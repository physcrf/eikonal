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
   (%listeners :initform '() :accessor %listeners))
  (:documentation
   "A document held directly in memory: a vector of nodes plus annotations and
change listeners."))

(defmethod print-object ((document simple-document) stream)
  (print-unreadable-object (document stream :type t)
    (format stream "~d node~:p, ~d annotation~:p"
            (length (%simple-nodes document))
            (length (document-annotations document)))))

(defun %normalize-nodes (nodes)
  "Drop empty text runs; every remaining node is a real element of the
sequence, so a position with offset 0 always has an interior to point into."
  (remove-if (lambda (node)
               (and (typep node 'text-run)
                    (zerop (length (node-text node)))))
             nodes))

(defun make-simple-document (&key nodes annotations)
  "A SIMPLE-DOCUMENT over NODES, with ANNOTATIONS (newest first)."
  (make-instance 'simple-document
                 :nodes (coerce (%normalize-nodes (coerce nodes 'list)) 'vector)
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

(defmethod document-add-annotation ((document simple-document) annotation)
  (push annotation (document-annotations document))
  document)

(defmethod document-clear-annotations ((document simple-document))
  (setf (document-annotations document) '())
  document)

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
the nodes and annotations are in place."
  (incf (document-revision document))
  (dolist (listener (copy-list (%listeners document)) document)
    (funcall listener document)))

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

(defmethod document-insert ((document simple-document) position nodes)
  "Insert NODES before the node at POSITION's index.  The new nodes become one
contiguous run of nodes there, and annotations move as ANNOTATION-MAPPING says:
text inserted inside a span joins it, text inserted at either end stays
outside."
  (let* ((index (check-node-boundary document position))
         (old (%simple-nodes document))
         (new (coerce (%normalize-nodes (coerce nodes 'list)) 'vector))
         (count (length new)))
    (setf (%simple-nodes document)
          (concatenate 'vector (subseq old 0 index) new (subseq old index)))
    (map-document-annotations
     document
     (lambda (annotation)
       (map-annotation-after-insertion annotation position count)))
    (note-document-change document)
    (make-document-position (+ index count) 0)))

(defmethod document-delete ((document simple-document) range)
  "Delete the whole nodes in RANGE, whose endpoints must be boundaries."
  (let* ((start (document-range-start range))
         (end (document-range-end range))
         (start-index (check-node-boundary document start))
         (end-index (check-node-boundary document end)))
    (when (> start-index end-index)
      (error 'document-boundary-error :document document :position start))
    (let ((old (%simple-nodes document)))
      (setf (%simple-nodes document)
            (concatenate 'vector (subseq old 0 start-index) (subseq old end-index)))
      (map-document-annotations
       document
       (lambda (annotation)
         (map-annotation-after-deletion annotation range)))
      (note-document-change document)
      (make-document-position start-index 0))))

(defmethod document-replace ((document simple-document) range nodes)
  "Replace the whole nodes in RANGE with NODES.  Annotations map through the
deletion and then through the insertion, the same order a region replacement in
the buffer applies them."
  (let* ((start (document-range-start range))
         (end (document-range-end range))
         (start-index (check-node-boundary document start))
         (end-index (check-node-boundary document end)))
    (when (> start-index end-index)
      (error 'document-boundary-error :document document :position start))
    (let* ((old (%simple-nodes document))
           (new (coerce (%normalize-nodes (coerce nodes 'list)) 'vector))
           (count (length new)))
      (setf (%simple-nodes document)
            (concatenate 'vector (subseq old 0 start-index) new (subseq old end-index)))
      (map-document-annotations
       document
       (lambda (annotation)
         (map-annotation-after-insertion
          (map-annotation-after-deletion annotation range)
          start count)))
      (note-document-change document)
      (make-document-position (+ start-index count) 0))))
