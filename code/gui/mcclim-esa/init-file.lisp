;;; 用户初始化文件：像 .emacs 一样，编辑器启动时把 ~/.eikonalrc 当 Lisp 读进来跑。
;;;
;;; 以前这台机器把 ~/.eikonalrc 当 **shell 环境文件**（run.sh 用 `.` source），只能设
;;; 环境变量，写不了配置。现在它是 Lisp：CLIMACS 启动时 LOAD-INIT-FILE 读它，里面可以
;;; 用 (setf (uiop:getenv "…") "…") 设凭据，也可以调编辑器自己的函数改配置。
;;;
;;; 读的时候 *PACKAGE* 绑到 CL-USER，用户写不带包名的 (setf …) 即可；文件里也可以自己
;;; (in-package …)。老位置 ~/.config/eikonal/init.lisp 仍然兜底：只有 ~/.eikonalrc
;;; 不在时才读它。
;;;
;;; 初始化文件报错不该让编辑器开不了窗（否则改错一个字就进不去、也没法改回来）：错误
;;; 打到 *ERROR-OUTPUT* 后继续启动，和 Emacs 对 init file 的做法一致。
(cl:in-package #:eikonal.clim.base)

(defparameter +init-file-name+ ".eikonalrc"
  "用户初始化文件的名字，放在家目录下（像 .emacs）。")

(defun init-file-pathname ()
  "用户初始化文件的路径：~/.eikonalrc。"
  (merge-pathnames +init-file-name+ (user-homedir-pathname)))

(defun legacy-init-file-pathname ()
  "旧的初始化文件位置 ~/.config/eikonal/init.lisp（XDG），只在 .eikonalrc 不在时兜底。"
  (uiop:xdg-config-home "eikonal" "init.lisp"))

(defun find-init-file ()
  "找要读的初始化文件：~/.eikonalrc 优先，没有才退回旧的 XDG 路径；都没有给 NIL。"
  (or (probe-file (init-file-pathname))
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
