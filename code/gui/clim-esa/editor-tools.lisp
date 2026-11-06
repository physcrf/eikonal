;;; 模型改文档的那一半：EDITOR-EDIT 工具从回合线程来，必须由 frame 线程做。
;;;
;;; 回合线程不能直接动 cluffer：undo 记录、装饰位置、光标与重画都归命令循环。这里用
;;; 一个 PENDING-EDITOR-EDIT 把请求交给 EXECUTE-FRAME-COMMAND，回合线程等 done 再拿结果；
;;; 与 QUESTIONS.LISP 是同一个交接方式。
;;;
;;; 应用一批 op 的 document 侧实现（revision CAS、快照、事务、对象/tree 边界）在
;;; editor-edit.lisp。
(cl:in-package #:eikonal.editor.base)
(defstruct (pending-editor-edit
             (:constructor %make-pending-editor-edit (designator revision ops)))
  designator
  revision
  ops
  ;; 结果/错误/完成三格由 frame 线程写、回合线程读；用独立锁，别拿 frame 的聊天锁。
  (lock (eikonal.clim.sys:make-lock "eikonal editor edit") :read-only t)
  (done-p nil)
  (result nil)
  (error nil))

(defstruct (pending-editor-command
             (:constructor %make-pending-editor-command (command args recovery)))
  command
  args
  recovery
  (lock (eikonal.clim.sys:make-lock "eikonal editor command") :read-only t)
  (done-p nil)
  (result nil)
  (error nil))

(defstruct (pending-editor-read
             (:constructor %make-pending-editor-read (thunk)))
  thunk
  (lock (eikonal.clim.sys:make-lock "eikonal editor read") :read-only t)
  (done-p nil)
  (result nil)
  (error nil))

(defun %map-after-replacement
    (line column end-line end-column start-line new-line-count new-last-column
     old-line-count)
  "Where (LINE, COLUMN) ends up after a replaced multi-line region.

Positions on the old end line move to the last new line; later lines only shift by
the line-count delta.
"
  (if (= line end-line)
      (values (+ start-line (1- new-line-count))
              (+ new-last-column (- column end-column)))
      (values (+ line (- new-line-count old-line-count)) column)))

(defun %remap-decorations
    (decorations start-line start-column end-line end-column old-line-count new)
  "Map DECORATIONS across replacing the region with NEW.

A span wholly before or after the region survives; one that merely touches a
boundary is trimmed; one that spans the whole region is split into its before and
after pieces.  A span wholly inside the region is dropped, because NEW is plain
text — this is what keeps a decoration on the suffix from bleeding onto the
replacement.
"
  (let* ((new-line-count (1+ (count #\Newline new)))
         (last-newline (position #\Newline new :from-end t))
         (new-last-column (if last-newline (- (length new) last-newline 1)
                              (length new))))
    (loop for decoration in decorations
          for sline = (base:decoration-start-line decoration)
          for scol = (base:decoration-start-column decoration)
          for eline = (base:decoration-end-line decoration)
          for ecol = (base:decoration-end-column decoration)
          for attributes = (base:decoration-attributes decoration)
          append
          (cond
            ;; 完全在区域之前：原样保留。
            ((%position<= eline ecol start-line start-column)
             (list decoration))
            ;; 完全在区域末尾之后：按行/列偏移搬过去。
            ((%position<= end-line end-column sline scol)
             (multiple-value-bind (nsline nscol)
                 (%map-after-replacement sline scol end-line end-column
                                         start-line new-line-count new-last-column
                                         old-line-count)
               (multiple-value-bind (neline necol)
                   (%map-after-replacement eline ecol end-line end-column
                                           start-line new-line-count new-last-column
                                           old-line-count)
                 (list (base:make-decoration nsline nscol neline necol attributes)))))
            ;; 起点在前、终点在区域内：只保留区域前的那一段。
            ((and (%position< sline scol start-line start-column)
                  (%position<= eline ecol end-line end-column)
                  (%position< start-line start-column eline ecol))
             (list (base:make-decoration sline scol start-line start-column attributes)))
            ;; 起点在区域内、终点在后：只保留区域后的那一段。
            ((and (%position<= start-line start-column sline scol)
                  (%position<= sline scol end-line end-column)
                  (%position< end-line end-column eline ecol))
             ;; 保留下来的那一段从 NEW 的末尾开始，不能按旧的 start 行做行偏移；
             ;; 否则区域内的起点会留在原来那一行。
             (multiple-value-bind (nsline nscol)
                 (values (+ start-line (1- new-line-count)) new-last-column)
               (multiple-value-bind (neline necol)
                   (%map-after-replacement eline ecol end-line end-column
                                           start-line new-line-count new-last-column
                                           old-line-count)
                 (list (base:make-decoration nsline nscol neline necol attributes)))))
            ;; 横跨整个区域：拆成区域前、区域后两段。
            ((and (%position< sline scol start-line start-column)
                  (%position< end-line end-column eline ecol))
             (multiple-value-bind (neline necol)
                 (%map-after-replacement eline ecol end-line end-column
                                         start-line new-line-count new-last-column
                                         old-line-count)
               (multiple-value-bind (nsline nscol)
                   (%map-after-replacement end-line end-column end-line end-column
                                           start-line new-line-count new-last-column
                                           old-line-count)
                 (list (base:make-decoration sline scol start-line start-column attributes)
                       (base:make-decoration nsline nscol neline necol attributes)))))
            (t nil)))))

(defun replace-text-via-document (buffer line column end-line end-column new)
  "Replace the single-line range with NEW through DOCUMENT-REPLACE.

DOCUMENT-REPLACE already maps decorations through the region deletion and the
string insertion, which is the same arithmetic the old delete-loop +
INSERT-CHARACTERS path used: a span covering the replaced text keeps its
attributes.  Answers the new range's end position; point ends after it."
  (multiple-value-bind (nodes lines) (%string-document-nodes new)
    (declare (ignore lines))
    (let ((after (eikonal.document:document-replace
                  buffer
                  (eikonal.document:make-document-range
                   (base:buffer-document-position buffer line column)
                   (base:buffer-document-position buffer end-line end-column))
                  nodes)))
      (multiple-value-bind (after-line after-column)
          (base:document-position-buffer-location buffer after)
        (edit:move-cursor-to-line (edit:point buffer) after-line after-column))
      after)))

(defun %replace-text-locally (buffer old new)
  "Replace the first OLD with NEW in place, answering the new text.

OLD may span lines.  The region goes through DOCUMENT-REPLACE.  A multi-line OLD
captures the decoration list first and installs the remapped spans afterwards;
spans outside the region survive, spans wholly inside it are dropped because NEW
is plain text.
"
  (let* ((text (base:buffer-text buffer))
         (start (search old text)))
    (when start
      (let* ((count (length old))
             (multiline (or (find #\Newline old) (find #\Return old)))
             (old-decorations (and multiline
                                   (copy-list (base:buffer-decorations buffer)))))
        (multiple-value-bind (line column) (%text-position text start)
          (multiple-value-bind (end-line end-column)
              (%text-position text (+ start count))
            (progn
              (replace-text-via-document buffer line column end-line end-column
                                         new)
              (when (and multiline old-decorations)
                (base:replace-decorations
                 buffer
                 (%remap-decorations old-decorations line column
                                     end-line end-column
                                     (1+ (count #\Newline old)) new))))
            (concatenate 'string
                         (subseq text 0 start)
                         new
                         (subseq text (+ start count)))))))))

(defun %replace-text-in-object-buffer (buffer old new)
  "Replace OLD when it lies entirely in character items of one line.

Object buffers are edited only where the target is plain characters: the object
items themselves, and their printed representations in `BUFFER-TEXT`, are left
alone.  A target that contains a newline, or that touches an object's printed
span, is refused (NIL) rather than rewriting the document and losing item identity.
"
  (when (and (plusp (length old))
             (not (find #\Newline old))
             (not (find #\Return old)))
    (let ((text (eikonal.cluffer:buffer (edit:point buffer))))
      (loop for line-number from 0 below (eikonal.cluffer:line-count text)
            for line = (eikonal.cluffer:find-line text line-number)
            do (let* ((items (eikonal.cluffer:items line))
                      (line-text (with-output-to-string (stream)
                                   (loop for item across items
                                         do (format stream "~a" item))))
                      (char-columns (make-array (length line-text)
                                                :element-type 'bit
                                                :initial-element 0))
                      (item-columns (make-array (length line-text)
                                                :element-type 'fixnum
                                                :initial-element 0))
                      (column 0))
                 ;; CHAR-COLUMNS marks real character items; ITEM-COLUMNS maps a
                 ;; text column back to the cluffer item index (an object's printed
                 ;; form is several text columns wide but one item).
                 (loop for item across items
                       for item-index from 0
                       for printed = (format nil "~a" item)
                       do (when (characterp item)
                            (setf (aref char-columns column) 1))
                          (loop for offset from 0 below (length printed)
                                do (setf (aref item-columns (+ column offset)) item-index))
                          (incf column (length printed)))
                 (loop for start = (search old line-text)
                       then (search old line-text :start2 (1+ start))
                       while start
                       when (loop for offset from start below (+ start (length old))
                                  always (= 1 (aref char-columns offset)))
                         do (let ((item-column (aref item-columns start)))
                              (replace-text-via-document
                               buffer line-number item-column
                               line-number (+ item-column (length old))
                               new)
                              (return-from %replace-text-in-object-buffer
                                (base:buffer-text buffer)))))))
    nil))


(defun apply-editor-text-edit (buffer old new)
  "Replace the first OLD with NEW in BUFFER, answering the new text.

A plain-text buffer is replaced locally.  In an object-bearing buffer, OLD must
lie entirely in character items on one line: the object items are never rewritten
or deleted, and their identity survives.  The command wrapper's undo group records
every primitive edit.
"
  (if (buffer-object-bearing-p buffer)
      (or (%replace-text-in-object-buffer buffer old new)
          (error "对象缓冲区里 OLD 不在同一行的纯字符段内；EDITOR_WRITE 不改对象本身。"))
      (let* ((text (base:buffer-text buffer))
             (start (search old text)))
        (unless start
          (error "缓冲区 ~a 里找不到要替换的文本。"
                 (or (ignore-errors (utils:name buffer)) "?")))
        (or (%replace-text-locally buffer old new)
            (error "替换失败：位置无法映射。")))))

(eikonal.editor.base:define-internal-command (com-editor-apply-edit
                                   :name "Apply an editor edit"
                                   :command-table global-table) ()
  "把 FRAME 上挂着的那次 EDITOR-EDIT 落到目标文档（frame 线程）。

它自己开一次 `:commit-on-error nil` 的事务（见 EDITOR-APPLY-EDIT），所以命令边界
必须把它放进例外名单，不能再套一层当前缓冲区事务。"
  (let* ((frame eikonal.clim:*application-frame*)
         (pending (and (typep frame 'eikonal) (frame-editor-edit frame))))
    (when pending
      (handler-case
          (let* ((designator (pending-editor-edit-designator pending))
                 (target (editor-edit-target designator frame)))
            (unless target
              (editor-edit-fail "BUFFER_NOT_FOUND"
                                "没有打开的缓冲区或文档叫 ~s。"
                                designator))
            (let* ((session (ignore-errors (platform-current-session frame)))
                   (session (and session
                                 (eq (ignore-errors
                                       (base:session-document session))
                                     target)
                                 session))
                   (result (editor-apply-edit
                            target
                            (pending-editor-edit-revision pending)
                            (pending-editor-edit-ops pending)
                            :session session)))
              (eikonal.clim.sys:with-lock-held ((pending-editor-edit-lock pending))
                (setf (pending-editor-edit-result pending) result))))
        (error (condition)
          (eikonal.clim.sys:with-lock-held ((pending-editor-edit-lock pending))
            (setf (pending-editor-edit-error pending) condition))))
      (eikonal.clim.sys:with-lock-held ((pending-editor-edit-lock pending))
        (setf (pending-editor-edit-done-p pending) t)))))

(eikonal.editor.base:define-internal-command (com-editor-call-command
                                   :name "Call an editor command"
                                   :command-table global-table) ()
  "把 FRAME 上挂着的那次命令调用执行掉（frame 线程）。

走的是 M-x 同一条 `(execute-frame-command frame (cons command args))`：撤销组、
document 事务、after-command-hook 都是同一条路径。"
  (let* ((frame eikonal.clim:*application-frame*)
         (pending (and (typep frame 'eikonal) (frame-editor-command frame))))
    (when pending
      (handler-case
          (eikonal.clim.sys:with-lock-held ((pending-editor-command-lock pending))
            (setf (pending-editor-command-result pending)
                  ;; Cut 2：命令体失败不往外抛，结果对象带回 :failed / :code /
                  ;; :recoveries；调用方（PLATFORM-CALL-COMMAND）再决定怎么报。
                  (execute-command
                   frame
                   (pending-editor-command-command pending)
                   :args (pending-editor-command-args pending)
                   :recovery (pending-editor-command-recovery pending))))
        (error (condition)
          (eikonal.clim.sys:with-lock-held ((pending-editor-command-lock pending))
            (setf (pending-editor-command-error pending) condition))))
      (eikonal.clim.sys:with-lock-held ((pending-editor-command-lock pending))
        (setf (pending-editor-command-done-p pending) t)))))

(defun wait-for-editor-command (pending)
  "Wait up to fifteen seconds for PENDING; answer its result or signal its error."
  (loop repeat 300
        until (eikonal.clim.sys:with-lock-held ((pending-editor-command-lock pending))
                (pending-editor-command-done-p pending))
        do (sleep 0.05))
  (eikonal.clim.sys:with-lock-held ((pending-editor-command-lock pending))
    (unless (pending-editor-command-done-p pending)
      (error "编辑器在十五秒内没有完成这条命令。"))
    (let ((error (pending-editor-command-error pending)))
      (when error (error error))
      (pending-editor-command-result pending))))

(defun editor-call-command-in-frame (frame command args &key recovery)
  "Ask FRAME's thread to run COMMAND with ARGS; answer its value.

Only one command at a time: a pending buffer edit or another command is refused
rather than queued (same reasoning as EDITOR-EDIT-IN-FRAME)."
  (unless (and frame (eq (ignore-errors (eikonal.clim:frame-state frame)) :enabled))
    (editor-edit-fail "NO_FRAME" "没有可用的编辑器窗口。"))
  (when (or (frame-editor-edit frame) (frame-editor-command frame))
    (editor-edit-fail "PLATFORM_BUSY"
                      "编辑器正忙（另一条修改或命令还没完成），稍后再试。"))
  (let ((pending (%make-pending-editor-command command args recovery)))
    (setf (frame-editor-command frame) pending)
    (unwind-protect
         (progn
           (ignore-errors
            (eikonal.clim:execute-frame-command frame '(com-editor-call-command)))
           (wait-for-editor-command pending))
      (setf (frame-editor-command frame) nil))))

(defun wait-for-editor-edit (pending)
  "Wait up to ten seconds for PENDING; answer its result or signal its error."
  (loop repeat 200
        until (eikonal.clim.sys:with-lock-held ((pending-editor-edit-lock pending))
                (pending-editor-edit-done-p pending))
        do (sleep 0.05))
  (eikonal.clim.sys:with-lock-held ((pending-editor-edit-lock pending))
    (unless (pending-editor-edit-done-p pending)
      (error "编辑器在十秒内没有完成这次修改。"))
    (let ((error (pending-editor-edit-error pending)))
      (when error (error error))
      (pending-editor-edit-result pending))))

(defun wait-for-editor-read (pending)
  "Wait up to five seconds for PENDING; answer its result or signal its error."
  (loop repeat 100
        until (eikonal.clim.sys:with-lock-held ((pending-editor-read-lock pending))
                (pending-editor-read-done-p pending))
        do (sleep 0.05))
  (eikonal.clim.sys:with-lock-held ((pending-editor-read-lock pending))
    (unless (pending-editor-read-done-p pending)
      (error "编辑器在五秒内没有完成这次读取。"))
    (let ((error (pending-editor-read-error pending)))
      (when error (error error))
      (pending-editor-read-result pending))))

(defun editor-call-on-frame (frame thunk)
  "Run THUNK on FRAME's thread and return its value.

The chat backend calls the editor bridge from the turn/tool thread; `frame:buffers`
and Cluffer reads must stay on the frame thread.  When already on that thread (or
before the frame has a process) call THUNK directly; otherwise hand it to the
command loop and wait.
"
  (unless (and frame (eq (ignore-errors (eikonal.clim:frame-state frame)) :enabled))
    (error "没有可用的编辑器窗口。"))
  (let ((process (ignore-errors (eikonal.clim::frame-process frame))))
    (if (or (null process)
            (eq process (bordeaux-threads:current-thread)))
        (funcall thunk)
        (progn
          (when (frame-editor-read frame)
            (error "另一条编辑器读取还没完成，稍后再试。"))
          (let ((pending (%make-pending-editor-read thunk)))
            (setf (frame-editor-read frame) pending)
            (unwind-protect
                 (progn
                   (eikonal.clim:execute-frame-command
                    frame '(com-editor-bridge-read))
                   (wait-for-editor-read pending))
              (setf (frame-editor-read frame) nil)))))))

(eikonal.editor.base:define-internal-command (com-editor-bridge-read
                                               :name "Run a pending editor read"
                                               :command-table global-table) ()
  (let* ((frame eikonal.clim:*application-frame*)
         (pending (and (typep frame 'eikonal) (frame-editor-read frame))))
    (when pending
      (handler-case
          (eikonal.clim.sys:with-lock-held ((pending-editor-read-lock pending))
            (setf (pending-editor-read-result pending)
                  (funcall (pending-editor-read-thunk pending))))
        (error (condition)
          (eikonal.clim.sys:with-lock-held ((pending-editor-read-lock pending))
            (setf (pending-editor-read-error pending) condition))))
      (eikonal.clim.sys:with-lock-held ((pending-editor-read-lock pending))
        (setf (pending-editor-read-done-p pending) t)))))

(defun editor-edit-in-frame (designator expect-revision ops
                             &optional (frame eikonal.clim:*application-frame*))
  "Ask FRAME's thread to run one EDITOR-EDIT; answer its result plist.

Only one edit at a time: a second request while PENDING-EDITOR-EDIT is occupied
is refused with PLATFORM_BUSY instead of queued (two tools rewriting one buffer
would race on the undo group).

The handoff rides COM-EDITOR-BRIDGE-READ (the reliable frame-entry command, also
used by every read) and calls COM-EDITOR-APPLY-EDIT inside it.  The boundary
excludes COM-EDITOR-BRIDGE-READ from its current-buffer transaction, so the edit
still gets exactly its own target-document transaction.
"
  (unless (and frame (eq (ignore-errors (eikonal.clim:frame-state frame)) :enabled))
    (editor-edit-fail "NO_FRAME" "没有可用的编辑器窗口。"))
  (when (frame-editor-edit frame)
    (editor-edit-fail "PLATFORM_BUSY" "另一条编辑器编辑还没完成，稍后再试。"))
  (let ((pending (%make-pending-editor-edit designator expect-revision ops)))
    (setf (frame-editor-edit frame) pending)
    (unwind-protect
         (progn
           (handler-case
               (editor-call-on-frame
                frame
                (lambda ()
                  (let ((eikonal.clim:*application-frame* frame))
                    (com-editor-apply-edit))))
             (error (condition)
               (eikonal.clim.sys:with-lock-held ((pending-editor-edit-lock pending))
                 (setf (pending-editor-edit-error pending) condition)
                 (setf (pending-editor-edit-done-p pending) t))))
           (wait-for-editor-edit pending))
      (setf (frame-editor-edit frame) nil))))

(defun editor-replace-text-in-frame (designator old new
                                     &optional (frame eikonal.clim:*application-frame*))
  "Compatibility wrapper: replace the first OLD with NEW through EDITOR-EDIT.

The new tool surface is EDITOR-EDIT; this entry keeps the old bridge capability
working.  It reads the revision on the frame thread first, then runs the same
revision-checked transaction, so a concurrent edit is refused instead of applied
to stale text.
"
  (unless (and frame (eq (ignore-errors (eikonal.clim:frame-state frame)) :enabled))
    (editor-edit-fail "NO_FRAME" "没有可用的编辑器窗口。"))
  (let ((revision
          (editor-call-on-frame
           frame
           (lambda ()
             (let ((target (editor-edit-target designator frame)))
               (unless target
                 (editor-edit-fail "BUFFER_NOT_FOUND"
                                   "没有打开的缓冲区或文档叫 ~s。" designator))
               (eikonal.document:document-revision target))))))
    (editor-edit-in-frame
     designator revision
     (list (list :op :replace_text :old old :new new))
     frame)
    (editor-call-on-frame
     frame
     (lambda ()
       (let ((target (editor-edit-target designator frame)))
         (if (typep target 'base:standard-buffer)
             (base:buffer-text target)
             ""))))))
