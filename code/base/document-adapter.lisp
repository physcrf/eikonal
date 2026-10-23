;;; A Cluffer buffer answering the EIKONAL.DOCUMENT protocol (Phase 0 of
;;; documentation/document-model.md).
;;;
;;; The buffer still owns the text.  This file projects it as a node sequence on
;;; demand: each line becomes text runs (one per run of characters) and inline
;;; objects (one per item that is not a character), with a line-break node
;;; between lines.  Decorations become annotations, positions become
;;; (line, column) again through the two conversion functions at the bottom.
;;;
;;; Nothing here copies the text into a second sequence: every call reads the
;;; Cluffer buffer, so an edit made by the existing commands is visible to the
;;; document protocol immediately.  That is the point of the adapter - the
;;; migration must not create a second truth (document-model.md section 1.2).
;;;
;;; The NODE write half of the protocol signals DOCUMENT-IMMUTABLE-ERROR for a
;;; buffer: the buffer's own commands (and the undo/decoration arithmetic beside
;;; them) own every edit, and a second write path would bypass undo and the
;;; decoration adjustments.  Annotations are the other half and they ARE
;;; writable: decorations are the transitional implementation of the annotation
;;; protocol (document-model.md section 2.5), so DOCUMENT-ADD-ANNOTATION and
;;; DOCUMENT-CLEAR-ANNOTATIONS go straight to them.
;;;
;;; Mapping a decoration endpoint needs the node index of its line.  Walking
;;; every preceding line once per endpoint is quadratic in the buffer and was
;;; measurable on a decorated file; %BUFFER-LINE-NODE-STARTS computes the index
;;; of every line in one pass and lets BUFFER-DOCUMENT-POSITION be a lookup
;;; plus one line's items.
(cl:in-package #:eikonal.base)

;;; ---------------------------------------------------------------------------
;;; Projecting lines
;;; ---------------------------------------------------------------------------

(defun %buffer-line-nodes (line)
  "The nodes of one Cluffer LINE: a text run per character run, an
INLINE-OBJECT per item that is not a character.  An empty line has no nodes;
the line breaks are added by BUFFER-DOCUMENT-NODES."
  (let ((nodes '())
        (run '()))
    (labels ((flush-run ()
               (when run
                 (push (doc:make-text-run (coerce (nreverse run) 'string)) nodes)
                 (setf run '()))))
      (loop for item across (eikonal.cluffer:items line)
            do (if (characterp item)
                   (push item run)
                   (progn
                     (flush-run)
                     (push (doc:make-inline-object item) nodes))))
      (flush-run))
    (nreverse nodes)))

(defun %buffer-line-node-count (line)
  "How many nodes one Cluffer line contributes: one text run per character run
and one inline object per item that is not a character.  This counts without
building the nodes, which is what keeps %BUFFER-LINE-NODE-STARTS cheap."
  (let ((count 0)
        (in-run nil))
    (loop for item across (eikonal.cluffer:items line)
          do (cond ((characterp item)
                    (unless in-run
                      (incf count)
                      (setf in-run t)))
                   (t
                    (incf count)
                    (setf in-run nil))))
    count))

(defun %buffer-line-node-starts (buffer)
  "A vector of LINE-COUNT + 1 node indices: element L is the node index of
line L's first node, and the last element is the document's total node count.

A line contributes its content nodes plus one line-break node, except that the
last line has no break after it.  Positions are gaps, so the end of line L is
the index of its line break and the start of line L+1 is one past it."
  (let* ((text (eikonal.cluffer:buffer (edit:point buffer)))
         (line-count (eikonal.cluffer:line-count text))
         (starts (make-array (1+ line-count)))
         (node-index 0))
    (loop for number from 0 below line-count
          for line = (eikonal.cluffer:find-line text number)
          do (setf (aref starts number) node-index)
             (incf node-index (1+ (%buffer-line-node-count line))))
    (setf (aref starts line-count) (1- node-index))
    starts))

(defun %buffer-line-node-columns (nodes)
  "The item column each of NODES starts at, in order.  A text run advances the
column by its length; every other node takes exactly one item."
  (let ((column 0))
    (loop for node in nodes
          collect (prog1 column
                    (incf column
                          (if (typep node 'doc:text-run)
                              (length (doc:node-text node))
                              1))))))

(defun buffer-document-nodes (buffer)
  "Every node of BUFFER, in order: each line's nodes, with a LINE-BREAK node
between one line and the next.  The projection is rebuilt on every call and
never cached, so it cannot go stale."
  (let ((text (eikonal.cluffer:buffer (edit:point buffer)))
        (nodes '()))
    (loop for line-number from 0 below (eikonal.cluffer:line-count text)
          for line = (eikonal.cluffer:find-line text line-number)
          do (when (plusp line-number)
               (push (doc:make-line-break) nodes))
             (dolist (node (%buffer-line-nodes line))
               (push node nodes)))
    (nreverse nodes)))

;;; ---------------------------------------------------------------------------
;;; The read half of the document protocol
;;; ---------------------------------------------------------------------------

(defmethod doc:document-node-count ((buffer standard-buffer))
  (let ((starts (%buffer-line-node-starts buffer)))
    (aref starts (1- (length starts)))))

(defmethod doc:document-node-at ((buffer standard-buffer) index)
  (let ((nodes (buffer-document-nodes buffer)))
    (unless (<= 0 index (1- (length nodes)))
      (error 'doc:document-boundary-error
             :document buffer
             :position (doc:make-document-position index 0)))
    (nth index nodes)))

(defmethod doc:document-nodes ((buffer standard-buffer) &key start end)
  (let ((nodes (buffer-document-nodes buffer)))
    (subseq nodes (or start 0) (or end (length nodes)))))

(defmethod doc:document-revision ((buffer standard-buffer))
  ;; The buffer's generation only moves for controlled whole-buffer writers;
  ;; ordinary edits are noticed by the analyzer's per-line timestamps.  Until
  ;; Phase 1 gives the buffer a real revision, this is the closest honest
  ;; answer, and no cache in this phase relies on it.
  (buffer-change-generation buffer))

(defmethod doc:document-annotations ((buffer standard-buffer))
  "The buffer's decorations as annotations, newest first, the way the buffer
stores them.  A decoration endpoint at the end of a line maps to the gap before
that line's line break, which is the same gap the document protocol uses."
  (let ((starts (%buffer-line-node-starts buffer)))
    (loop for decoration in (buffer-decorations buffer)
          for start = (%buffer-document-position
                       buffer
                       (decoration-start-line decoration)
                       (decoration-start-column decoration)
                       starts)
          for end = (%buffer-document-position
                     buffer
                     (decoration-end-line decoration)
                     (decoration-end-column decoration)
                     starts)
          when (doc:position< start end)
            collect (doc:make-annotation start end
                                         (decoration-attributes decoration)))))

(defmethod doc:document-add-annotation ((buffer standard-buffer) annotation)
  "Add ANNOTATION to BUFFER by writing the decoration for its span.

This is the annotation half of the protocol, and unlike the node half it is
writable: decorations are already the buffer's own representation of annotations
(see DECORATIONS.LISP), and every consumer of the buffer sees them.  The
annotation's document positions are translated to (line, column); a position that
is not a gap inside BUFFER is a DOCUMENT-BOUNDARY-ERROR."
  (multiple-value-bind (start-line start-column)
      (document-position-buffer-location buffer (doc:annotation-start annotation))
    (multiple-value-bind (end-line end-column)
        (document-position-buffer-location buffer (doc:annotation-end annotation))
      (unless (or (< start-line end-line)
                  (and (= start-line end-line) (< start-column end-column)))
        (error 'doc:document-boundary-error
               :document buffer
               :position (doc:annotation-start annotation)))
      (add-decoration buffer start-line start-column end-line end-column
                      (doc:annotation-attributes annotation))
      buffer)))

(defmethod doc:document-clear-annotations ((buffer standard-buffer))
  "Remove every annotation of BUFFER; decorations are where they are stored."
  (clear-decorations buffer))

;;; ---------------------------------------------------------------------------
;;; Positions: (line, column) <-> document position
;;; ---------------------------------------------------------------------------

(defun %buffer-document-position (buffer line-number column starts)
  "BUFFER-DOCUMENT-POSITION with the line start table already computed."
  (let* ((text (eikonal.cluffer:buffer (edit:point buffer)))
         (line-count (1- (length starts)))
         (line-number (max 0 (min line-number (1- line-count))))
         (line (eikonal.cluffer:find-line text line-number))
         (items (eikonal.cluffer:items line))
         (column (max 0 (min column (length items))))
         (line-start (aref starts line-number))
         (nodes (%buffer-line-nodes line)))
    (if (= column (length items))
        (doc:make-document-position (+ line-start (length nodes)) 0)
        (or (loop for node in nodes
                  for node-column in (%buffer-line-node-columns nodes)
                  for relative from 0
                  do (let ((offset (- column node-column)))
                       (cond ((and (typep node 'doc:text-run)
                                   (<= 0 offset)
                                   (< offset (length (doc:node-text node))))
                              (return (doc:make-document-position
                                       (+ line-start relative) offset)))
                             ((and (typep node 'doc:inline-object)
                                   (zerop offset))
                              (return (doc:make-document-position
                                       (+ line-start relative) 0))))))
            ;; The loop only falls through when the line has nodes but the
            ;; column somehow matched none of them; the end of the line is the
            ;; honest answer and the one the caller would compute from
            ;; COLUMN = length.
            (doc:make-document-position (+ line-start (length nodes)) 0)))))

(defun buffer-document-position (buffer line-number column)
  "The document position of (LINE-NUMBER, COLUMN) in BUFFER.

COLUMN counts Cluffer items, so an inline object counts as one column, exactly
as the cursor moves over it as one item.  The gap at the end of a line is the
position of that line's terminating line break (or the end of the last line's
content), never an offset equal to a text run's length: that spelling would
make the same gap have two positions."
  (%buffer-document-position buffer line-number column
                             (%buffer-line-node-starts buffer)))

(defun document-position-buffer-location (buffer position)
  "Where POSITION is in BUFFER, as (values line column).

A position on a line's terminating line break is the end of that line; a
position past it is the start of the next line.  The two are different gaps and
this function keeps them apart."
  (let* ((starts (%buffer-line-node-starts buffer))
         (line-count (1- (length starts)))
         (target (doc:document-position-index position))
         (offset (doc:document-position-offset position)))
    (unless (<= 0 target (aref starts line-count))
      (error 'doc:document-boundary-error :document buffer :position position))
    (let ((line-number
            (loop for number from 0 below line-count
                  when (< target (aref starts (1+ number)))
                    return number
                  finally (return (1- line-count)))))
      (let* ((line (eikonal.cluffer:find-line
                    (eikonal.cluffer:buffer (edit:point buffer)) line-number))
             (items (eikonal.cluffer:items line))
             (line-start (aref starts line-number))
             (relative (- target line-start))
             (nodes (%buffer-line-nodes line))
             (count (length nodes)))
        (cond ((< relative count)
               (let ((node (nth relative nodes))
                     (columns (%buffer-line-node-columns nodes)))
                 (unless (or (and (typep node 'doc:text-run)
                                  (< offset (length (doc:node-text node))))
                             (and (not (typep node 'doc:text-run))
                                  (zerop offset)))
                   (error 'doc:document-boundary-error
                          :document buffer :position position))
                 (values line-number
                         (+ (nth relative columns)
                            (if (typep node 'doc:text-run) offset 0)))))
              (t
               ;; RELATIVE = COUNT: the gap before this line's terminating line
               ;; break (or the end of the last line).
               (unless (and (= relative count) (zerop offset))
                 (error 'doc:document-boundary-error
                        :document buffer :position position))
               (values line-number (length items))))))))

;;; ---------------------------------------------------------------------------
;;; Ranges and fragments
;;; ---------------------------------------------------------------------------

(defun buffer-document-range (buffer start-line start-column end-line end-column)
  "The document range between two buffer locations."
  (let ((starts (%buffer-line-node-starts buffer)))
    (doc:make-document-range
     (%buffer-document-position buffer start-line start-column starts)
     (%buffer-document-position buffer end-line end-column starts))))

(defun buffer-fragment (buffer start-line start-column end-line end-column)
  "A document fragment of BUFFER between two buffer locations: the nodes
(themselves plus line breaks between them), the annotations clipped to the
range, and the plain-text projection.  This is what a kill will store once the
kill ring moves to fragments."
  (doc:document-fragment
   buffer
   (buffer-document-range buffer start-line start-column end-line end-column)))
