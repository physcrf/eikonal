;;; 插件清单与发现。
;;;
;;; 一个插件是一个目录，里面有：
;;;
;;;   eikonal-plugin.sexp   纯数据清单（本文件读它，*READ-EVAL* 关掉）
;;;   *.asd                 ASDF 系统（加载仍然走 ASDF）
;;;
;;; 清单只回答「叫什么、版本多少、要哪个 API、装进来会多出哪些模式/关联」；真正的
;;; 代码加载与生命周期在 REGISTRY.LISP。发现阶段**不加载代码**，只登记 :DECLARED。
(cl:in-package #:eikonal.extensions)

(defparameter +plugin-manifest-name+ "eikonal-plugin.sexp"
  "插件目录里的清单文件名。")

(defparameter +plugin-api-version+ 2
  "插件 API 的版本。插件清单写 :API-VERSION；比这个大的拒绝加载。

v2 加了 document 模型（节点/文档/位置/注解/片段/事务/撤销）与渲染器协议
（NODE-METRICS / RENDER-NODE / DRAW-DOCUMENT）；v1 清单仍然兼容。")

(defun plugin-api-version ()
  "当前插件 API 版本（整数）。"
  +plugin-api-version+)

(defun plugin-api-compatible-p (required)
  "REQUIRED 这个 API 版本能不能在当前的插件 API 上跑。

NIL 表示老插件没声明，按兼容处理；比当前版本大就拒绝。低版本允许加载（API 只加不删
的阶段），由调用方决定要不要 warning。"
  (or (null required)
      (<= required +plugin-api-version+)))

(define-condition plugin-api-incompatible-error (error)
  ((extension :initarg :extension :reader plugin-api-incompatible-error-extension)
   (required :initarg :required :reader plugin-api-incompatible-error-required)
   (supported :initarg :supported :reader plugin-api-incompatible-error-supported))
  (:report (lambda (condition stream)
             (format stream "插件 ~a 要求 API 版本 ~a，当前只支持 ~a。"
                     (base:extension-name
                      (plugin-api-incompatible-error-extension condition))
                     (plugin-api-incompatible-error-required condition)
                     (plugin-api-incompatible-error-supported condition)))))

;;; ---------------------------------------------------------------------------
;;; 目录
;;; ---------------------------------------------------------------------------

(defun builtin-plugin-directory ()
  "随树发布的插件目录（CODE/EXTENSIONS/）。"
  (merge-pathnames "code/extensions/"
                   (asdf:system-source-directory "eikonal.extensions")))

(defun user-plugin-directory ()
  "用户插件目录：~/.eikonal.d/plugins/。"
  (merge-pathnames ".eikonal.d/plugins/" (user-homedir-pathname)))

(defun environment-plugin-directories ()
  "EIKONAL_PLUGIN_PATH 里的目录，冒号分隔；空项跳过。"
  (let ((value (uiop:getenv "EIKONAL_PLUGIN_PATH")))
    (when (and value (plusp (length value)))
      (loop for item in (uiop:split-string value :separator '(#\:))
            when (plusp (length item))
              collect (uiop:ensure-directory-pathname
                       (uiop:parse-native-namestring item))))))

(defun default-plugin-directories ()
  "插件目录，按优先级从低到高：内置、用户、环境变量。

  后扫到的同名插件覆盖先扫到的（清单发现只登记元数据，不加载代码）。"
  (remove-duplicates
   (append (list (builtin-plugin-directory)
                 (user-plugin-directory))
           (environment-plugin-directories))
   :test #'equal :key #'namestring))

(defparameter *plugin-directories* nil
  "DISCOVER-PLUGINS 默认扫描的目录；NIL 表示用 DEFAULT-PLUGIN-DIRECTORIES。")

(defun plugin-manifest-path (directory)
  "DIRECTORY 里的清单路径。"
  (merge-pathnames +plugin-manifest-name+
                   (uiop:ensure-directory-pathname directory)))

;;; ---------------------------------------------------------------------------
;;; 清单读取
;;; ---------------------------------------------------------------------------

(defun %manifest-value (plist key &optional default)
  (let ((cell (member key plist :test #'eq)))
    (if cell (second cell) default)))

(defun %string-list (value)
  "把清单里的名字列表化成字符串列表；NIL 就是 NIL。"
  (when value
    (mapcar (lambda (item) (string item)) value)))

(defun %normalize-provides (plist)
  "把 :PROVIDES 里允许的键留下；不是 plist 就报错。"
  (unless (or (null plist) (and (listp plist) (evenp (length plist))))
    (error "插件的 :PROVIDES 必须是 plist，拿到 ~s" plist))
  plist)

(defun read-plugin-manifest (pathname)
  "读并校验一个插件清单，返回规范化的 plist。

文件按**数据**读：`*READ-EVAL*` 绑 NIL、`*PACKAGE*` 绑 KEYWORD，所以清单里写
`:NAME` / `:SYSTEMS` 这种关键字，不需要 `#.` 或任何求值。
"
  (let ((plist
          (with-open-file (stream pathname :direction :input
                                           :external-format :utf-8)
            (let ((*read-eval* nil)
                  (*package* (find-package '#:keyword)))
              (let ((form (read stream nil :eof)))
                (when (eq form :eof)
                  (error "插件清单是空的：~a" pathname))
                (let ((trailing (read stream nil :eof)))
                  (when (not (eq trailing :eof))
                    (error "插件清单只能有一个顶层形式：~a" pathname)))
                form)))))
    (unless (and (listp plist) (evenp (length plist)))
      (error "插件清单必须是 plist：~a" pathname))
    (let* ((name (or (%manifest-value plist :name)
                     (error "插件清单缺少 :NAME：~a" pathname)))
           (name (string-downcase (string name)))
           (systems (%string-list (%manifest-value plist :systems)))
           (entry (%manifest-value plist :entry-system))
           (api (%manifest-value plist :api-version))
           (version (%manifest-value plist :version))
           (requires (%manifest-value plist :requires))
           (provides (%normalize-provides (%manifest-value plist :provides)))
           (modes (or (%string-list (%manifest-value plist :modes))
                      (%string-list (%manifest-value provides :modes))))
           (file-types (or (%string-list (%manifest-value plist :file-types))
                           (%string-list (%manifest-value provides :file-types))))
           (hooks (or (%string-list (%manifest-value plist :hooks))
                      (%string-list (%manifest-value provides :hooks))))
           (commands (or (%string-list (%manifest-value plist :commands))
                         (%string-list (%manifest-value provides :commands)))))
      (unless (and systems (plusp (length systems)))
        (error "插件 ~a 的 :SYSTEMS 不能是空的：~a" name pathname))
      (unless (or (null api) (integerp api))
        (error "插件 ~a 的 :API-VERSION 必须是整数：~s" name api))
      (list :name name
            :description (%manifest-value plist :description)
            :version (and version (string version))
            :api-version api
            :systems systems
            :entry-system (and entry (string entry))
            :requires requires
            :provides provides
            :modes modes
            :file-types file-types
            :hooks hooks
            :commands commands
            :source pathname))))

(defun register-manifest (pathname &optional directory)
  "把 PATHNAME 这份清单登记成扩展，返回扩展对象；不加载它的 ASDF 系统。"
  (let* ((manifest (read-plugin-manifest pathname))
         (directory (or directory
                        (uiop:pathname-directory-pathname pathname)))
         (name (getf manifest :name))
         (api (getf manifest :api-version))
         (extension
           (base:make-extension
            :name name
            :description (getf manifest :description)
            :version (getf manifest :version)
            :api-version (getf manifest :api-version)
            :systems (getf manifest :systems)
            :entry-system (or (getf manifest :entry-system)
                              (first (getf manifest :systems)))
            :modes (getf manifest :modes)
            :file-types (getf manifest :file-types)
            :hooks (getf manifest :hooks)
            :commands (getf manifest :commands)
            :requires (getf manifest :requires)
            :provides (getf manifest :provides)
            :path directory
            :status (if (plugin-api-compatible-p api) :declared :failed)
            :error (unless (plugin-api-compatible-p api)
                     (format nil "要求 API ~a，当前 ~a"
                             api +plugin-api-version+)))))
    (base:register-extension extension)))

(defun %register-plugin-directory (directory)
  "DIRECTORY 自己或它的直接子目录里有清单就登记；返回登记到的扩展列表。"
  (let ((found '()))
    (flet ((try (path &optional parent)
             (when (probe-file path)
               (handler-case
                   (push (register-manifest path parent) found)
                 (error (condition)
                   (warn "跳过插件清单 ~a：~a" path condition))))))
      (try (plugin-manifest-path directory) directory)
      (when (uiop:directory-exists-p directory)
        (dolist (sub (uiop:subdirectories directory))
          (try (plugin-manifest-path sub) sub))))
    (nreverse found)))

(defun discover-plugins (&key directories)
  "扫描插件目录，把清单登记进扩展表；返回发现的扩展列表。

默认目录见 `DEFAULT-PLUGIN-DIRECTORIES`。这个函数只登记元数据，不加载任何代码；
真正的加载是 `LOAD-PLUGIN` / `LOAD-EXTENSION`。
"
  (let ((directories (or directories *plugin-directories*
                         (default-plugin-directories)))
        (found '()))
    (dolist (directory directories)
      (when (uiop:directory-exists-p directory)
        (setf found (nconc found (%register-plugin-directory directory)))))
    (values found)))

;;; ---------------------------------------------------------------------------
;;; 给界面看的摘要
;;; ---------------------------------------------------------------------------

(defun %plugin-status-label (extension)
  (cond ((not (base:extension-enabled-p extension)) "disabled")
        ((eq (base:extension-status extension) :failed) "failed")
        ((base:extension-loaded-p extension) "loaded")
        ((eq (base:extension-status extension) :loading) "loading")
        (t "available")))

(defun plugin-summary-lines ()
  "一行一个插件的摘要，第一行是表头；给 M-x list-plugins 和审计用。"
  (let ((lines (list (format nil "~a~20t~a~32t~a~48t~a"
                             "Name" "Version" "Status" "Description"))))
    (dolist (extension (base:all-extensions) (nreverse lines))
      (push (format nil "~a~20t~a~32t~a~48t~a"
                    (base:extension-name extension)
                    (or (base:extension-version extension) "-")
                    (%plugin-status-label extension)
                    (or (base:extension-description extension) ""))
            lines)
      (when (base:extension-error extension)
        (push (format nil "  ! ~a" (base:extension-error extension)) lines)))))
