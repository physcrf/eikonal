;;; Fragments: an immutable snapshot of consecutive nodes plus the annotations
;;; that belong to them.
;;;
;;; The kill ring stores these (documentation/document-model.md section 3), and
;;; so do copy/paste and drag and drop: a fragment is the unit of "a piece of
;;; this document" that can survive an edit to the document it came from,
;;; because the nodes are values, not references to positions.
;;;
;;; Fragment positions are relative to the fragment: index 0, offset 0 is its
;;; first node.  An annotation copied out of a document is clipped to the
;;; fragment and rebased, so a fragment can be inserted anywhere without
;;; carrying coordinates from where it came.
;;;
;;; A text run inside a fragment is always non-empty.  The protocol documents
;;; positions as gaps inside runs, and a run with no characters has no inside,
;;; so keeping empty runs out of sequences keeps "offset < length" true for
;;; every position.
(cl:in-package #:eikonal.document)

;;; Fragments may also carry ORIGINS: where a kill came from.  The document layer
;;; treats them as opaque values (it never looks inside), so the editor can attach
;;; buffer/mode/position records while a library or an audit can leave them empty.
;;; See KILL-RING.LISP for the concrete origin record.

(defstruct (document-fragment
             (:constructor %make-document-fragment
                 (nodes annotations plain-text origins)))
  (nodes '() :type list :read-only t)
  (annotations '() :type list :read-only t)
  (plain-text "" :type string :read-only t)
  (origins '() :type list :read-only t))

(defmethod print-object ((fragment document-fragment) stream)
  (print-unreadable-object (fragment stream :type t)
    (format stream "~d node~:p, ~d annotation~:p, ~d character~:p~@[, ~d origin~:p~]"
            (length (document-fragment-nodes fragment))
            (length (document-fragment-annotations fragment))
            (length (document-fragment-plain-text fragment))
            (length (document-fragment-origins fragment)))))

(defun make-document-fragment (&key nodes annotations origins)
  "A fragment of NODES with ANNOTATIONS already relative to it, newest first.
ORIGINS are opaque provenance records, also in fragment order.  The plain-text
projection is computed here so that every fragment has one."
  (let ((nodes (coerce nodes 'list)))
    (declare (type list nodes))
    (%make-document-fragment
     nodes
     (coerce annotations 'list)
     (with-output-to-string (stream)
       (dolist (node nodes)
         (write-string (node-plain-text node) stream)))
     (coerce origins 'list))))

(defun fragment-with-origins (fragment origins)
  "A copy of FRAGMENT carrying ORIGINS (in fragment order)."
  (make-document-fragment
   :nodes (document-fragment-nodes fragment)
   :annotations (document-fragment-annotations fragment)
   :origins origins))

(defun fragment-node-count (fragment)
  "How many nodes FRAGMENT holds."
  (length (document-fragment-nodes fragment)))

(defun fragment-character-count (fragment)
  "How many characters FRAGMENT's plain-text projection has."
  (length (document-fragment-plain-text fragment)))

(defun fragment-empty-p (fragment)
  "True when FRAGMENT holds no nodes at all."
  (null (document-fragment-nodes fragment)))

;;; ---------------------------------------------------------------------------
;;; Slicing
;;; ---------------------------------------------------------------------------

(defun check-slice-position (nodes position)
  "Signal a boundary error unless POSITION is a valid gap in NODES."
  (let* ((index (document-position-index position))
         (offset (document-position-offset position))
         (count (length nodes)))
    (unless (<= 0 index count)
      (error 'document-boundary-error :position position))
    (cond ((= index count)
           (unless (zerop offset)
             (error 'document-boundary-error :position position)))
          (t
           (let ((node (nth index nodes)))
             (if (typep node 'text-run)
                 (unless (< offset (length (node-text node)))
                   (error 'document-boundary-error :position position))
                 (unless (zerop offset)
                   (error 'document-boundary-error :position position))))))))

(defun %slice-node (node from to)
  "The part of NODE between the offsets FROM and TO (:end means to the end).
Only a text run has an interior, so a non-text node comes back whole or not at
all; the caller has already validated the offset."
  (etypecase node
    (text-run
     (let ((text (node-text node)))
       (make-text-run (subseq text from (if (eq to :end) (length text) to))
                      :attributes (node-attributes node))))
    (node
     (when (and (zerop from) (eq to :end))
       node))))

(defun slice-nodes (nodes start end)
  "The nodes of NODES from START to END (two document positions), with the
first and last text runs trimmed to the offsets.

START and END are gaps in the same sequence, so END's offset is either 0 (the
boundary is before node END-INDEX) or a positive offset inside that text run.
The result is a new list; text runs are copied, other nodes are shared because
they are immutable."
  (let* ((start-index (document-position-index start))
         (end-index (document-position-index end))
         (start-offset (document-position-offset start))
         (end-offset (document-position-offset end)))
    (unless (position<= start end)
      (error 'document-boundary-error :position start))
    (check-slice-position nodes start)
    (check-slice-position nodes end)
    (cond ((position= start end) '())
          (t
           (let ((result '())
                 (rest (nthcdr start-index nodes)))
             ;; Walk the list once: `(nth index nodes)' inside this loop is O(n) per
             ;; node and made a whole-document fragment O(n²) — 19s for a 5MB text
             ;; file (DOCUMENT-FRAGMENT is what NOTE-BUFFER-SAVED calls on open).
             (loop for index from start-index below end-index
                   for node = (pop rest)
                   do (push (%slice-node node
                                         (if (= index start-index) start-offset 0)
                                         :end)
                            result))
             (when (plusp end-offset)
               (push (%slice-node (first rest)
                                  (if (= end-index start-index) start-offset 0)
                                  end-offset)
                     result))
             (nreverse result))))))

;;; ---------------------------------------------------------------------------
;;; Producing a fragment from a document
;;; ---------------------------------------------------------------------------

(defun %relative-position (position origin)
  "POSITION expressed relative to the fragment that starts at ORIGIN."
  (let ((index (document-position-index position))
        (origin-index (document-position-index origin)))
    (make-document-position
     (- index origin-index)
     (if (= index origin-index)
         (- (document-position-offset position)
            (document-position-offset origin))
         (document-position-offset position)))))

(defun %relative-annotation (annotation origin)
  "ANNOTATION rebased so that ORIGIN becomes index 0, offset 0."
  (make-annotation (%relative-position (annotation-start annotation) origin)
                   (%relative-position (annotation-end annotation) origin)
                   (annotation-attributes annotation)))

(defun %fragment-of (nodes start end annotations)
  "A fragment of NODES between START and END, with ANNOTATIONS clipped to it."
  (let ((range (make-document-range start end)))
    (make-document-fragment
     :nodes (slice-nodes nodes start end)
     :annotations (loop for annotation in annotations
                        for trimmed = (trim-annotation annotation range)
                        when trimmed
                          collect (%relative-annotation trimmed start)))))

(defmethod document-fragment ((document t) &optional range)
  "The fragment of DOCUMENT over RANGE, or the whole document when RANGE is NIL.

Only the read half of the protocol is needed: the default method asks
DOCUMENT-NODES and DOCUMENT-ANNOTATIONS and does the clipping itself.  A
buffer answers both directly: its nodes are the document, and its decorations
project onto annotations."
  (let* ((nodes (document-nodes document))
         (start (if range
                    (document-range-start range)
                    (make-document-position 0 0)))
         (end (if range
                  (document-range-end range)
                  (make-document-position (length nodes) 0))))
    (%fragment-of nodes start end (document-annotations document))))

;;; ---------------------------------------------------------------------------
;;; Combining fragments
;;; ---------------------------------------------------------------------------

(defun %shift-annotation (annotation node-count)
  "ANNOTATION moved forward by NODE-COUNT nodes."
  (make-annotation
   (make-document-position (+ (document-position-index (annotation-start annotation))
                              node-count)
                           (document-position-offset (annotation-start annotation)))
   (make-document-position (+ (document-position-index (annotation-end annotation))
                              node-count)
                           (document-position-offset (annotation-end annotation)))
   (annotation-attributes annotation)))

(defun fragment-concatenate (before after)
  "A fragment holding BEFORE followed by AFTER.

Consecutive kills use this: the result's annotations stay newest first, so
AFTER's come before BEFORE's.  ORIGINS stay in fragment order, so AFTER's follow
BEFORE's.  Nothing here deduplicates or merges spans; a caller that wants to
merge adjacent equal annotations has to do it itself."
  (let ((shift (fragment-node-count before)))
    (make-document-fragment
     :nodes (append (document-fragment-nodes before)
                    (document-fragment-nodes after))
     :annotations (append (mapcar (lambda (annotation)
                                    (%shift-annotation annotation shift))
                                  (document-fragment-annotations after))
                          (document-fragment-annotations before))
     :origins (append (document-fragment-origins before)
                      (document-fragment-origins after)))))
