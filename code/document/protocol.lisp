;;; 2026-11-02 LF1：本文件保留错误条件与基础 NODE 协议；具体节点类见
;;; **规范**：可执行契约以本文件为准，叙述性模型以
;;; documentation/document-model.md §1 为准；document-contract.md 与
;;; architecture.md 只解释分层并链接这两处，不再另立位置/路径定义。
;;; PROTOCOL-NODES.LISP，位置/范围见 PROTOCOL-POSITION.LISP，document
;;; 协议见 PROTOCOL-DOCUMENT.LISP。
;;; The node protocol, positions and ranges, and the document protocol itself.
;;;
;;; A DOCUMENT is a sequence of NODES.  The sequence is the content: text runs,
;;; line breaks, inline objects (a formula, an image) and blocks.  Nothing in a
;;; document knows about cursors, scrolling or panes; that is view state and
;;; stays outside (documentation/document-model.md section 1.2).
;;;
;;; **Positions are gaps, not characters.**  A DOCUMENT-POSITION is a node index
;;; plus an offset into that node's text run; it names the gap before character
;;; OFFSET of node INDEX.  The gap at the end of a text run is written as the
;;; next node with offset 0, so the same gap has exactly one spelling: offsets
;;; are 0 <= OFFSET < length for a text run and always 0 for every other node
;;; type.  Only TEXT-RUN nodes can be entered by INDEX+OFFSET; a position inside
;;; a LINE-BREAK is a DOCUMENT-BOUNDARY-ERROR.  An INLINE-OBJECT may carry the
;;; optional INTERNAL vector instead (2026-11-23): CORE only compares it, the
;;; object interprets it.  This is what keeps range slicing and annotation
;;; mapping unambiguous.
;;;
;;; Positions are gaps between nodes, but a position may also carry an offset
;;; inside a TEXT-RUN (2026-11-19).  DOCUMENT-INSERT / -DELETE / -REPLACE accept
;;; those in-run offsets and SIMPLE-DOCUMENT splits / joins the run itself
;;; (SIMPLE-DOCUMENT-EDIT.LISP) — callers never compute prefix/suffix runs.
;;; SLICE-NODES in FRAGMENT.LISP still copies; it is not a mutation.
;;;
;;; Editing a node sequence is the job of the document that owns the nodes
;;; (SIMPLE-DOCUMENT) or of a buffer answering the write half of this protocol
;;; (DOCUMENT-INSERT / -DELETE / -REPLACE).  The default mutation methods below
;;; say that a projection which cannot be written signals DOCUMENT-IMMUTABLE-ERROR
;;; instead of silently doing nothing.
(cl:in-package #:eikonal.document)

;;; ---------------------------------------------------------------------------
;;; Conditions
;;; ---------------------------------------------------------------------------

(define-condition document-error (eikonal.conditions:eikonal.error)
  ((document :initarg :document :initform nil :reader document-error-document))
  (:documentation "Base condition for misuse of the document protocol."))

(define-condition document-boundary-error (document-error)
  ((position :initarg :position :initform nil :reader document-boundary-error-position))
  (:report
   (lambda (condition stream)
     (let ((document (document-error-document condition)))
       (format stream "~s is not a node boundary~@[ of a ~a~]~@[ (revision ~a)~]"
               (document-boundary-error-position condition)
               (and document (type-of document))
               (and document (ignore-errors (document-revision document))))))) ; swallow-ok: report path
  (:documentation
   "Signalled when a position points inside a node that has no interior
(a line break, an inline object) or is outside the document."))

(define-condition document-immutable-error (document-error)
  ((operation :initarg :operation :initform nil :reader document-immutable-error-operation))
  (:report
   (lambda (condition stream)
     (format stream "~@[~a is not supported: ~]a ~a is a read-only projection of its buffer"
             (document-immutable-error-operation condition)
             (if (document-error-document condition)
                 (type-of (document-error-document condition))
                 "document"))))
  (:documentation
   "Signalled when an edit is attempted on a document that only projects
another object's content, such as a read-only projection."))

;;; ---------------------------------------------------------------------------
;;; Nodes
;;; ---------------------------------------------------------------------------

(defclass node ()
  ((%attributes
    :initarg :attributes
    :initform '()
    :reader node-attributes))
  (:documentation
   "One element of a document sequence.  Subclasses say what they are through
NODE-KIND and, when they hold content, NODE-TEXT, NODE-CHILDREN or NODE-OBJECT.
Nodes are immutable: NODE-WITH-ATTRIBUTES makes the copy an edit needs."))

(defgeneric node-kind (node)
  (:documentation
   "A keyword naming what NODE is: :TEXT, :LINE-BREAK, :INLINE-OBJECT, :BLOCK,
or whatever keyword a package's node class answers.")
  (:method ((node node))
    (declare (ignore node))
    :node))

(defgeneric node-children (node)
  (:documentation "The child nodes of a block node; NIL for a leaf.")
  (:method ((node node))
    (declare (ignore node))
    nil))

(defgeneric node-text (node)
  (:documentation "The string a text run holds, or NIL.")
  (:method ((node node))
    (declare (ignore node))
    nil))

(defgeneric node-object (node)
  (:documentation "The Lisp object an inline-object node wraps, or NIL.")
  (:method ((node node))
    (declare (ignore node))
    nil))

(defgeneric node-block-kind (node)
  (:documentation "For a block node, what kind of block it is (:PARAGRAPH, :QUOTE, ...).")
  (:method ((node node))
    (declare (ignore node))
    nil))

(defgeneric node-plain-text (node)
  (:documentation
   "The textual projection of NODE: text for a run, a newline for a line break,
the concatenation of its children for a block, and the empty string for a node
that carries no text (an inline object).  This is what the system clipboard and
plain-text search see; it never stands in for the node itself.")
  (:method ((node node))
    (declare (ignore node))
    ""))

(defgeneric node-with-attributes (node attributes)
  (:documentation
   "A copy of NODE with its attribute plist replaced by ATTRIBUTES.  Node
classes that a package introduces must implement this to take part in annotation
mapping.")
  (:method ((node node) attributes)
    (declare (ignore attributes))
    (error "NODE-WITH-ATTRIBUTES is not implemented for ~s." (type-of node))))

(defgeneric node-equal (first second)
  (:documentation
   "Structural equality: same kind, same attributes and the same content.
Inline objects compare with EQUAL, so two nodes are equal when they wrap the
same object (not a copy of it).")
  (:method ((first node) (second node))
    (and (eq (node-kind first) (node-kind second))
         (equal (node-attributes first) (node-attributes second)))))

