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

;;; A block: a nested sequence with its own kind.  Lists, quotes and tables come
;;; later; the node is here now so the protocol does not have to grow a new
;;; shape when they do.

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

(defun make-block (block-kind children &key attributes)
  "A BLOCK of BLOCK-KIND holding CHILDREN."
  (make-instance 'block :block-kind block-kind :children children
                        :attributes attributes))

(defun make-node-from-element (element)
  "Turn one `.eikon` page element into a node: a string becomes a text run, :LINE
becomes a line break, and anything else becomes an inline object.  This is the
bridge between the page format (EIKONAL.BASE:document) and the node sequence."
  (cond ((stringp element) (make-text-run element))
        ((eq element :line) (make-line-break))
        (t (make-inline-object element))))

