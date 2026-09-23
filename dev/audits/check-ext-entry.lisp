;;; 验证扩展入口自成一体：从一个干净镜像只加载 second-climacs-extensions，
;;; 核心应被它按依赖自动带进来，并且 ".lisp" 已经指向 CL 视图。
;;;   sbcl --non-interactive --load check-ext-entry.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "setup.lisp"
                       (merge-pathnames ".quicklisp/"
                                        (user-homedir-pathname))))

(defparameter *workspace* #p"/home/crf/.quicklisp/local-projects/")
(defparameter *fasl* (merge-pathnames "_second-climacs-fasl/" *workspace*))

(setf asdf:*user-cache* (merge-pathnames "user-cache/" *fasl*))
(asdf:initialize-output-translations
 `(:output-translations
   (,(merge-pathnames "**/*.*" *workspace*)
    ,(merge-pathnames "**/*.*" *fasl*))
   :inherit-configuration))
(asdf:initialize-source-registry
 `(:source-registry
   (:tree ,*workspace*)
   :inherit-configuration))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.extensions" :silent t))

(defun loaded-p (name)
  (let ((system (asdf:find-system name nil)))
    (and system (asdf:component-loaded-p system))))

(format t "~&@@@ 只加载扩展: 核心已加载 = ~a, 扩展已加载 = ~a~%"
        (loaded-p "eikonal.clim")
        (loaded-p "eikonal.clim.common.lisp.view"))
(format t "~&@@@ view-class \"lisp\" = ~a~%"
        (funcall (fdefinition (find-symbol "VIEW-CLASS" "EIKONAL.BASE"))
                 "lisp"))
(format t "~&@@@ DONE~%")
(finish-output)
