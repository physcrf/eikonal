;;; 具体节点：text-run / line-break / inline-object / block 与构造器。
;;; 基础 NODE 协议见 PROTOCOL.LISP。
(cl:in-package #:eikonal.document)

;;; A text run.  The sequence granularity is the run, not the character:
;;; per-character nodes would make layout, search and undo slower for nothing
;;; (documentation/document-model.md section 2.2).

(defclass text-run (node)
  ((%text :initarg :text :initform "" :reader node-text))
  (:documentation "A string of characters, the ordinary content of a document."))

(defmethod node-kind ((node text-run))
  (declare (ignore node))
  :text)

(defmethod node-plain-text ((node text-run))
  (node-text node))

(defmethod node-equal ((first text-run) (second text-run))
  (and (call-next-method)
       (string= (node-text first) (node-text second))))

(defmethod node-with-attributes ((node text-run) attributes)
  (make-text-run (node-text node) :attributes attributes))

(defun make-text-run (text &key attributes)
  "A TEXT-RUN holding TEXT."
  (make-instance 'text-run :text text :attributes attributes))

;;; A line break between two lines.  It is one node, not a character, so that a
;;; document never carries two spellings of the same line structure.

(defclass line-break (node)
  ()
  (:documentation "The boundary between two lines of a document."))

(defmethod node-kind ((node line-break))
  (declare (ignore node))
  :line-break)

(defmethod node-plain-text ((node line-break))
  (declare (ignore node))
  (string #\Newline))

(defmethod node-with-attributes ((node line-break) attributes)
  (declare (ignore node))
  (make-line-break :attributes attributes))

(defun make-line-break (&key attributes)
  "A LINE-BREAK node."
  (make-instance 'line-break :attributes attributes))

;;; An inline object: a formula, an image, anything the editor lays out as one
;;; box instead of characters.  The protocol does not care what it is; the
;;; editor's INLINE-OBJECT-P decides how it is measured and drawn.

(defclass inline-object (node)
  ((%object :initarg :object :initform nil :reader node-object))
  (:documentation
   "A non-text item held as one node.  The object itself is shared with the
buffer; nodes are immutable and so is the object from the document's point of
view."))

(defmethod node-kind ((node inline-object))
  (declare (ignore node))
  :inline-object)

(defmethod node-plain-text ((node inline-object))
  (declare (ignore node))
  "")

(defmethod node-equal ((first inline-object) (second inline-object))
  (and (call-next-method)
       (equal (node-object first) (node-object second))))

(defmethod node-with-attributes ((node inline-object) attributes)
  (make-inline-object (node-object node) :attributes attributes))

(defun make-inline-object (object &key attributes)
  "An INLINE-OBJECT node wrapping OBJECT."
  (make-instance 'inline-object :object object :attributes attributes))

;;; A block: a nested sequence with its own kind.  Heading/list/quote/code/table
;;; are already in use; the node shape stays generic so new kinds need no new
;;; protocol shape.

(defclass block (node)
  ((%block-kind :initarg :block-kind :initform nil :reader node-block-kind)
   (%children :initarg :children :initform '() :reader node-children))
  (:documentation "A sequence of child nodes with a kind of its own."))

(defmethod node-kind ((node block))
  (declare (ignore node))
  :block)

(defmethod node-plain-text ((node block))
  (with-output-to-string (stream)
    (dolist (child (node-children node))
      (write-string (node-plain-text child) stream))))

(defmethod node-equal ((first block) (second block))
  (and (call-next-method)
       (eq (node-block-kind first) (node-block-kind second))
       (let ((left (node-children first))
             (right (node-children second)))
         (and (= (length left) (length right))
              (every #'node-equal left right)))))

(defmethod node-with-attributes ((node block) attributes)
  (make-block (node-block-kind node) (node-children node) :attributes attributes))

(defun %validate-table-cell-children (children)
  "Signal unless every CHILD is legal table-cell content.

A table cell is one paragraph: text runs and inline objects.  Line breaks and
blocks are not representable there because the typesetter treats the cell as a
paragraph (and used to fail much later with "段落里出现 :LINE-BREAK 节点").
"
  (dolist (child children)
    (unless (member (node-kind child) '(:text :inline-object))
      (error "表格单元格只能包含文字或行内对象，收到 ~a 节点。" (node-kind child)))))

(defun validate-node-shapes (node)
  "Recursively check shape rules that are not expressible as slot types."
  (when (typep node 'block)
    (when (eq (node-block-kind node) :table-cell)
      (%validate-table-cell-children (node-children node)))
        (dolist (child (node-children node))
          (validate-node-shapes child)))
  node)

(defvar *document-shape-validators* '()
  "Extra whole-document shape validators, registered by content systems.

Each validator is called with the top-level node sequence after the built-in
recursive rules (table cells) have run.  It may signal a condition; the error
propagates out of the document transaction/constructor, so the edit fails
before a half-invalid tree is stored.")

(defun register-document-shape-validator (validator)
  "Register VALIDATOR (a function designator) for every document shape check."
  (check-type validator (or symbol function))
  (pushnew validator *document-shape-validators* :test #'eq)
  validator)

(defun unregister-document-shape-validator (validator)
  "Remove VALIDATOR; answer true when it was registered."
  (let ((present (member validator *document-shape-validators* :test #'eq)))
    (setf *document-shape-validators*
          (remove validator *document-shape-validators* :test #'eq))
    (not (null present))))

(defun validate-document-shapes (nodes)
  "Check the shape rules over NODES; answer NODES."
  (map nil #'validate-node-shapes nodes)
  (dolist (validator (reverse *document-shape-validators*))
    (funcall validator nodes))
  nodes)

(defun make-block (block-kind children &key attributes)
  "A BLOCK of BLOCK-KIND holding CHILDREN; table cells are paragraph-only."
  (when (eq block-kind :table-cell)
    (%validate-table-cell-children children))
  (make-instance 'block :block-kind block-kind :children children
                        :attributes attributes))

(defun make-node-from-element (element)
  "Turn one `.eikon` page element into a node: a string becomes a text run, :LINE
becomes a line break, and anything else becomes an inline object.  This is the
bridge between the page format (EIKONAL.BASE:document) and the node sequence."
  (cond ((stringp element) (make-text-run element))
        ((eq element :line) (make-line-break))
        (t (make-inline-object element))))


;;; ---------------------------------------------------------------------------
;;; 形状（UD2）：存储无关的规范投影
;;; ---------------------------------------------------------------------------

(defun node-rendered-text (node)
  "The text a reader sees for NODE: text content plus object display projections.

TEXT-RUN → its string; LINE-BREAK → newline; INLINE-OBJECT →
`DOCUMENT-OBJECT-DISPLAY-TEXT'; BLOCK → its children recursively.  Unlike
`NODE-PLAIN-TEXT' this is **not** the content model (a formula adds characters
here); it is for search, TOC/anchor labels and export fallbacks (CM3 T5).
"
  (case (node-kind node)
    (:text (node-text node))
    (:line-break (string #\Newline))
    (:inline-object (document-object-display-text (node-object node)))
    (:block (with-output-to-string (out)
              (dolist (child (node-children node))
                (write-string (node-rendered-text child) out))))
    (t (node-plain-text node))))

(defun document-shape (document)
  "A storage-independent canonical shape for DOCUMENT.

The answer is a list of node descriptors in document order:

  (:text \"…\")                    one text segment; adjacent text runs merge
  :line-break                     a line break
  (:inline-object KIND)           an inline object, by registered kind
  (:block KIND (CHILD…))          a block with the same shape for its children

JSON-serializable and EQUAL-comparable, so an audit can compare the SAME page
read through different storage backends (`text-buffer` vs `tree-document`).
Merging adjacent text runs is part of the normalization: storage is allowed to
split a paragraph into several runs, and that is not a shape difference.  Empty
runs never appear (the document constructor drops them)."
  (labels ((walk (nodes)
             (let ((parts '())
                   (pending ""))
               (labels ((flush-text ()
                          (when (plusp (length pending))
                            (push (list :text pending) parts)
                            (setf pending ""))))
                 (dolist (node nodes)
                   (let ((kind (node-kind node)))
                     (cond
                       ((eq kind :text)
                        (setf pending
                              (concatenate 'string pending (node-text node))))
                       ((and (eq kind :inline-object)
                             (eq (document-object-kind (node-object node))
                                 :rich-text))
                        ;; Rich text's CONTENT is just text: the tree backend
                        ;; stores it as an object, the buffer backend as
                        ;; characters + :PRESENTATION.  Shape compares content,
                        ;; not storage, so it joins the adjacent text segment.
                        (setf pending
                              (concatenate 'string pending
                                           (document-object-plain-text
                                            (node-object node)))))
                       (t
                        (flush-text)
                        (case kind
                          (:line-break (push :line-break parts))
                          (:inline-object
                           (push (list :inline-object
                                       (document-object-kind (node-object node)))
                                 parts))
                          (:block
                           (push (list :block
                                       (node-block-kind node)
                                       (walk (node-children node)))
                                 parts))
                          (t
                           ;; Report unknown kinds too; otherwise a storage
                           ;; difference would be silently swallowed.
                           (push (list kind) parts)))))))
                 (flush-text)
                 (nreverse parts)))))
    (walk (coerce (document-nodes document) 'list))))
