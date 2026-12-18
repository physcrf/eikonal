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
;;;   dev/checks、dev/probes、dev/repl、dev/tools 下的脚本：
;;;     (load (merge-pathnames "../bootstrap.lisp" *load-truename*))
;;;   仓库根的 run.lisp：
;;;     (load (merge-pathnames "dev/bootstrap.lisp" *load-truename*))
(cl:in-package #:cl-user)

;;; Quicklisp 必须在任何 UIOP/ASDF 形式被 reader 读到之前加载：run.sh 传
;;; --no-userinit，这时 UIOP 包还不存在。所以这一节只用纯 CL + SB-EXT。
(unless (member :quicklisp *features*)
  (let* ((override (sb-ext:posix-getenv "EIKONAL_QUICKLISP_HOME"))
         (setup (if (and override (plusp (length override)))
                    (concatenate 'string override "/setup.lisp")
                    (merge-pathnames ".quicklisp/setup.lisp"
                                     (user-homedir-pathname)))))
    ;; .sbclrc 已加载过同一份 setup 时走不到这里（feature 已置位），因此不会
    ;; 重复 load、也不会刷 redefinition warnings。
    (unless (probe-file setup)
      (error "Quicklisp setup 不存在：~a（检查 EIKONAL_QUICKLISP_HOME）" setup))
    (load setup)))

(defparameter *core-bootstrap-p*
  (let ((launch (uiop:getenv "EIKONAL_LAUNCH_CORE"))
        (core (uiop:getenv "EIKONAL_CORE")))
    (if launch
        (string= launch "1")
        (and core (plusp (length core)) (not (string= core "0")) t)))
  "T when the caller restored EIKONAL_CORE; quicklisp and the source registry
are already in the dumped image, so the workspace scan is skipped.
EIKONAL_CORE=0 means disabled, not restored; EIKONAL_LAUNCH_CORE=0 (run.sh
fell back to source because the core was stale) also means not restored.")
(defparameter *quicklisp-home*
  (let ((override (uiop:getenv "EIKONAL_QUICKLISP_HOME")))
    (if (and override (plusp (length override)))
        (uiop:ensure-directory-pathname override)
        (merge-pathnames ".quicklisp/" (user-homedir-pathname))))
  "Quicklisp home；EIKONAL_QUICKLISP_HOME 指到别处（例如工作区内可写的一份）。
run.sh 走 --no-userinit，所以这里的 home 说了算；审计脚本仍由 .sbclrc 先加载默认
home，那种情况下上面的加载段是 no-op。")

(defparameter *checkout*
  ;; TRUENAME 把 `dev/../` 归一化：否则 PARENT-DIRECTORY-PATHNAME 会造出
  ;; 一个没有 namestring 的 pathname，SOURCE-REGISTRY 静默少掉整个工作区。
  (uiop:ensure-directory-pathname
   (truename (merge-pathnames "../" (directory-namestring *load-truename*))))
  "本 checkout 的根（bootstrap.lisp 在 dev/ 下面）。")
(defparameter *workspace*
  (let ((override (uiop:getenv "EIKONAL_WORKSPACE")))
    (if (and override (plusp (length override)))
        (uiop:ensure-directory-pathname
         (truename (uiop:ensure-directory-pathname override)))
        (uiop:ensure-directory-pathname
         (uiop:pathname-parent-directory-pathname *checkout*))))
  "与 checkout 并列的那个工作区（eikonal.clim / eikonal.harness 都在这里；SDL3 绑定在 eikonal.clim 的 sdl3/，SDL2 回退在 sdl2/）。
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

;;; SBCL 上的 ASDF 把任何非 style-warning 都算编译失败
;;; （ASDF:*COMPILE-FILE-FAILURE-BEHAVIOUR* 默认 :ERROR）：一个已接受的 warning
;;; 只要所在文件被重编，整个构建就中止——增量构建绿、干净构建红就是这么来的。
;;; 警告基线工具已于 2026-12-07 删除；构建本身必须能用。:WARN 仍让条件经过 HANDLER-BIND，但不中止；输出文件缺失照旧报错
;;; （ASDF 对那种情况始终抛错）。
(setf asdf:*compile-file-failure-behaviour* :warn)
(unless *core-bootstrap-p*
  (asdf:initialize-output-translations
   `(:output-translations
     (,(merge-pathnames "**/*.*" *workspace*)
      ,(merge-pathnames "**/*.*" *fasl*))
     :inherit-configuration)))
(defun ignored-subdirectory-name-p (name ignored)
  "目录名是否该从源码扫描里跳过。.mutation-worktree-* 也是变异 worktree。
本机实测 `.mutation-worktree-scrollfix` 这种带后缀的名字会绕过旧的精确匹配，排到
主 checkout 前面，让新启动的 Eikonal 加载 worktree 里的旧源码。"
  (or (member name ignored :test #'string-equal)
      (uiop:string-prefix-p ".mutation-worktree" name)))

(defun asd-directories (root &optional (ignored '("dist" ".git" "_eikonal-fasl"
                                                  ".mutation-fasl" ".mutation-worktree")))
  "ROOT 下所有直接含 *.asd 的目录（跳过 IGNORED 目录名）。
为什么不用 `(:tree ROOT)`：checkout 里还有 `dist/archive/<包>-<版本>/`（本地打包
产物），它和同级 checkout 有**同名系统**；整棵树扫下去会先命中旧归档 —— 2026-11-04
实测：`eikonal.markdown` 被解析到 `dist/archive/markdown-0.1.0/`，聊天呈现审计因此
找不到新函数。按目录精确注册，dist/ 就被排除在外了。"
  (let ((result '())
        ;; 真实目录 -> 已访问。符号链接可能把 `.quicklisp` 指回工作区本身
        ;; （本机 `.scratch-home/.quicklisp -> /home/crf/.quicklisp`），
        ;; 不按真实路径去重就会无限递归，启动从 7 秒变成 90 秒以上。
        (seen (make-hash-table :test #'equal)))
    (labels ((scratch-directory-name-p (name)
               ;; .scratch 是本仓的临时目录（日志/探针/以及 `.scratch/em1/worktrees/`
               ;; 这类 git worktree）；.scratch-* 是临时 HOME；.tmp-* 是一次性
               ;; worktree/拷贝。它们里面都有同名 eikonal.*.asd，扫进来会遮蔽当前
               ;; checkout（2026-12-08 实测：build/probe 一直加载 eikonal/.tmp-imp
               ;; 的旧源码；2026-12-11 又实测：EM1 的 worktree 在 `.scratch/em1/
               ;; worktrees/caret`，探针加载的是那份旧源码，caret-cell 导出都看不到）。
               (or (string= name ".scratch")
                   (and (>= (length name) 8)
                        (string= name ".scratch-" :end1 8))
                   (and (>= (length name) 5)
                        (string= name ".tmp-" :end1 5))))
             (walk (directory)
               (let ((truename (handler-case (truename directory)
                                 (error () nil))))
                 (when (and truename (not (gethash truename seen)))
                   (setf (gethash truename seen) t)
                   (dolist (sub (uiop:subdirectories directory))
                     (let ((name (car (last (pathname-directory sub)))))
                       (unless (or (ignored-subdirectory-name-p name ignored)
                                   (scratch-directory-name-p name))
                         (let ((sub-truename (handler-case (truename sub)
                                               (error () nil))))
                           ;; 不跟到 ROOT 外面的符号链接：那可能是整个 ~/.quicklisp，
                           ;; 扫进来既慢又会把别的 checkout 的同名系统排到前面。
                           (when (and sub-truename
                                      (uiop:subpathp sub-truename root))
                             (when (directory (merge-pathnames "*.asd" sub))
                               (pushnew sub result :test #'equal))
                             (walk sub))))))))))
      (when (directory (merge-pathnames "*.asd" root))
        (pushnew root result :test #'equal))
      (walk root))
    (nreverse result)))

(unless *core-bootstrap-p*
  (asdf:initialize-source-registry
   `(:source-registry
     ;; 先精确注册「本 checkout」的 asd 目录，再扫工作区：`git worktree` 副本里也有一份
     ;; eikonal.*.asd，若只注册 `(:tree workspace)` 就分不清哪份是**被改过的**，审计可能
     ;; 加载主 checkout 的源码 —— 变异于是永远绿（2026-11-04 实测：20 颗种子里 17 颗
     ;; 「没变红」，其实是被改的文件根本没进编译）。
     ,@(mapcar (lambda (directory) `(:directory ,directory))
               (asd-directories *checkout*))
     ;; 工作区其余 checkout 也按目录精确注册，不扫整棵树：`.mutation-worktree`
     ;; 是旧 worktree，里面有同名系统和已从 eikonal 删掉的 cluffer，扫进来会遮蔽
     ;; 当前 checkout（2026-11-10 拆出同级 cluffer/ 后实测）。
     ,@(mapcar (lambda (directory) `(:directory ,directory))
               (asd-directories *workspace*))
     :inherit-configuration)))

(defparameter *eikonal-bootstrap-loaded* t
  "Marker: the body has run in this image; subsequent BOOTSTRAP loads are no-ops.")
