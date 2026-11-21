;;; EDITOR-EDIT 的 apply 侧：把校验过的 op 落到缓冲区/tree，一个事务、失败整批回滚。
;;;
;;; op 的解析与校验在 editor-edit.lisp；这里只做 APPLY、revision CAS、目标解析和
;;; 事务边界。对象 item 与 tree 文本节点的限制在这一层拒绝（OBJECT_IN_RANGE）。
(cl:in-package #:eikonal.editor.base)

(defun %check-tree-op-range (document op)
  (let* ((start (editor-edit-op-start op))
         (end (editor-edit-op-end op))
         (start-index (eikonal.document:document-position-index start))
         (end-index (eikonal.document:document-position-index end))
         (count (eikonal.document:document-node-count document)))
    (when (eikonal.document:position< end start)
      (editor-edit-fail "INVALID_RANGE" "start 在 end 之后。"))
    ;; text-document stores line/object nodes, so one op may span several nodes
    ;; (the document layer replaces the range at once); only object nodes inside
    ;; the range are rejected.  Endpoints must be inside text nodes or on boundaries.
    (when (typep document 'eikonal.base:text-document)
      (let ((start-node (and (< start-index count)
                             (handler-case (eikonal.document:document-node-at document start-index)
                               (error () nil))))
            (end-node (and (< end-index count)
                           (handler-case (eikonal.document:document-node-at document end-index)
                             (error () nil)))))
        (when (and start-node (plusp (eikonal.document:document-position-offset start))
                   (not (eq (eikonal.document:node-kind start-node) :text)))
          (editor-edit-fail "OBJECT_IN_RANGE" "start 落在非文本节点上。"))
        (when (and end-node (plusp (eikonal.document:document-position-offset end))
                   (not (eq (eikonal.document:node-kind end-node) :text)))
          (editor-edit-fail "OBJECT_IN_RANGE" "end 落在非文本节点上。"))
        (loop for index from start-index below end-index
              for node = (eikonal.document:document-node-at document index)
              do (unless (member (eikonal.document:node-kind node) '(:text :line-break))
                   (editor-edit-fail
                    "OBJECT_IN_RANGE"
                    "编辑区间里有 ~a 节点；对象缓冲区只允许纯字符段。"
                    (eikonal.document:node-kind node))))
        (return-from %check-tree-op-range t)))
    (cond
      ((eikonal.document:position= start end)
       (unless (or (= start-index count)
                   (let ((node (handler-case
                                   (eikonal.document:document-node-at document start-index)
                                 (error () nil))))
                     (and node (eq (eikonal.document:node-kind node) :text))))
         (editor-edit-fail
          "OBJECT_IN_RANGE"
          "v1 的 op 只能落在同一个文本节点内；这里落在 ~a 节点上。请按节点拆分 op。"
          (or (with-noted-errors ("%check-tree-op-range:49")
                (eikonal.document:node-kind (eikonal.document:document-node-at document start-index)))
              :non-text))))
      (t
       (unless (= start-index end-index)
         (editor-edit-fail
          "OBJECT_IN_RANGE"
          "v1 一条 op 只能在同一个文本节点内（节点 ~a → ~a）；跨节点请按节点拆分 op。"
          start-index end-index))
       (let ((node (handler-case (eikonal.document:document-node-at document start-index)
                     (error () nil))))
         (unless (and node (eq (eikonal.document:node-kind node) :text))
           (editor-edit-fail
            "OBJECT_IN_RANGE"
            "v1 一条 op 只能落在同一个文本节点内；节点 #~a 是 ~a。请按节点拆分 op。"
            start-index (or (and node (eikonal.document:node-kind node)) :out-of-range))))))))

(defun %tree-insert-op (document op)
  (let* ((position (editor-edit-op-start op))
         (index (eikonal.document:document-position-index position))
         (offset (eikonal.document:document-position-offset position))
         (count (eikonal.document:document-node-count document))
         (nodes (editor-edit-op-nodes op)))
    (if (= index count)
        (eikonal.document:document-insert document (eikonal.document:make-document-position count 0) nodes)
        (let* ((node (eikonal.document:document-node-at document index))
               (text (eikonal.document:node-text node))
               (prefix (subseq text 0 offset))
               (suffix (subseq text offset)))
          (eikonal.document:document-replace
           document
           (eikonal.document:make-document-range (eikonal.document:make-document-position index 0)
                                    (eikonal.document:make-document-position (1+ index) 0))
           (append (when (plusp (length prefix))
                     (list (eikonal.document:make-text-run prefix)))
                   nodes
                   (when (plusp (length suffix))
                     (list (eikonal.document:make-text-run suffix)))))))))

(defun %tree-replace-op (document op)
  "Replace OP's range with its nodes; text-document allows cross-node ranges.

PREFIX/SUFFIX come from the text nodes at the range ends; object nodes are never
split (validation already rejects them)."
  (let* ((start (editor-edit-op-start op))
         (end (editor-edit-op-end op))
         (index (eikonal.document:document-position-index start))
         (from (eikonal.document:document-position-offset start))
         (end-index (eikonal.document:document-position-index end))
         (to (eikonal.document:document-position-offset end))
         (count (eikonal.document:document-node-count document))
         (start-node (and (< index count)
                          (eikonal.document:document-node-at document index)))
         (end-node (and (< end-index count)
                        (eikonal.document:document-node-at document end-index)))
         (prefix (when (and start-node
                            (eq (eikonal.document:node-kind start-node) :text)
                            (plusp from))
                   (eikonal.document:node-text start-node)))
         (suffix (when (and end-node
                            (eq (eikonal.document:node-kind end-node) :text)
                            (plusp to))
                   (eikonal.document:node-text end-node)))
         (range-start index)
         (range-end (if (and suffix (< end-index count))
                        (1+ end-index)
                        end-index)))
    (eikonal.document:document-replace
     document
     (eikonal.document:make-document-range
      (eikonal.document:make-document-position range-start 0)
      (eikonal.document:make-document-position range-end 0))
     (append (when (plusp (length (or prefix "")))
               (list (eikonal.document:make-text-run (subseq prefix 0 from))))
             (editor-edit-op-nodes op)
             (when (plusp (length (or suffix "")))
               (list (eikonal.document:make-text-run (subseq suffix to))))))))

(defun %apply-tree-editor-op (document op)
  (%check-tree-op-range document op)
  (if (typep document 'eikonal.base:text-document)
      ;; 文本缓冲区走 text-document 的专门路径：它自己会按行列映射 decorations。
      (ecase (editor-edit-op-kind op)
        (:insert (%tree-insert-op document op))
        ((:replace :delete) (%tree-replace-op document op)))
      ;; tree document 必须走 base 的写路径：它在拆 run 时保留 :ATTRIBUTES，并把注解
      ;; 按 run 内偏移重映射（%TREE-INSERT-OP 直接 make-text-run + document-replace 会
      ;; 把富文本/链接属性一起丢掉——2026-11-15 审查）。
      (ecase (editor-edit-op-kind op)
        (:insert (eikonal.base::%tree-document-insert
                  document
                  (editor-edit-op-start op)
                  (editor-edit-op-nodes op)))
        ((:replace :delete)
         (eikonal.base::%tree-document-replace
          document
          (eikonal.document:make-document-range
           (editor-edit-op-start op)
           (editor-edit-op-end op))
          (editor-edit-op-nodes op))))))

(defun %apply-editor-edit-op (document op)
  (if (typep document 'eikonal.document:simple-document)
      (%apply-tree-editor-op document op)
      (editor-edit-fail "BUFFER_NOT_FOUND" "不支持的编辑目标：~s"
                        (type-of document))))

(defun %editor-document-flat-offset (document position)
  "Character offset of POSITION in DOCUMENT's plain-text projection."
  (let ((index (eikonal.document:document-position-index position))
        (offset (eikonal.document:document-position-offset position))
        (count (eikonal.document:document-node-count document)))
    (loop for i from 0 below (min index count)
          sum (length (eikonal.document:node-plain-text (eikonal.document:document-node-at document i)))
            into flat
          finally (return (+ flat offset)))))

(defun %editor-document-position-at-flat (document flat)
  (let ((count (eikonal.document:document-node-count document))
        (remaining flat))
    (cond
      ((<= flat 0) (eikonal.document:make-document-position 0 0))
      (t
       (loop for index from 0 below count
             for text = (eikonal.document:node-plain-text (eikonal.document:document-node-at document index))
             for length = (length text)
             do (cond
                  ((< remaining length)
                   (return (eikonal.document:make-document-position index remaining)))
                  ((= remaining length)
                   (return (if (< (1+ index) count)
                               (eikonal.document:make-document-position (1+ index) 0)
                               (eikonal.document:make-document-position count 0))))
                  (t (decf remaining length)))
             finally (return (eikonal.document:make-document-position count 0)))))))

(defun %editor-map-edit-position (document position old-flat start end delta)
  "Map POSITION through replacing [START, END] with DELTA more characters.

OLD-FLAT is POSITION's character offset before the edit.  Positions before the
range do not move; a position inside it collapses onto START; at/after END it
shifts by DELTA.  A zero-length insertion leaves a position exactly at the
insertion point before the inserted text (the agent must not grab the cursor).
"
  (cond
    ((null position) nil)
    ((and (eikonal.document:position= start end)
          (eikonal.document:position= position start))
     position)
    ((eikonal.document:position< position start) position)
    ((eikonal.document:position<= end position)
     (%editor-document-position-at-flat document (+ old-flat delta)))
    (t start)))

(defun %editor-document-name (document)
  (cond
    ((typep document 'base:buffer)
     (or (with-noted-errors ("%editor-document-name:189") (utils:name document)) "未命名缓冲区"))
    ((typep document 'base:tree-document)
     (let ((path (with-noted-errors ("%editor-document-name:191") (base:tree-document-path document))))
       (if path (namestring path) "未命名文档")))
    (t "文档")))

(defun %ensure-editor-edit-writable (document session)
  "EDITOR-EDIT 的只读门：与 SESSION-EDIT 共用 BASE:PAGE-READ-ONLY-P。

这里不再分别查 buffer / tree / session 三个标志：同一个页面在三处必须给出同一个答案
（2026-11-21）。编辑器的错误码仍是 READ_ONLY_BUFFER，agent 侧协议不变。
"
  (let ((reason (base:page-read-only-reason session document)))
    (when reason
      (editor-edit-fail "READ_ONLY_BUFFER"
                        "~a 是只读的（~(~a~)）。"
                        (%editor-document-name document) reason)))
  t)

(defun %editor-edit-op-report (op)
  (list :kind (editor-edit-op-label op)
        :start (list (eikonal.document:document-position-index (editor-edit-op-start op))
                     (eikonal.document:document-position-offset (editor-edit-op-start op)))
        :end (list (eikonal.document:document-position-index (editor-edit-op-end op))
                   (eikonal.document:document-position-offset (editor-edit-op-end op)))
        :text (editor-edit-op-text op)
        :old (editor-edit-op-old op)
        :new (editor-edit-op-new op)
        :occurrence (editor-edit-op-occurrence op)))

(defun editor-apply-edit (document expect-revision ops &key session)
  "Apply OPS to DOCUMENT in one transaction after checking EXPECT-REVISION.

Returns a plist describing the call (:NAME :REVISION-BEFORE :REVISION-AFTER :OPS
:UNDO-COUNT :TARGET :MODIFIED).  Signals EDITOR-EDIT-ERROR with the contract's
codes when refused.  An error inside the transaction rolls the whole batch back
(:COMMIT-ON-ERROR NIL); the document is untouched and no undo entry is pushed.
"
  (let* ((name (%editor-document-name document))
         (before (eikonal.document:document-revision document)))
    (unless (and (integerp expect-revision) (= expect-revision before))
      (editor-edit-fail "DOCUMENT_CHANGED"
                        "~a 的 revision 是 ~a，期望 ~a；没有修改任何字符。"
                        name before expect-revision))
    (%ensure-editor-edit-writable document session)
    (let* ((prepared (%prepare-editor-edit-ops document ops))
           (state (and session
                       (eq (with-noted-errors ("editor-apply-edit:237") (base:session-document session)) document)
                       (base:session-view-state session)))
           (caret (and state (base:view-state-caret state)))
           (selection (and state (base:view-state-selection state)))
           (mark (and state (base:view-state-mark state))))
      (eikonal.document:call-with-document-command-transaction
       document
       (lambda ()
         ;; 事务归属与光标快照：C-_ 只撤 owner 是本 session 的条目，编辑器
         ;; agent 的这批改动也必须记成 SESSION 的（见 SESSION-UNDO）。
         (let ((transaction (eikonal.document:current-document-transaction document)))
           (when (and transaction state caret)
             (setf (eikonal.document:document-transaction-caret-before transaction)
                   caret)))
         (dolist (op (reverse prepared))
           (let* ((start (editor-edit-op-start op))
                  (end (editor-edit-op-end op))
                  (start-flat (%editor-document-flat-offset document start))
                  (end-flat (%editor-document-flat-offset document end))
                  (new-length (%editor-edit-nodes-length (editor-edit-op-nodes op)))
                  (delta (- new-length (- end-flat start-flat)))
                  (caret-flat (and caret
                                   (%editor-document-flat-offset document caret)))
                  (selection-start-flat
                    (and selection
                         (%editor-document-flat-offset
                          document (eikonal.document:document-range-start selection))))
                  (selection-end-flat
                    (and selection
                         (%editor-document-flat-offset
                          document (eikonal.document:document-range-end selection))))
                  (mark-flat (and mark
                                  (%editor-document-flat-offset document mark))))
             (%apply-editor-edit-op document op)
             (when state
               (setf caret (%editor-map-edit-position
                            document caret caret-flat start end delta))
               (when selection
                 (let ((mapped-start
                         (%editor-map-edit-position
                          document (eikonal.document:document-range-start selection)
                          selection-start-flat start end delta))
                       (mapped-end
                         (%editor-map-edit-position
                          document (eikonal.document:document-range-end selection)
                          selection-end-flat start end delta)))
                   (setf selection
                         (if (eikonal.document:position= mapped-start mapped-end)
                             nil
                             (eikonal.document:make-document-range mapped-start mapped-end)))))
               (when mark
                 (setf mark (%editor-map-edit-position
                             document mark mark-flat start end delta))))))
         (let ((transaction (eikonal.document:current-document-transaction document)))
           (when (and transaction state caret)
             ;; CARET 是已经映射过的编辑后位置。view state 要等事务结束才写回，
             ;; 这里读 (VIEW-STATE-CARET STATE) 只会拿到编辑前的位置，
             ;; SESSION-REDO 会把光标放错（2026-11-21）。
             (setf (eikonal.document:document-transaction-caret-after transaction)
                   (canonical-document-position document caret)))))
       :commit-on-error nil
       ;; 工具编辑在当前页时归当前 session；否则目标可能是「打开着但没显示」的
       ;; buffer，没有活 session 可记，就标 :TOOL。SESSION-UNDO 接受同一 document
       ;; 上的任意 session，agent 的改动因此仍可撤，而不是留一条无主事务堵在栈顶
       ;; （2026-11-21）。
       :owner (or session :tool))
      (when state
        (eikonal.base::%session-note-caret
         session (canonical-document-position document caret))
        (setf (base:view-state-selection state) selection
              (base:view-state-mark state) mark)
        nil)
      (let ((after (eikonal.document:document-revision document)))
        (list :name name
              :revision-before before
              :revision-after after
              :ops (mapcar #'%editor-edit-op-report prepared)
              :undo-count 1
              :target :document
              :modified (if (typep document 'base:tree-document)
                            (not (null (with-noted-errors ("editor-apply-edit:298")
                                         (base:tree-document-modified-p document))))
                            (not (null (with-noted-errors ("editor-apply-edit:300")
                                         (base:buffer-modified-p document))))))))))

;;; ---------------------------------------------------------------------------
;;; Target resolution: a buffer name/path, a tree document path, or the current page
;;; ---------------------------------------------------------------------------

(defun %frame-tree-documents (frame)
  (let ((documents '()))
    (flet ((add (document)
             (when (typep document 'base:tree-document)
               (pushnew document documents :test #'eq))))
      (add (with-noted-errors ("%frame-tree-documents:312") (frame-main-surface-tree-document frame)))
      (dolist (pane (cons (with-noted-errors ("%frame-tree-documents:313") (frame-main-surface-pane frame))
                          (with-noted-errors ("%frame-tree-documents:314") (frame-main-surface-extra-panes frame))))
        (let ((session (and pane
                            (with-noted-errors ("%frame-tree-documents:316")
                              (document-surface-session pane)))))
          (when session
            (add (with-noted-errors ("%frame-tree-documents:319") (base:session-document session)))))))
    documents))

(defun editor-edit-target (designator frame)
  "The buffer or tree document DESIGNATOR names in FRAME.

DESIGNATOR may be a buffer/document object (audits, direct callers), a name/path
string (buffers first, then tree documents open in FRAME), or NIL/\"\" for the
current editor page.  The chat input buffer is never a target.
"
  (cond
    ((typep designator 'base:buffer) designator)
    ((typep designator 'eikonal.document:simple-document) designator)
    ((or (null designator)
         (and (stringp designator) (zerop (length designator))))
     (or (and frame (with-noted-errors ("editor-edit-target:334") (platform-current-document frame)))
         (and frame (with-noted-errors ("editor-edit-target:335") (editor-page-buffer frame)))))
    ((stringp designator)
     (or (and frame (editor-buffer-by-designator designator frame))
         (find-if (lambda (document)
                    (let ((path (with-noted-errors ("editor-edit-target:339")
                                  (base:tree-document-path document))))
                      (and path
                           (or (string= designator (namestring path))
                               (string= designator (file-namestring path))))))
                  (%frame-tree-documents frame))))
    (t nil)))

