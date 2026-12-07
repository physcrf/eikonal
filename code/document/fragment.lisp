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
                 ;; DP1.1: OFFSET may equal the run's length — that is the gap
                 ;; after its last character (an annotation's end naturally lands
                 ;; there).  SLICE-NODES turns that into the empty slice and drops
                 ;; it, i.e. "the run is included whole".
                 (unless (<= offset (length (node-text node)))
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

(defun %empty-text-run-p (node)
  "True for a text run that a slice cut down to nothing; other nodes are kept."
  (and (typep node 'text-run) (zerop (length (node-text node)))))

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
                   for slice = (%slice-node node
                                            (if (= index start-index) start-offset 0)
                                            :end)
                   unless (%empty-text-run-p slice)
                     do (push slice result))
             (when (plusp end-offset)
               (let ((slice (%slice-node (first rest)
                                         (if (= end-index start-index) start-offset 0)
                                         end-offset)))
                 (unless (%empty-text-run-p slice)
                   (push slice result))))
             (nreverse result))))))

;;; ---------------------------------------------------------------------------
;;; Producing a fragment from a document
;;; ---------------------------------------------------------------------------

(defun %relative-position (position origin)
  "POSITION expressed relative to the fragment that starts at ORIGIN.

Both positions may be nested (DP1.1): only the component at ORIGIN's depth is
subtracted, so a fragment taken from inside a block still answers root-relative
positions (the fragment's node sequence is its own root).  Positions that do not
share ORIGIN's parent container cannot be rebased and signal a boundary error."
  (let* ((path (document-position-path position))
         (origin-path (document-position-path origin))
         (depth (length origin-path)))
    (unless (and (>= (length path) depth)
                 (equalp (subseq path 0 (1- depth))
                         (subseq origin-path 0 (1- depth))))
      (error 'document-boundary-error :position position))
    (let* ((index (aref path (1- depth)))
           (origin-index (aref origin-path (1- depth)))
           (offset (document-position-offset position))
           (origin-offset (document-position-offset origin)))
      (make-document-position
       (- index origin-index)
       (if (= index origin-index)
           (- offset origin-offset)
           offset)))))

(defun %localize-position (position origin-path)
  "POSITION with ORIGIN-PATH (a block path) peeled off; ORIGIN-PATH NIL = root.

A nested position must have exactly one component below ORIGIN-PATH; the result
is a root-style position inside that parent's children, which is the coordinate
system a fragment uses."
  (if (or (null origin-path) (zerop (length origin-path)))
      position
      (let ((path (document-position-path position)))
        (unless (and (= (length path) (1+ (length origin-path)))
                     (equalp (subseq path 0 (length origin-path)) origin-path))
          (error 'document-boundary-error :position position))
        (make-document-position (aref path (length origin-path))
                                (document-position-offset position)))))

(defun %fragment-container (document start end)
  "The node sequence a fragment of [START, END) lives in, and its path.

Root ranges are fragments of the document's nodes (ORIGIN-PATH NIL).  A range
inside one block is a fragment of that block's children (ORIGIN-PATH is the
block path): that is what lets a selection inside a table cell be copied.  A
range whose endpoints sit in different parents is not a fragment — it would have
to straddle blocks — and signals a boundary error."
  (let* ((start-path (document-position-path start))
         (end-path (document-position-path end)))
    (cond
      ((and (= (length start-path) 1) (= (length end-path) 1))
       (values (coerce (document-nodes document) 'list) nil))
      ((and (> (length start-path) 1)
            (> (length end-path) 1)
            (equalp (subseq start-path 0 (1- (length start-path)))
                    (subseq end-path 0 (1- (length end-path)))))
       (let* ((parent-path (subseq start-path 0 (1- (length start-path))))
              (parent (document-node-at-path document parent-path)))
         (unless (and parent (eq (node-kind parent) :block))
           (error 'document-boundary-error :position start))
         (values (coerce (node-children parent) 'list) parent-path)))
      (t
       (error 'document-boundary-error :position start)))))

(defun %localize-annotation (annotation origin-path)
  "ANNOTATION with both endpoints expressed inside ORIGIN-PATH's children."
  (if (or (null origin-path) (zerop (length origin-path)))
      annotation
      (make-annotation
       (%localize-position (annotation-start annotation) origin-path)
       (%localize-position (annotation-end annotation) origin-path)
       (annotation-attributes annotation))))

(defun %relative-annotation (annotation origin)
  "ANNOTATION rebased so that ORIGIN becomes index 0, offset 0."
  (make-annotation (%relative-position (annotation-start annotation) origin)
                   (%relative-position (annotation-end annotation) origin)
                   (annotation-attributes annotation)))

(defun %fragment-of (nodes start end annotations &key origin-path)
  "A fragment of NODES between START and END, with ANNOTATIONS clipped to it.

START/END are in DOCUMENT coordinates; NODES are the sequence ORIGIN-PATH
addresses (root when NIL).  Clipping happens in document coordinates, then the
kept endpoints are localized into the fragment's container and rebased, so the
fragment's own annotations stay root-relative."
  (let* ((document-range (make-document-range start end))
         (local-start (%localize-position start origin-path))
         (local-end (%localize-position end origin-path))
         ;; A fragment's annotations are positions in its own node sequence, so an
         ;; annotation may only cross a boundary the fragment's nodes expose.  An
         ;; annotation inside a block that is itself one fragment node cannot be
         ;; represented (the block is a single node): drop it instead of writing a
         ;; block-offset position that no document accepts.
         (carried-p (lambda (annotation)
                      (= (length (document-position-path
                                  (annotation-start annotation)))
                         (if origin-path
                             (1+ (length origin-path))
                             1)))))
    (make-document-fragment
     :nodes (slice-nodes nodes local-start local-end)
     :annotations (loop for annotation in annotations
                        for trimmed = (trim-annotation annotation document-range)
                        when (and trimmed (funcall carried-p trimmed))
                          collect (%relative-annotation
                                   (%localize-annotation trimmed origin-path)
                                   local-start)))))

(defmethod document-fragment ((document t) &optional range)
  "The fragment of DOCUMENT over RANGE, or the whole document when RANGE is NIL.

Only the read half of the protocol is needed: the default method asks
DOCUMENT-NODES and DOCUMENT-ANNOTATIONS and does the clipping itself.  A
buffer answers both directly: its nodes are the document, and its decorations
project onto annotations."
  (let* ((start (if range
                    (document-range-start range)
                    (make-document-position 0 0)))
         (end (if range
                  (document-range-end range)
                  (make-document-position (document-node-count document) 0))))
    (multiple-value-bind (nodes origin-path) (%fragment-container document start end)
      (%fragment-of nodes start end (document-annotations document)
                    :origin-path origin-path))))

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
