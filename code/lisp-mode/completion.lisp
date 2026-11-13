;;; COMPLETION --- Lisp symbol completion for lisp-mode buffers (LM1 L2/A4).
;;;
;;; The core completion sources only know file paths and buffer words.  This
;;; source turns the token before point into external-symbol candidates from
;;; every package; it is appended to LISP-MODE's completion-functions, so
;;; C-M-i (and TAB in *Lisp REPL*) offers Lisp names as well.
(in-package #:eikonal.lisp-mode)

(defun symbol-token (buffer point)
  "The Lisp token before POINT: (START-COLUMN TOKEN), or NIL."
  (let* ((line (edit:cursor-line-number point))
         (column (edit:cursor-column point))
         (string (base:completion-line-string buffer line)))
    (when (and string (<= column (length string)))
      (let ((start column))
        (loop while (and (plusp start)
                         (let ((character (char string (1- start))))
                           (or (alphanumericp character)
                               (member character
                                       '(#\- #\+ #\* #\/ #\< #\> #\= #\_
                                         #\? #\! #\% #\& #\. #\:)
                                       :test #'char=))))
              do (decf start))
        (let ((token (subseq string start column)))
          (when (plusp (length token))
            (values start token)))))))

(defun lisp-symbol-candidates (token)
  "Sorted unique external symbol names that start with TOKEN (case-insensitive)."
  (let ((prefix (string-upcase token))
        (seen (make-hash-table :test #'equal))
        (names '()))
    (dolist (package (list-all-packages))
      (do-external-symbols (symbol package)
        (let ((name (symbol-name symbol)))
          (when (and (>= (length name) (length prefix))
                     (string= prefix name :end2 (length prefix))
                     (not (gethash name seen)))
            (setf (gethash name seen) t)
            (push name names)))))
    (sort names #'string<)))

(defun completion-lisp-symbols (buffer point)
  "Completion source: Lisp symbols matching the token before POINT."
  (multiple-value-bind (start token) (symbol-token buffer point)
    (when token
      (let ((candidates (lisp-symbol-candidates token)))
        (when candidates
          (base:make-completion-spec
           :start (base:make-completion-position
                   (edit:cursor-line-number point) start)
           :end (base:make-completion-position
                 (edit:cursor-line-number point)
                 (edit:cursor-column point))
           :collection candidates
           :kind :symbol))))))
