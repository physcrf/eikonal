;;; 2026-11-02 LF1: this file keeps the DECORATION struct, the buffer mixin and
;;; add/remove/query; post-edit position mapping lives in DECORATIONS-EDIT.LISP.
;;; A decoration is an attribute plist attached to a (line, column) span of the
;;; buffer, e.g. text style or foreground/background ink; the buffer content is
;;; the document's node sequence, and attributes are merely read later by views
;;; and extensions.
;;; This file stores and queries decorations; span adjustment after edits
;;; (insert/delete, split/join lines) lives in DECORATIONS-EDIT.LISP.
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
  ((%decorations :initform '() :accessor decorations)
   ;; The smallest line number any decoration change has touched since a view
   ;; last asked, or NIL when nothing changed.  A view uses it to forget only
   ;; the part of its measured layout that can have changed.
   (%decoration-change-line :initform nil :accessor decoration-change-line)
   ;; Bumped on every decoration change.  A view remembers the version it last
   ;; looked at, which is what makes the note readable by *several* views of the
   ;; same buffer - see CONSUME-DECORATION-CHANGE.
   (%decoration-change-serial :initform 0 :accessor decoration-change-serial)))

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
to [END-LINE, END-COLUMN) of BUFFER.  Newer decorations win over older ones."
  (push (%make-decoration start-line start-column end-line end-column attributes)
        (decorations buffer))
  (note-decoration-change buffer start-line)
  buffer)

(defun clear-decorations (buffer)
  "Remove every decoration of BUFFER."
  (setf (decorations buffer) '())
  (note-decoration-change buffer 0)
  buffer)

(defun remove-decorations-with-tag (buffer tag)
  "Remove decorations of BUFFER whose attributes carry :TAG TAG."
  (let ((before (length (decorations buffer))))
    (setf (decorations buffer)
          (remove-if (lambda (decoration)
                       (eq (getf (decoration-attributes decoration) :tag) tag))
                     (decorations buffer)))
    (unless (= before (length (decorations buffer)))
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

