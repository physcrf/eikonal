;;; 探针：公式是 Lisp 对象——直接从 Lisp 表达式建，和标记导入的结果对照。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(load (merge-pathnames "setup.lisp"
                       (merge-pathnames ".quicklisp/" (user-homedir-pathname))))
(defparameter *workspace* #p"/home/crf/.quicklisp/local-projects/")
(defparameter *fasl* (merge-pathnames "_second-climacs-fasl/" *workspace*))
(setf asdf:*user-cache* (merge-pathnames "user-cache/" *fasl*))
(asdf:initialize-output-translations
 `(:output-translations
   (,(merge-pathnames "**/*.*" *workspace*) ,(merge-pathnames "**/*.*" *fasl*))
   :inherit-configuration))
(asdf:initialize-source-registry
 `(:source-registry (:tree ,*workspace*) :inherit-configuration))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defun size-of (formula)
  (multiple-value-list (eikonal.math:formula-size formula)))

;; Lisp 对象建的公式
(defparameter *quadratic*
  (eikonal.math::make-math-formula
   '(= x (frac (- b) (* 2 a)))
   ))

(format t "~&@@@ 1) 公式对象 = ~s~%" *quadratic*)
(format t "~&@@@ 2) inline-object-p = ~s  presentation 类型 = ~s~%"
        (eikonal.clim.base:inline-object-p *quadratic*)
        (eikonal.clim.base:inline-object-presentation-type *quadratic*))
(format t "~&@@@ 3) 度量 = ~s~%" (size-of *quadratic*))

;; 对几个表达式逐个量
(dolist (expression (list '(+ a b)
                          '(= x (frac (- b) (* 2 a)))
                          '(sqrt (- (^ b 2) (* 4 a c)))
                          '(= x (frac (- b) (sqrt (- (^ b 2) (* 4 a c)))) ( * 2 a))
                          '(big sum i n (frac 1 (^ i 2)))
                          '(matrix (row a b) (row c d))
                          '(delim |(| (frac 1 2) |)|)
                          '(sin x + alpha)
                          '(/ 1 2)
                          "text"
                          '(^ e (* i pi))
                          'frak-A
                          '(forall)
                          '(subset A (cup B C))))
  (handler-case
      (let ((size (size-of (eikonal.math:make-math-formula expression))))
        (format t "~&@@@ [~a] -> ~a ~a ~a~%"
                expression (first size) (second size) (third size)))
    (error (c) (format t "~&@@@ [~a] -> ERROR: ~a~%" expression c))))
(format t "~&@@@ DONE~%")
(finish-output)
