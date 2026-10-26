;;; A Cluffer buffer answering the EIKONAL.DOCUMENT protocol (see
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
;;; The write half is implemented at the bottom of this file: DOCUMENT-INSERT /
;;; -DELETE / -REPLACE turn nodes into cluffer items and go through the same
;;; primitives the editing commands use, so the analyzer, undo wrappers and
;;; decoration arithmetic all see an ordinary edit.  Annotations are writable
;;; too: decorations are the transitional implementation of the annotation
;;; protocol (document-model.md section 2.6), so DOCUMENT-ADD-ANNOTATION and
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
;;; Nodes as buffer items (shared with FRAGMENT-BUFFER.LISP)
;;; ---------------------------------------------------------------------------

(defun %node-sequence-items (nodes)
  "The cluffer items NODES become: characters of text runs, #\Newline for a
line break, the object itself for an inline object.  The order is the sequence's
order."
  (let ((items '()))
    (dolist (node nodes (nreverse items))
      (case (doc:node-kind node)
        (:text
         (loop for character across (doc:node-text node)
               do (push character items)))
        (:line-break
         (push #\Newline items))
        (:inline-object
         (push (doc:node-object node) items))
        (t
         (error "缓冲区装不下 ~s 节点（~s）。"
                (doc:node-kind node) (type-of node)))))))

(defun %node-sequence-shape-text (nodes)
  "One character per item of NODES, newlines kept as newlines.

ADJUST-DECORATIONS-FOR-STRING-INSERTION counts characters and newlines; a buffer
column counts items.  For text they are the same, and one ordinary character per
inline object makes them the same for objects too."
  (with-output-to-string (stream)
    (dolist (node nodes)
      (case (doc:node-kind node)
        (:text (write-string (doc:node-text node) stream))
        (:line-break (write-char #\Newline stream))
        (:inline-object (write-char #\Space stream))
        (t (error "缓冲区装不下 ~s 节点（~s）。"
                  (doc:node-kind node) (type-of node)))))))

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
  ;; Every content edit bumps this (see BUFFER.LISP / UNDO.LISP); unlike
  ;; BUFFER-CHANGE-GENERATION it moves on ordinary typing too, so views that
  ;; follow a buffer can ask "did it change?" cheaply.
  (buffer-document-revision buffer))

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

(defun buffer-fragment (buffer start-line start-column end-line end-column
                        &key origin)
  "A document fragment of BUFFER between two buffer locations: the nodes
(themselves plus line breaks between them), the annotations clipped to the
range, and the plain-text projection.  ORIGIN, when given, is attached as the
fragment's provenance (a KILL-RING-ORIGIN; see KILL-RING.LISP)."
  (let ((fragment
          (doc:document-fragment
           buffer
           (buffer-document-range buffer start-line start-column
                                   end-line end-column))))
    (if origin
        (doc:fragment-with-origins fragment (list origin))
        fragment)))

;;; ---------------------------------------------------------------------------
;;; The write half: editing a buffer through the document protocol
;;;
;;; A node sequence is turned into cluffer items and inserted through the same
;;; primitives the editing commands use, so the analyzer, the undo wrappers and
;;; the decoration arithmetic all see an ordinary edit.  Buffer positions are
;;; whole-node boundaries here as well: a text run is edited by inserting a new
;;; run at a gap, never by addressing the inside of an existing one (the
;;; protocol's positions are gaps, and DOCUMENT-POSITION-BUFFER-LOCATION already
;;; turns them into (line, column)).
;;;
;;; Edits are grouped by the command loop's transaction (or by an explicit
;;; WITH-DOCUMENT-TRANSACTION); the methods below record the inverse edits and
;;; replay them for DOCUMENT-UNDO / -REDO, while Cluffer's own history remains
;;; the fallback for direct edits outside a command.
;;; ---------------------------------------------------------------------------

(defun %normalize-buffer-document-nodes (nodes)
  "Drop empty text runs, like MAKE-SIMPLE-DOCUMENT does: a run with no
characters has no gap inside it."
  (remove-if (lambda (node)
               (and (typep node 'doc:text-run)
                    (zerop (length (doc:node-text node)))))
             (coerce nodes 'list)))

(defstruct (buffer-document-edit
             (:constructor make-buffer-document-edit
                 (&key kind start-line start-column end-line end-column
                       removed-end-line removed-end-column nodes removed)))
  "One document edit on a buffer, described by buffer (line, column) locations.

The range is the buffer region the edit changed: for :insert/:replace it runs
from the old point to where the cursor ended, so undo can delete exactly the
inserted items even when the text merged into a run or sat at a line end (a
document position would canonicalize both ends to the same gap there).  REMOVED
holds the nodes a delete/replace took out.  Used only by explicit
WITH-DOCUMENT-TRANSACTION; normal edits go straight to the listeners."
  (kind :insert)
  (start-line 0 :type (integer 0 *))
  (start-column 0 :type (integer 0 *))
  (end-line 0 :type (integer 0 *))
  (end-column 0 :type (integer 0 *))
  ;; Where the text a delete/replace REMOVED ended (before the new nodes went in).
  (removed-end-line 0 :type (integer 0 *))
  (removed-end-column 0 :type (integer 0 *))
  (nodes '())
  (removed '()))

(defvar *document-undo-operation* nil
  "Bound while DOCUMENT-UNDO/REDO applies inverse edits: don't clear redo.")

(defun notify-buffer-document-change (buffer)
  (dolist (listener (buffer-document-listeners buffer))
    (funcall listener buffer)))

(defun %note-buffer-edit (buffer edit)
  "Record EDIT in an open transaction, else tell the listeners right away.

A direct edit outside a command transaction ends any open typing group: a later
command must not merge into an entry an unrelated edit happened after.
"
  (let ((transaction (doc:current-document-transaction buffer)))
    (if transaction
        (doc:document-note-edit buffer edit)
        (progn
          (setf (buffer-document-undo-open-p buffer) nil)
          (notify-buffer-document-change buffer)))))

(defun %note-new-document-edit (buffer)
  (unless *document-undo-operation*
    (setf (buffer-document-redo-stack buffer) '())))

(defun insert-nodes-at-cursor (buffer cursor nodes &key (record t))
  "Insert NODES at CURSOR's position, move decorations, answer the position after.

The node -> item conversion, read-only check and decoration arithmetic are the
same as DOCUMENT-INSERT; this entry point exists for callers that already have a
cursor (the `.eik`/object insertion path and INSERT-CHARACTERS) instead of a
document position.  CURSOR ends up after the inserted nodes.
"
  (check-buffer-writable buffer)
  (%note-new-document-edit buffer)
  (let* ((nodes (%normalize-buffer-document-nodes nodes))
         (items (%node-sequence-items nodes))
         (shape (%node-sequence-shape-text nodes))
         (line (eikonal.cluffer:line-number cursor))
         (column (eikonal.cluffer:cursor-position cursor)))
    (if (null items)
        (values (buffer-document-position buffer line column) line column)
        (progn
          (edit:insert-items cursor items)
          (adjust-decorations-for-string-insertion buffer line column shape)
          (let ((after-line (eikonal.cluffer:line-number cursor))
                (after-column (eikonal.cluffer:cursor-position cursor)))
            ;; 原始编辑已经在 CLUFFER 的四个原始操作上记进事务，这里不再记节点
            ;; 级编辑；命令事务提交时统一通知。直接编辑（没有事务）才当场通知。
            (when (and record
                       (null (doc:current-document-transaction buffer)))
              (setf (buffer-document-undo-open-p buffer) nil)
              (notify-buffer-document-change buffer))
            (values (buffer-document-position buffer after-line after-column)
                    after-line after-column))))))

(defun %insert-nodes-at-locations (buffer line column nodes &key (record t))
  (check-buffer-writable buffer)
  (let ((cursor (edit:clone-cursor (edit:point buffer))))
    (edit:move-cursor-to-line cursor line column)
    (insert-nodes-at-cursor buffer cursor nodes :record record)))

(defun %buffer-insert-at-position (buffer position nodes &key (record t))
  (multiple-value-bind (line column)
      (document-position-buffer-location buffer position)
    (%insert-nodes-at-locations buffer line column nodes :record record)))

(defmethod doc:document-insert ((buffer standard-buffer) position nodes)
  "Insert NODES at POSITION in BUFFER.

Text runs become characters, line breaks split lines, inline objects become one
item each; the buffer's decorations move as they do for typed text or a paste.
Answers the position after the inserted nodes."
  (%buffer-insert-at-position buffer position nodes))

(defun %delete-buffer-locations (buffer start-line start-column
                                         end-line end-column)
  (check-buffer-writable buffer)
  (%note-new-document-edit buffer)
  (if (and (= start-line end-line) (= start-column end-column))
      (buffer-document-position buffer start-line start-column)
      (let ((start-cursor (edit:clone-cursor (edit:point buffer)))
            (end-cursor (edit:clone-cursor (edit:point buffer))))
        (edit:move-cursor-to-line start-cursor start-line start-column)
        (edit:move-cursor-to-line end-cursor end-line end-column)
        (edit:delete start-cursor end-cursor :forward)
        (adjust-decorations-for-region-deletion
         buffer start-line start-column end-line end-column)
        (buffer-document-position
         buffer
         (eikonal.cluffer:line-number start-cursor)
         (eikonal.cluffer:cursor-position start-cursor)))))

(defun %delete-buffer-range (buffer range)
  (let* ((start (doc:document-range-start range))
         (end (doc:document-range-end range)))
    (unless (doc:position<= start end)
      (error 'doc:document-boundary-error :document buffer :position start))
    (multiple-value-bind (start-line start-column)
        (document-position-buffer-location buffer start)
      (multiple-value-bind (end-line end-column)
          (document-position-buffer-location buffer end)
        (%delete-buffer-locations buffer start-line start-column
                                  end-line end-column)))))

(defmethod doc:document-delete ((buffer standard-buffer) range)
  "Delete the whole nodes in RANGE, whose endpoints must be boundaries.
Answers the position where they were."
  (check-buffer-writable buffer)
  (let ((transaction (doc:current-document-transaction buffer)))
    (if (null transaction)
        (prog1 (%delete-buffer-range buffer range)
          (setf (buffer-document-undo-open-p buffer) nil)
          (notify-buffer-document-change buffer))
        (let ((start (doc:document-range-start range))
              (end (doc:document-range-end range)))
          (multiple-value-bind (start-line start-column)
              (document-position-buffer-location buffer start)
            (multiple-value-bind (end-line end-column)
                (document-position-buffer-location buffer end)
              (declare (ignore start-line start-column end-line end-column))
              (%delete-buffer-range buffer range)))))))

(defmethod doc:document-replace ((buffer standard-buffer) range nodes)
  "Replace the whole nodes in RANGE with NODES.  Answers the position after the
inserted nodes."
  (check-buffer-writable buffer)
  (let* ((start (doc:document-range-start range))
         (end (doc:document-range-end range))
         (nodes (%normalize-buffer-document-nodes nodes)))
    (unless (doc:position<= start end)
      (error 'doc:document-boundary-error :document buffer :position start))
    ;; Validate that every node can become an item BEFORE deleting anything.
    (%node-sequence-items nodes)
    (%node-sequence-shape-text nodes)
    (let ((transaction (doc:current-document-transaction buffer)))
      (if (null transaction)
          (prog1
              (let ((after (%delete-buffer-range buffer range)))
                (%buffer-insert-at-position buffer after nodes :record nil))
            (setf (buffer-document-undo-open-p buffer) nil)
            (notify-buffer-document-change buffer))
          (let ((delete-after (%delete-buffer-range buffer range)))
            (%buffer-insert-at-position buffer delete-after nodes
                                        :record nil))))))

;;; ---------------------------------------------------------------------------
;;; Listeners, explicit transactions and snapshots
;;; ---------------------------------------------------------------------------

(defmethod doc:document-add-change-listener ((buffer standard-buffer) function)
  (pushnew function (buffer-document-listeners buffer) :test #'eq)
  function)

(defmethod doc:document-remove-change-listener ((buffer standard-buffer) function)
  (setf (buffer-document-listeners buffer)
        (remove function (buffer-document-listeners buffer) :test #'eq))
  function)

(defmethod doc:document-change-state ((buffer standard-buffer))
  (decorations buffer))

(defmethod (setf doc:document-change-state) (state (buffer standard-buffer))
  (setf (decorations buffer) state))

(defun apply-primitive-edit-backward (buffer edit)
  "Undo one primitive edit (the inverse direction recorded in PRIMITIVE-EDIT)."
  (let ((*undo-recording* nil)
        (*document-command-context-p* nil))
    (ecase (primitive-edit-kind edit)
      (:insert
       (eikonal.cluffer:delete-item-at-position
        (eikonal.cluffer:find-line buffer (primitive-edit-line edit))
        (primitive-edit-position edit)))
      (:delete
       (eikonal.cluffer:insert-item-at-position
        (eikonal.cluffer:find-line buffer (primitive-edit-line edit))
        (primitive-edit-item edit)
        (primitive-edit-position edit)))
      (:split
       (eikonal.cluffer:join-line
        (eikonal.cluffer:find-line buffer (primitive-edit-line edit))))
      (:join
       (eikonal.cluffer:split-line-at-position
        (eikonal.cluffer:find-line buffer (primitive-edit-line edit))
        (primitive-edit-position edit))))))

(defun apply-primitive-edit-forward (buffer edit)
  "Redo one primitive edit (the forward direction recorded in PRIMITIVE-EDIT)."
  (let ((*undo-recording* nil)
        (*document-command-context-p* nil))
    (ecase (primitive-edit-kind edit)
      (:insert
       (eikonal.cluffer:insert-item-at-position
        (eikonal.cluffer:find-line buffer (primitive-edit-line edit))
        (primitive-edit-item edit)
        (primitive-edit-position edit)))
      (:delete
       (eikonal.cluffer:delete-item-at-position
        (eikonal.cluffer:find-line buffer (primitive-edit-line edit))
        (primitive-edit-position edit)))
      (:split
       (eikonal.cluffer:split-line-at-position
        (eikonal.cluffer:find-line buffer (primitive-edit-line edit))
        (primitive-edit-position edit)))
      (:join
       (eikonal.cluffer:join-line
        (eikonal.cluffer:find-line buffer (primitive-edit-line edit)))))))

(defun apply-buffer-edit-backward (buffer edit)
  (cond
    ((typep edit 'primitive-edit)
     (apply-primitive-edit-backward buffer edit))
    ((typep edit 'doc:document-object-edit)
     (funcall (doc:document-object-edit-revert edit)))
    (t
     (apply-document-edit-backward buffer edit))))

(defun apply-document-edit-backward (buffer edit)
  (ecase (buffer-document-edit-kind edit)
    (:insert
     (%delete-buffer-locations
      buffer
      (buffer-document-edit-start-line edit)
      (buffer-document-edit-start-column edit)
      (buffer-document-edit-end-line edit)
      (buffer-document-edit-end-column edit)))
    (:delete
     (%insert-nodes-at-locations
      buffer
      (buffer-document-edit-start-line edit)
      (buffer-document-edit-start-column edit)
      (buffer-document-edit-removed edit)
      :record nil))
    (:replace
     (%delete-buffer-locations
      buffer
      (buffer-document-edit-start-line edit)
      (buffer-document-edit-start-column edit)
      (buffer-document-edit-end-line edit)
      (buffer-document-edit-end-column edit))
     (%insert-nodes-at-locations
      buffer
      (buffer-document-edit-start-line edit)
      (buffer-document-edit-start-column edit)
      (buffer-document-edit-removed edit)
      :record nil))))

(defun apply-buffer-edit-forward (buffer edit)
  (cond
    ((typep edit 'primitive-edit)
     (apply-primitive-edit-forward buffer edit))
    ((typep edit 'doc:document-object-edit)
     (funcall (doc:document-object-edit-redo edit)))
    (t
     (apply-document-edit-forward buffer edit))))

(defun apply-document-edit-forward (buffer edit)
  (ecase (buffer-document-edit-kind edit)
    (:insert
     (%insert-nodes-at-locations
      buffer
      (buffer-document-edit-start-line edit)
      (buffer-document-edit-start-column edit)
      (buffer-document-edit-nodes edit)
      :record nil))
    (:delete
     (%delete-buffer-locations
      buffer
      (buffer-document-edit-start-line edit)
      (buffer-document-edit-start-column edit)
      (buffer-document-edit-removed-end-line edit)
      (buffer-document-edit-removed-end-column edit)))
    (:replace
     (%delete-buffer-locations
      buffer
      (buffer-document-edit-start-line edit)
      (buffer-document-edit-start-column edit)
      (buffer-document-edit-removed-end-line edit)
      (buffer-document-edit-removed-end-column edit))
     (%insert-nodes-at-locations
      buffer
      (buffer-document-edit-start-line edit)
      (buffer-document-edit-start-column edit)
      (buffer-document-edit-nodes edit)
      :record nil))))

(defmethod doc:document-transaction-commit ((buffer standard-buffer)
                                            (transaction doc:document-transaction))
  (setf (doc:document-transaction-annotations-after transaction)
        (doc:document-change-state buffer))
  (setf (doc:document-transaction-committed-p transaction) t)
  (when (doc:document-transaction-edits transaction)
    (unless *document-undo-operation*
      (setf (redo-groups buffer) '())
      (let ((top (first (buffer-document-undo-stack buffer))))
        (if (and doc:*document-command-amalgamate-p*
                 (buffer-document-undo-open-p buffer)
                 top)
            ;; Consecutive typing: append to the open entry.
            (setf (doc:document-transaction-edits top)
                  (append (doc:document-transaction-edits transaction)
                          (doc:document-transaction-edits top))
                  (doc:document-transaction-annotations-after top)
                  (doc:document-transaction-annotations-after transaction))
            (progn
              (push transaction (buffer-document-undo-stack buffer))
              (setf (buffer-document-undo-open-p buffer)
                    doc:*document-command-amalgamate-p*)
              (setf (buffer-document-redo-stack buffer) '())
              (when (> (length (buffer-document-undo-stack buffer))
                       doc:+document-undo-limit+)
                (setf (buffer-document-undo-stack buffer)
                      (subseq (buffer-document-undo-stack buffer) 0
                              doc:+document-undo-limit+)))))))
    (notify-buffer-document-change buffer))
  (unless doc:*document-command-amalgamate-p*
    (setf (buffer-document-undo-open-p buffer) nil))
  buffer)

(defmethod doc:document-undo ((buffer standard-buffer))
  (let ((transaction (pop (buffer-document-undo-stack buffer))))
    (when transaction
      (let ((*document-undo-operation* t)
            (*undo-recording* nil)
            (*document-command-context-p* nil))
        (dolist (edit (doc:document-transaction-edits transaction))
          (apply-buffer-edit-backward buffer edit))
        (setf (doc:document-change-state buffer)
              (doc:document-transaction-annotations-before transaction)))
      (push transaction (buffer-document-redo-stack buffer))
      (setf (buffer-document-undo-open-p buffer) nil)
      (notify-buffer-document-change buffer)
      t)))

(defmethod doc:document-redo ((buffer standard-buffer))
  (let ((transaction (pop (buffer-document-redo-stack buffer))))
    (when transaction
      (let ((*document-undo-operation* t)
            (*undo-recording* nil)
            (*document-command-context-p* nil))
        (dolist (edit (reverse (doc:document-transaction-edits transaction)))
          (apply-buffer-edit-forward buffer edit))
        (setf (doc:document-change-state buffer)
              (doc:document-transaction-annotations-after transaction)))
      (push transaction (buffer-document-undo-stack buffer))
      (setf (buffer-document-undo-open-p buffer) nil)
      (notify-buffer-document-change buffer)
      t)))

(defmethod doc:document-undoable-p ((buffer standard-buffer))
  (not (null (buffer-document-undo-stack buffer))))

(defmethod doc:document-redoable-p ((buffer standard-buffer))
  (not (null (buffer-document-redo-stack buffer))))

(defmethod doc:document-clear-undo-history ((buffer standard-buffer))
  (setf (buffer-document-undo-stack buffer) '()
        (buffer-document-redo-stack buffer) '()
        (buffer-document-undo-open-p buffer) nil)
  buffer)

(defmethod doc:document-transaction-rollback ((buffer standard-buffer)
                                              (transaction doc:document-transaction))
  (let ((*undo-recording* nil))
    (dolist (edit (doc:document-transaction-edits transaction))
      (apply-buffer-edit-backward buffer edit))
    (setf (doc:document-change-state buffer)
          (doc:document-transaction-annotations-before transaction)))
  buffer)
