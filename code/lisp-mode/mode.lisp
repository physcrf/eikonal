;;; MODE.LISP --- the host Common Lisp major mode.
(cl:in-package #:eikonal.lisp-mode)

(base:define-mode lisp-mode
    (:description "Lisp"
     :documentation "Common Lisp major mode: IN-PACKAGE tracking, eval and defun bounds."
     :lighter "LISP")
  nil)

(defmethod base:mode-enter ((mode lisp-mode) (buffer base:buffer) state)
  (declare (ignore mode state))
  (when (typep buffer 'doc:document)
    (setf (base:buffer-package buffer)
          (buffer-package-from-text (doc:document-plain-text buffer)))
    (font-lock-buffer buffer))
  nil)

(defmethod base:mode-evaluate ((mode lisp-mode) text package)
  (declare (ignore mode))
  (let* ((*package* (or (find-package package) *package*))
         (*read-eval* t)
         (eof (list :eof)))
    (multiple-value-bind (form position)
        (read-from-string text nil eof)
      (when (eq form eof)
        (error "READER-ERROR: empty form"))
      (when (< position (length text))
        (let ((rest (string-trim '(#\Space #\Tab #\Newline #\Return)
                                 (subseq text position))))
          (unless (zerop (length rest))
            (error "READER-ERROR: trailing content in ~s" text))))
      (let ((values (multiple-value-list (eval form))))
        (values values
                (format nil "~{~a~^~%~}"
                        (mapcar (lambda (value)
                                  (let ((*print-circle* t))
                                    (prin1-to-string value)))
                                values)))))))

(defmethod base:mode-defun-bounds ((mode lisp-mode) (buffer doc:document) point)
  (declare (ignore mode))
  (read-buffer-form (doc:document-plain-text buffer) point))

(base:define-file-type ("lisp" "lsp" "cl" "asd") lisp-mode)
