;;; 启动时的包初始化与自动加载。
;;;
;;; 默认只加载用户显式选择的包（:selected，Q2.1 A：核心可用、六包按需）；
;;; 也可配置为 :none / :all，
;;; 落在 <package-directory>/auto-load.sexp。
(cl:in-package #:eikonal.package)

(defparameter *package-auto-load-mode* :selected
  "启动时自动加载哪些包：:none / :selected / :all。

默认 :selected（H2 Q2.1 A，2026-12-04）：只加载 `*PACKAGE-SELECTED-PACKAGES*` 里
用户显式选择/安装的包，核心不依赖六个运行时包；`:all` 加载所有已发现的运行时包
（含同级 checkout）并递归满足 :requires；`:none` 只做 package-initialize。禁用
状态仍然优先。临时恢复旧行为用 EIKONAL_PACKAGE_AUTO_LOAD=all。")

(defparameter *package-auto-load-state-loaded-p* nil)

(defun package-auto-load-file ()
  "自动加载模式的落盘位置：<package-directory>/auto-load.sexp。"
  (merge-pathnames "auto-load.sexp" (package-directory)))

(defun %valid-package-auto-load-mode-p (mode)
  (member mode '(:none :selected :all) :test #'eq))

(defun load-package-auto-load-state ()
  "从 auto-load.sexp 读模式；文件不在/坏掉就保持默认，不挡启动。"
  (let ((path (probe-file (package-auto-load-file))))
    (when path
      (handler-case
          (let ((form (read-sexp-data path)))
            (let ((mode (getf form :mode)))
              (when (%valid-package-auto-load-mode-p mode)
                (setf *package-auto-load-mode* mode))))
        (error (condition)
          (warn "读包自动加载配置 ~a 失败：~a" path condition))))
    (setf *package-auto-load-state-loaded-p* t)
    *package-auto-load-mode*))

(defun package-auto-load-mode ()
  "当前启动自动加载模式。第一次读取时会先看 auto-load.sexp。"
  (unless *package-auto-load-state-loaded-p*
    (load-package-auto-load-state))
  *package-auto-load-mode*)

(defun (setf package-auto-load-mode) (mode)
  "设置并落盘启动自动加载模式；MODE 是 :none / :selected / :all。"
  (unless (%valid-package-auto-load-mode-p mode)
    (error "自动加载模式只能是 :none / :selected / :all，不是 ~s" mode))
  (setf *package-auto-load-mode* mode
        *package-auto-load-state-loaded-p* t)
  (let* ((path (package-auto-load-file))
         (temporary (merge-pathnames
                     (format nil ".auto-load-~a.tmp" (get-universal-time))
                     (package-directory))))
    (ensure-directories-exist path)
    (with-open-file (stream temporary :direction :output
                                       :if-exists :supersede
                                       :if-does-not-exist :create
                                       :external-format :utf-8)
      (let ((*print-pretty* t))
        (prin1 `(:format 1 :mode ,mode) stream)
        (terpri stream)))
    (uiop:rename-file-overwriting-target temporary path)
    mode))

(defun package-set-auto-load-mode (mode)
  "设置启动自动加载模式并落盘；MODE 是 :none / :selected / :all。"
  (setf (package-auto-load-mode) mode))

(defun %package-auto-load-mode-from-environment ()
  (let ((value (uiop:getenv "EIKONAL_PACKAGE_AUTO_LOAD")))
    (when (and value (plusp (length value)))
      (cond ((member value '("0" "none" "NONE") :test #'string=) :none)
            ((member value '("all" "ALL") :test #'string=) :all)
            ((member value '("selected" "SELECTED") :test #'string=) :selected)
            (t nil)))))

(defun package-auto-load-candidates (&key (mode (package-auto-load-mode)))
  "按 MODE 返回应该自动加载的包名（有 :SYSTEMS、未禁用的运行时包）。

:selected 只看 selected 列表；:all 还包含本目录/环境路径里发现的运行时包，而不只是
`~/.eikonal.d/packages/` 里已安装的那些。"
  (package-initialize)
  (let* ((names (ecase mode
                  (:none '())
                  (:selected (package-selected-packages))
                  (:all (mapcar #'package-desc-name (all-runtime-packages)))))
         (candidates
           (remove-if-not
            (lambda (name)
              (let ((descriptor (find-runtime-package name)))
                (and descriptor
                     (package-desc-systems descriptor)
                     (package-desc-enabled-p descriptor))))
            names)))
    (sort (remove-duplicates (mapcar #'string-downcase candidates)
                             :test #'string=)
          #'string-lessp)))

(defun package-auto-load (&key (mode (package-auto-load-mode)))
  "加载 MODE 选中的包；单个包失败只 warn，不挡启动。返回成功加载的描述符。"
  (let ((loaded '())
        (candidates (package-auto-load-candidates :mode mode)))
    (dolist (name candidates)
      (handler-case
          (push (load-package name) loaded)
        (error (condition)
          (base:present-user-error :package/load
                                 :detail (format nil "~a：~a" name condition))
        (warn "自动加载包 ~a 失败：~a" name condition))))
    (nreverse loaded)))

(defvar *package-startup-done-p* nil
  "PACKAGE-STARTUP 是否已经跑过；run.lisp 与 frame 启动都会调，第二次只回答上次的。")

(defun package-startup ()
  "启动入口：初始化已安装表，再按配置自动加载包。

由编辑器开窗时在装载 init-file 之后调用（RUN-PACKAGE-STARTUP）；包系统没被加载
时不会被调用。`EIKONAL_RUN=0` 的 headless 构建只加载系统，不跑这里。
默认模式是 :selected（H2 Q2.1 A：核心可用、六包按需）；`:all` 会执行工作区里
发现的包代码，工作区需可信。环境变量 `EIKONAL_PACKAGE_AUTO_LOAD` 可临时覆盖
:none/:selected/:all。
"
  (when *package-startup-done-p*
    (return-from package-startup nil))
  (setf *package-startup-done-p* t)
  (let ((start (get-internal-real-time)))
    (package-initialize)
    ;; 只报告，不阻断：缺锁提示未生成；版本/依赖/缺包/禁用都写显式 WARNING 行。
    (package-check-lock)
    (let* ((mode (or (%package-auto-load-mode-from-environment)
                     (package-auto-load-mode)))
           (loaded (package-auto-load :mode mode))
           ;; F3：启动预算有数字。只算包初始化/自动加载这一段，不含编辑器系统
           ;; 本身与窗口；冷/热由调用方（make startup-budget）分进程测。
           (elapsed-ms (round (* 1000 (/ (- (get-internal-real-time) start)
                                         internal-time-units-per-second)))))
      (format t "~&=== PACKAGES-STARTUP mode=~a loaded=~d ms=~d ===~%"
              mode (length loaded) elapsed-ms)
      loaded)))
