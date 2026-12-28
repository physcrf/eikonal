;;; EVAL-DIAGNOSTICS --- turn reader/symbol failures into a next action.
;;;
;;; CF1.5: the biggest chat failure group was an agent guessing an internal or
;;; mistyped package symbol.  EVAL and LISP-INSPECT already return a condition
;;; and a next step is more useful than making the agent retry the same guess.
;;; These helpers never evaluate or intern the guessed symbol.
(cl:in-package #:eikonal.editor.platform)

(defparameter *eval-diagnostic-suggestion-limit* 3)

(defun %eval-diagnostic-distance (left right)
  (let* ((left (string left))
         (right (string right))
         (left-length (length left))
         (right-length (length right))
         (previous (make-array (1+ right-length)))
         (current (make-array (1+ right-length))))
    (loop for column from 0 to right-length
          do (setf (aref previous column) column))
    (loop for row from 1 to left-length
          do (setf (aref current 0) row)
             (loop for column from 1 to right-length
                   for cost = (if (char= (char left (1- row))
                                         (char right (1- column)))
                                  0 1)
                   do (setf (aref current column)
                            (min (1+ (aref current (1- column)))
                                 (1+ (aref previous column))
                                 (+ (aref previous (1- column)) cost))))
             (rotatef previous current))
    (aref previous right-length)))

(defun %eval-diagnostic-score (query candidate)
  "Smaller is closer; a contained name beats a merely similar spelling."
  (let ((query (string-upcase query))
        (candidate (string-upcase candidate)))
    (cond
      ((string= query candidate) 0)
      ((search query candidate)
       (+ -0.5 (/ (- (length candidate) (length query))
                  (float (max 1 (length candidate))))))
      ((search candidate query)
       (+ 0.25 (/ (- (length query) (length candidate))
                  (float (max 1 (length query))))))
      (t
       (/ (%eval-diagnostic-distance query candidate)
          (float (max 1 (length query) (length candidate))))))))

(defun %eval-diagnostic-nearest (target candidates &key (limit 3))
  (let ((scored (loop for candidate in candidates
                      for score = (%eval-diagnostic-score target candidate)
                      when (< score 0.65)
                        collect (cons score candidate))))
    (mapcar #'cdr
            (subseq (stable-sort scored
                                 (lambda (left right)
                                   (or (< (car left) (car right))
                                       (and (= (car left) (car right))
                                            (string-lessp (cdr left) (cdr right))))))
                    0 (min limit (length scored))))))

(defun %eval-diagnostic-packages (target)
  (let ((names (loop for package in (list-all-packages)
                     for name = (package-name package)
                     unless (string-equal name target)
                       collect name)))
    (%eval-diagnostic-nearest target names
                              :limit *eval-diagnostic-suggestion-limit*)))

(defun %eval-diagnostic-exported-symbols (symbol-name)
  (let ((name (string-upcase symbol-name))
        (packages '()))
    (dolist (package (list-all-packages))
      (multiple-value-bind (symbol status)
          (find-symbol name package)
        (when (and symbol
                   (eq status :external)
                   (eq (symbol-package symbol) package))
          (pushnew (package-name package) packages :test #'string=))))
    (sort packages #'string-lessp)))

(defun %eval-diagnostic-exported-names (package-name)
  (let ((package (find-package package-name)))
    (when package
      (loop for symbol being the external-symbols of package
            unless (member (symbol-name symbol) '("NIL" "T"))
              collect (symbol-name symbol)))))

(defun %eval-diagnostic-symbol-hint (symbol-name package-name &key missing-p)
  "Next steps for a symbol that is not external (or missing) in PACKAGE-NAME."
  (let* ((other-packages (%eval-diagnostic-exported-symbols symbol-name))
         (same-names (loop for package in other-packages
                           repeat *eval-diagnostic-suggestion-limit*
                           collect (format nil "~a:~a"
                                           package (string-upcase symbol-name))))
         (nearest (unless same-names
                    (remove symbol-name
                            (%eval-diagnostic-nearest
                             symbol-name
                             (%eval-diagnostic-exported-names package-name)
                             :limit *eval-diagnostic-suggestion-limit*)
                            :test #'string=))))
    (with-output-to-string (out)
      (format out "~%符号查找建议：")
      (if missing-p
          (format out "~a 里没有 ~a。" package-name symbol-name)
          (format out "~a 里的 ~a 是内部符号（未导出），不是笔误可以猜的名字。"
                  package-name symbol-name))
      (when same-names
        (format out "已加载包里有导出同名符号：~{~a~^, ~}。"
                same-names))
      (when nearest
        (format out "该包里相近的导出符号：~{~a~^, ~}。" nearest))
      (format out "先查公开面：lisp-inspect {op:\"apropos\", pattern:\"~a\", package:\"~a\"}；~%~
                  或看具体符号：lisp-inspect {op:\"describe\", name:\"~a\", package:\"~a\"}。"
              symbol-name package-name symbol-name package-name)
      (when same-names
        (format out " 已经导出的同名符号优先用带包限定的名字（例如 ~a）。" (first same-names))))))

(defun %eval-diagnostic-package-hint (package-name)
  (let ((packages (%eval-diagnostic-packages package-name)))
    (with-output-to-string (out)
      (format out "~%包查找建议：当前 image 没有 ~a 这个包；不要猜内部/未加载的包名。"
              package-name)
      (when packages
        (format out " 相近的已加载包：~{~a~^, ~}。" packages))
      (format out " 用 lisp-inspect {op:\"apropos\", pattern:\"~a\"} 查已加载符号，~%~
                  或用 lisp-inspect {op:\"system\"} 查系统；需要具体符号时先 lisp-inspect {op:\"describe\"}。"
              package-name))))

(defun %eval-diagnostic-split-name (name)
  "Split a printed symbol name into (VALUES PACKAGE-NAME SYMBOL-NAME)."
  (let* ((name (string-upcase
                (string-trim '(#\Space #\Tab #\Newline #\Return) name)))
         (double (search "::" name))
         (single (and (null double) (position #\: name))))
    (cond
      (double (values (subseq name 0 double)
                      (string-left-trim ":" (subseq name (+ double 2)))))
      (single (values (subseq name 0 single)
                      (string-left-trim ":" (subseq name (1+ single)))))
      (t (values nil name)))))

(defun %eval-diagnostic-reader-parts (condition)
  "Return (VALUES KIND PACKAGE-NAME SYMBOL-NAME) for a reader package error."
  (handler-case
      (let* ((control (string-downcase
                       (princ-to-string (simple-condition-format-control condition))))
             (arguments (simple-condition-format-arguments condition))
             (package-slot (slot-value condition 'package)))
        (cond
          ((or (search "does not exist" control)
               (stringp package-slot))
           (values :package
                   (if (stringp package-slot)
                       package-slot
                       (first arguments))
                   nil))
          ((search "not external" control)
           (values :unexported
                   (if (second arguments)
                       (princ-to-string (second arguments))
                       (and (typep package-slot 'package)
                            (package-name package-slot)))
                   (first arguments)))
          ((search "not found" control)
           (values :symbol
                   (if (second arguments)
                       (princ-to-string (second arguments))
                       (and (typep package-slot 'package)
                            (package-name package-slot)))
                   (first arguments)))
          (t (values nil nil nil))))
    (error () (values nil nil nil))))

(defun %eval-diagnostic-text (condition)
  "Extra agent-facing guidance for CONDITION, or NIL when it is unrelated.

Only reads package/symbol metadata from the condition and loaded packages.  It
never evaluates, interns, or resolves the guessed symbol."
  (handler-case
      (cond
        ((typep condition 'sb-int:simple-reader-package-error)
         (multiple-value-bind (kind package-name symbol-name)
             (%eval-diagnostic-reader-parts condition)
           (case kind
             (:package (%eval-diagnostic-package-hint
                        (princ-to-string package-name)))
             (:unexported
              (%eval-diagnostic-symbol-hint
               (princ-to-string symbol-name)
               (princ-to-string package-name)))
             (:symbol
              (%eval-diagnostic-symbol-hint
               (princ-to-string symbol-name)
               (princ-to-string package-name) :missing-p t)))))
        (t
         (let ((text (princ-to-string condition)))
           (cond
             ((search "There is no applicable method" text)
              (let* ((marker
                       (cond ((search "STANDARD-GENERIC-FUNCTION " text)
                              "STANDARD-GENERIC-FUNCTION ")
                             ((search "generic function " text)
                              "generic function ")))
                     (start (and marker (search marker text)))
                     (name (and start
                                (let* ((begin (+ start (length marker)))
                                       (end (position-if
                                             (lambda (character)
                                               (member character
                                                       '(#\Space #\Newline #\Tab #\>)))
                                             text :start begin)))
                                  (subseq text begin (or end (length text)))))))
                (format nil "~%方法查找建议：用 lisp-inspect {op:\"methods\", name:\"~a\"} ~
                      查看现有泛型方法/签名；不要猜内部泛型或参数类型。"
                        (or name "?"))))
             ((search "There is no class named" text)
              (format nil "~%类查找建议：用 lisp-inspect {op:\"apropos\", pattern:\"<类名>\"} 或 {op:\"describe\"} 查已导出的类名和包；不要猜内部类。"))
             ((search "The function " text)
              (let* ((start (search "The function " text))
                     (begin (+ start (length "The function ")))
                     (end (position-if
                           (lambda (character)
                             (member character '(#\Space #\Newline #\Tab)))
                           text :start begin))
                     (name (subseq text begin (or end (length text)))))
                (if (and name (plusp (length name)))
                    (multiple-value-bind (package-name symbol-name)
                        (%eval-diagnostic-split-name name)
                      (%eval-diagnostic-symbol-hint
                       symbol-name
                       (or (and package-name
                                (find-package package-name)
                                (package-name (find-package package-name)))
                           (package-name *package*))
                       :missing-p t))
                    "符号查找建议：先 lisp-inspect {op:\"apropos\"} / {op:\"describe\"} 查公开符号。")))
             (t nil)))))
    (error () nil)))
