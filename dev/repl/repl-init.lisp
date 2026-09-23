;;; 在沙箱内启动 Common Lisp REPL 的公共前置代码。
;;;
;;; 文件沙箱只允许写入工作区，而 ASDF 默认把 fasl 写进 ~/.cache/common-lisp，
;;; 会直接报 "Can't create directory" 而失败。这里把编译产物和 ASDF 用户缓存
;;; 都重定向到工作区的 _dsh-fasl/，并把本目录注册为源码树。
;;;
;;; 用法：
;;;   sbcl --noinform --load repl-init.lisp
;;;   echo '(asdf:load-system :cluffer)' | sbcl --noinform --load repl-init.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "setup.lisp"
                       (merge-pathnames ".quicklisp/"
                                        (user-homedir-pathname))))

(defparameter *workspace* #p"/home/crf/.quicklisp/local-projects/")
(defparameter *fasl* (merge-pathnames "_dsh-fasl/" *workspace*))

(ensure-directories-exist *fasl*)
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

(format t "~&;;; repl-init: ~a ~a, fasl -> ~a~%"
        (lisp-implementation-type) (lisp-implementation-version) *fasl*)
