;;; 帮助 topic 的模式匹配/apropos（GB1：从 HELP-TOPICS.LISP 拆出）。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; Apropos
;;; ---------------------------------------------------------------------------

(defun help-pattern-match-p (pattern text)
  "按 Emacs 的习惯做大小写不敏感的正则匹配；正则写坏了就退回字面子串。"
  (cond ((or (null text) (zerop (length pattern))) t)
        (t (handler-case
               (not (null (cl-ppcre:scan
                           (cl-ppcre:create-scanner pattern
                                                    :case-insensitive-mode t)
                           text)))
             (error ()
               (not (null (search (string-downcase pattern)
                                  (string-downcase text)))))))))

(defun help-doc-first-line (symbol &optional (kind 'function))
  "SYMBOL 的文档第一行；没有给 NIL。"
  (let ((doc (with-noted-errors () (documentation symbol kind))))
    (when doc
      (let ((first (first (help-split-lines doc))))
        (and first (plusp (length (string-trim '(#\Space #\Tab) first)))
             first)))))

(defun help-apropos-match-p (pattern symbol &key (scope :commands))
  "SYMBOL 是否匹配 PATTERN；SCOPE 决定查名字/显示名/哪种文档。"
  (or (help-pattern-match-p pattern (symbol-name symbol))
      (let ((user-name (with-noted-errors () (help-command-user-name symbol))))
        (and user-name (help-pattern-match-p pattern user-name)))
      (case scope
        (:commands
         (help-pattern-match-p pattern
                               (or (documentation symbol 'function) "")))
        (:variables
         (help-pattern-match-p pattern
                               (or (documentation symbol 'variable) "")))
        (otherwise
         (or (help-pattern-match-p pattern
                                   (or (documentation symbol 'function) ""))
             (help-pattern-match-p pattern
                                   (or (documentation symbol 'variable) "")))))))

(defun help-apropos-candidates (&key (scope :commands))
  "APROPOS 的候选符号。"
  (case scope
    (:commands (help-all-commands))
    (:variables
     (loop for package in (help-packages)
           append (loop for symbol being the symbols of package
                        when (and (eq (symbol-package symbol) package)
                                  (boundp symbol))
                          collect symbol)))
    (otherwise
     (loop for package in (help-packages)
           append (loop for symbol being the symbols of package
                        when (and (eq (symbol-package symbol) package)
                                  (or (fboundp symbol)
                                      (boundp symbol)
                                      (find-class symbol nil)
                                      (base:find-mode symbol)))
                          collect symbol)))))

(defun help-symbol-kind-string (symbol)
  "符号在帮助语言里的类型名。"
  (cond ((help-command-symbol-p symbol) "command")
        ((fboundp symbol) "function")
        ((find-class symbol nil) "class")
        ((base:find-mode symbol) "mode")
        ((or (boundp symbol) (documentation symbol 'variable)) "variable")
        (t "symbol")))

(defun help-out-apropos-result (out symbol scope)
  "写一条 apropos 结果：可点的名字 + 类型 + 文档第一行。"
  (help-out-text out "  ")
  (help-out-link out (if (help-command-symbol-p symbol)
                         (help-command-user-name symbol)
                         (help-symbol-string symbol))
                 (if (help-command-symbol-p symbol)
                     (list :function symbol)
                     (list :symbol symbol)))
  (help-out-text out "  ")
  (help-out-text out (help-symbol-kind-string symbol))
  (help-out-text out "  ")
  (help-out-text out (or (help-doc-first-line
                          symbol
                          (cond ((eq scope :variables) 'variable)
                                ((fboundp symbol) 'function)
                                ((boundp symbol) 'variable)
                                (t 'function)))
                         ""))
  (help-out-line out)
  out)

(defun help-render-apropos (out pattern scope)
  "C-h a / M-x apropos 的结果页。"
  (let ((candidates (help-apropos-candidates :scope scope))
        (matches '()))
    (dolist (symbol candidates)
      (when (help-apropos-match-p pattern symbol :scope scope)
        (push symbol matches)))
    (setf matches (sort (remove-duplicates matches :test #'eq)
                        #'string-lessp :key #'symbol-name))
    (help-out-title out (format nil "Apropos：~a（~a）" pattern
                                (case scope
                                  (:commands "命令")
                                  (:variables "变量")
                                  (otherwise "所有符号"))))
    (if matches
        (progn
          (help-out-field out "匹配数" (length matches))
          (help-out-line out "")
          (dolist (symbol matches)
            (help-out-apropos-result out symbol scope)))
        (help-out-line out "没有匹配。"))
    (help-out-line out "")
    (help-out-line out "匹配的是符号名、命令显示名和文档；正则语法与 Emacs 的 apropos 一样。")
    out))
