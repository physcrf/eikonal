;;; FONT-LOCK.LISP --- line-based comment/string highlighting for LISP-MODE.
;;;
;;; This is deliberately a whole-buffer scan on mode entry, not an incremental
;;; matcher.  It covers the two high-value spans (comments and strings); a
;;; proper jit-lock comes with L3.
;;;
;;; The decorations carry :face; `clim-style-context` resolves them into the
;;; CLIM style/ink used by the surface and the exporters (V1).
(cl:in-package #:eikonal.lisp-mode)

(defparameter +keyword-names+
  '("defun" "defmacro" "defvar" "defparameter" "defconstant" "defgeneric"
    "defmethod" "defclass" "defstruct" "defpackage" "in-package" "lambda"
    "let" "let*" "flet" "labels" "if" "when" "unless" "cond" "case" "loop"
    "do" "dolist" "dotimes" "progn" "prog1" "handler-case" "handler-bind"
    "restart-case" "multiple-value-bind" "destructuring-bind" "values"))

(defparameter +definition-keywords+
  '("defun" "defmacro" "defgeneric" "defmethod" "defclass" "defstruct"
    "defvar" "defparameter" "defconstant" "defpackage" "in-package"
    "define-condition" "defsystem")
  "Keywords whose next token is a definition name; highlighted structurally.")

(defparameter +package-keywords+
  '("defpackage" "in-package")
  "Definition keywords whose name is a package designator.")

;; :FACE 装饰由 `clim-style-context` 解析（V1）；注释/字符串等面颜色可见。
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

(defun %token-char-p (character)
  (or (alphanumericp character)
      (find character "-*/+_%<>=!?&~^" :test #'char=)))

(defun %name-char-p (character)
  "Token chars plus COLON, for the name after DEFUN / IN-PACKAGE."
  (or (%token-char-p character) (char= character #\:)))

(defun %next-name-span (line start)
  "The next token after START on LINE, as (VALUES START END); NIL if none."
  (let ((length (length line)))
    (loop while (and (< start length)
                     (not (%name-char-p (char line start))))
          do (incf start))
    (when (< start length)
      (let ((end start))
        (loop while (and (< end length)
                         (%name-char-p (char line end)))
              do (incf end))
        (values start end)))))

(defun %covered-p (decorations row column)
  "Is COLUMN on ROW inside a comment/string decoration?"
  (some (lambda (decoration)
          (let ((attributes (base:decoration-attributes decoration)))
            (and (member (getf attributes :face)
                         '(:lisp-comment :lisp-string)
                         :test #'eq)
                 (let ((start-line (base:decoration-start-line decoration))
                       (end-line (base:decoration-end-line decoration)))
                   (and (<= start-line row end-line)
                        (or (< start-line row)
                            (<= (base:decoration-start-column decoration) column))
                        (or (< row end-line)
                            (> (base:decoration-end-column decoration) column)))))))
        decorations))

(defun %scan-keywords (buffer line row)
  "Decorate keyword tokens on LINE at ROW, skipping comment/string spans."
  (let ((length (length line))
        (position 0)
        (decorations (base:buffer-decorations buffer)))
    (loop while (< position length)
          do (let ((character (char line position)))
               (if (%token-char-p character)
                   (let ((start position))
                     (loop while (and (< position length)
                                      (%token-char-p (char line position)))
                           do (incf position))
                     (let* ((token (subseq line start position))
                            (keyword (string-downcase token)))
                       (when (and (member keyword +keyword-names+
                                          :test #'string=)
                                  (not (%covered-p decorations row start)))
                         (%add-span buffer row start position :lisp-keyword)
                         ;; Structural slice: the token after a defining form is
                         ;; a name, not ordinary text.  Line-local; a name on the
                         ;; next line stays plain for now.
                         (when (member keyword +definition-keywords+
                                       :test #'string=)
                           (multiple-value-bind (name-start name-end)
                               (%next-name-span line position)
                             (when (and name-start
                                        (not (%covered-p decorations row name-start)))
                               (%add-span
                                buffer row name-start name-end
                                (if (member keyword +package-keywords+
                                            :test #'string=)
                                    :lisp-package-name
                                    :lisp-function-name))))))))
                   (incf position))))))

(defun %buffer-lines (buffer)
  (uiop:split-string (doc:document-plain-text buffer)
                     :separator '(#\Newline)))

(defun font-lock-buffer (buffer)
  "Recompute LISP-MODE's decorations for BUFFER; answer (LINES STARTS END)."
  (base:remove-decorations-with-tag buffer :lisp-font-lock)
  (let* ((lines (%buffer-lines buffer))
         (starts (make-array (length lines) :initial-element nil))
         (in-block-p nil))
    (loop for line in lines
          for row from 0
          do (setf (aref starts row) in-block-p
                   in-block-p (%scan-line buffer line row in-block-p)))
    (loop for line in lines
          for row from 0
          do (%scan-keywords buffer line row))
    (values lines starts in-block-p)))

(defun font-lock-buffer-changed (buffer state)
  "Rescan from the first changed line to the end; keep the prefix decorations."
  (let* ((old (lisp-mode-state-font-lock-lines state))
         (new (%buffer-lines buffer))
         (start (or (mismatch old new :test #'string=)
                    (min (length old) (length new)))))
    (when (or (< start (length old)) (< start (length new)))
      (setf (base:buffer-decorations buffer)
            (remove-if (lambda (decoration)
                         (and (eq (getf (base:decoration-attributes decoration)
                                        :tag)
                                  :lisp-font-lock)
                              (>= (base:decoration-end-line decoration) start)))
                       (base:buffer-decorations buffer)))
      (let* ((starts (adjust-array
                      (copy-seq (or (lisp-mode-state-block-starts state)
                                    (make-array 0)))
                      (length new) :initial-element nil))
             (in-block-p (if (> start 0)
                             (if (< start (length old))
                                 (aref starts start)
                                 (lisp-mode-state-block-end state))
                             nil)))
        (loop for line in (nthcdr start new)
              for row from start
              do (setf (aref starts row) in-block-p
                       in-block-p (%scan-line buffer line row in-block-p)))
        (loop for line in (nthcdr start new)
              for row from start
              do (%scan-keywords buffer line row))
        (setf (lisp-mode-state-font-lock-lines state) new
              (lisp-mode-state-block-starts state) starts
              (lisp-mode-state-block-end state) in-block-p)))
    buffer))
