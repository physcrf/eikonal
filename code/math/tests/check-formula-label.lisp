;;; 审计：公式编号/标签（P7 余项的第一片）。
;;;
;;;   sbcl --non-interactive --load check-formula-label.lisp
;;;
;;; 覆盖：构造/规范化、页面写回（MAKE-LOAD-FORM）保留、LaTeX 环境导出、
;;; 非法标签拒绝。引用（\ref 解析）与自动编号仍不在本片。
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

(let ((formula (eikonal.math:make-math-formula
                (eikonal.math:var "x") :label "  eq:one  " :number 3)))
  (check "标签去首尾空白" (string= "eq:one" (eikonal.math:formula-label formula))
         (eikonal.math:formula-label formula))
  (check "数字编号规范成字符串" (string= "3" (eikonal.math:formula-number formula))
         (eikonal.math:formula-number formula))
  (check "无环境时仍是纯片段"
         (string= "x" (eikonal.math:formula->latex formula))
         (eikonal.math:formula->latex formula))
  (check "equation + 编号用 equation* 和 tag"
         (string= "\\begin{equation*}x\\tag{3}\\label{eq:one}\\end{equation*}"
                  (eikonal.math:formula->latex formula :environment :equation))
         (eikonal.math:formula->latex formula :environment :equation)))

(let ((formula (eikonal.math:make-math-formula
                (eikonal.math:var "y") :label "eq:two")))
  (check "无编号时用普通 equation"
         (string= "\\begin{equation}y\\label{eq:two}\\end{equation}"
                  (eikonal.math:formula->latex formula :environment :equation))
         (eikonal.math:formula->latex formula :environment :equation)))

;;; 页面写回：MAKE-LOAD-FORM 必须保留标签/编号。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:var "z") :label "eq:roundtrip" :number "7"))
       (form (eikonal.math::make-load-form formula))
       (*package* (find-package '#:cl-user))
       (copy (eval form)))
  (check "MAKE-LOAD-FORM 保留标签"
         (string= "eq:roundtrip" (eikonal.math:formula-label copy))
         (eikonal.math:formula-label copy))
  (check "MAKE-LOAD-FORM 保留编号"
         (string= "7" (eikonal.math:formula-number copy))
         (eikonal.math:formula-number copy)))

;;; 空标签/编号规范成 NIL。
(let ((formula (eikonal.math:make-math-formula
                (eikonal.math:var "w") :label "   " :number "")))
  (check "空标签 -> NIL" (null (eikonal.math:formula-label formula))
         (eikonal.math:formula-label formula))
  (check "空编号 -> NIL" (null (eikonal.math:formula-number formula))
         (eikonal.math:formula-number formula)))

;;; 非法标签拒绝（会写进 LaTeX，不能带花括号/反斜杠）。
(let ((message (handler-case
                    (progn (eikonal.math:make-math-formula
                            (eikonal.math:var "x") :label "eq:{bad}")
                           nil)
                  (error (condition) (princ-to-string condition)))))
  (check "带花括号的标签报错" (and message (search "花括号" message)) message))

(report-audit :label "公式编号/标签")
(if (zerop *failures*)
    (progn (format t "~&@@@ FORMULA-LABEL-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FORMULA-LABEL-FAILED~%") (uiop:quit 1)))
