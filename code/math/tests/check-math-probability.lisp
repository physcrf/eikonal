;;; 审计 20：概率与统计记号（eikonal.math.probability，probability/）。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))
(asdf:load-asd (merge-pathnames "base/eikonal.math.base.asd" *root*))
(asdf:load-asd (merge-pathnames "probability/eikonal.math.probability.asd" *root*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (asdf:load-system "eikonal.math")
  (asdf:load-system "eikonal.math.base")
  (asdf:load-system "eikonal.math.probability"))

(defparameter *formula-scale* 2/65536)
(defun formula (node) (eikonal.math:make-math-formula node :scale *formula-scale*))
(defun latex (node) (eikonal.math:formula->latex (formula node)))
(defun width (node) (eikonal.math:formula-size (formula node)))
(defun v (name) (eikonal.math:var name))

(check "期望 E[X]"
       (string= "\\mathbb{E}\\left[X\\right]"
                (latex (eikonal.math.probability:expect (v "X")))))

(check "方差 Var(X)"
       (string= "\\operatorname{Var}\\left(X\\right)"
                (latex (eikonal.math.probability:variance (v "X")))))

(check "协方差 Cov(X,Y)"
       (string= "\\operatorname{Cov}\\left(X,Y\\right)"
                (latex (eikonal.math.probability:covariance (v "X") (v "Y")))))

(check "标准差 SD(X)"
       (string= "\\operatorname{SD}\\left(X\\right)"
                (latex (eikonal.math.probability:standard-deviation (v "X")))))

(check "概率 P(A)"
       (string= "\\mathbb{P}\\left(A\\right)"
                (latex (eikonal.math.probability:probability (v "A")))))

(check "条件概率 P(A|B)"
       (string= "\\mathbb{P}\\left(A\\middle|B\\right)"
                (latex (eikonal.math.probability:conditional (v "A") (v "B")))))

(check "正态分布缺省 N(μ, σ²)"
       (string= "\\mathcal{N}\\left(\\mu,{\\sigma}^{2}\\right)"
                (latex (eikonal.math.probability:normal))))

(check "二项分布 Bin(n,p)"
       (string= "\\operatorname{Bin}\\left(n,p\\right)"
                (latex (eikonal.math.probability:binomial (v "n") (v "p")))))

(check "Poisson 分布 Pois(λ)"
       (string= "\\operatorname{Pois}\\left(\\lambda\\right)"
                (latex (eikonal.math.probability:poisson (v "lambda")))))

(check "均匀分布 U(a,b)"
       (string= "\\mathcal{U}\\left(a,b\\right)"
                (latex (eikonal.math.probability:uniform (v "a") (v "b")))))

(check "短别名与原命令同义"
       (let ((x (v "X")) (y (v "Y")) (a (v "A")) (b (v "B")))
         (and (string= (latex (eikonal.math.probability:cov x y))
                       (latex (eikonal.math.probability:covariance x y)))
              (string= (latex (eikonal.math.probability:std x))
                       (latex (eikonal.math.probability:standard-deviation x)))
              (string= (latex (eikonal.math.probability:prob a))
                       (latex (eikonal.math.probability:probability a)))
              (string= (latex (eikonal.math.probability:cprob a b))
                       (latex (eikonal.math.probability:conditional a b))))))

(check "概率命令都排得出（宽度为正）"
       (every (lambda (node) (plusp (width node)))
              (list (eikonal.math.probability:expect (v "X"))
                    (eikonal.math.probability:variance (v "X"))
                    (eikonal.math.probability:covariance (v "X") (v "Y"))
                    (eikonal.math.probability:conditional (v "A") (v "B"))
                    (eikonal.math.probability:normal)
                    (eikonal.math.probability:binomial (v "n") (v "p"))
                    (eikonal.math.probability:poisson (v "lambda"))
                    (eikonal.math.probability:uniform (v "a") (v "b")))))

(check "probability 命令表与实现对应"
       (every (lambda (entry)
                (fboundp (intern (string-upcase (first entry))
                                 (find-package "EIKONAL.MATH.PROBABILITY"))))
              eikonal.math.probability:*probability-commands*))

(check "probability 命令登记成页面操作符"
       (and (eikonal.page:page-operator-p 'eikonal.math.probability:expect)
            (equal "eikonal.math.probability"
                   (eikonal.page:page-operator-provider
                    'eikonal.math.probability:expect))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
