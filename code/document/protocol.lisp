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
;;; type.  Only TEXT-RUN nodes can be entered at all; a position inside a
;;; LINE-BREAK or an INLINE-OBJECT is a DOCUMENT-BOUNDARY-ERROR.  This is what
;;; keeps range slicing and annotation mapping unambiguous.
;;;
;;; The sequence is append-only in the small: DOCUMENT-INSERT, -DELETE and
;;; -REPLACE work on whole nodes between two boundaries.  Splitting a text run
;;; inside a fragment is a copy operation (SLICE-NODES in FRAGMENT.LISP), not a
;;; mutation, so the protocol needs no "split node" primitive with its own
;;; position arithmetic.
;;;
;;; Editing a node sequence is the job of the document that owns the nodes
;;; (SIMPLE-DOCUMENT).  A buffer answers the read half of this protocol by
;;; projecting its Cluffer content, but it is not a document that can be
;;; written through: the buffer's own commands still own every edit until
;;; Phase 1 of the migration.  The default mutation methods below say exactly
;;; that instead of silently doing nothing.
(cl:in-package #:eikonal.document)

;;; ---------------------------------------------------------------------------
;;; Conditions
;;; ---------------------------------------------------------------------------

(define-condition document-error (error)
  ((document :initarg :document :initform nil :reader document-error-document))
  (:documentation "Base condition for misuse of the document protocol."))

(define-condition document-boundary-error (document-error)
  ((position :initarg :position :initform nil :reader document-boundary-error-position))
  (:report
   (lambda (condition stream)
     (format stream "~s is not a node boundary~@[ of a ~a~]"
             (document-boundary-error-position condition)
             (and (document-error-document condition)
                  (type-of (document-error-document condition))))))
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
another object's content (a buffer in Phase 0)."))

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
or whatever keyword a plugin's node class answers.")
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
classes that a plugin introduces must implement this to take part in annotation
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
  "Turn one `.eik` page element into a node: a string becomes a text run, :LINE
becomes a line break, and anything else becomes an inline object.  This is the
bridge between the page format (EIKONAL.BASE:document) and the node sequence."
  (cond ((stringp element) (make-text-run element))
        ((eq element :line) (make-line-break))
        (t (make-inline-object element))))

;;; ---------------------------------------------------------------------------
;;; Positions and ranges
;;; ---------------------------------------------------------------------------

(defstruct (document-position
             (:constructor make-document-position (index &optional (offset 0))))
  (index 0 :type (integer 0 *))
  (offset 0 :type (integer 0 *)))

(defmethod print-object ((position document-position) stream)
  (print-unreadable-object (position stream :type t)
    (format stream "~d:~d"
            (document-position-index position)
            (document-position-offset position))))

(defun position= (first second)
  "True when FIRST and SECOND name the same gap."
  (and (= (document-position-index first) (document-position-index second))
       (= (document-position-offset first) (document-position-offset second))))

(defun position< (first second)
  "True when FIRST is strictly before SECOND in document order."
  (let ((first-index (document-position-index first))
        (second-index (document-position-index second)))
    (or (< first-index second-index)
        (and (= first-index second-index)
             (< (document-position-offset first)
                (document-position-offset second))))))

(defun position<= (first second)
  (or (position= first second) (position< first second)))

(defstruct (document-range
             (:constructor make-document-range (start end)))
  (start nil :type (or null document-position))
  (end nil :type (or null document-position)))

(defmethod print-object ((range document-range) stream)
  (print-unreadable-object (range stream :type t)
    (format stream "~s..~s"
            (document-range-start range)
            (document-range-end range))))

(defun range-empty-p (range)
  "True when RANGE covers no content."
  (let ((start (document-range-start range))
        (end (document-range-end range)))
    (or (null start) (null end) (position<= end start))))

;;; Mapping a position through a node edit.  Both functions address whole nodes:
;;; INSERTION is the gap the new nodes were inserted at, RANGE spans the deleted
;;; nodes.  The only choice is what a position exactly at the edit point does;
;;; callers that track a marker-like endpoint pick it with ADVANCE (true = the
;;; position moves past the inserted nodes, false = it stays before them).

(defun map-position-after-insertion (position insertion node-count &key (advance t))
  "Where POSITION ends up after NODE-COUNT nodes are inserted at INSERTION.

A position strictly before the insertion does not move.  A position after it
moves forward by NODE-COUNT.  A position exactly at the insertion point stays
there when ADVANCE is false and moves past the new nodes when it is true."
  (let ((index (document-position-index position))
        (insertion-index (document-position-index insertion)))
    (cond ((< index insertion-index) position)
          ((and (= index insertion-index)
                (zerop (document-position-offset position))
                (not advance))
           position)
          (t (make-document-position (+ index node-count)
                                     (document-position-offset position))))))

(defun map-position-after-deletion (position range)
  "Where POSITION ends up after RANGE is deleted: positions before it stay,
positions after it move back by the number of deleted nodes, and positions
inside it collapse onto the start of the deleted region."
  (let* ((start (document-range-start range))
         (end (document-range-end range))
         (start-index (document-position-index start))
         (end-index (document-position-index end))
         (index (document-position-index position)))
    (cond ((< index start-index) position)
          ((>= index end-index)
           (make-document-position (- index (- end-index start-index))
                                   (document-position-offset position)))
          (t (make-document-position start-index 0)))))

(defun map-range-after-insertion (range insertion node-count
                                  &key (start-advance nil) (end-advance t))
  "Map RANGE through an insertion of NODE-COUNT nodes at INSERTION.

By default the start stays outside the inserted nodes and the end moves past
them, so an insertion at the start of the range grows it; START-ADVANCE moves
the start past the insertion instead."
  (make-document-range
   (map-position-after-insertion (document-range-start range) insertion
                                 node-count :advance start-advance)
   (map-position-after-insertion (document-range-end range) insertion
                                 node-count :advance end-advance)))

(defun map-range-after-deletion (range deleted)
  "Map RANGE through the deletion of DELETED."
  (make-document-range
   (map-position-after-deletion (document-range-start range) deleted)
   (map-position-after-deletion (document-range-end range) deleted)))

;;; ---------------------------------------------------------------------------
;;; The document protocol
;;; ---------------------------------------------------------------------------

(defclass document ()
  ()
  (:documentation
   "Marker class for a sequence that owns its nodes and can be edited through
the protocol.  A buffer answers most of the generic functions below without
being one of these; it projects its contents until Phase 1 of the migration."))

(defgeneric document-parse (source mode)
  (:documentation "Parse SOURCE according to MODE, answering a document.")
  (:method ((source string) (mode t))
    (declare (ignore source mode))
    (error "No document codec for mode ~s." mode)))

(defgeneric document-serialize (document mode)
  (:documentation "Serialize DOCUMENT according to MODE, answering source text."))

(defgeneric document-node-count (document)
  (:documentation "How many nodes DOCUMENT has."))

(defgeneric document-node-at (document index)
  (:documentation "The node at INDEX, or an error when INDEX is out of range."))

(defgeneric document-nodes (document &key start end)
  (:documentation
   "The nodes of DOCUMENT from START (inclusive) to END (exclusive), as a list.
Both bounds are node indices; the whole sequence when both are NIL.")
  (:method ((document t) &key start end)
    (let ((count (document-node-count document)))
      (loop for index from (or start 0) below (or end count)
            collect (document-node-at document index)))))

(defgeneric document-character-count (document)
  (:documentation
   "How many characters DOCUMENT's plain-text projection has.  Inline objects
project to nothing, so they add no characters.")
  (:method ((document t))
    (length (document-plain-text document))))

(defgeneric document-plain-text (document)
  (:documentation "The plain-text projection of the whole document.")
  (:method ((document t))
    (with-output-to-string (stream)
      (dolist (node (document-nodes document))
        (write-string (node-plain-text node) stream)))))

(defun document-end-position (document)
  "The gap after the last node of DOCUMENT."
  (make-document-position (document-node-count document) 0))

(defgeneric document-revision (document)
  (:documentation
   "A counter that changes whenever DOCUMENT's content changes.  A cache that
remembers the revision it saw can tell whether it is stale.  Buffers answer
with their change generation until Phase 1 gives them a real revision.")
  (:method ((document t))
    (declare (ignore document))
    0))

(defgeneric document-insert (document position nodes)
  (:documentation
   "Insert NODES at POSITION, which must be a node boundary, and answer the
position after the inserted nodes.")
  (:method ((document t) position nodes)
    (declare (ignore position nodes))
    (error 'document-immutable-error :document document :operation 'document-insert)))

(defgeneric document-delete (document range)
  (:documentation
   "Delete the nodes in RANGE, whose endpoints must be node boundaries, and
answer the position where they were.")
  (:method ((document t) range)
    (declare (ignore range))
    (error 'document-immutable-error :document document :operation 'document-delete)))

(defgeneric document-replace (document range nodes)
  (:documentation
   "Replace the nodes in RANGE with NODES, whose endpoints must be node
boundaries, and answer the position after the inserted nodes.")
  (:method ((document t) range nodes)
    (declare (ignore range nodes))
    (error 'document-immutable-error :document document :operation 'document-replace)))

(defgeneric document-annotations (document)
  (:documentation
   "The annotations of DOCUMENT, newest first, so that a later annotation wins
over an earlier one that covers the same position.")
  (:method ((document t))
    (declare (ignore document))
    '()))

(defgeneric document-add-annotation (document annotation)
  (:documentation "Add ANNOTATION to DOCUMENT, newest first, and answer DOCUMENT.")
  (:method ((document t) annotation)
    (declare (ignore annotation))
    (error 'document-immutable-error :document document :operation 'document-add-annotation)))

(defgeneric document-clear-annotations (document)
  (:documentation "Remove every annotation of DOCUMENT and answer it.")
  (:method ((document t))
    (error 'document-immutable-error :document document :operation 'document-clear-annotations)))

(defgeneric document-add-change-listener (document function)
  (:documentation
   "Call FUNCTION with DOCUMENT after every change.  Listeners are advisory:
they run after the nodes are in place and the revision has moved.")
  (:method ((document t) function)
    (declare (ignore function))
    (error 'document-immutable-error :document document
                                     :operation 'document-add-change-listener)))

(defgeneric document-remove-change-listener (document function)
  (:documentation "Stop calling FUNCTION for DOCUMENT.")
  (:method ((document t) function)
    (declare (ignore function))
    (error 'document-immutable-error :document document
                                     :operation 'document-remove-change-listener)))

;;; DOCUMENT-FRAGMENT lives in FRAGMENT.LISP: its default method is written in
;;; terms of the helpers there.
(defgeneric document-fragment (document &optional range)
  (:documentation
   "A snapshot fragment of DOCUMENT: the nodes in RANGE (the whole sequence
when RANGE is NIL), the annotations clipped to it, and their plain-text
projection."))
