;;; 审计 19：张量指标记号（eikonal.math.tensor，tensor/）。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))
(asdf:load-asd (merge-pathnames "base/eikonal.math.base.asd" *root*))
(asdf:load-asd (merge-pathnames "tensor/eikonal.math.tensor.asd" *root*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (asdf:load-system "eikonal.math")
  (asdf:load-system "eikonal.math.base")
  (asdf:load-system "eikonal.math.tensor"))

(defparameter *formula-scale* 2/65536)
(defun formula (node) (eikonal.math:make-math-formula node :scale *formula-scale*))
(defun latex (node) (eikonal.math:formula->latex (formula node)))
(defun width (node) (eikonal.math:formula-size (formula node)))

(check "上指标写成 T^{i}"
       (string= "{T}^{i}"
                (latex (eikonal.math.tensor:tensor "T" :upper '("i")))))

(check "下指标写成 T_{i}"
       (string= "{T}_{i}"
                (latex (eikonal.math.tensor:tensor "T" :lower '("i")))))

(check "上下都有指标时先上后下"
       (string= "{{T}^{ij}}_{k}"
                (latex (eikonal.math.tensor:tensor "T"
                                                    :upper '("i" "j")
                                                    :lower '("k")))))

(check "符号指标按小写（'(i j) 是 i、j）"
       (string= "{T}^{ij}"
                (latex (eikonal.math.tensor:tensor "T" :upper '(i j)))))

(check "张量积 a⊗b"
       (string= "a\\otimes b"
                (latex (eikonal.math.tensor:tensor-product
                        (eikonal.math:var "a") (eikonal.math:var "b")))))

(check "短别名与原命令同义"
       (let ((t1 (eikonal.math.tensor:tensor "T" :upper '("i") :lower '("j")))
             (tp (eikonal.math.tensor:tensor-product
                  (eikonal.math:var "a") (eikonal.math:var "b"))))
         (and (string= (latex (eikonal.math.tensor:tens "T"
                                                         :upper '("i")
                                                         :lower '("j")))
                       (latex t1))
              (string= (latex (eikonal.math.tensor:tprod
                               (eikonal.math:var "a") (eikonal.math:var "b")))
                       (latex tp)))))

(check "张量命令都排得出（宽度为正）"
       (every (lambda (node) (plusp (width node)))
              (list (eikonal.math.tensor:tensor "T" :upper '("i") :lower '("j"))
                    (eikonal.math.tensor:tensor-product
                     (eikonal.math:var "a") (eikonal.math:var "b")))))

(check "tensor 命令表与实现对应"
       (every (lambda (entry)
                (fboundp (intern (string-upcase (first entry))
                                 (find-package "EIKONAL.MATH.TENSOR"))))
              eikonal.math.tensor:*tensor-commands*))

(check "tensor 命令登记成页面操作符，provider 是 tensor"
       (and (eikonal.page:page-operator-p 'eikonal.math.tensor:tensor)
            (equal "eikonal.math.tensor"
                   (eikonal.page:page-operator-provider
                    'eikonal.math.tensor:tensor))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
