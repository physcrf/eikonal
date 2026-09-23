;;; find-spell-ref.lisp —— 定位扩展构建里那处 "Component \"spell\" not found"。
;;;
;;; run.lisp 用 (ql:quickload … :silent t) ✗，日志里不会出现「正在编译哪个文件」✗，
;;; 报错又只给出行号与字符偏移（line 34 / position 1640）✗。这里改成不静默，
;;; 并在出错时打完整回溯 —— 回溯里会点名正在处理的文件 ✓。
;;;
;;;   sbcl --non-interactive --load dev/tools/find-spell-ref.lisp
;;;
;;; （ASDF 的前置设置与 run.lisp 一致：fasl 与 user-cache 都落在工作区内。）
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "setup.lisp"
                       (merge-pathnames ".quicklisp/"
                                        (user-homedir-pathname))))

(defvar *workspace* #p"/home/crf/.quicklisp/local-projects/")
(defvar *fasl* (merge-pathnames "_second-climacs-fasl/" *workspace*))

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

;; 让 ASDF 把「正在编译的文件」打出来 ✓
(setf *compile-verbose* t)

(format t "~&@@@LOADING eikonal.extensions（不静默）~%")
(finish-output)

(handler-bind ((error
                 (lambda (condition)
                   (format t "~&@@@CAUGHT ~a : ~a~%" (type-of condition) condition)
                   (sb-debug:print-backtrace :count 40 :stream *standard-output*)
                   (finish-output)
                   (uiop:quit 1))))
  (handler-bind ((warning #'muffle-warning))
    (ql:quickload "eikonal.extensions" :silent nil)))

(format t "~&@@@EXT-OK~%")
(uiop:quit 0)
