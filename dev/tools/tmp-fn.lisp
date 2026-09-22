(load (merge-pathnames "setup.lisp" (merge-pathnames ".quicklisp/" (user-homedir-pathname))))
(defparameter *workspace* #p"/home/crf/.quicklisp/local-projects/")
(defparameter *fasl* (merge-pathnames "_second-climacs-fasl/" *workspace*))
(setf asdf:*user-cache* (merge-pathnames "user-cache/" *fasl*))
(asdf:initialize-output-translations
 `(:output-translations (,(merge-pathnames "**/*.*" *workspace*) ,(merge-pathnames "**/*.*" *fasl*)) :inherit-configuration))
(asdf:initialize-source-registry `(:source-registry (:tree ,*workspace*) :inherit-configuration))
(handler-bind ((warning #'muffle-warning)) (ql:quickload "second-climacs-math" :silent t))
(format t "~&@@@ 一元 ~a 个，二元 ~a，带限 ~a~%"
        (length second-climacs-math::*function-names*)
        (length second-climacs-math::*binary-function-names*)
        (length second-climacs-math::*limit-function-names*))
(dolist (e (list '(sin x) '(cos x) '(exp x) '(log x) '(sin (cos x))
                 '(lim (to x 0) (frac (sin x) x))
                 '(max (in i S) (^ x i))
                 '(div a b) '(mod a b)
                 '(sin) '(det A)))
  (handler-case
      (let ((s (multiple-value-list
                (second-climacs-math:formula-size
                 (second-climacs-math:make-math-formula e)))))
        (format t "~&@@@ ~38s -> ~a wide, ~a tall~%" (format nil "~s" e)
                (first s) (+ (second s) (third s))))
    (error (c) (format t "~&@@@ ~38s -> ERROR ~a~%" (format nil "~s" e) c))))
(format t "~&@@@ DONE~%")
