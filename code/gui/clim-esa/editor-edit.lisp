;;; The document side of EDITOR-EDIT: revision CAS, snapshot ops, a single
;;; transaction, object/tree boundaries.
;;;
;;; Split out of editor-tools.lisp (LF1 ratchet): this file parses, validates
;;; and "resolves to a concrete range" an op; applying it to the buffer/tree,
;;; transactions and target resolution live in editor-edit-apply.lisp; the
;;; frame-thread handoff and the command entry points stay in editor-tools.lisp.
;;; One call = one document transaction = one undo entry; object (formula, rich
;;; text, image) and tree document boundaries are checked at APPLY time: v1 only
;;; allows a pure character run within one line / within one text node.
(cl:in-package #:eikonal.editor.base)
(cl:in-package #:eikonal.editor.base)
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

