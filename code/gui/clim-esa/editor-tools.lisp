;;; 模型改文档的那一半：EDITOR-EDIT 工具从回合线程来，必须由 frame 线程做。
;;;
;;; 回合线程不能直接动 buffer/document：undo 记录、装饰位置、光标与重画都归命令循环。这里用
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

(defstruct (pending-editor-read
             (:constructor %make-pending-editor-read (thunk)))
  thunk
  (lock (eikonal.clim.sys:make-lock "eikonal editor read") :read-only t)
  (done-p nil)
  (result nil)
  (error nil)
  ;; B4：调用方在 thunk 还没开始时超时，就把这一格置 T；frame 线程的
  ;; COM-EDITOR-BRIDGE-READ 看到它就不执行 thunk（不是「只让调用方放弃」）。
  (cancelled-p nil))

(defvar *editor-handoff-lock* (eikonal.clim.sys:make-lock "eikonal editor handoff")
  "保护每个 frame 的 FRAME-EDITOR-READ 抢占/清空。

pending 自己的锁只负责发布 result/error/done，不该用来决定谁拥有 frame 的唯一读槽。
把检查和设置放进同一把锁，才不会让两个非 frame 调用方同时通过「忙」检查（2026-11-21）。
")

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
    (let ((after (doc:document-replace
                  buffer
                  (doc:make-document-range
                   (base:document-line-column-position buffer line column)
                   (base:document-line-column-position
                    buffer end-line end-column))
                  nodes)))
      (multiple-value-bind (after-line after-column)
          (base:document-position-line-column buffer after)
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
    (let ((text buffer))
      (loop for line-number from 0 below (edit:buffer-line-count text)
            do (let* ((items (edit:buffer-line-items text line-number))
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
                 ;; text column back to the buffer item index (an object's printed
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
                 (or (with-noted-errors () (eikonal.esclados.utils:name buffer)) "?")))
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
            (let* ((session (with-noted-errors () (platform-current-session frame)))
                   (session (and session
                                 (eq (with-noted-errors ()
                                       (base:session-document session))
                                     target)
                                 session))
                   (result (editor-apply-edit
                            target
                            (pending-editor-edit-revision pending)
                            (pending-editor-edit-ops pending)
                            :session session)))
              ;; 改了文档就重画**显示它的窗格**：工具编辑不走命令循环的 redisplay，
              ;; 光标也不一定在那块窗格里（焦点可能在聊天框），只刷当前窗格会让用户
              ;; 「点一下才看到结果」（2026-11-26 用户报告）。
              (refresh-document-panes target frame)
              (eikonal.clim.sys:with-lock-held ((pending-editor-edit-lock pending))
                (setf (pending-editor-edit-result pending) result))))
        (error (condition)
          (eikonal.clim.sys:with-lock-held ((pending-editor-edit-lock pending))
            (setf (pending-editor-edit-error pending) condition))))
      (eikonal.clim.sys:with-lock-held ((pending-editor-edit-lock pending))
        (setf (pending-editor-edit-done-p pending) t)))))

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

(defun wait-for-editor-read (pending &key (seconds 5))
  "按**墙钟**最多等 SECONDS 秒；返回结果或抛出错误。

deadline 用 INTERNAL-REAL-TIME 算，不用循环次数：frame 线程可能忙任意长时间，
它 thunk 持锁时更不能把这次调用变成无限等待（2026-11-21）。"
  (let ((deadline (+ (get-internal-real-time)
                     (round (* seconds internal-time-units-per-second)))))
    (loop
      (when (eikonal.clim.sys:with-lock-held ((pending-editor-read-lock pending))
              (pending-editor-read-done-p pending))
        (return))
      (when (>= (get-internal-real-time) deadline)
        (error "编辑器在 ~a 秒内没有完成这次读取。" seconds))
      (sleep 0.02))
    (eikonal.clim.sys:with-lock-held ((pending-editor-read-lock pending))
      (let ((error (pending-editor-read-error pending)))
        (when error (error error))
        (pending-editor-read-result pending)))))

(defun %frame-process-or-wait (frame &key (seconds 2))
  "FRAME's process, waiting briefly for the top-level loop to install it.

ENABLE-FRAME sets `frame-state' to :enabled before RUN-FRAME-TOP-LEVEL binds
the process slot; a caller that reads the slot in that window would otherwise
mistake a live frame for one without a thread and run THUNK on its own thread.
"
  (or (eikonal.clim.internals::frame-process frame)
      (loop repeat (round (* seconds 20))
            for process = (eikonal.clim.internals::frame-process frame)
            when process return process
            do (sleep 0.05))))

(defun %claim-editor-read (frame pending)
  "把 PENDING 装成 FRAME 的唯一读请求；已有请求在飞就拒绝。

检查和设置共用 *EDITOR-HANDOFF-LOCK*：两个非 frame 调用方不能都看到空槽，
再互相覆盖对方的 pending（2026-11-21）。
"
  (eikonal.clim.sys:with-lock-held (*editor-handoff-lock*)
    (when (frame-editor-read frame)
      (error "编辑器正忙（另一条读取/命令还没完成），稍后再试。"))
    (setf (frame-editor-read frame) pending))
  pending)

(defun %release-editor-read (frame pending)
  "只在槽还属于 PENDING 时清空它。

超时的调用方不能把后来者的 pending 一起清掉。"
  (eikonal.clim.sys:with-lock-held (*editor-handoff-lock*)
    (when (eq (frame-editor-read frame) pending)
      (setf (frame-editor-read frame) nil))))

(defun editor-call-on-frame (frame thunk &key (seconds 5))
  "在 FRAME 的线程里跑 THUNK，返回它的值。

聊天后端从回合/工具线程调编辑器桥；`eikonal.esclados.frame:buffers` 与缓冲区读取必须留在 frame
线程。已经在该线程（或 frame 还没有进程）时直接调用；否则交给命令循环，按墙钟
最多等 SECONDS 秒。
"
  (unless (and frame (eq (with-noted-errors () (eikonal.clim:frame-state frame)) :enabled))
    (error "没有可用的编辑器窗口。"))
  (let ((process (%frame-process-or-wait frame)))
    (if (or (null process)
            (eq process (eikonal.clim.sys:current-process)))
        (funcall thunk)
        (let ((pending (%make-pending-editor-read thunk))
              (completed nil))
          (%claim-editor-read frame pending)
          (unwind-protect
               (prog1 (progn
                        (eikonal.clim:execute-frame-command
                         frame '(com-editor-bridge-read))
                        (wait-for-editor-read pending :seconds seconds))
                 (setf completed t))
            (unless completed
              ;; B4：超时/出错时，thunk 可能还排在 frame 的命令循环里。标成
              ;; cancelled 并置 done，让 frame 线程跳过它，而不是稍后替一个
              ;; 已经放弃的调用方执行副作用。
              (eikonal.clim.sys:with-lock-held ((pending-editor-read-lock pending))
                (setf (pending-editor-read-cancelled-p pending) t
                      (pending-editor-read-done-p pending) t)))
            (%release-editor-read frame pending))))))

(defun %run-pending-editor-read (pending)
  "Run PENDING's thunk unless it was cancelled; publish result/error.

The cancellation check and the thunk share no lock (a thunk may take arbitrarily
long); only the check and the result publication take PENDING's lock.  A caller
that timed out marks CANCELLED-P under the same lock, so either the frame thread
sees the flag before starting, or the thunk already started and the caller can
only abandon its result (B4: cancel the queued thunk, not just the waiter)."
  (unless (eikonal.clim.sys:with-lock-held ((pending-editor-read-lock pending))
            (pending-editor-read-cancelled-p pending))
    (let ((value nil) (failure nil) (ok nil))
      (handler-case
          (progn
            (setf value (funcall (pending-editor-read-thunk pending))
                  ok t))
        (error (condition)
          (setf failure condition)))
      (eikonal.clim.sys:with-lock-held ((pending-editor-read-lock pending))
        (if ok
            (setf (pending-editor-read-result pending) value)
            (setf (pending-editor-read-error pending) failure))
        (setf (pending-editor-read-done-p pending) t)))))

(eikonal.editor.base:define-internal-command (com-editor-bridge-read
                                               :name "Run a pending editor read"
                                               :command-table global-table) ()
  (let* ((frame eikonal.clim:*application-frame*)
         (pending (and (typep frame 'eikonal)
                       (eikonal.clim.sys:with-lock-held (*editor-handoff-lock*)
                         (frame-editor-read frame)))))
    (when pending
      (%run-pending-editor-read pending))))

(defun editor-call-command-in-frame (frame command args &key recovery)
  "Ask FRAME's thread to run COMMAND with ARGS; answer its COMMAND-OUTCOME.

Only one edit or read at a time: a pending buffer edit is refused rather than
queued (same reasoning as EDITOR-EDIT-IN-FRAME).  The handoff rides
COM-EDITOR-BRIDGE-READ, the same frame-entry command as reads and edits, so
commands and reads share one queue and one busy check."
  (unless (and frame (eq (with-noted-errors () (eikonal.clim:frame-state frame)) :enabled))
    (editor-edit-fail "NO_FRAME" "没有可用的编辑器窗口。"))
  (when (frame-editor-edit frame)
    (editor-edit-fail "PLATFORM_BUSY"
                      "编辑器正忙（另一条修改还没完成），稍后再试。"))
  (editor-call-on-frame
   frame
   (lambda ()
     (execute-command frame command :args args :recovery recovery))
   :seconds 15))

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
  (unless (and frame (eq (with-noted-errors () (eikonal.clim:frame-state frame)) :enabled))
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
  (unless (and frame (eq (with-noted-errors () (eikonal.clim:frame-state frame)) :enabled))
    (editor-edit-fail "NO_FRAME" "没有可用的编辑器窗口。"))
  (let ((revision
          (editor-call-on-frame
           frame
           (lambda ()
             (let ((target (editor-edit-target designator frame)))
               (unless target
                 (editor-edit-fail "BUFFER_NOT_FOUND"
                                   "没有打开的缓冲区或文档叫 ~s。" designator))
               (doc:document-revision target))))))
    (editor-edit-in-frame
     designator revision
     (list (list :op :replace_text :old old :new new))
     frame)
    (editor-call-on-frame
     frame
     (lambda ()
       (let ((target (editor-edit-target designator frame)))
         (if (typep target 'base:buffer)
             (base:buffer-text target)
             ""))))))
