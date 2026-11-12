;;; FONT-LOCK.LISP --- line-based comment/string highlighting for LISP-MODE.
;;;
;;; This is deliberately a whole-buffer scan on mode entry, not an incremental
;;; matcher.  It covers the two high-value spans (comments and strings); a
;;; proper jit-lock comes with L3.
(cl:in-package #:eikonal.lisp-mode)

(defparameter +keyword-names+
  '("defun" "defmacro" "defvar" "defparameter" "defconstant" "defgeneric"
    "defmethod" "defclass" "defstruct" "defpackage" "in-package" "lambda"
    "let" "let*" "flet" "labels" "if" "when" "unless" "cond" "case" "loop"
    "do" "dolist" "dotimes" "progn" "prog1" "handler-case" "handler-bind"
    "restart-case" "multiple-value-bind" "destructuring-bind" "values"))

(defun %add-span (buffer line start end face)
  (when (< start end)
    (base:add-decoration buffer line start line end
                         (list :face face :tag :lisp-font-lock))))

(defun %scan-line (buffer line row in-block-p)
  "Decorate LINE at ROW; answer the block-comment state at end of line."
  (block scan
    (let ((length (length line))
          (position 0))
      (loop
        (when (>= position length)
          (return in-block-p))
        (if in-block-p
            (let ((close (search "|#" line :start2 position)))
              (if close
                  (progn
                    (%add-span buffer row position (+ close 2) :lisp-comment)
                    (setf position (+ close 2)
                          in-block-p nil))
                  (progn
                    (%add-span buffer row position length :lisp-comment)
                    (return t))))
            (let* ((semicolon (position #\; line :start position))
                   (block (search "#|" line :start2 position))
                   (string (position #\" line :start position))
                   (next (reduce #'min (remove nil (list semicolon block string))
                                 :initial-value length)))
              (cond
                ((= next length)
                 (return nil))
                ((eq next semicolon)
                 (%add-span buffer row semicolon length :lisp-comment)
                 (return nil))
                ((eq next block)
                 (let ((close (search "|#" line :start2 (+ block 2))))
                   (if close
                       (progn
                         (%add-span buffer row block (+ close 2) :lisp-comment)
                         (setf position (+ close 2)))
                       (progn
                         (%add-span buffer row block length :lisp-comment)
                         (return t)))))
                (t
                 (let ((cursor (1+ string))
                       (closed nil))
                   (loop while (< cursor length)
                         do (cond
                              ((char= (char line cursor) #\\)
                               (incf cursor 2))
                              ((char= (char line cursor) #\")
                               (setf closed t)
                               (return))
                              (t (incf cursor))))
                   (%add-span buffer row string
                              (if closed (1+ cursor) length) :lisp-string)
                   (if closed
                       (setf position (1+ cursor))
                       (return nil)))))))))))

(defun font-lock-buffer (buffer)
  "Recompute LISP-MODE's comment/string decorations for BUFFER."
  (base:remove-decorations-with-tag buffer :lisp-font-lock)
  (let* ((text (doc:document-plain-text buffer))
         (lines (uiop:split-string text :separator '(#\Newline)))
         (in-block-p nil))
    (loop for line in lines
          for row from 0
          do (setf in-block-p (%scan-line buffer line row in-block-p)))
    buffer))
