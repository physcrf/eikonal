;;; 审计 22：向量/矩阵运算记号（eikonal.math.linear，linear/）。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))
(asdf:load-asd (merge-pathnames "base/eikonal.math.base.asd" *root*))
(asdf:load-asd (merge-pathnames "linear/eikonal.math.linear.asd" *root*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (asdf:load-system "eikonal.math")
  (asdf:load-system "eikonal.math.base")
  (asdf:load-system "eikonal.math.linear"))

(defparameter *formula-scale* 2/65536)
(defun formula (node) (eikonal.math:make-math-formula node :scale *formula-scale*))
(defun latex (node) (eikonal.math:formula->latex (formula node)))
(defun width (node) (eikonal.math:formula-size (formula node)))
(defun v (name) (eikonal.math:var name))

(check "转置 A^⊤"
       (string= "{A}^{\\top}"
                (latex (eikonal.math.linear:transpose (v "A")))))

(check "逆 A^-1"
       (string= "{A}^{-1}"
                (latex (eikonal.math.linear:inverse (v "A")))))

(check "行列式 det(A)"
       (string= "\\det \\left(A\\right)"
                (latex (eikonal.math.linear:determinant (v "A")))))

(check "秩 rank(A)"
       (string= "\\operatorname{rank}\\left(A\\right)"
                (latex (eikonal.math.linear:rank (v "A")))))

(check "点积 a·b"
       (string= "a\\cdot b"
                (latex (eikonal.math.linear:dot (v "a") (v "b")))))

(check "叉积 a×b"
       (string= "a\\times b"
                (latex (eikonal.math.linear:cross (v "a") (v "b")))))

(check "短别名与原命令同义"
       (let ((a (v "A")) (b (v "B")))
         (and (string= (latex (eikonal.math.linear:trans a))
                       (latex (eikonal.math.linear:transpose a)))
              (string= (latex (eikonal.math.linear:inv a))
                       (latex (eikonal.math.linear:inverse a)))
              (string= (latex (eikonal.math.linear:rk a))
                       (latex (eikonal.math.linear:rank a))))))

(check "线性代数命令都排得出（宽度为正）"
       (every (lambda (node) (plusp (width node)))
              (list (eikonal.math.linear:transpose (v "A"))
                    (eikonal.math.linear:inverse (v "A"))
                    (eikonal.math.linear:determinant (v "A"))
                    (eikonal.math.linear:rank (v "A"))
                    (eikonal.math.linear:dot (v "a") (v "b"))
                    (eikonal.math.linear:cross (v "a") (v "b")))))

(check "linear 命令表与实现对应"
       (every (lambda (entry)
                (fboundp (intern (string-upcase (first entry))
                                 (find-package "EIKONAL.MATH.LINEAR"))))
              eikonal.math.linear:*linear-commands*))

(check "linear 命令登记成页面操作符"
       (and (eikonal.page:page-operator-p 'eikonal.math.linear:transpose)
            (equal "eikonal.math.linear"
                   (eikonal.page:page-operator-provider
                    'eikonal.math.linear:transpose))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
