;;; MODE.LISP --- the host Common Lisp major mode.
(cl:in-package #:eikonal.lisp-mode)

(defclass lisp-mode-state (base:mode-state)
  ((font-lock-listener :initform nil :accessor lisp-mode-state-font-lock-listener)
   (font-lock-lines :initform nil :accessor lisp-mode-state-font-lock-lines)
   (block-starts :initform nil :accessor lisp-mode-state-block-starts)
   (block-end :initform nil :accessor lisp-mode-state-block-end)
   ;; Top-level form spans and the revision they were computed from.  M-. and
   ;; eval-defun ask repeatedly; re-reading the whole buffer each time is the
   ;; thing this cache removes.
   (form-spans :initform nil :accessor lisp-mode-state-form-spans)
   (form-spans-revision :initform -1 :accessor lisp-mode-state-form-spans-revision))
  (:documentation "Per-buffer state: font-lock listener, line/block cache, form spans."))

(base:define-mode lisp-mode
    (:description "Lisp"
     :documentation "Common Lisp major mode: IN-PACKAGE tracking, eval and defun bounds."
     :lighter "LISP"
     :state-class 'lisp-mode-state
     :variables ((base:completion-functions
                  (list #'base:completion-file-paths
                        #'completion-lisp-symbols
                        #'base:completion-buffer-words))))
  nil)

(defvar *buffer-package-cache* (make-hash-table :test #'eq :weakness :key)
  "BUFFER -> (REVISION . PACKAGE); keeps refresh-buffer-package from re-reading
the whole buffer on every eval/defun when nothing changed.")

(defun refresh-buffer-package (buffer)
  "Rescan BUFFER's IN-PACKAGE and set BUFFER-PACKAGE.

The scan is cached by document revision; a buffer that has not changed since
the last call only copies the cached package into BUFFER-PACKAGE."
  (when (typep buffer 'doc:document)
    (let* ((revision (doc:document-revision buffer))
           (cached (gethash buffer *buffer-package-cache*)))
      (if (and cached (eql revision (car cached)))
          (setf (base:buffer-package buffer) (cdr cached))
          (let ((package (buffer-package-from-text
                          (doc:document-plain-text buffer))))
            (setf (gethash buffer *buffer-package-cache*) (cons revision package)
                  (base:buffer-package buffer) package)))))
  buffer)

(defmethod base:mode-enter ((mode lisp-mode) (buffer base:buffer) state)
  (declare (ignore mode))
  (when (typep buffer 'doc:document)
    (refresh-buffer-package buffer)
    (when (typep state 'lisp-mode-state)
      (multiple-value-bind (lines starts end)
          (font-lock-buffer buffer)
        (setf (lisp-mode-state-font-lock-lines state) lines
              (lisp-mode-state-block-starts state) starts
              (lisp-mode-state-block-end state) end))
      (unless (lisp-mode-state-font-lock-listener state)
        (let ((listener (lambda (changed)
                          (declare (ignore changed))
                          (font-lock-buffer-changed buffer state))))
          (doc:document-add-change-listener buffer listener)
          (setf (lisp-mode-state-font-lock-listener state) listener))))
    (unless (typep state 'lisp-mode-state)
      (font-lock-buffer buffer)))
  nil)

(defmethod base:mode-leave ((mode lisp-mode) (buffer base:buffer) state)
  (declare (ignore mode))
  (when (typep state 'lisp-mode-state)
    (let ((listener (lisp-mode-state-font-lock-listener state)))
      (when listener
        (doc:document-remove-change-listener buffer listener)
        (setf (lisp-mode-state-font-lock-listener state) nil)))))

(defmethod base:mode-symbol-at-point ((mode lisp-mode) (buffer doc:document) point)
  (declare (ignore mode))
  (let* ((text (doc:document-plain-text buffer))
         (length (length text))
         (point (max 0 (min point length)))
         (start point)
         (end point))
    (flet ((symbol-char-p (index)
             (and (>= index 0) (< index length)
                  (let ((character (char text index)))
                    (or (alphanumericp character)
                        (find character "-*/+_%<>=!?&~^:" :test #'char=))))))
      (loop while (symbol-char-p (1- start)) do (decf start))
      (loop while (symbol-char-p end) do (incf end))
      (when (< start end)
        (subseq text start end)))))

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

(defun lisp-mode-form-bounds (buffer state point)
  "The top-level form span containing POINT, from the revision-keyed cache."
  (let ((revision (doc:document-revision buffer)))
    (unless (eql revision (lisp-mode-state-form-spans-revision state))
      (setf (lisp-mode-state-form-spans state)
            (buffer-form-spans (doc:document-plain-text buffer))
            (lisp-mode-state-form-spans-revision state) revision))
    (let ((last nil)
          (point (max 0 point)))
      (dolist (span (lisp-mode-state-form-spans state)
               (if last
                   (values (car last) (cdr last))
                   (values 0 0)))
        (when (<= point (cdr span))
          (return-from lisp-mode-form-bounds
            (values (car span) (cdr span))))
        (setf last span)))))

(defmethod base:mode-defun-bounds ((mode lisp-mode) (buffer doc:document) point)
  (let ((state (base:buffer-mode-state buffer mode)))
    (if (typep state 'lisp-mode-state)
        (lisp-mode-form-bounds buffer state point)
        (read-buffer-form (doc:document-plain-text buffer) point))))

(base:define-file-type ("lisp" "lsp" "cl" "asd") lisp-mode)
