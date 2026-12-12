;;; INDENT.LISP --- a first reader-ish indentation slice for LISP-MODE.
;;;
;;; This is deliberately small: it counts parentheses outside strings and
;;; comments, and gives DEF* forms a two-space body.  It is not a full Lisp
;;; indenter (no special-form table, no loop/cond alignment); the extension
;;; point MODE-INDENT-LINE is what commands and packages call.
(cl:in-package #:eikonal.lisp-mode)

(defun %scan-line-parens (line stack in-string block-depth)
  "Scan LINE outside strings, line/block comments and character literals.

Returns (VALUES STACK IN-STRING BLOCK-DEPTH); the caller carries the state
across lines, so a multi-line string or #| ... |# does not leak parens into the
indent calculation.  #\( and #\" are character literals, not syntax."
  (let ((length (length line))
        (position 0)
        (escaped nil))
    (loop while (< position length)
          do (let ((character (char line position)))
               (cond
                 ((plusp block-depth)
                  (cond ((and (< (1+ position) length)
                              (char= character #\|)
                              (char= (char line (1+ position)) #\#))
                         (decf block-depth)
                         (incf position 2))
                        ((and (< (1+ position) length)
                              (char= character #\#)
                              (char= (char line (1+ position)) #\|))
                         (incf block-depth)
                         (incf position 2))
                        (t (incf position))))
                 (in-string
                  (cond (escaped (setf escaped nil) (incf position))
                        ((char= character #\\) (setf escaped t) (incf position))
                        ((char= character #\") (setf in-string nil) (incf position))
                        (t (incf position))))
                 ((and (< (1+ position) length)
                       (char= character #\#)
                       (char= (char line (1+ position)) #\|))
                  (incf block-depth)
                  (incf position 2))
                 ((and (< (1+ position) length)
                       (char= character #\#)
                       (char= (char line (1+ position)) #\\))
                  ;; #\X: skip '#', the backslash and the escaped character so
                  ;; #\( / #\" are not mistaken for syntax.
                  (incf position 3))
                 ((char= character #\") (setf in-string t) (incf position))
                 ((char= character #\;) (return))
                 ((char= character #\() (push position stack) (incf position))
                 ((char= character #\)) (when stack (pop stack)) (incf position))
                 (t (incf position)))))
    (values stack in-string block-depth)))

(defun lisp-indent-for-line (buffer line)
  "The column LISP-MODE would indent LINE to.

The previous lines are scanned outside strings/comments and their open-paren
columns are kept on a stack.  A line that starts with `)` aligns to the matching
open; a DEF* body gets two spaces past its head; everything else aligns one
column past the innermost open.  Not a full indenter (no special-form table),
but useful and cheap."
  (if (zerop line)
      0
      (let ((stack '())
            (in-string nil)
            (block-depth 0)
            (previous nil)
            (current (string-left-trim
                      '(#\Space #\Tab)
                      (edit:buffer-line-string buffer line))))
        (dotimes (row line)
          (let ((text (edit:buffer-line-string buffer row)))
            (unless (zerop (length (string-trim '(#\Space #\Tab) text)))
              (setf previous text))
            (multiple-value-setq (stack in-string block-depth)
              (%scan-line-parens text stack in-string block-depth))))
        (cond
          ((and (plusp (length current)) (char= (char current 0) #\)))
           (if stack (car stack) 0))
          ((null stack) 0)
          ((and previous
                (let* ((trimmed (string-left-trim '(#\Space #\Tab) previous))
                       (leading (- (length previous) (length trimmed))))
                  (and (>= (length trimmed) 4)
                       (string-equal trimmed "(def" :end1 4 :end2 4)
                       (+ 2 leading)))))
          (t (1+ (car stack)))))))

(defmethod base:mode-indent-line ((mode lisp-mode) (buffer base:buffer) cursor)
  "Indent CURSOR's line with LISP-INDENT-FOR-LINE; answer the new column."
  (declare (ignore mode))
  (let* ((line (edit:cursor-line-number cursor))
         (text (edit:buffer-line-string buffer line))
         (indent (lisp-indent-for-line buffer line))
         ;; Count the leading whitespace once.  Reading the original TEXT inside
         ;; the loop goes stale as soon as the first character is deleted and
         ;; deletes the line's content (or runs past the end).
         (leading (or (position-if-not
                       (lambda (character)
                         (member character '(#\Space #\Tab)))
                       text)
                      (length text))))
    (edit:move-cursor-to-line cursor line 0)
    (loop repeat leading do (edit:delete-item-forward cursor))
    (when (plusp indent)
      (edit:insert-items cursor (make-string indent :initial-element #\Space)))
    (edit:move-cursor-to-line cursor line indent)
    indent))
;;; FM1-LEGACY: direct caret/point writes remain; see dev/cursor-writes.json.
