;;; SIMPLE-DOCUMENT: a concrete document that owns a vector of nodes.
;;;
;;; The migration keeps the editor's content in Cluffer buffers for now, so this
;;; class is not what the GUI edits.  It exists for three jobs:
;;;
;;;   * the protocol has something real to be tested against;
;;;   * a caller that only wants a sequence in memory (a help page, a chat
;;;     transcript, a fragment assembled elsewhere) can build one;
;;;   * the buffer projection in EIKONAL.BASE has a reference implementation to
;;;     compare with.
;;;
;;; Node insertion and deletion work on whole nodes between two boundaries.
;;; Text-run interiors are handled by slicing (see SLICE-NODES), which copies,
;;; so there is no need for a split primitive with its own coordinate
;;; arithmetic.  Empty text runs are dropped when a document is built: a run with
;;; no characters has no gap inside it, and every position has to be a gap.
(cl:in-package #:eikonal.document)

(defclass simple-document (document)
  ((%nodes :initarg :nodes :initform #() :accessor %simple-nodes)
   (%annotations :initarg :annotations :initform '() :accessor document-annotations)
   (%revision :initform 0 :accessor document-revision)
   (%listeners :initform '() :accessor %listeners)
   ;; Committed transactions, newest first (see UNDO.LISP).
   (%undo-stack :initform '() :accessor %simple-undo-stack)
   (%redo-stack :initform '() :accessor %simple-redo-stack))
  (:documentation
   "A document held directly in memory: a vector of nodes plus annotations and
change listeners."))

(defmethod print-object ((document simple-document) stream)
  (print-unreadable-object (document stream :type t)
    (format stream "~d node~:p, ~d annotation~:p"
            (length (%simple-nodes document))
            (length (document-annotations document)))))

(defun normalize-document-nodes (nodes)
  "Drop empty text runs from NODES; every remaining node is a real element of
the sequence, so a position with offset 0 always has an interior to point into.
NODES may be any sequence; the answer is a list."
  (remove-if (lambda (node)
               (and (typep node 'text-run)
                    (zerop (length (node-text node)))))
             (coerce nodes 'list)))

(defmethod initialize-instance :after ((document simple-document) &key &allow-other-keys)
  "Enforce the node invariant for every constructed document, including
subclasses such as TREE-DOCUMENT and the `.eikon` document that build themselves
with MAKE-INSTANCE.  A document is never allowed to hold an empty text run: it
would be a node with no gap inside it."
  (setf (%simple-nodes document)
        (coerce (normalize-document-nodes (%simple-nodes document)) 'vector)))

(defun make-simple-document (&key nodes annotations)
  "A SIMPLE-DOCUMENT over NODES, with ANNOTATIONS (newest first).  Empty text
runs are dropped by the constructor invariant."
  (make-instance 'simple-document
                 :nodes nodes
                 :annotations (coerce annotations 'list)))

(defun document-from-elements (elements)
  "A SIMPLE-DOCUMENT built from `.eik` page elements: strings are text runs,
:LINE is a line break and everything else is an inline object."
  (make-simple-document :nodes (mapcar #'make-node-from-element elements)))

(defun make-text-document (text)
  "A SIMPLE-DOCUMENT holding TEXT: one text run per non-empty line, with a line
break node between lines.  TEXT with a trailing newline ends with a line break;
the empty line after it contributes no node, because an empty run has no
interior and positions address gaps."
  (let ((nodes '())
        (start 0)
        (text-length (length text)))
    (loop
      (let ((newline (position #\Newline text :start start)))
        (let ((line (subseq text start (or newline text-length))))
          (when (plusp (length line))
            (push (make-text-run line) nodes)))
        (if newline
            (progn
              (push (make-line-break) nodes)
              (setf start (1+ newline)))
            (return))))
    (make-simple-document :nodes (nreverse nodes))))

;;; ---------------------------------------------------------------------------
;;; Reading
;;; ---------------------------------------------------------------------------

(defmethod document-node-count ((document simple-document))
  (length (%simple-nodes document)))

(defmethod document-node-at ((document simple-document) index)
  (unless (<= 0 index (1- (length (%simple-nodes document))))
    (error 'document-boundary-error :document document
                                    :position (make-document-position index 0)))
  (aref (%simple-nodes document) index))

(defmethod document-nodes ((document simple-document) &key start end)
  (coerce (subseq (%simple-nodes document) (or start 0) (or end (length (%simple-nodes document))))
          'list))

(defmethod document-plain-text ((document simple-document))
  (with-output-to-string (stream)
    (loop for node across (%simple-nodes document)
          do (write-string (node-plain-text node) stream))))

(defmethod document-character-count ((document simple-document))
  (loop for node across (%simple-nodes document)
        sum (length (node-plain-text node))))

;;; ---------------------------------------------------------------------------
;;; Annotations
;;; ---------------------------------------------------------------------------

(defun check-annotation-span (document annotation)
  "Signal a boundary error unless ANNOTATION covers content of DOCUMENT.

Zero-length spans are rejected: an annotation is a half-open [START, END)
interval, and a span whose endpoints coincide would have no meaning (and would
turn into a reversed interval when an edit maps its endpoints differently)."
  (let ((start (annotation-start annotation))
        (end (annotation-end annotation)))
    (unless (and start end (position< start end))
      (error 'document-boundary-error :document document :position start))))

(defmethod document-add-annotation ((document simple-document) annotation)
  "Add ANNOTATION to DOCUMENT, newest first.  The write is one transaction (one
revision bump, one listener call, one undo step) even when the caller did not
open one, like the node edits.  A zero-length span is a boundary error."
  (check-annotation-span document annotation)
  (with-document-edit (document)
    (push annotation (document-annotations document))
    document))

(defmethod document-clear-annotations ((document simple-document))
  "Remove every annotation of DOCUMENT as one transaction.  Clearing an already
empty annotation list is a no-op: it records no revision and no undo step."
  (with-document-edit (document)
    (setf (document-annotations document) '())
    document))

;;; ---------------------------------------------------------------------------
;;; Change listeners
;;; ---------------------------------------------------------------------------

(defmethod document-add-change-listener ((document simple-document) function)
  (pushnew function (%listeners document) :test #'eq)
  document)

(defmethod document-remove-change-listener ((document simple-document) function)
  (setf (%listeners document) (remove function (%listeners document) :test #'eq))
  document)

(defun note-document-change (document)
  "Bump DOCUMENT's revision and tell its listeners.  Called once per edit, after
the nodes and annotations are in place.

A listener that signals does not fail the edit: the edit has already been applied
and its undo entry recorded, so propagating would tell the caller "nothing
changed" when it did.  The error is reported on *ERROR-OUTPUT* and the remaining
listeners still run - otherwise one broken listener silently stops every later
view from updating.  (Reentrancy has the same shape: a listener that tries to
undo or open another transaction signals DOCUMENT-TRANSACTION-ERROR, which is
reported and ignored the same way.)"
  (incf (document-revision document))
  (dolist (listener (copy-list (%listeners document)) document)
    (handler-case (funcall listener document)
      (error (condition)
        (format *error-output*
                "~&!!! document 变更监听者 ~s 报错（已忽略，编辑本身成功）：~a~%"
                listener condition)
        (finish-output *error-output*)))))

;;; ---------------------------------------------------------------------------
;;; Editing
;;; ---------------------------------------------------------------------------

(defun check-node-boundary (document position)
  "Signal a boundary error unless POSITION is a whole-node boundary of DOCUMENT,
then answer its node index."
  (let ((index (document-position-index position))
        (offset (document-position-offset position)))
    (unless (and (<= 0 index (length (%simple-nodes document)))
                 (zerop offset))
      (error 'document-boundary-error :document document :position position))
    index))

(defun map-document-annotations (document function)
  "Rebuild DOCUMENT's annotation list through FUNCTION, dropping the NILs.
The list keeps its newest-first order."
  (setf (document-annotations document)
        (loop for annotation in (document-annotations document)
              for mapped = (funcall function annotation)
              when mapped
                collect mapped)))

;;; ---------------------------------------------------------------------------
;;; The edit primitives
;;;
;;; These do the vector splice and the annotation arithmetic, and nothing else:
;;; no revision bump, no listener call, no history.  The public methods below
;;; wrap them in a transaction and record an edit; UNDO.LISP applies them with
;;; the direction reversed.
;;; ---------------------------------------------------------------------------

(defun %simple-insert-at (document index nodes)
  "Insert the vector NODES before node INDEX.  Answers nothing useful; the
caller (or the undo layer) knows what it inserted."
  (let ((old (%simple-nodes document)))
    (setf (%simple-nodes document)
          (concatenate 'vector (subseq old 0 index) nodes (subseq old index)))
    (map-document-annotations
     document
     (lambda (annotation)
       (map-annotation-after-insertion annotation
                                       (make-document-position index 0)
                                       (length nodes))))
    index))

(defun %simple-delete-at (document start end)
  "Delete nodes START .. END (end exclusive) and answer them as a vector."
  (let* ((old (%simple-nodes document))
         (removed (subseq old start end)))
    (setf (%simple-nodes document)
          (concatenate 'vector (subseq old 0 start) (subseq old end)))
    (map-document-annotations
     document
     (lambda (annotation)
       (map-annotation-after-deletion
        annotation
        (make-document-range (make-document-position start 0)
                             (make-document-position end 0)))))
    removed))

;;; ---------------------------------------------------------------------------
;;; Editing (transactional)
;;; ---------------------------------------------------------------------------

(defmethod document-insert ((document simple-document) position nodes)
  "Insert NODES before the node at POSITION's index.  The new nodes become one
contiguous run of nodes there, and annotations move as ANNOTATION-MAPPING says:
text inserted inside a span joins it, text inserted at either end stays
outside.

The edit is one transaction (one revision, one listener call, one undo step)
even when the caller did not open one.  Inserting no nodes is a no-op: it opens
no transaction, so it neither pollutes undo nor clears redo."
  (let* ((index (check-node-boundary document position))
         (new (coerce (normalize-document-nodes nodes) 'vector))
         (count (length new)))
    (if (zerop count)
        (make-document-position index 0)
        (with-document-edit (document)
          (%simple-insert-at document index new)
          (document-note-edit
           document
           (make-document-edit :kind :insert
                               :start index
                               :end (+ index count)
                               :nodes (coerce new 'list)))
          (make-document-position (+ index count) 0)))))

(defmethod document-delete ((document simple-document) range)
  "Delete the whole nodes in RANGE, whose endpoints must be boundaries.  An
empty range is a no-op: no transaction, no revision, no undo step."
  (let* ((start (document-range-start range))
         (end (document-range-end range))
         (start-index (check-node-boundary document start))
         (end-index (check-node-boundary document end)))
    (when (> start-index end-index)
      (error 'document-boundary-error :document document :position start))
    (if (= start-index end-index)
        (make-document-position start-index 0)
        (with-document-edit (document)
          (let ((removed (%simple-delete-at document start-index end-index)))
            (document-note-edit
             document
             (make-document-edit :kind :delete
                                 :start start-index
                                 :end end-index
                                 :removed (coerce removed 'list)))
            (make-document-position start-index 0))))))

(defmethod document-replace ((document simple-document) range nodes)
  "Replace the whole nodes in RANGE with NODES.  Annotations map through the
deletion and then through the insertion, the same order a region replacement in
the buffer applies them.

Only a non-empty deletion or a non-empty insertion is an edit.  Replacing an
empty range with no nodes is a no-op, with no transaction and no history."
  (let* ((start (document-range-start range))
         (end (document-range-end range))
         (start-index (check-node-boundary document start))
         (end-index (check-node-boundary document end)))
    (when (> start-index end-index)
      (error 'document-boundary-error :document document :position start))
    (let ((new (coerce (normalize-document-nodes nodes) 'vector)))
      (if (and (= start-index end-index) (zerop (length new)))
          (make-document-position start-index 0)
          (with-document-edit (document)
            (let ((removed (%simple-delete-at document start-index end-index)))
              (%simple-insert-at document start-index new)
              (document-note-edit
               document
               (make-document-edit :kind :replace
                                   :start start-index
                                   :end end-index
                                   :nodes (coerce new 'list)
                                   :removed (coerce removed 'list)))
              (make-document-position (+ start-index (length new)) 0)))))))

(defun sync-document-nodes (document nodes)
  "Make DOCUMENT hold NODES, replacing only the non-EQ head/tail difference.

Used by projections that rebuild a node list each frame (chat): unchanged nodes are
reused objects, so the common EQ prefix stays in place and the layout paragraph cache
can be reused.  Returns DOCUMENT."
  (flet ((sync ()
           (let* ((old (document-nodes document))
                  (old-count (length old))
                  (prefix 0))
             (loop for a in old
                   for b in nodes
                   while (eq a b)
                   do (incf prefix))
             (let ((suffix (nthcdr prefix nodes)))
               (when (or (< prefix old-count) suffix)
                 (when (< prefix old-count)
                   (document-delete
                    document
                    (make-document-range
                     (make-document-position prefix 0)
                     (make-document-position old-count 0))))
                 (when suffix
                   (document-insert document
                                    (make-document-position prefix 0)
                                    suffix)))))))
    ;; **A projection may coexist with a user-buffer transaction**: the chat panel
    ;; repaints while the command transaction is open on the input buffer; this
    ;; code edits the chat projection document in its own transaction, commits
    ;; it, so the cross-document nesting check never fires. Otherwise Enter
    ;; would refresh first and error out (2026-11-01: text stuck, screen blank).
    (if (and *document-transaction*
             (not (eq (document-transaction-document *document-transaction*)
                      document)))
        (call-with-document-transaction-suspended #'sync document)
        (sync)))
  ;; Synthetic projection sync, not a user edit: keep it off the undo stack.
  (setf (%simple-undo-stack document) '()
        (%simple-redo-stack document) '())
  document)
