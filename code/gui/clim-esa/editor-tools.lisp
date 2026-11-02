;;; 模型改文档的那一半：EDITOR-EDIT 工具从回合线程来，必须由 frame 线程做。
;;;
;;; 回合线程不能直接动 cluffer：undo 记录、装饰位置、光标与重画都归命令循环。这里用
;;; 一个 PENDING-EDITOR-EDIT 把请求交给 EXECUTE-FRAME-COMMAND，回合线程等 done 再拿结果；
;;; 与 QUESTIONS.LISP 是同一个交接方式。
;;;
;;; 一次调用 = 一个 document 事务 = 一个撤销条目：COM-EDITOR-APPLY-EDIT 自己开
;;; `:commit-on-error nil` 的事务（用 EIKONAL.DOCUMENT 现有的协议），所以非当前缓冲区
;;; 也有撤销条目，批量中途失败整批回滚。对象（公式/富文本/图片）与 tree 文档的边界在
;;; APPLY 时检查：v1 只允许同一行纯字符段 / 同一个文本节点。
(cl:in-package #:eikonal.editor.base)

;;; EDITOR-EDIT 的错误必须带稳定错误码：agent 的调用方按码分支，不解析中文消息。
(define-condition editor-edit-error (eikonal.base:eikonal.error)
  ((code :initarg :code :reader editor-edit-error-code)
   (detail :initarg :detail :initform "" :reader editor-edit-error-detail))
  (:report
   (lambda (condition stream)
     (format stream "~a: ~a"
             (editor-edit-error-code condition)
             (editor-edit-error-detail condition))))
  (:documentation
   "EDITOR-EDIT 的拒绝：CODE 是契约里的稳定错误码（DOCUMENT_CHANGED / INVALID_RANGE /
OBJECT_IN_RANGE / READ_ONLY_BUFFER / BUFFER_NOT_FOUND / PLATFORM_BUSY /
EDIT_TOO_LARGE / NO_FRAME），DETAIL 是给人看的一句话。"))

(defun editor-edit-fail (code control &rest arguments)
  "Signal EDITOR-EDIT-ERROR with CODE and a formatted DETAIL."
  (error 'editor-edit-error
         :code code
         :detail (apply #'format nil control arguments)))

(defconstant +editor-edit-size-limit+ (* 200 1024)
  "单次 EDITOR-EDIT 插入文本的总上限（200 KB）；整文件重写请走 fs 工具。")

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
             (:constructor %make-pending-editor-command (command args)))
  command
  args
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

(defun %text-position (text offset)
  "Return (VALUES LINE COLUMN) of character OFFSET in TEXT.

Columns are zero-based, like cluffer's cursor positions; a newline increments the
line and resets the column.
"
  (loop with line = 0
        with column = 0
        for index from 0 below offset
        for character = (char text index)
        do (if (char= character #\Newline)
               (progn (incf line) (setf column 0))
               (incf column))
        finally (return (values line column))))

(defun %position<= (line1 column1 line2 column2)
  (or (< line1 line2) (and (= line1 line2) (<= column1 column2))))

(defun %position< (line1 column1 line2 column2)
  (or (< line1 line2) (and (= line1 line2) (< column1 column2))))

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

;;; ---------------------------------------------------------------------------
;;; EDITOR-EDIT: revision CAS, snapshot ops, one transaction
;;; ---------------------------------------------------------------------------
;;;
;;; The plan is built from the snapshot the caller read: op positions are document
;;; positions (index . offset), never line/column, and every op is resolved before
;;; the first character changes.  Validation refuses overlap/reversal/out-of-range
;;; up front (INVALID_RANGE); object and tree-node limits are checked when the op
;;; is applied, so a mid-batch refusal exercises the transaction rollback.

(defstruct (editor-edit-op (:constructor %make-editor-edit-op))
  (kind nil :read-only t)
  (label nil :read-only t)
  (start nil :read-only t)
  (end nil :read-only t)
  (nodes '() :read-only t)
  (text "" :read-only t)
  (old "" :read-only t)
  (new "" :read-only t)
  (occurrence 1 :read-only t))

(defun %editor-edit-position (value what)
  "VALUE as a DOCUMENT-POSITION: (INDEX . OFFSET), (INDEX OFFSET), or the struct."
  (cond
    ((typep value 'eikonal.document:document-position) value)
    ((and (consp value)
          (integerp (first value)) (integerp (second value)))
     (eikonal.document:make-document-position (first value) (second value)))
    ((and (vectorp value) (= 2 (length value))
          (integerp (aref value 0)) (integerp (aref value 1)))
     (eikonal.document:make-document-position (aref value 0) (aref value 1)))
    (t (editor-edit-fail "INVALID_RANGE" "~a 不是 (index . offset)：~s" what value))))

(defun %editor-edit-text-nodes (text)
  (multiple-value-bind (nodes lines) (%string-document-nodes text)
    (declare (ignore lines))
    nodes))

(defun %editor-edit-nodes-length (nodes)
  (loop for node in nodes
        sum (length (eikonal.document:node-plain-text node))))

(defun editor-edit-nth-occurrence (needle haystack occurrence)
  "The start of the OCCURRENCE-th NEEDLE in HAYSTACK, or NIL."
  (when (zerop (length needle))
    (editor-edit-fail "INVALID_RANGE" "搜索文本不能为空。"))
  (loop with start = 0
        repeat occurrence
        for found = (search needle haystack :start2 start)
        while found
        do (setf start (+ found (length needle)))
        finally (return found)))

(defun %normalize-editor-edit-op (raw)
  "RAW (a plist with keyword keys) -> an EDITOR-EDIT-OP with positions unchecked."
  (unless (and (listp raw) (getf raw :op))
    (editor-edit-fail "INVALID_RANGE" "op 缺少 :op：~s" raw))
  (let ((kind (getf raw :op)))
    (unless (member kind '(:replace :insert :delete :replace_text) :test #'eq)
      (editor-edit-fail "INVALID_RANGE" "未知的 op：~s" kind))
    (flet ((text-of (key)
             (let ((value (getf raw key "")))
               (unless (stringp value)
                 (editor-edit-fail "INVALID_RANGE" "~a 必须是字符串：~s" key value))
               value)))
      (ecase kind
        (:replace
         (let ((start (%editor-edit-position (getf raw :start) "start"))
               (end (%editor-edit-position (getf raw :end) "end"))
               (text (text-of :text)))
           (when (eikonal.document:position< end start)
             (editor-edit-fail "INVALID_RANGE" "replace 的 start 在 end 之后。"))
           (when (and (eikonal.document:position= start end) (zerop (length text)))
             (editor-edit-fail "INVALID_RANGE" "空 replace 没有效果。"))
           (%make-editor-edit-op :kind :replace :label :replace
                                 :start start :end end :text text
                                 :nodes (%editor-edit-text-nodes text))))
        (:insert
         (let ((position (%editor-edit-position (getf raw :at) "at"))
               (text (text-of :text)))
           (when (zerop (length text))
             (editor-edit-fail "INVALID_RANGE" "insert 的 text 不能为空。"))
           (%make-editor-edit-op :kind :insert :label :insert
                                 :start position :end position :text text
                                 :nodes (%editor-edit-text-nodes text))))
        (:delete
         (let ((start (%editor-edit-position (getf raw :start) "start"))
               (end (%editor-edit-position (getf raw :end) "end")))
           (when (or (eikonal.document:position< end start) (eikonal.document:position= start end))
             (editor-edit-fail "INVALID_RANGE" "delete 的区间为空或倒序。"))
           (%make-editor-edit-op :kind :delete :label :delete
                                 :start start :end end)))
        (:replace_text
         (let ((old (text-of :old))
               (new (text-of :new))
               (occurrence (or (getf raw :occurrence) 1)))
           (when (zerop (length old))
             (editor-edit-fail "INVALID_RANGE" "replace_text 的 old 不能为空。"))
           (unless (and (integerp occurrence) (plusp occurrence))
             (editor-edit-fail "INVALID_RANGE" "occurrence 必须是正整数：~s" occurrence))
           (%make-editor-edit-op :kind :replace_text :label :replace_text
                                 :old old :new new :occurrence occurrence
                                 :text new :nodes (%editor-edit-text-nodes new))))))))

(defun %buffer-object-bearing-document-p (buffer)
  (some (lambda (element)
          (not (or (stringp element) (eq element :line))))
        (base:document-of-buffer buffer)))

(defun %buffer-canonical-position (buffer position)
  "POSITION folded to the buffer's canonical gap, or INVALID_RANGE."
  (handler-case
      (multiple-value-bind (line column)
          (base:document-position-buffer-location buffer position)
        (base:buffer-document-position buffer line column))
    (error ()
      (editor-edit-fail "INVALID_RANGE" "位置 ~s 越界。" position))))

(defun %check-tree-position (document position what)
  (let* ((index (eikonal.document:document-position-index position))
         (offset (eikonal.document:document-position-offset position))
         (count (eikonal.document:document-node-count document)))
    (unless (and (integerp index) (integerp offset)
                 (<= 0 index) (<= 0 offset))
      (editor-edit-fail "INVALID_RANGE" "~a 位置非法：~s" what position))
    (cond
      ((= index count)
       (unless (zerop offset)
         (editor-edit-fail "INVALID_RANGE" "~a 在文档末尾却带偏移 ~a。" what offset)))
      (t
       (let ((node (handler-case (eikonal.document:document-node-at document index)
                     (error () nil))))
         (unless node
           (editor-edit-fail "INVALID_RANGE" "~a 的节点下标越界：~a" what index))
         (if (eq (eikonal.document:node-kind node) :text)
             (let ((length (length (eikonal.document:node-text node))))
               (when (> offset length)
                 (editor-edit-fail "INVALID_RANGE"
                                   "~a 的 offset ~a 超过文本节点长度 ~a。"
                                   what offset length)))
             (when (plusp offset)
               (editor-edit-fail "INVALID_RANGE"
                                 "~a 落在非文本节点上，offset 必须为 0：~s"
                                 what position)))))))
  position)

(defun %validate-editor-edit-position (document position what)
  (cond
    ((typep document 'base:standard-buffer)
     (%buffer-canonical-position document position))
    ((typep document 'eikonal.document:simple-document)
     (%check-tree-position document position what))
    (t (editor-edit-fail "BUFFER_NOT_FOUND" "不支持的编辑目标：~s"
                         (type-of document)))))

(defun %plain-buffer-resolve-replace-text (buffer old occurrence)
  (let* ((text (base:buffer-text buffer))
         (start (editor-edit-nth-occurrence old text occurrence)))
    (unless start
      (editor-edit-fail "INVALID_RANGE" "找不到第 ~a 处 ~s。" occurrence old))
    (multiple-value-bind (start-line start-column) (%text-position text start)
      (multiple-value-bind (end-line end-column)
          (%text-position text (+ start (length old)))
        (values (base:buffer-document-position buffer start-line start-column)
                (base:buffer-document-position buffer end-line end-column))))))

(defun %object-buffer-resolve-replace-text (buffer old occurrence)
  (when (or (find #\Newline old) (find #\Return old))
    (editor-edit-fail "OBJECT_IN_RANGE"
                      "replace_text 的 old 跨行；对象缓冲区只允许同一行的纯字符段。"))
  (let* ((cluffer (eikonal.cluffer:buffer (edit:point buffer)))
         (seen 0))
    (loop for line-number from 0 below (eikonal.cluffer:line-count cluffer)
          do (let* ((line (eikonal.cluffer:find-line cluffer line-number))
                    (items (eikonal.cluffer:items line))
                    (line-text (with-output-to-string (stream)
                                 (loop for item across items
                                       do (format stream "~a" item))))
                    (char-columns (make-array (length line-text)
                                              :element-type 'bit
                                              :initial-element 0))
                    (item-columns (make-array (1+ (length line-text))
                                              :element-type 'fixnum
                                              :initial-element 0))
                    (column 0)
                    (item-index 0))
               (loop for item across items
                     for printed = (format nil "~a" item)
                     do (when (characterp item)
                          (setf (aref char-columns column) 1))
                        (loop for offset from 0 below (length printed)
                              do (setf (aref item-columns (+ column offset))
                                       item-index))
                        (incf column (length printed))
                        (incf item-index))
               (setf (aref item-columns column) item-index)
               (loop for start = (search old line-text)
                     then (search old line-text :start2 (1+ start))
                     while start
                     do (when (loop for offset from start below (+ start (length old))
                                    always (= 1 (aref char-columns offset)))
                          (incf seen)
                          (when (= seen occurrence)
                            (return-from %object-buffer-resolve-replace-text
                              (values (base:buffer-document-position
                                       buffer line-number
                                       (aref item-columns start))
                                      (base:buffer-document-position
                                       buffer line-number
                                       (aref item-columns (+ start (length old)))))))))))
    (editor-edit-fail "INVALID_RANGE" "找不到第 ~a 处 ~s。" occurrence old)))

(defun %tree-position-at-flat (document flat &key end-p)
  "DOCUMENT position at character offset FLAT.

END-P keeps a match that ends exactly at a text run's end on that run (offset =
length), which the tree-node edit path accepts as a range end; otherwise the gap
is folded onto the following node, the canonical spelling."
  (let ((count (eikonal.document:document-node-count document))
        (remaining flat))
    (cond
      ((<= flat 0) (eikonal.document:make-document-position 0 0))
      (t
       (loop for index from 0 below count
             for node = (eikonal.document:document-node-at document index)
             for text = (eikonal.document:node-plain-text node)
             for length = (length text)
             do (cond
                  ((< remaining length)
                   (return (eikonal.document:make-document-position index remaining)))
                  ((= remaining length)
                   (cond
                     (end-p
                      (return (eikonal.document:make-document-position index length)))
                     ((< (1+ index) count)
                      (return (eikonal.document:make-document-position (1+ index) 0)))
                     (t
                      (return (eikonal.document:make-document-position count 0)))))
                  (t
                   (decf remaining length)))
             finally (return (eikonal.document:make-document-position count 0)))))))

(defun %tree-resolve-replace-text (document old occurrence)
  (let* ((text (eikonal.document:document-plain-text document))
         (start (editor-edit-nth-occurrence old text occurrence)))
    (unless start
      (editor-edit-fail "INVALID_RANGE" "找不到第 ~a 处 ~s。" occurrence old))
    (values (%tree-position-at-flat document start)
            (%tree-position-at-flat document (+ start (length old))
                                    :end-p t))))

(defun %resolve-editor-replace-text (document old occurrence)
  (cond
    ((typep document 'base:standard-buffer)
     (if (%buffer-object-bearing-document-p document)
         (%object-buffer-resolve-replace-text document old occurrence)
         (%plain-buffer-resolve-replace-text document old occurrence)))
    ((typep document 'eikonal.document:simple-document)
     (%tree-resolve-replace-text document old occurrence))
    (t (editor-edit-fail "BUFFER_NOT_FOUND" "不支持的编辑目标：~s"
                         (type-of document)))))

(defun %prepare-editor-edit-op (document raw)
  (let ((op (%normalize-editor-edit-op raw)))
    (if (eq (editor-edit-op-kind op) :replace_text)
        (multiple-value-bind (start end)
            (%resolve-editor-replace-text document
                                          (editor-edit-op-old op)
                                          (editor-edit-op-occurrence op))
          (let ((start (%validate-editor-edit-position document start "start"))
                (end (%validate-editor-edit-position document end "end")))
            (when (eikonal.document:position< end start)
              (editor-edit-fail "INVALID_RANGE" "replace_text 解析出的区间倒序。"))
            (%make-editor-edit-op :kind :replace :label :replace_text
                                  :start start :end end
                                  :nodes (editor-edit-op-nodes op)
                                  :text (editor-edit-op-new op)
                                  :old (editor-edit-op-old op)
                                  :new (editor-edit-op-new op)
                                  :occurrence (editor-edit-op-occurrence op))))
        (%make-editor-edit-op
         :kind (editor-edit-op-kind op)
         :label (editor-edit-op-label op)
         :start (%validate-editor-edit-position
                 document (editor-edit-op-start op) "start")
         :end (%validate-editor-edit-position
               document (editor-edit-op-end op) "end")
         :nodes (editor-edit-op-nodes op)
         :text (editor-edit-op-text op)
         :old (editor-edit-op-old op)
         :new (editor-edit-op-new op)
         :occurrence (editor-edit-op-occurrence op)))))

(defun editor-edit-op-before-p (first second)
  (eikonal.document:position< (editor-edit-op-start first) (editor-edit-op-start second)))

(defun %prepare-editor-edit-ops (document ops)
  (unless (and (listp ops) ops)
    (editor-edit-fail "INVALID_RANGE" "ops 必须是非空表。"))
  (let ((prepared (mapcar (lambda (raw) (%prepare-editor-edit-op document raw)) ops)))
    (let ((total (loop for op in prepared
                       sum (%editor-edit-nodes-length (editor-edit-op-nodes op)))))
      (when (> total +editor-edit-size-limit+)
        (editor-edit-fail "EDIT_TOO_LARGE"
                          "单次编辑插入 ~a 个字符，超过上限 ~a。"
                          total +editor-edit-size-limit+)))
    (setf prepared (sort prepared #'editor-edit-op-before-p))
    (loop for (first second) on prepared
          while second
          do (when (or (eikonal.document:position= (editor-edit-op-start first)
                                      (editor-edit-op-start second))
                       (not (eikonal.document:position<= (editor-edit-op-end first)
                                            (editor-edit-op-start second))))
               (editor-edit-fail
                "INVALID_RANGE"
                "op 区间重叠，或同一位置有多条 op：~s / ~s"
                (editor-edit-op-label first)
                (editor-edit-op-label second))))
    prepared))

(defun %check-buffer-op-against-objects (buffer op)
  (multiple-value-bind (start-line start-column)
      (handler-case
          (base:document-position-buffer-location buffer (editor-edit-op-start op))
        (error () (editor-edit-fail "INVALID_RANGE" "start 越界。")))
    (multiple-value-bind (end-line end-column)
        (handler-case
            (base:document-position-buffer-location buffer (editor-edit-op-end op))
          (error () (editor-edit-fail "INVALID_RANGE" "end 越界。")))
      (unless (= start-line end-line)
        (editor-edit-fail "OBJECT_IN_RANGE"
                          "对象缓冲区的范围不能跨行（~a:~a → ~a:~a）。"
                          start-line start-column end-line end-column))
      (let* ((cluffer (eikonal.cluffer:buffer (edit:point buffer)))
             (line (handler-case (eikonal.cluffer:find-line cluffer start-line)
                     (error () nil)))
             (items (and line (eikonal.cluffer:items line))))
        (unless (and items (<= 0 start-column end-column (length items)))
          (editor-edit-fail "INVALID_RANGE" "对象缓冲区的范围越界。"))
        (loop for column from start-column below end-column
              do (unless (characterp (aref items column))
                   (editor-edit-fail
                    "OBJECT_IN_RANGE"
                    "范围跨过对象 item（行 ~a 第 ~a 列）；v1 只允许同一行的纯字符段。"
                    start-line column)))))))

(defun %apply-buffer-editor-op (buffer op)
  (when (and (%buffer-object-bearing-document-p buffer)
             (not (eq (editor-edit-op-kind op) :insert)))
    (%check-buffer-op-against-objects buffer op))
  (ecase (editor-edit-op-kind op)
    (:insert
     (eikonal.document:document-insert buffer (editor-edit-op-start op)
                          (editor-edit-op-nodes op)))
    (:replace
     ;; Insert first, delete second: an annotation that merely covers the
     ;; replaced text grows over the insertion and is then trimmed by the
     ;; deletion, so it keeps its span.  Delete-first (DOCUMENT-REPLACE's own
     ;; order) trims it to nothing before the inserted text exists.
     (let* ((start (editor-edit-op-start op))
            (end (editor-edit-op-end op))
            (nodes (editor-edit-op-nodes op)))
       (if (null nodes)
           (eikonal.document:document-delete
            buffer
            (eikonal.document:make-document-range start end))
           (let* ((start-flat (%editor-document-flat-offset buffer start))
                  (end-flat (%editor-document-flat-offset buffer end))
                  (new-length (%editor-edit-nodes-length nodes)))
             (eikonal.document:document-insert buffer start nodes)
             (let ((new-start (%editor-document-position-at-flat
                               buffer (+ start-flat new-length)))
                   (new-end (%editor-document-position-at-flat
                             buffer (+ end-flat new-length))))
               (eikonal.document:document-delete
                buffer
                (eikonal.document:make-document-range new-start new-end)))))))
    (:delete
     (eikonal.document:document-delete buffer
                          (eikonal.document:make-document-range (editor-edit-op-start op)
                                                   (editor-edit-op-end op))))))

(defun %check-tree-op-range (document op)
  (let* ((start (editor-edit-op-start op))
         (end (editor-edit-op-end op))
         (start-index (eikonal.document:document-position-index start))
         (end-index (eikonal.document:document-position-index end))
         (count (eikonal.document:document-node-count document)))
    (when (eikonal.document:position< end start)
      (editor-edit-fail "INVALID_RANGE" "start 在 end 之后。"))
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
          (or (ignore-errors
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
  (let* ((start (editor-edit-op-start op))
         (end (editor-edit-op-end op))
         (index (eikonal.document:document-position-index start))
         (from (eikonal.document:document-position-offset start))
         (to (eikonal.document:document-position-offset end))
         (node (eikonal.document:document-node-at document index))
         (text (eikonal.document:node-text node))
         (prefix (subseq text 0 from))
         (suffix (subseq text to)))
    (eikonal.document:document-replace
     document
     (eikonal.document:make-document-range (eikonal.document:make-document-position index 0)
                              (eikonal.document:make-document-position (1+ index) 0))
     (append (when (plusp (length prefix))
               (list (eikonal.document:make-text-run prefix)))
             (editor-edit-op-nodes op)
             (when (plusp (length suffix))
               (list (eikonal.document:make-text-run suffix)))))))

(defun %apply-tree-editor-op (document op)
  (%check-tree-op-range document op)
  (ecase (editor-edit-op-kind op)
    (:insert (%tree-insert-op document op))
    ((:replace :delete) (%tree-replace-op document op))))

(defun %apply-editor-edit-op (document op)
  (cond
    ((typep document 'base:standard-buffer)
     (%apply-buffer-editor-op document op))
    ((typep document 'eikonal.document:simple-document)
     (%apply-tree-editor-op document op))
    (t (editor-edit-fail "BUFFER_NOT_FOUND" "不支持的编辑目标：~s"
                         (type-of document)))))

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
    ((typep document 'base:standard-buffer)
     (or (ignore-errors (utils:name document)) "未命名缓冲区"))
    ((typep document 'base:tree-document)
     (let ((path (ignore-errors (base:tree-document-path document))))
       (if path (namestring path) "未命名文档")))
    (t "文档")))

(defun %ensure-editor-edit-writable (document session)
  (when (and (typep document 'base:standard-buffer)
             (base:buffer-read-only-p document))
    (editor-edit-fail "READ_ONLY_BUFFER" "~a 是只读缓冲区。"
                      (%editor-document-name document)))
  (when (and (typep document 'base:tree-document)
             (base:tree-document-read-only-p document))
    (editor-edit-fail "READ_ONLY_BUFFER" "~a 是只读文档。"
                      (%editor-document-name document)))
  (when (and session (base:session-read-only-p session))
    (editor-edit-fail "READ_ONLY_BUFFER" "~a 所在的页面是只读的。"
                      (%editor-document-name document)))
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
                       (eq (ignore-errors (base:session-document session)) document)
                       (base:session-view-state session)))
           (caret (and state (base:view-state-caret state)))
           (selection (and state (base:view-state-selection state)))
           (mark (and state (base:view-state-mark state))))
      (eikonal.document:call-with-document-command-transaction
       document
       (lambda ()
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
                             document mark mark-flat start end delta)))))))
       :commit-on-error nil)
      (when state
        (setf (base:view-state-caret state) caret
              (base:view-state-selection state) selection
              (base:view-state-mark state) mark)
        (when (typep document 'base:standard-buffer)
          (ignore-errors (%document-surface-sync-buffer-point session caret))))
      (let ((after (eikonal.document:document-revision document)))
        (list :name name
              :revision-before before
              :revision-after after
              :ops (mapcar #'%editor-edit-op-report prepared)
              :undo-count 1
              :target (if (typep document 'base:standard-buffer) :buffer :document)
              :modified (cond
                          ((typep document 'base:standard-buffer)
                           (not (null (ignore-errors
                                        (base:buffer-modified-p document)))))
                          ((typep document 'base:tree-document)
                           (not (null (ignore-errors
                                        (base:tree-document-modified-p document)))))
                          (t nil)))))))

;;; ---------------------------------------------------------------------------
;;; Target resolution: a buffer name/path, a tree document path, or the current page
;;; ---------------------------------------------------------------------------

(defun %frame-tree-documents (frame)
  (let ((documents '()))
    (flet ((add (document)
             (when (typep document 'base:tree-document)
               (pushnew document documents :test #'eq))))
      (add (ignore-errors (frame-main-surface-tree-document frame)))
      (dolist (pane (cons (ignore-errors (frame-main-surface-pane frame))
                          (ignore-errors (frame-main-surface-extra-panes frame))))
        (let ((session (and pane
                            (ignore-errors
                              (document-surface-session pane)))))
          (when session
            (add (ignore-errors (base:session-document session)))))))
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
     (or (and frame (ignore-errors (platform-current-document frame)))
         (and frame (ignore-errors (editor-page-buffer frame)))))
    ((stringp designator)
     (or (and frame (editor-buffer-by-designator designator frame))
         (find-if (lambda (document)
                    (let ((path (ignore-errors
                                  (base:tree-document-path document))))
                      (and path
                           (or (string= designator (namestring path))
                               (string= designator (file-namestring path))))))
                  (%frame-tree-documents frame))))
    (t nil)))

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
                  (eikonal.clim:execute-frame-command
                   frame
                   (cons (pending-editor-command-command pending)
                         (pending-editor-command-args pending)))))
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

(defun editor-call-command-in-frame (frame command args)
  "Ask FRAME's thread to run COMMAND with ARGS; answer its value.

Only one command at a time: a pending buffer edit or another command is refused
rather than queued (same reasoning as EDITOR-EDIT-IN-FRAME)."
  (unless (and frame (eq (ignore-errors (eikonal.clim:frame-state frame)) :enabled))
    (editor-edit-fail "NO_FRAME" "没有可用的编辑器窗口。"))
  (when (or (frame-editor-edit frame) (frame-editor-command frame))
    (editor-edit-fail "PLATFORM_BUSY"
                      "编辑器正忙（另一条修改或命令还没完成），稍后再试。"))
  (let ((pending (%make-pending-editor-command command args)))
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
