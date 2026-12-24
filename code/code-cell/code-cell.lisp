;;; Executable code cells: pure node helpers, page normalization and shape rules.
;;;
;;; A code cell is a normal :CODE-CELL block:
;;;   (:CODE-CELL [source :CODE block] [zero or more :CODE-OUTPUT blocks])
;;; Page parsing builds page elements, not document nodes; the page-level
;;; normalizer fills missing ids before `EVAL-PAGE-FORM` finally constructs the
;;; page.  Node-level edits are guarded by the document shape-validator hook.
(cl:in-package #:eikonal.code-cell)

;;; ---------------------------------------------------------------------------
;;; Language runners
;;; ---------------------------------------------------------------------------

(defvar *code-cell-runners* (make-hash-table :test #'equal)
  "Lower-case language name -> runner function.")

(defparameter +code-output-streams+
  '(:stdout :stderr :trace :result :error)
  "The :STREAM values a :CODE-OUTPUT block may carry.")

(defun %language-key (language)
  (and language
       (string-downcase (string-trim '(#\Space #\Tab #\Newline #\Return)
                                     (string language)))))

(defun register-code-cell-runner (language runner)
  "Register RUNNER for LANGUAGE (a string or symbol, case-insensitive)."
  (let ((key (%language-key language)))
    (unless (and key (plusp (length key)))
      (error "代码格语言必须是非空字符串，收到 ~s。" language))
    (check-type runner (or symbol function))
    (setf (gethash key *code-cell-runners*) runner)
    runner))

(defun unregister-code-cell-runner (language)
  "Remove LANGUAGE's runner; answer true when one existed."
  (let ((key (%language-key language)))
    (prog1 (not (null (gethash key *code-cell-runners*)))
      (remhash key *code-cell-runners*))))

(defun find-code-cell-runner (language)
  "The runner registered for LANGUAGE, or NIL."
  (gethash (%language-key language) *code-cell-runners*))

(defun read-code-cell-forms (text package)
  "Read every top-level form in TEXT, with *READ-EVAL* NIL.

Returns (values forms condition).  A read error (including a half-read form at
EOF) answers NIL forms and the condition, so the whole cell is left unevaluated.
"
  (let ((*package* package)
        (*read-eval* nil)
        (eof (list :eof))
        (position 0)
        (forms '()))
    (handler-case
        (loop
          (when (>= position (length text))
            (return (values (nreverse forms) nil)))
          (multiple-value-bind (form end)
              (read-from-string text nil eof :start position)
            (when (eq form eof)
              (return (values (nreverse forms) nil)))
            (push form forms)
            (setf position end)))
      (error (condition)
        (values nil condition)))))

;;; ---------------------------------------------------------------------------
;;; Node helpers
;;; ---------------------------------------------------------------------------

(defun code-block-node-p (node)
  "NODE is a plain :CODE block."
  (and (eq (doc:node-kind node) :block)
       (eq (doc:node-block-kind node) :code)))

(defun code-cell-node-p (node)
  "NODE is a :CODE-CELL block."
  (and (eq (doc:node-kind node) :block)
       (eq (doc:node-block-kind node) :code-cell)))

(defun code-output-node-p (node)
  "NODE is a :CODE-OUTPUT block."
  (and (eq (doc:node-kind node) :block)
       (eq (doc:node-block-kind node) :code-output)))

(defun code-cell-source-node (cell)
  "The first :CODE child of CELL, or NIL."
  (find-if #'code-block-node-p (doc:node-children cell)))

(defun code-cell-output-nodes (cell)
  "The :CODE-OUTPUT children of CELL, in order."
  (remove-if-not #'code-output-node-p (doc:node-children cell)))

(defun code-cell-source-text (cell)
  "The current source text of CELL; NIL when it has no source block."
  (let ((source (code-cell-source-node cell)))
    (and source (doc:node-plain-text source))))

(defun code-cell-id (cell)
  (getf (doc:node-attributes cell) :id))

(defun code-cell-session (cell)
  (or (getf (doc:node-attributes cell) :session) "default"))

(defun code-cell-timeout (cell)
  (getf (doc:node-attributes cell) :timeout))

(defun make-code-cell-block (source &key (language "lisp") (session "default") id timeout)
  "Build a top-level :CODE-CELL with one source :CODE block and no outputs.

SOURCE is a string.  ID is required and must be a non-empty string.  The source
text runs carry :CODE and :CODE-BLOCK so the existing code-card renderer treats
them like other code blocks."
  (unless (stringp source)
    (error "代码格源码必须是字符串，收到 ~s。" source))
  (unless (and (stringp id) (plusp (length id)))
    (error "代码格需要非空字符串 :id，收到 ~s。" id))
  (unless (stringp language)
    (error "代码格 :language 必须是字符串，收到 ~s。" language))
  (unless (and (stringp session) (plusp (length session)))
    (error "代码格 :session 必须是非空字符串，收到 ~s。" session))
  (when (and timeout (not (and (integerp timeout) (plusp timeout))))
    (error "代码格 :timeout 必须是正整数，收到 ~s。" timeout))
  (let ((lines (loop for start = 0 then (1+ end)
                     for end = (position #\Newline source :start start)
                     collect (subseq source start (or end (length source)))
                     while end))
        (nodes '()))
    (loop for line in lines
          for index from 0
          do (unless (zerop (length line))
               (push (doc:make-text-run line
                                        :attributes '(:code t :code-block t))
                     nodes))
             (when (< index (1- (length lines)))
               (push (doc:make-line-break) nodes)))
    (doc:make-block
     :code-cell
     (list (doc:make-block :code (nreverse nodes)
                           :attributes (list :language language)))
     :attributes (append (list :id id :session session)
                         (when timeout (list :timeout timeout))))))

(defun make-code-output-block (text &key (stream :stdout))
  "Build one :CODE-OUTPUT block carrying TEXT for STREAM.

The allowed stream tags are :STDOUT, :STDERR, :TRACE, :RESULT and :ERROR.
:ERROR runs carry :FACE :ERROR so the existing style context can colour them;
the block itself is ordinary document content."
  (unless (stringp text)
    (error "代码格输出必须是字符串，收到 ~s。" text))
  (unless (member stream +code-output-streams+ :test #'eq)
    (error "未知的代码格输出流：~s。" stream))
  (let* ((lines (loop for start = 0 then (1+ end)
                      for end = (position #\Newline text :start start)
                      collect (subseq text start (or end (length text)))
                      while end))
         (attributes (when (eq stream :error) (list :face :error)))
         (nodes '()))
    (loop for line in lines
          for index from 0
          do (unless (zerop (length line))
               (push (doc:make-text-run line :attributes attributes) nodes))
             (when (< index (1- (length lines)))
               (push (doc:make-line-break) nodes)))
    (doc:make-block :code-output (nreverse nodes)
                    :attributes (list :stream stream))))

;;; ---------------------------------------------------------------------------
;;; Ids
;;; ---------------------------------------------------------------------------

(defun %next-unused-id (used)
  (loop for index from 1
        for id = (format nil "code-cell-~d" index)
        unless (gethash id used)
          return id))

(defun next-code-cell-id (document)
  "A fresh :ID for a code cell in DOCUMENT."
  (let ((used (make-hash-table :test #'equal)))
    (dolist (node (coerce (doc:document-nodes document) 'list) used)
      (when (code-cell-node-p node)
        (let ((id (code-cell-id node)))
          (when (stringp id) (setf (gethash id used) t)))))
    (%next-unused-id used)))

(defun find-code-cell-by-id (document id)
  "Find the top-level code cell in DOCUMENT whose :ID equals ID."
  (find-if (lambda (node)
             (and (code-cell-node-p node)
                  (equal (code-cell-id node) id)))
           (doc:document-nodes document)))

(defun reassign-code-cell-ids (nodes document)
  "Clone any :CODE-CELL nodes among NODES with fresh ids for DOCUMENT.

A paste is a copy, not a move: duplicate ids would make run results attach to
the wrong cell.  Non-code-cell nodes are returned unchanged."
  (let ((used (make-hash-table :test #'equal))
        (copy '()))
    (dolist (node (coerce (doc:document-nodes document) 'list))
      (when (code-cell-node-p node)
        (let ((id (code-cell-id node)))
          (when (stringp id) (setf (gethash id used) t)))))
    (dolist (node nodes)
      (push (if (code-cell-node-p node)
                (let ((id (%next-unused-id used)))
                  (setf (gethash id used) t)
                  (doc:node-with-attributes
                   node (%plist-set (doc:node-attributes node) :id id)))
                node)
            copy))
    (nreverse copy)))

(defun nearest-code-cell (document position)
  "Find the nearest :CODE-CELL ancestor of POSITION.

Answers (values cell path) or NIL.  The position may be inside the source, an
output, or the cell block itself."
  (let ((path (doc:document-position-path position)))
    (loop for length from (length path) downto 1
          for prefix = (subseq path 0 length)
          for node = (doc:document-node-at-path document prefix)
          when (and node (code-cell-node-p node))
            return (values node prefix))))

;;; ---------------------------------------------------------------------------
;;; Page elements (before they become nodes)
;;; ---------------------------------------------------------------------------

(defun %block-element-p (element)
  (eikonal.page:block-page-element-p element))

(defun %element-kind (element)
  (getf (rest element) :kind))

(defun %element-children (element)
  (getf (rest element) :children))

(defun %element-attributes (element)
  (getf (rest element) :attributes))

(defun %plist-set (plist key value)
  (list* key value
         (loop for (name item) on plist by #'cddr
               unless (eq name key)
                 append (list name item))))

(defun %make-block-element (kind children attributes)
  (list :block :kind kind :children children :attributes attributes))

(defun %code-cell-element-p (element)
  (and (%block-element-p element)
       (eq (%element-kind element) :code-cell)))

(defun %code-output-element-p (element)
  (and (%block-element-p element)
       (eq (%element-kind element) :code-output)))

(defun %check-element-attributes-shape (element)
  (let ((attributes (%element-attributes element)))
    (unless (or (null attributes) (listp attributes))
      (error "代码格 :attributes 必须是 plist，收到 ~s。" attributes))
    attributes))

(defun %validate-code-cell-attributes (attributes context)
  (unless (or (null attributes) (listp attributes))
    (error "~a 的 :attributes 必须是 plist，收到 ~s。" context attributes))
  (let ((id (getf attributes :id)))
    (unless (and (stringp id) (plusp (length id)))
      (error "~a 缺少有效的 :id（非空字符串）：~s。" context attributes)))
  (let ((session (getf attributes :session :missing)))
    (when (and (not (eq session :missing))
               (not (and (stringp session) (plusp (length session)))))
      (error "~a 的 :session 必须是非空字符串，收到 ~s。" context session)))
  (let ((timeout (getf attributes :timeout :missing)))
    (when (and (not (eq timeout :missing))
               (not (and (integerp timeout) (plusp timeout))))
      (error "~a 的 :timeout 必须是正整数，收到 ~s。" context timeout)))
  attributes)

(defun %validate-code-output-attributes (attributes context)
  (unless (or (null attributes) (listp attributes))
    (error "~a 的 :attributes 必须是 plist，收到 ~s。" context attributes))
  (let ((stream (getf attributes :stream :missing)))
    (unless (member stream +code-output-streams+ :test #'eq)
      (error "~a 的 :stream 必须是 ~s 之一，收到 ~s。"
             context +code-output-streams+ stream)))
  attributes)

(defun %normalize-page-code-cell-ids (elements)
  (let ((used (make-hash-table :test #'equal)))
    (dolist (element elements)
      (when (%code-cell-element-p element)
        (let* ((attributes (%check-element-attributes-shape element))
               (id (getf attributes :id)))
          (when (stringp id) (setf (gethash id used) t)))))
    (mapcar (lambda (element)
              (if (and (%code-cell-element-p element)
                       (null (getf (%check-element-attributes-shape element)
                                   :id)))
                  (let* ((attributes (%element-attributes element))
                         (id (%next-unused-id used)))
                    (setf (gethash id used) t)
                    (%make-block-element
                     :code-cell
                     (%element-children element)
                     (%plist-set attributes :id id)))
                  element))
            elements)))

(defun %validate-no-nested-page-code-kinds (element)
  "Reject code-cell/code-output elements below a non-code-cell block."
  (when (%block-element-p element)
    (let ((kind (%element-kind element)))
      (when (member kind '(:code-cell :code-output) :test #'eq)
        (error "代码格块 ~s 只能出现在文档顶层。" kind))
      (dolist (child (%element-children element))
        (%validate-no-nested-page-code-kinds child)))))

(defun %validate-code-cell-page-element (element)
  (let* ((attributes (%check-element-attributes-shape element))
         (children (%element-children element)))
    (%validate-code-cell-attributes attributes "页面代码格")
    (unless (and (listp children) (consp children))
      (error "代码格的第一个子块必须是 :code 源码块。"))
    (let ((source (first children)))
      (unless (and (%block-element-p source)
                   (eq (%element-kind source) :code))
        (error "代码格的第一个子块必须是 :code 源码块，收到 ~s。" source))
      (%validate-no-nested-page-code-kinds source))
    (dolist (child (rest children))
      (unless (%code-output-element-p child)
        (error "代码格后续子块只能是 :code-output，收到 ~s。" child))
      (%validate-code-output-attributes
       (%check-element-attributes-shape child) "页面代码格输出")
      (dolist (grandchild (%element-children child))
        (%validate-no-nested-page-code-kinds grandchild)))
    element))

(defun %validate-page-code-cell-ids (elements)
  (let ((seen (make-hash-table :test #'equal)))
    (dolist (element elements)
      (when (%code-cell-element-p element)
        (let ((id (getf (%check-element-attributes-shape element) :id)))
          (when (gethash id seen)
            (error "同一文档内代码格 :id 重复：~s。" id))
          (setf (gethash id seen) t))))))

(defun %style-page-text-element (element)
  (if (stringp element)
      (doc:make-text-run element :attributes '(:code t :code-block t))
      element))

(defun %style-page-code-cell-element (element)
  (let* ((children (%element-children element))
         (source (first children)))
    (%make-block-element
     :code-cell
     (cons (if (and (%block-element-p source)
                    (eq (%element-kind source) :code))
               (%make-block-element
                :code
                (mapcar #'%style-page-text-element
                        (%element-children source))
                (%element-attributes source))
               source)
           (rest children))
     (%element-attributes element))))

(defun %style-page-code-elements (elements)
  "Turn plain strings inside every :CODE block into code-attributed text runs.

Page syntax stores code-block bodies as strings.  Without this pass ordinary
`.eikon` :code blocks (not just code-cell sources) would render as prose, while
the editor requires the :CODE / :CODE-BLOCK run attributes for monospace, code
line height and syntax faces.  Non-code blocks are walked so nested code works.
"
  (if (not (listp elements))
      elements
      (mapcar
       (lambda (element)
         (if (not (%block-element-p element))
             element
             (let ((children (%element-children element))
                   (kind (%element-kind element))
                   (attributes (%element-attributes element)))
               (cond
                 ((not (listp children)) element)
                 ((eq kind :code)
                  (%make-block-element
                   :code
                   (mapcar #'%style-page-text-element children)
                   attributes))
                 (t
                  (%make-block-element
                   kind
                   (%style-page-code-elements children)
                   attributes))))))
       elements)))

(defun normalize-page-code-cells (elements)
  "Fill missing code-cell ids and reject invalid page code-cell structures."
  (let ((elements (%normalize-page-code-cell-ids elements)))
    (dolist (element elements)
      (cond
        ((%code-cell-element-p element)
         (%validate-code-cell-page-element element))
        ((%code-output-element-p element)
         (error "代码格输出块 :code-output 只能作为 :code-cell 的子块。"))
        ((%block-element-p element)
         (%validate-no-nested-page-code-kinds element))))
    (%validate-page-code-cell-ids elements)
    (%style-page-code-elements
     (mapcar (lambda (element)
               (if (%code-cell-element-p element)
                   (%style-page-code-cell-element element)
                   element))
             elements))))

;;; ---------------------------------------------------------------------------
;;; Document nodes (after page parsing and during edits)
;;; ---------------------------------------------------------------------------

(defun %validate-node-code-cell-attributes (node)
  (let ((attributes (doc:node-attributes node)))
    (%validate-code-cell-attributes attributes "代码格节点"))
  node)

(defun %validate-no-nested-node-code-kinds (node)
  (when (eq (doc:node-kind node) :block)
    (let ((kind (doc:node-block-kind node)))
      (when (member kind '(:code-cell :code-output) :test #'eq)
        (error "代码格块 ~s 只能出现在文档顶层。" kind))))
  (dolist (child (doc:node-children node))
    (%validate-no-nested-node-code-kinds child)))

(defun make-code-result-block (nodes)
  "Build a :CODE-OUTPUT :RESULT block carrying runner-provided document NODES.

Unlike MAKE-CODE-OUTPUT-BLOCK this preserves arbitrary node types (for example a
formula node); the caller is responsible for the runner outcome.  Result nodes
may not smuggle in nested code cells or outputs, and the normal node shape rules
still apply.  Signalling here lets the scheduler reject the result before any
document transaction is opened.
"
  (unless (and (listp nodes) nodes)
    (error "代码格结果节点必须是非空列表，收到 ~s。" nodes))
  (dolist (node nodes)
    (%validate-no-nested-node-code-kinds node))
  (doc:validate-document-shapes nodes)
  (doc:make-block :code-output nodes :attributes '(:stream :result)))

(defun %validate-code-cell-node (cell)
  (%validate-node-code-cell-attributes cell)
  (let* ((children (doc:node-children cell))
         (source (first children)))
    (unless (and source (code-block-node-p source))
      (error "代码格的第一个子块必须是 :code 源码块。"))
    (dolist (output (rest children))
      (unless (code-output-node-p output)
        (error "代码格后续子块只能是 :code-output，收到 ~s。" (doc:node-block-kind output))))
    (dolist (output (rest children))
      (%validate-code-output-attributes
       (doc:node-attributes output) "代码格输出节点"))
    (dolist (child (doc:node-children source))
      (%validate-no-nested-node-code-kinds child))
    (dolist (output (rest children))
      (dolist (child (doc:node-children output))
        (%validate-no-nested-node-code-kinds child))))
  cell)

(defun %validate-node-code-cell-ids (nodes)
  (let ((seen (make-hash-table :test #'equal)))
    (dolist (node nodes)
      (when (code-cell-node-p node)
        (let ((id (code-cell-id node)))
          (when (gethash id seen)
            (error "同一文档内代码格 :id 重复：~s。" id))
          (setf (gethash id seen) t))))))

(defun validate-code-cell-document (nodes)
  "Document shape validator: code-cell structure, nesting and id uniqueness."
  (let ((top (if (listp nodes) nodes (coerce nodes 'list))))
    (dolist (node top)
      (cond
        ((code-cell-node-p node)
         (%validate-code-cell-node node))
        ((code-output-node-p node)
         (error "代码格输出块 :code-output 只能作为 :code-cell 的子块。"))
        (t
         (%validate-no-nested-node-code-kinds node))))
    (%validate-node-code-cell-ids top))
  nodes)

;;; ---------------------------------------------------------------------------
;;; Registration
;;; ---------------------------------------------------------------------------

(eikonal.page:register-page-element-normalizer 'normalize-page-code-cells)
(eikonal.document:register-document-shape-validator 'validate-code-cell-document)
