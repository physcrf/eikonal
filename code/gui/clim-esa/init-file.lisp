;;; 用户初始化文件：像 .emacs 一样，编辑器启动时把 ~/.eikonal.d/config.lisp 当 Lisp 读进来跑。
;;;
;;; 以前这台机器把配置当 **shell 环境文件**（run.sh 用 `.` source），只能设环境变量，
;;; 写不了配置。现在它是 Lisp：EIKONAL 启动时 LOAD-INIT-FILE 读它，里面可以用
;;; (setf (uiop:getenv "…") "…") 设凭据，也可以调编辑器自己的函数改配置。
;;;
;;; 读的时候 *PACKAGE* 绑到 CL-USER，用户写不带包名的 (setf …) 即可；文件里也可以自己
;;; (in-package …)。配置放在家目录的子目录里（像 .emacs.d），首选
;;; ~/.eikonal.d/config.lisp；旧的 ~/.eikonalrc、以及更旧的 XDG 位置
;;; ~/.config/eikonal/init.lisp 依次兜底。
;;;
;;; 初始化文件报错不该让编辑器开不了窗（否则改错一个字就进不去、也没法改回来）：错误
;;; 打到 *ERROR-OUTPUT* 后继续启动，和 Emacs 对 init file 的做法一致。
(cl:in-package #:eikonal.editor.base)

(defparameter +init-file-directory+ ".eikonal.d"
  "用户初始化文件所在的家目录子目录（像 .emacs.d）。")

(defparameter +init-file-name+ "config.lisp"
  "用户初始化文件的名字，放在 +INIT-FILE-DIRECTORY+ 下。")

(defun init-file-pathname ()
  "用户初始化文件的首选路径：~/.eikonal.d/config.lisp。"
  (merge-pathnames +init-file-name+
                   (merge-pathnames (make-pathname :directory (list :relative +init-file-directory+))
                                    (user-homedir-pathname))))

(defun old-init-file-pathname ()
  "旧的首选路径 ~/.eikonalrc（迁到 ~/.eikonal.d 之前的位置），只在首选不在时兜底。"
  (merge-pathnames ".eikonalrc" (user-homedir-pathname)))

(defun legacy-init-file-pathname ()
  "更旧的初始化文件位置 ~/.config/eikonal/init.lisp（XDG），最后兜底。"
  (uiop:xdg-config-home "eikonal" "init.lisp"))

(defun find-init-file ()
  "找要读的初始化文件：~/.eikonal.d/config.lisp 优先，其次 ~/.eikonalrc 与 XDG 旧位置；都没有给 NIL。"
  (or (probe-file (init-file-pathname))
      (probe-file (old-init-file-pathname))
      (probe-file (legacy-init-file-pathname))))

(defun load-init-file (&key pathname)
  "把用户的初始化文件当 Lisp 源码读进来跑（像 .emacs），返回真正读了的路径或 NIL。

PATHNAME 给了就读它（审计/测试用，必须在；不在给 NIL），否则按 FIND-INIT-FILE 去找。
文件不存在就什么都不做。*PACKAGE* 临时绑到 CL-USER，省得用户写 eikonal 的内部包；文件
自己的 (in-package …) 照常生效。读/跑出错只报告并继续 —— 初始化文件的错误不该把编辑器
挡在门外。"
  (let ((pathname (if pathname (probe-file pathname) (find-init-file))))
    (when pathname
      (handler-case
          (let ((*package* (find-package :cl-user)))
            (load pathname))
        (error (condition)
          (format *error-output*
                  "~&!!! 读初始化文件 ~a 出错：~a~%    跳过它继续启动；改好再开一次。~%"
                  pathname condition)
          (finish-output *error-output*)))
      pathname)))
