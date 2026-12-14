;;; 审计：公式模板调色板（P4 状态缺口）。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))
(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.math"))

(let* ((items (eikonal.math::formula-template-palette-items))
       (names (mapcar (lambda (item) (getf (rest item) :value)) items)))
  (check "调色板覆盖全部模板名（含显式重音）"
         (= (length names)
            (+ (length eikonal.math::+formula-template-names+)
               (length eikonal.math::+formula-accent-template-names+)))
         (length names))
  (check "每个菜单项都有 说明 — name 标签"
         (every (lambda (item) (search " — " (first item))) items)
         (first items))
  (check "选项值都是已知模板"
         (every (lambda (name)
                  (member name (append eikonal.math::+formula-template-names+
                                       eikonal.math::+formula-accent-template-names+)
                          :test #'string=))
                names)
         names)
  (check "frac 有中文说明"
         (let ((item (find "frac" items
                            :key (lambda (item) (getf (rest item) :value))
                            :test #'string=)))
           (and item (search "分式" (first item))))
         (first (find "frac" items :key (lambda (item) (getf (rest item) :value))
                      :test #'string=))))

;;; 显式重音模板：进调色板，但不进自动识别。
(check "调色板包含显式重音模板 hat"
       (find "hat" (eikonal.math::formula-template-palette-items)
             :key (lambda (item) (getf (rest item) :value)) :test #'string=)
       nil)

(let ((name "tilde"))
  (multiple-value-bind (node focus)
      (eikonal.math::formula-accent-template name)
    (check "重音模板造出 \\tilde{空槽} 并聚焦内容"
           (and (string= "\\tilde{\\square}" (eikonal.math:node->latex node))
                (equal '(1) focus))
           (list (eikonal.math:node->latex node) focus))))

(let ((kind (eikonal.math::formula-input-token-kind
             (eikonal.math::classify-formula-token "hat" :boundary-p t))))
  (check "hat 在键入路径仍是普通值，不自动变模板"
         (not (eq kind :template))
         kind))

(check "hat 仍不走符号表路径"
       (null (eikonal.math::formula-symbol-for-name "hat" *package*))
       nil)

(check "调色板命令已定义"
       (fboundp (find-symbol "FORMULA-TEMPLATE-PALETTE" :eikonal.math))
       nil)

(report-audit :label "模板调色板")
(if (zerop *failures*)
    (progn (format t "~&@@@ TEMPLATE-PALETTE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ TEMPLATE-PALETTE-FAILED~%") (uiop:quit 1)))
