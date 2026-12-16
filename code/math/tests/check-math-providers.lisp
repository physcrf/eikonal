;;; 审计 23：数学领域包的页面操作符 provider 互不冲突。
;;;
;;;   sbcl --non-interactive --load check-math-providers.lisp
;;;
;;; 页面命名空间按符号名 import；两个 provider 登记同名不同符号会报冲突。
;;; 这里把 eikonal.math 与全部领域包一起 require 一次，守住 TR / TR*
;;; （tr 默认小写、tr* 大写）这类大小写撞名，以及以后新增命令时的撞名。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))
(dolist (path '("base/eikonal.math.base.asd"
                "notation/eikonal.math.notation.asd"
                "calculus/eikonal.math.calculus.asd"
                "quantum/eikonal.math.quantum.asd"
                "tensor/eikonal.math.tensor.asd"
                "units/eikonal.math.units.asd"
                "probability/eikonal.math.probability.asd"
                "chemistry/eikonal.math.chemistry.asd"
                "linear/eikonal.math.linear.asd"))
  (asdf:load-asd (merge-pathnames path *root*)))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (dolist (system '("eikonal.math"
                    "eikonal.math.base"
                    "eikonal.math.notation"
                    "eikonal.math.calculus"
                    "eikonal.math.quantum"
                    "eikonal.math.tensor"
                    "eikonal.math.units"
                    "eikonal.math.probability"
                    "eikonal.math.chemistry"
                    "eikonal.math.linear"))
    (asdf:load-system system)))

(defparameter *all-providers*
  '("eikonal.math"
    "eikonal.math.notation"
    "eikonal.math.calculus"
    "eikonal.math.quantum"
    "eikonal.math.tensor"
    "eikonal.math.units"
    "eikonal.math.probability"
    "eikonal.math.chemistry"
    "eikonal.math.linear"))

(check "全部 provider 一起建页面命名空间不冲突"
       (let ((package (eikonal.page:make-page-namespace *all-providers*)))
         (and (packagep package)
              (eq (find-symbol "TR" package) 'eikonal.math.quantum:tr)
              (eq (find-symbol "TR*" package) 'eikonal.math.quantum:tr*)
              (eq (find-symbol "EXPVAL" package) 'eikonal.math.quantum:expval)
              (eq (find-symbol "EXPVAL*" package) 'eikonal.math.quantum:expval*)
              (eq (find-symbol "EV*" package) 'eikonal.math.quantum:ev*)
              (eq (find-symbol "TENSOR" package) 'eikonal.math.tensor:tensor)
              (eq (find-symbol "EXPECT" package) 'eikonal.math.probability:expect)
              (eq (find-symbol "FORMULA" package) 'eikonal.math.chemistry:formula)
              (eq (find-symbol "TRANSPOSE" package) 'eikonal.math.linear:transpose)
              (eq (find-symbol "QUANTITY" package) 'eikonal.math.units:quantity)
              (eq (find-symbol "QTY" package) 'eikonal.math.notation:qty)
              (eq (find-symbol "DV" package) 'eikonal.math.calculus:dv)
              (eq (find-symbol "BRA" package) 'eikonal.math.quantum:bra)
              (eq (find-symbol "MATHBB" package) 'eikonal.math:mathbb))))

(check "各领域命令的 provider 是它自己的系统名"
       (every (lambda (pair)
                (equal (car pair)
                       (eikonal.page:page-operator-provider (cdr pair))))
              '(("eikonal.math" . eikonal.math:mathbb)
                ("eikonal.math.notation" . eikonal.math.notation:qty)
                ("eikonal.math.calculus" . eikonal.math.calculus:dv)
                ("eikonal.math.quantum" . eikonal.math.quantum:bra)
                ("eikonal.math.tensor" . eikonal.math.tensor:tensor)
                ("eikonal.math.units" . eikonal.math.units:quantity)
                ("eikonal.math.probability" . eikonal.math.probability:expect)
                ("eikonal.math.chemistry" . eikonal.math.chemistry:formula)
                ("eikonal.math.linear" . eikonal.math.linear:transpose))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
