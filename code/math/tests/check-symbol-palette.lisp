;;; 审计：符号补全浮层（菜单候选）。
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

(let ((items (eikonal.math::formula-symbol-palette-items "al")))
  (check "前缀 al 的候选包含 alpha"
         (find "alpha" items :key (lambda (item) (getf (rest item) :value))
               :test #'string=)
         items)
  (check "菜单项值是符号名"
         (every (lambda (item)
                  (stringp (getf (rest item) :value)))
                items)
         items))
(check "没有前缀时不给候选"
       (null (eikonal.math::formula-symbol-palette-items ""))
       nil)
(check "空 NIL 前缀也不给候选"
       (null (eikonal.math::formula-symbol-palette-items nil))
       nil)
(let ((items (eikonal.math::formula-symbol-palette-items "a" 3)))
  (check "limit 生效" (<= (length items) 3) (length items)))
(check "大小写不敏感"
       (find "alpha" (eikonal.math::formula-symbol-palette-items "AL")
             :key (lambda (item) (getf (rest item) :value)) :test #'string=)
       nil)
(check "符号调色板命令已定义"
       (fboundp (find-symbol "FORMULA-SYMBOL-PALETTE" :eikonal.math))
       nil)

(report-audit :label "符号补全浮层")
(if (zerop *failures*)
    (progn (format t "~&@@@ SYMBOL-PALETTE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ SYMBOL-PALETTE-FAILED~%") (uiop:quit 1)))
