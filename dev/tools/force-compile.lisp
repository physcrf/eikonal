;;; dev/tools/force-compile.lisp — 强制重新编译整套系统，检查编译期错误。
;;;
;;; 为什么需要它：日常构建走 fasl 缓存 ✓，改过的文件才会重编；
;;; 但改的是**宏 / 包 / 系统定义**时，缓存可能掩盖问题 ✗，
;;; 所以合并前用它把所有组件强制重编一遍 ✓。
;;;
;;;   sbcl --non-interactive --load dev/tools/force-compile.lisp
;;;
;;; 退出码 0 = 编译通过 ✓；非 0 = 有编译错误 ✗。
;;; （ASDF 的前置设置与 run.lisp 一致：fasl 与 user-cache 都落在工作区内。）

;;; 这个脚本本身在 CL-USER 里跑 ✓。
(cl:in-package #:cl-user)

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

(defparameter *targets*
  '("eikonal.clim" "eikonal.extensions"))

(handler-bind ((warning #'muffle-warning))
  (dolist (name *targets*)
    (handler-case
        (progn
          (asdf:compile-system name :force t)
          (format t "~&@@@ 编译通过：~a~%" name))
      (error (c)
        (format t "~&@@@ 编译失败：~a —— ~a~%" name c)
        (uiop:quit 1)))))

(format t "~&@@@ 全部强制编译通过~%")
(uiop:quit 0)
