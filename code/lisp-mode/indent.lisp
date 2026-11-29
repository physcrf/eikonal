;;; INDENT.LISP --- a first reader-ish indentation slice for LISP-MODE.
;;;
;;; This is deliberately small: it counts parentheses outside strings and
;;; comments, and gives DEF* forms a two-space body.  It is not a full Lisp
;;; indenter (no special-form table, no loop/cond alignment); the extension
;;; point MODE-INDENT-LINE is what commands and packages call.
(cl:in-package #:eikonal.lisp-mode)

(defun %scan-line-parens (line stack)
  "Scan LINE outside strings/comments; push/pop open-paren columns on STACK."
  (let ((length (length line))
        (position 0)
        (in-string nil)
        (escaped nil))
    (loop while (< position length)
          do (let ((character (char line position)))
               (cond
                 (in-string
                  (cond (escaped (setf escaped nil))
                        ((char= character #\\) (setf escaped t))
                        ((char= character #\") (setf in-string nil))))
                 ((char= character #\") (setf in-string t))
                 ((char= character #\;) (return))
                 ((char= character #\() (push position stack))
                 ((char= character #\)) (when stack (pop stack)))
                 (t nil)))
             (incf position)))
    stack)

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
            (previous nil)
            (current (string-left-trim
                      '(#\Space #\Tab)
                      (edit:buffer-line-string buffer line))))
        (dotimes (row line)
          (let ((text (edit:buffer-line-string buffer row)))
            (unless (zerop (length (string-trim '(#\Space #\Tab) text)))
              (setf previous text))
            (setf stack (%scan-line-parens text stack))))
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
         (indent (lisp-indent-for-line buffer line)))
    ;; Drop the existing leading whitespace first, then insert the computed one.
    (edit:move-cursor-to-line cursor line 0)
    (loop while (and (< (edit:cursor-column cursor) (length text))
                     (member (char text (edit:cursor-column cursor))
                             '(#\Space #\Tab)))
          do (edit:delete-item-forward cursor))
    (when (plusp indent)
      (edit:insert-items cursor (make-string indent :initial-element #\Space)))
    (edit:move-cursor-to-line cursor line indent)
    indent))
