;;; Turning a document fragment back into buffer content (Phase 1 of
;;; documentation/document-model.md).
;;;
;;; A fragment is a snapshot of nodes plus annotations (EIKONAL.DOCUMENT).
;;; Inserting one into a Cluffer buffer is the other half of copy/paste:
;;;
;;;   * text runs become their characters, line breaks become #\Newline, and
;;;     inline objects (a formula, an image) become the item itself, so the
;;;     buffer keeps them as objects rather than as their printed form;
;;;   * the annotations become decorations over the inserted range, with their
;;;     positions translated from fragment coordinates to buffer (line, column);
;;;   * existing decorations of the target buffer move over the insertion the
;;;     same way an ordinary paste moves them (ADJUST-DECORATIONS-FOR-STRING-
;;;     INSERTION), which is why the fragment also computes a shape string -
;;;     one character per item - for that arithmetic.  The shape string is only
;;;     ever used for its length and its newlines.
;;;
;;; Nothing here knows about commands or the kill ring; the GUI layer decides
;;; when a yank happens.  The hard part this file exists to keep in one place is
;;; the coordinate translation, and the one case that is more than a translation:
;;; a rich-text run carries the rich-text object under :PRESENTATION, and a pasted
;;; copy must not keep pointing at the source object (whose text goes stale the
;;; moment either copy is edited).  DOCUMENT-DECORATION-OBJECT is the existing
;;; hook for that: it rebuilds an extension's object from the current text, the
;;; same hook `.eik` uses when it writes a page.
(cl:in-package #:eikonal.base)

;;; ---------------------------------------------------------------------------
;;; Fragment -> buffer items
;;; ---------------------------------------------------------------------------

(defun fragment-buffer-items (fragment)
  "The items FRAGMENT would put into a buffer: characters of its text runs,
#\\Newline for each line break, and the object itself for each inline object.
The order is the fragment's order."
  (let ((items '()))
    (dolist (node (doc:document-fragment-nodes fragment) (nreverse items))
      (case (doc:node-kind node)
        (:text
         (loop for character across (doc:node-text node)
               do (push character items)))
        (:line-break
         (push #\Newline items))
        (:inline-object
         (push (doc:node-object node) items))
        (t
         (error "粘贴还不支持 ~s 节点（~s）。"
                (doc:node-kind node) (type-of node)))))))

(defun fragment-shape-text (fragment)
  "One character per item of FRAGMENT, newlines kept as newlines.

ADJUST-DECORATIONS-FOR-STRING-INSERTION counts characters and newlines to move
the target buffer's decorations; a buffer column counts items.  For text they
are the same, and giving an inline object one ordinary character makes them the
same for objects too.  The contents never matter, only the length and the
newlines."
  (with-output-to-string (stream)
    (dolist (node (doc:document-fragment-nodes fragment))
      (case (doc:node-kind node)
        (:text (write-string (doc:node-text node) stream))
        (:line-break (write-char #\Newline stream))
        (:inline-object (write-char #\Space stream))
        (t (error "粘贴还不支持 ~s 节点（~s）。"
                  (doc:node-kind node) (type-of node)))))))

;;; ---------------------------------------------------------------------------
;;; Fragment positions -> buffer locations
;;; ---------------------------------------------------------------------------

(defun fragment-position-buffer-location (fragment position start-line start-column)
  "Where POSITION of FRAGMENT lands when the fragment is inserted at
START-LINE/START-COLUMN.  Answers (values line column).

A line break in the fragment ends the line it is on: the next node starts at
column 0 of the following line, exactly as the insertion splits the line.  An
inline object takes one column, like the cursor moving over it."
  (let ((line start-line)
        (column start-column)
        (nodes (doc:document-fragment-nodes fragment))
        (index (doc:document-position-index position)))
    (loop for number from 0 below index
          for node = (nth number nodes)
          do (case (doc:node-kind node)
               (:text (incf column (length (doc:node-text node))))
               (:line-break (incf line) (setf column 0))
               (:inline-object (incf column))))
    (when (< index (length nodes))
      (let ((node (nth index nodes)))
        (when (eq (doc:node-kind node) :text)
          (incf column (doc:document-position-offset position)))))
    (values line column)))

(defun fragment-text (fragment &optional start end)
  "The plain text of FRAGMENT between positions START and END (whole fragment
when both are NIL)."
  (let ((nodes (doc:document-fragment-nodes fragment)))
    (with-output-to-string (stream)
      (dolist (node (if (or start end)
                        (doc:slice-nodes nodes
                                         (or start (doc:make-document-position 0 0))
                                         (or end (doc:make-document-position
                                                  (length nodes) 0)))
                        nodes))
        (write-string (doc:node-plain-text node) stream)))))

;;; ---------------------------------------------------------------------------
;;; Fragment -> buffer
;;; ---------------------------------------------------------------------------

(defun fragment-annotation-attributes (fragment annotation)
  "ANNOTATION's attributes, with a :PRESENTATION that is document content
rebuilt from the fragment's text.

An extension that wants its objects pasted as objects (rich text does)
implements DOCUMENT-DECORATION-PRESENTATION-P / -OBJECT.  A presentation the
extension does not claim stays as it is: the decoration still carries it, and
the paste is no worse than before."
  (let ((attributes (copy-list (doc:annotation-attributes annotation))))
    (let ((presentation (getf attributes :presentation)))
      (when (and presentation
                 (document-decoration-presentation-p presentation))
        (let ((replacement
                (document-decoration-object
                 presentation
                 (fragment-text fragment (doc:annotation-start annotation)
                                (doc:annotation-end annotation)))))
          (when replacement
            (setf (getf attributes :presentation) replacement)))))
    attributes))

(defun insert-fragment (buffer fragment)
  "Insert FRAGMENT at BUFFER's point and answer (values START END), where START
and END are (LINE COLUMN) lists describing the inserted range.

The nodes go in as Cluffer items (so undo records them like typing), the
buffer's existing decorations move over the insertion, and the fragment's
annotations become decorations over the inserted range.  Fragment annotations
are newest first; they are added oldest first so the newest still wins in
LINE-DECORATION-LIST."
  (let* ((point (edit:point buffer))
         (line (eikonal.cluffer:line-number point))
         (column (eikonal.cluffer:cursor-position point))
         (items (fragment-buffer-items fragment))
         (shape (fragment-shape-text fragment)))
    (edit:insert-items point items)
    (adjust-decorations-for-string-insertion buffer line column shape)
    (dolist (annotation (reverse (doc:document-fragment-annotations fragment)))
      (multiple-value-bind (start-line start-column)
          (fragment-position-buffer-location
           fragment (doc:annotation-start annotation) line column)
        (multiple-value-bind (end-line end-column)
            (fragment-position-buffer-location
             fragment (doc:annotation-end annotation) line column)
          (when (or (< start-line end-line)
                    (and (= start-line end-line) (< start-column end-column)))
            (add-decoration buffer start-line start-column end-line end-column
                            (fragment-annotation-attributes fragment annotation))))))
    (values (list line column)
            (list (eikonal.cluffer:line-number point)
                  (eikonal.cluffer:cursor-position point)))))
