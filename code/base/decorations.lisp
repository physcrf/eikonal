;;; 装饰（DECORATION）：贴在缓冲区某 (行,列) 区段上的属性表，如文本样式、前景/背景 ink；
;;; 缓冲区的文本本身仍是普通 Cluffer 缓冲区，属性只是随后由视图与扩展读取。
;;; 本文件还负责在编辑（插入/删除、拆行/合行）之后调整这些区段的位置。
(cl:in-package #:eikonal.base)

;;; Decorations: attributes attached to a span of the buffer.
;;;
;;; The buffer itself stays a plain Cluffer buffer - a sequence of items that
;;; the editing commands move over and delete without knowing anything about
;;; how the text looks.  Attributes live beside it, the way text properties do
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

;;; Keeping decorations correct while the buffer is edited.
;;;
;;; A decoration is a span of (line, column) positions, so editing the text moves
;;; it.  The mapping functions below cover single-item insertion and deletion,
;;; string / multi-line insertion, region deletion, and line split / join.  The
;;; editing commands reach them through the document adapter; a caller that
;;; maintains its own spans can use the same arithmetic.

(defun adjust-decorations-for-insertion (buffer line-number column count)
  "Move and grow the decorations of LINE-NUMBER as COUNT items are inserted at
COLUMN.  Text inserted inside a span joins it - typing in the middle of a bold
word is bold - while text inserted at a span's start stays outside, which is what
Emacs text properties do by default."
  (unless (typep buffer 'decorated-buffer-mixin)
    (return-from adjust-decorations-for-insertion buffer))
  (let ((result '()))
    (dolist (decoration (decorations buffer))
      (if (or (/= (decoration-start-line decoration) line-number)
              (/= (decoration-end-line decoration) line-number))
          (push decoration result)
          (let ((start (decoration-start-column decoration))
                (end (decoration-end-column decoration)))
            (push (%make-decoration (decoration-start-line decoration)
                                    (if (<= column start) (+ start count) start)
                                    (decoration-end-line decoration)
                                    (if (< column end) (+ end count) end)
                                    (decoration-attributes decoration))
                  result))))
    (setf (decorations buffer) (nreverse result))
    (note-decoration-change buffer line-number)
    buffer))

(defun adjust-decorations-for-deletion (buffer line-number column count)
  "Shrink the decorations of LINE-NUMBER as the COUNT items at COLUMN are
deleted; a decoration whose text is all gone is dropped."
  (unless (typep buffer 'decorated-buffer-mixin)
    (return-from adjust-decorations-for-deletion buffer))
  (let ((limit (+ column count))
        (result '()))
    (dolist (decoration (decorations buffer))
      (if (or (/= (decoration-start-line decoration) line-number)
              (/= (decoration-end-line decoration) line-number))
          (push decoration result)
          (let* ((start (decoration-start-column decoration))
                 (end (decoration-end-column decoration))
                 (new-start (if (<= limit start) (- start count)
                                (min start column)))
                 (new-end (if (<= limit end) (- end count)
                              (min end column))))
            (when (< new-start new-end)
              (push (%make-decoration (decoration-start-line decoration)
                                      new-start
                                      (decoration-end-line decoration)
                                      new-end
                                      (decoration-attributes decoration))
                    result)))))
    (setf (decorations buffer) (nreverse result))
    (note-decoration-change buffer line-number)
    buffer))

;;; Edits that add or remove a *line* - typing Return, joining two lines by
;;; deleting the newline between them - move the decorations of every line below
;;; as well.  Both cases are the same arithmetic on the two endpoints of a span:
;;; map each (line, column) through the edit and keep the span if it is still
;;; non-empty.  A span that straddles the edit point therefore comes out right
;;; on both sides of it.

(defun map-position-after-line-split (line column split-line split-column)
  "Where (LINE, COLUMN) ends up when SPLIT-LINE is split at SPLIT-COLUMN."
  (cond ((< line split-line) (values line column))
        ;; Only the split line itself cares about the column: text at or before
        ;; the split stays, text after it moves down and shifts left.  Every
        ;; line BELOW the split moves down whole, whatever its column - checking
        ;; the column first here used to leave a position on line > SPLIT-LINE
        ;; with COLUMN <= SPLIT-COLUMN on its old line, so a decoration on a
        ;; lower line did not follow the line it sits on (measured: a span on
        ;; line 1 stayed on line 1 after splitting line 0 at column 3).
        ((= line split-line)
         (if (< split-column column)
             (values (1+ line) (- column split-column))
             (values line column)))
        (t (values (1+ line) column))))

(defun map-position-after-line-join (line column joined-line joined-length)
  "Where (LINE, COLUMN) ends up when the line after JOINED-LINE is joined to it.
JOINED-LENGTH is the length JOINED-LINE had before the join, that is, the column
the joined text starts at."
  (cond ((<= line joined-line) (values line column))
        ((= line (1+ joined-line)) (values joined-line (+ joined-length column)))
        (t (values (1- line) column))))

(defun map-decorations (buffer function)
  "Rebuild the decoration list, keeping the spans FUNCTION maps to a non-empty
result."
  (unless (typep buffer 'decorated-buffer-mixin)
    (return-from map-decorations buffer))
  (let ((result '()))
    (dolist (decoration (decorations buffer))
      (multiple-value-bind (start-line start-column)
          (funcall function (decoration-start-line decoration)
                   (decoration-start-column decoration))
        (multiple-value-bind (end-line end-column)
            (funcall function (decoration-end-line decoration)
                     (decoration-end-column decoration))
          (when (or (< start-line end-line)
                    (and (= start-line end-line) (< start-column end-column)))
            (push (%make-decoration start-line start-column end-line end-column
                                    (decoration-attributes decoration))
                  result)))))
    (setf (decorations buffer) (nreverse result))
    buffer))

(defun adjust-decorations-for-line-split (buffer line-number column)
  "Move the decorations as LINE-NUMBER is split at COLUMN (a newline is inserted
there): the text after COLUMN becomes the next line, so every decoration that
reached past it moves with it."
  (map-decorations buffer
                   (lambda (line column*)
                     (map-position-after-line-split line column*
                                                    line-number column)))
  (note-decoration-change buffer line-number)
  buffer)

(defun map-position-after-string-insertion (line column insertion-line
                                            insertion-column text
                                            &key (advance t))
  "Where (LINE, COLUMN) ends up when TEXT is inserted at INSERTION-LINE/COLUMN.

An endpoint before the insertion point does not move; an endpoint at or after it
moves past the inserted text.  With ADVANCE NIL an endpoint exactly at the
insertion point stays before the text instead.

Span mapping uses ADVANCE T for the start and NIL for the end: typing at a
span's start leaves the new text outside, typing inside grows the span, and
typing at its end also stays outside.  That is the rule
ADJUST-DECORATIONS-FOR-INSERTION and MAP-ANNOTATION-AFTER-INSERTION use."
  (let ((newlines (count #\Newline text)))
    (cond ((< line insertion-line) (values line column))
          ((> line insertion-line) (values (+ line newlines) column))
          ((or (< column insertion-column)
               (and (not advance) (= column insertion-column)))
           (values line column))
          (t (let* ((last-newline (position #\Newline text :from-end t))
                    (tail-length  (if last-newline
                                      (- (length text) (1+ last-newline))
                                      (length text))))
               (cond
                 ;; No line break: the original suffix stays on this line and
                 ;; moves right by the whole insertion.  (The old code used
                 ;; TAIL-LENGTH + (COLUMN - INSERTION-COLUMN) here, which only
                 ;; works when the insertion starts at column 0 - a paste in the
                 ;; middle of a line left the decorations after it one place too
                 ;; far left.  Measured: inserting "AB" at column 1 of "xy" with
                 ;; a span on "y" left it at 0:2-0:3 instead of 0:3-0:4.)
                 ((zerop newlines)
                  (values line (+ column (length text))))
                 (t
                  (values (+ line newlines)
                          (+ tail-length (- column insertion-column))))))))))

(defun map-position-after-region-deletion (line column
                                           start-line start-column
                                           end-line end-column)
  "Where (LINE, COLUMN) ends up when the region START..END is deleted.

Endpoints inside the deleted region collapse onto its start; endpoints after it
move back by the size of the region.  This is the inverse of the string
insertion mapping above."
  (cond ((or (< line start-line)
             (and (= line start-line) (<= column start-column)))
         (values line column))
        ((or (> line end-line)
             (and (= line end-line) (>= column end-column)))
         (if (= line end-line)
             (values start-line (+ start-column (- column end-column)))
             (values (- line (- end-line start-line)) column)))
        (t (values start-line start-column))))

(defun adjust-decorations-for-string-insertion (buffer line-number column text)
  "Move the decorations as TEXT (which may contain newlines) is inserted at
LINE-NUMBER/COLUMN.  YANK uses this: a pasted paragraph moves the decorations of
the lines below just like typing Return would.

The two endpoints are mapped separately: the start advances past the inserted
text at the insertion point, the end stays before it.  That keeps text typed or
pasted at a span's end outside the span, the same rule
ADJUST-DECORATIONS-FOR-INSERTION applies to single items."
  (unless (typep buffer 'decorated-buffer-mixin)
    (return-from adjust-decorations-for-string-insertion buffer))
  (let ((result '()))
    (dolist (decoration (decorations buffer))
      (multiple-value-bind (start-line start-column)
          (map-position-after-string-insertion
           (decoration-start-line decoration)
           (decoration-start-column decoration)
           line-number column text :advance t)
        (multiple-value-bind (end-line end-column)
            (map-position-after-string-insertion
             (decoration-end-line decoration)
             (decoration-end-column decoration)
             line-number column text :advance nil)
          (when (or (< start-line end-line)
                    (and (= start-line end-line) (< start-column end-column)))
            (push (%make-decoration start-line start-column end-line end-column
                                    (decoration-attributes decoration))
                  result)))))
    (setf (decorations buffer) (nreverse result))
    (note-decoration-change buffer line-number)
    buffer))

(defun adjust-decorations-for-region-deletion (buffer start-line start-column
                                               end-line end-column)
  "Move the decorations as the region START-LINE/START-COLUMN ..
END-LINE/END-COLUMN is deleted.  YANK-POP uses this before it inserts the
replacement text."
  (unless (typep buffer 'decorated-buffer-mixin)
    (return-from adjust-decorations-for-region-deletion buffer))
  (map-decorations buffer
                   (lambda (line column)
                     (map-position-after-region-deletion
                      line column start-line start-column end-line end-column)))
  (note-decoration-change buffer start-line)
  buffer)


(defun adjust-decorations-for-line-join (buffer joined-line joined-length)
  "Move the decorations as the line after JOINED-LINE is joined to it (the
newline between them is deleted).  JOINED-LENGTH is the length JOINED-LINE had
before the join."
  (map-decorations buffer
                   (lambda (line column)
                     (map-position-after-line-join line column
                                                   joined-line joined-length)))
  (note-decoration-change buffer joined-line)
  buffer)
