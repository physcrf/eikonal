;;; 编辑后保持装饰位置正确：插入/删除、拆行/合行与区间映射。
;;; 数据结构与增删/查询见 DECORATIONS.LISP。
(cl:in-package #:eikonal.base)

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
