;;; Decorations: a (line, column) view of the document's annotations.
;;;
;;; **The single stored span list is DOCUMENT-ANNOTATIONS.**  A decoration is
;;; derived from an annotation for callers that think in (line, column) terms
;;; (font-lock, isearch, rich text); writes through ADD-DECORATION and friends
;;; go back into the annotation list.  There is no second decoration storage to
;;; keep in sync.  Content edits and undo/redo are announced by the text-buffer
;;; hooks in TEXT-BUFFER-DECORATIONS.LISP; decoration writes announce
;;; themselves through NOTE-DECORATION-CHANGE.
(cl:in-package #:eikonal.buffer)

;;; Decorations: attributes attached to a span of the buffer.
;;;
;;; The buffer content is a sequence of document nodes that the editing
;;; commands move over and delete without knowing anything about how the text
;;; looks.  Attributes live beside it, the way text properties do
;;; in Emacs, so that "this span is bold", "this span is a link" or "this item
;;; is an image" is a matter for the view and for extensions, not for the
;;; editing commands.
;;;
;;; A decoration is a span of (line, column) positions plus a property list.
;;; Attributes the fundamental view understands today:
;;;
;;;   :text-style      a CLIM text style for the span
;;;   :ink             a CLIM ink for the text
;;;   :background-ink  a CLIM ink painted behind the span
;;;
;;; Others are simply carried along for whoever asked for them.
;;;
;;; Keeping a decoration correct while the buffer is edited is the job of
;;; whoever added it - the same contract Emacs text properties have.  A
;;; language extension that decorates syntax re-decorates from the analyzer
;;; whenever the buffer changes; a decoration whose span no longer exists is
;;; simply never matched.
;;;
;;; Positions are half open: [START-LINE, START-COLUMN) to
;;; [END-LINE, END-COLUMN).

;;; Position conversion lives in the buffer protocol so decoration projection
;;; can use it; the text-document methods are supplied by buffer-storage.
(defgeneric document-position-line-column (document position)
  (:documentation
   "POSITION in DOCUMENT as (values LINE COLUMN); shared by every document."))

(defgeneric document-line-column-position (document line column)
  (:documentation
   "The document position of (LINE, COLUMN); inverse of
DOCUMENT-POSITION-LINE-COLUMN.  A column past the line end clamps to its end."))

(defstruct (decoration (:constructor %make-decoration
                                     (start-line start-column
                                      end-line end-column attributes)))
  (start-line 0 :read-only t)
  (start-column 0 :read-only t)
  (end-line 0 :read-only t)
  (end-column 0 :read-only t)
  (attributes '() :read-only t))

(defun make-decoration (start-line start-column end-line end-column attributes)
  "A decoration value for a caller that needs to rebuild a span list.

The struct is otherwise immutable; this constructor plus `REPLACE-DECORATIONS` is
how a command that replaces a multi-line region keeps the spans outside it.
"
  (%make-decoration start-line start-column end-line end-column attributes))

(defmethod print-object ((object decoration) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~a:~a-~a:~a ~s"
            (decoration-start-line object)
            (decoration-start-column object)
            (decoration-end-line object)
            (decoration-end-column object)
            (decoration-attributes object))))

(defclass decorated-buffer-mixin ()
  ((%decoration-cache :initform nil :accessor %decoration-cache)
   (%decoration-cache-serial :initform -1 :accessor %decoration-cache-serial)
   ;; The smallest line number any decoration change has touched since a view
   ;; last asked, or NIL when nothing changed.  A view uses it to forget only
   ;; the part of its measured layout that can have changed.
   (%decoration-change-line :initform nil :accessor decoration-change-line)
   ;; Bumped on every decoration change.  A view remembers the version it last
   ;; looked at, which is what makes the note readable by *several* views of the
   ;; same buffer - see CONSUME-DECORATION-CHANGE.
   (%decoration-change-serial :initform 0 :accessor decoration-change-serial)))

(defgeneric decorations (buffer)
  (:documentation
   "BUFFER's annotations projected to (line, column) decorations, newest first.

This is a read of DOCUMENT-ANNOTATIONS, not a second store.  The result is cached
against DECORATION-CHANGE-SERIAL so repeated reads (a syntax scan, a layout pass)
do not convert every annotation each time.")
  (:method ((buffer t)) '())
  (:method ((buffer decorated-buffer-mixin))
    (let ((serial (decoration-change-serial buffer)))
      (if (= serial (%decoration-cache-serial buffer))
          (%decoration-cache buffer)
          (let ((fresh
                  (loop for annotation in (doc:document-annotations buffer)
                        collect (multiple-value-bind (start-line start-column)
                                    (document-position-line-column
                                     buffer (doc:annotation-start annotation))
                                  (multiple-value-bind (end-line end-column)
                                      (document-position-line-column
                                       buffer (doc:annotation-end annotation))
                                    (%make-decoration
                                     start-line start-column
                                     end-line end-column
                                     (doc:annotation-attributes annotation)))))))
            (setf (%decoration-cache buffer) fresh
                  (%decoration-cache-serial buffer) serial)
            fresh)))))

(defun %annotations-from-decorations (document decorations)
  "DECORATIONS in the order given, converted to annotation values.
Zero-length spans are dropped, matching the read-side projection."
  (loop for decoration in decorations
        for start = (document-line-column-position
                     document
                     (decoration-start-line decoration)
                     (decoration-start-column decoration))
        for end = (document-line-column-position
                   document
                   (decoration-end-line decoration)
                   (decoration-end-column decoration))
        when (doc:position< start end)
          collect (doc:make-annotation
                   start end (decoration-attributes decoration))))

(defgeneric (setf decorations) (new-decorations buffer)
  (:documentation
   "Replace BUFFER's decorations by rebuilding its annotation list.  Order is
preserved (newest first); zero-length spans are dropped."))

(defmethod (setf decorations) (new-decorations (buffer decorated-buffer-mixin))
  (doc:document-replace-annotations
   buffer (%annotations-from-decorations buffer new-decorations))
  (note-decoration-change buffer 0)
  new-decorations)

(defun replace-decorations (buffer new-decorations)
  "Install NEW-DECORATIONS as BUFFER's decoration list, replacing the old one.

Used after a multi-line edit whose incremental span adjustments were discarded:
the caller has already mapped the old spans to the new coordinates.  Answers
BUFFER.
"
  (when (typep buffer 'decorated-buffer-mixin)
    (setf (decorations buffer) new-decorations)
    (note-decoration-change buffer 0))
  buffer)

(defgeneric buffer-decorations (buffer)
  (:documentation "The decorations of BUFFER, newest first.")
  (:method ((buffer t)) '())
  (:method ((buffer decorated-buffer-mixin)) (decorations buffer)))

(defun (setf buffer-decorations) (new-value buffer)
  "Replace BUFFER's decoration list wholesale (a caller that knows the text
layout did not change, e.g. an in-place case transform)."
  (if (typep buffer 'decorated-buffer-mixin)
      (setf (decorations buffer) new-value)
      new-value))

(defgeneric consume-decoration-change (buffer &optional seen)
  (:documentation
   "The smallest line whose decorations changed since SEEN, plus a fresh version
number to pass as SEEN next time; NIL if nothing changed.

**不消费**。同一个缓冲区可以有多个 view —— 窗口分区就是同一个缓冲区在几块窗格里各
有一个 view —— 每个 view 各自记着自己看过的版本号，于是每个都能看到变化。这里以前是
消费式的（Consumes the note, so the next call returns NIL），两个 view 共享一个缓冲区
时只有一个能看到，另一个的布局永远不失效、那块窗格就一直空白。")
  (:method ((buffer t) &optional seen)
    (declare (ignore seen))
    nil)
  (:method ((buffer decorated-buffer-mixin) &optional seen)
    (let ((serial (decoration-change-serial buffer)))
      (unless (eql serial seen)
        (values (or (decoration-change-line buffer) 0) serial)))))

(defun note-decoration-change (buffer line-number)
  (let ((current (decoration-change-line buffer)))
    (setf (decoration-change-line buffer)
          (if (null current) line-number (min current line-number))))
  (incf (decoration-change-serial buffer)))

(defun add-decoration (buffer start-line start-column end-line end-column
                       attributes)
  "Attach ATTRIBUTES, a property list, to the span [START-LINE, START-COLUMN)
to [END-LINE, END-COLUMN) of BUFFER.  Newer decorations win over older ones.

The span is stored as an annotation (the single span store); the decoration
view is derived from it.  This is view state, not content: it is not a document
transaction and does not enter the undo history."
  (let ((start (document-line-column-position buffer start-line start-column))
        (end (document-line-column-position buffer end-line end-column)))
    (when (doc:position< start end)
      (doc:document-replace-annotations
       buffer
       (cons (doc:make-annotation start end attributes)
             (doc:document-annotations buffer)))))
  (note-decoration-change buffer start-line)
  buffer)

(defun clear-decorations (buffer)
  "Remove every decoration of BUFFER."
  (doc:document-replace-annotations buffer '())
  (note-decoration-change buffer 0)
  buffer)

(defun remove-decorations-with-tag (buffer tag)
  "Remove decorations of BUFFER whose attributes carry :TAG TAG."
  (let* ((annotations (doc:document-annotations buffer))
         (kept (remove-if
                (lambda (annotation)
                  (eq (getf (doc:annotation-attributes annotation) :tag) tag))
                annotations)))
    (unless (= (length kept) (length annotations))
      (doc:document-replace-annotations buffer kept)
      (note-decoration-change buffer 0)))
  buffer)

(defun decoration-covers-p (decoration line-number column)
  (and (or (> line-number (decoration-start-line decoration))
           (and (= line-number (decoration-start-line decoration))
                (>= column (decoration-start-column decoration))))
       (or (< line-number (decoration-end-line decoration))
           (and (= line-number (decoration-end-line decoration))
                (< column (decoration-end-column decoration))))))

(defun line-decoration-list (buffer line-number)
  "The decorations that overlap LINE-NUMBER, oldest first (so that a later
decoration overrides an earlier one when both cover the same position)."
  (loop for decoration in (reverse (buffer-decorations buffer))
        when (and (<= (decoration-start-line decoration) line-number)
                  (>= (decoration-end-line decoration) line-number))
          collect decoration))

(defun decoration-attributes-at (decorations line-number column)
  "The attributes in effect at (LINE-NUMBER, COLUMN), merged from DECORATIONS,
which is a list as returned by LINE-DECORATION-LIST."
  (let ((attributes '()))
    (dolist (decoration decorations)
      (when (decoration-covers-p decoration line-number column)
        (loop for (key value) on (decoration-attributes decoration) by #'cddr
              do (setf (getf attributes key) value))))
    attributes))
