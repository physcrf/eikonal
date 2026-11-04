;;; 所有本地脚本的公共前置：quicklisp、工作区、编译产物重定向、源码树注册。
;;;
;;; 为什么需要它：文件沙箱只允许写工作区，而 ASDF 默认把 fasl 写进
;;; ~/.cache/common-lisp，会直接报 "Can't create directory" 而失败。所以每个脚本
;;; 都得先把编译产物与 ASDF 用户缓存重定向到**本 checkout** 的 _eikonal-fasl/，并把
;;; 工作区注册为源码树。这段以前在 29 个脚本里各抄了一份，且已经抄漂（有的写
;;; _harness-fasl/、有的用 defvar、有的漏了 ensure-directories-exist），故集中于此。
;;;
;;; **缓存放在 checkout 里，不是放在工作区根**：本会话的沙箱只允许写
;;; `~/.quicklisp/local-projects/eikonal/`（checkout），写到上一级会报
;;; "Read-only file system" —— 改过源码之后第一次编译就失败，看起来像探针坏了。
;;; 源码树仍注册整个工作区（eikonal.harness / eikonal.clim / esclados 都在上一级）。
;;;
;;; 用法（各脚本按自己的位置取相对路径）：
;;;   dev/audits、dev/repl、dev/tools 下的脚本：
;;;     (load (merge-pathnames "../bootstrap.lisp" *load-truename*))
;;;   仓库根的 run.lisp：
;;;     (load (merge-pathnames "dev/bootstrap.lisp" *load-truename*))
(cl:in-package #:cl-user)

(load (merge-pathnames "setup.lisp"
                       (merge-pathnames ".quicklisp/"
                                        (user-homedir-pathname))))

(defparameter *checkout*
  (merge-pathnames "../" (directory-namestring *load-truename*))
  "本 checkout 的根（bootstrap.lisp 在 dev/ 下面）。")
(defparameter *workspace*
  (let ((override (uiop:getenv "EIKONAL_WORKSPACE")))
    (if (and override (plusp (length override)))
        (uiop:ensure-directory-pathname override)
        (uiop:pathname-parent-directory-pathname *checkout*)))
  "与 checkout 并列的那个工作区（eikonal.clim / eikonal.harness 都在这里；SDL2 绑定在 eikonal.clim 的 sdl2/）。
**从 *CHECKOUT* 推出来**，不再写死 /home/crf/...：换机器、换 checkout 位置不用改文件。
EIKONAL_WORKSPACE 非空时用它：`dev/mutation-check.sh` 把 checkout 放进
`git worktree` 副本后，源码树仍指回真正的工作区（副本里没有同级 checkout）。")
(defparameter *fasl*
  (let ((override (uiop:getenv "EIKONAL_FASL_DIR")))
    (if (and override (plusp (length override)))
        (uiop:ensure-directory-pathname override)
        (merge-pathnames "_eikonal-fasl/" *checkout*)))
  "编译产物目录；EIKONAL_FASL_DIR 非空时用它，多个窗口各用自己的缓存。")

(ensure-directories-exist *fasl*)
(setf asdf:*user-cache* (merge-pathnames "user-cache/" *fasl*))
(asdf:initialize-output-translations
 `(:output-translations
   (,(merge-pathnames "**/*.*" *workspace*)
    ,(merge-pathnames "**/*.*" *fasl*))
   :inherit-configuration))
(asdf:initialize-source-registry
 `(:source-registry
   ;; 先扫「本 checkout」的整棵树，再扫工作区：`git worktree` 副本里也有一份
   ;; eikonal.*.asd，若只注册 `(:tree workspace)` 就分不清哪份是**被改过的**，
   ;; 审计可能加载主 checkout 的源码 —— 变异于是永远绿（2026-11-04 实测：
   ;; 20 颗种子里 17 颗「没变红」，其实是被改的文件根本没进编译）。
   ;; 注意 :directory 只看本层，asd 都在 code/*/ 下，所以必须是 :tree。
   (:tree ,*checkout*)
   (:tree ,*workspace*)
   :inherit-configuration))
