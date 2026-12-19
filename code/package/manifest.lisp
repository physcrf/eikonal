;;; 运行时包清单与发现：与包管理器共用同一个 PACKAGE-DESC。
;;;
;;; 一个包是一个目录，里面有：
;;;
;;;   eikonal-package.sexp   纯数据清单（DESCRIPTOR.LISP 读它）
;;;   *.asd                  ASDF 系统（加载仍然走 ASDF）
;;;
;;; 这里只补“运行时”需要的部分：API 版本、发现目录、按名字找包、按需加载。
;;; 版本/依赖/归档/安装目录由同包的 ARCHIVE/INSTALL 部分处理。
(cl:in-package #:eikonal.package)

(defparameter +runtime-api-version+ 15
  "运行时 API 的版本。包清单写 :API-VERSION；比这个大的拒绝加载。

v2 加了 document 模型与渲染器协议；v3 加了 face/主题；v4 加了 mode document 能力
层与 document session；v5 把 link 交给当年的独立包（HX1 已并入 core 的 eikonal.hyperlink），并加缺包占位、每窗包私有状态
与 smex 的 M-x 窄面（命令元数据、选择器 provider、浮层宿主与状态目录；SM1 起 smex 也已并入 core）。v6 是
typeset 盒协议；v7 删掉 `VIEW`；v8–v9 删旧渲染器与视图导出（`LINE-CACHE` /
`LINE-CACHE-VIEW`、`:view-class` 约定一起移除）；v10 加平台查询/命令调用/运行时写面；
v11 把 :MATH-FORMULA / :IMAGE 的 kind 交给插件注册，加 DOCUMENT-OBJECT-DETAILS；
v12 加窗口/缓冲区原语（EDITOR-WINDOW / SHOW-BUFFER / CLOSE-BUFFER / SAVE-BUFFER /
UNIQUE-BUFFER-NAME / SPLIT-WINDOW-IN-FRAME / FRAME-EDITOR-VISIBLE-P /
SET-EDITOR-VISIBLE / FRAME-MAIN-SURFACE-* / OPEN-/RETURN-MAIN-DOCUMENT-SURFACE）、
MAKE-EDITOR-FRAME、EXTENDED-COMMAND-HISTORY 与 RUN-HOOK-FOR-BUFFER：七个同级包
不再读 EIKONAL.BASE / EIKONAL.EDITOR.BASE 的内部符号。v13 把包侧剩下的单冒号引用
收进契约面：模式/钩子（FIND-MODE、BUFFER-MODE、BUFFER-READ-ONLY-P、ENABLE-MINOR-MODE、
FIND-HOOK、ADD-HOOK、DOCUMENT-FILE-P 等）与 surface/typeset 协议（SET-BUFFER-MODE、
DOCUMENT-SURFACE-*、TYPESET-OBJECT-BOX、PAINT-TYPESET-LAYOUT 等）；之后包侧对
EIKONAL.BASE / EIKONAL.EDITOR.BASE 的引用应为 0（`check-package-api-boundary` 两种冒号都扫）。

v14 加 eval/result/image-status（EP1/RP1）；v15 加 `BUFFER-CHARACTER-OFFSET` /
`MODE-SYMBOL-AT-POINT`（LM1/EP1）。")

(defun runtime-api-version ()
  "当前运行时 API 版本（整数）。"
  +runtime-api-version+)

(defun runtime-api-compatible-p (required)
  "REQUIRED 这个 API 版本能不能在当前的运行时 API 上跑。

NIL 表示老包没声明，按兼容处理；比当前版本大就拒绝。低版本允许加载。"
  (or (null required)
      (<= required +runtime-api-version+)))

(define-condition runtime-api-incompatible-error (error)
  ((package :initarg :package
            :reader runtime-api-incompatible-error-package)
   (required :initarg :required
             :reader runtime-api-incompatible-error-required)
   (supported :initarg :supported
              :reader runtime-api-incompatible-error-supported))
  (:report (lambda (condition stream)
             (format stream "包 ~a 要求 API 版本 ~a，当前只支持 ~a。"
                     (package-desc-name
                      (runtime-api-incompatible-error-package condition))
                     (runtime-api-incompatible-error-required condition)
                     (runtime-api-incompatible-error-supported condition)))))

;;; ---------------------------------------------------------------------------
;;; 目录
;;; ---------------------------------------------------------------------------

(defun builtin-package-directory ()
  "随树发布的包目录：只有 CODE/THEMES/（内置主题）。

运行时包不再随核心树发布；它们来自同级 checkout、安装目录或环境变量。"
  (asdf:system-relative-pathname "eikonal.package"
                                 "../themes/"))

(defun installed-package-directory ()
  "包安装目录：~/.eikonal.d/packages/。"
  (merge-pathnames ".eikonal.d/packages/" (user-homedir-pathname)))

(defun environment-package-directories ()
  "EIKONAL_PACKAGE_PATH 里的目录，冒号分隔；空项跳过。"
  (let ((value (uiop:getenv "EIKONAL_PACKAGE_PATH")))
    (when (and value (plusp (length value)))
      (loop for item in (uiop:split-string value :separator '(#\:))
            when (plusp (length item))
              collect (uiop:ensure-directory-pathname
                       (uiop:parse-native-namestring item))))))

(defun default-package-directories ()
  "运行时包目录，按优先级从低到高：内置主题、已安装包、环境变量。"
  (remove-duplicates
   (append (list (builtin-package-directory)
                 (installed-package-directory)
                 (package-dev-directory))
           (environment-package-directories))
   :test #'equal :key #'namestring))

(defparameter *package-directories* nil
  "DISCOVER-PACKAGES 默认扫描的目录；NIL 表示用 DEFAULT-PACKAGE-DIRECTORIES。")

(defun package-manifest-path (directory)
  "DIRECTORY 里的清单路径；没有时给首选路径，让调用方报错。"
  (or (find-package-manifest directory)
      (merge-pathnames +package-manifest-name+
                       (uiop:ensure-directory-pathname directory))))

;;; ---------------------------------------------------------------------------
;;; 发现
;;; ---------------------------------------------------------------------------

(defun register-package-manifest (pathname &optional directory)
  "把 PATHNAME 这份清单登记成运行时包，返回 PACKAGE-DESC；不加载代码。

没有 :SYSTEMS 的清单是主题/数据包，不是运行时包；返回 NIL，让发现器安静跳过。"
  (let ((descriptor (package-dir-info (or directory pathname))))
    (when (and descriptor (package-desc-systems descriptor))
      (when (runtime-package-state-disabled-p (package-desc-name descriptor))
        (setf (package-desc-enabled-p descriptor) nil
              (package-desc-status descriptor) :disabled))
      (register-runtime-package descriptor))))

(defun %register-package-directory (directory)
  "DIRECTORY 自己或它的直接子目录里有清单就登记；返回登记到的运行时包列表。"
  (let ((found '()))
    (flet ((try (directory)
             (let ((manifest (find-package-manifest directory)))
               (when manifest
                 (handler-case
                     (let ((descriptor (register-package-manifest manifest directory)))
                       (when descriptor (push descriptor found)))
                   (error (condition)
                     (warn "跳过包清单 ~a：~a" manifest condition)))))))
      (try directory)
      (when (uiop:directory-exists-p directory)
        (dolist (sub (uiop:subdirectories directory))
          (try sub))))
    (nreverse found)))

(defun discover-packages (&key directories)
  "扫描包目录，把清单登记进运行时表；返回发现的包描述符列表。

默认目录见 `DEFAULT-PACKAGE-DIRECTORIES`。只登记元数据，不加载任何代码；
真正的加载是 `LOAD-PACKAGE`。"
  (let ((directories (or directories *package-directories*
                         (default-package-directories)))
        (found '()))
    (dolist (directory directories)
      (when (uiop:directory-exists-p directory)
        (setf found (nconc found (%register-package-directory directory)))))
    (values found)))

;;; ---------------------------------------------------------------------------
;;; 给界面看的摘要
;;; ---------------------------------------------------------------------------

(defun %runtime-package-status-label (descriptor)
  (cond ((not (package-desc-enabled-p descriptor)) "disabled")
        ((eq (package-desc-status descriptor) :failed) "failed")
        ((package-desc-loaded-p descriptor) "loaded")
        ((eq (package-desc-status descriptor) :loading) "loading")
        (t "available")))

(defun runtime-package-summary-lines ()
  "一行一个运行时包的摘要，第一行是表头。"
  (let ((lines (list (format nil "~a~20t~a~32t~a~48t~a"
                             "Name" "Version" "Status" "Description"))))
    (dolist (descriptor (all-runtime-packages) (nreverse lines))
      (push (format nil "~a~20t~a~32t~a~48t~a"
                    (package-desc-name descriptor)
                    (or (package-desc-version descriptor) "-")
                    (%runtime-package-status-label descriptor)
                    (or (package-desc-description descriptor) ""))
            lines)
      (when (package-desc-error descriptor)
        (push (format nil "  ! ~a" (package-desc-error descriptor)) lines)))))
