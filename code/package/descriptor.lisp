;;; 包描述符：从 eikonal-package.sexp 读元数据。
;;;
;;; 包清单（主题包也是包）用一个小 plist 格式：
;;;
;;;   (:name "demo" :version "1.2.0" :kind :runtime
;;;    :summary "一句话" :description "长说明"
;;;    :requires (("base" ">=1.0"))
;;;    :systems ("eikonal.demo") :themes ("demo-theme")
;;;    :modes ("demo-mode") :file-types ("demo"))
;;;
;;; 没有 :KIND 时按内容推断：有 systems 就是 :RUNTIME，有 themes 就是 :THEME，两者都有
;;; 就是 :BUNDLE，都没有就是 :DATA。发现阶段只读元数据，不加载代码。
(cl:in-package #:eikonal.package)

;;; ---------------------------------------------------------------------------
;;; 条件
;;; ---------------------------------------------------------------------------

(define-condition package-manager-error (error)
  ((name :initarg :name :reader package-manager-error-name))
  (:report (lambda (condition stream)
             (format stream "包 ~a 有问题。" (package-manager-error-name condition)))))

(define-condition package-not-found-error (package-manager-error)
  ()
  (:report (lambda (condition stream)
             (format stream "找不到包 ~a：既不在归档里，也没有安装。"
                     (package-manager-error-name condition)))))

(define-condition package-version-error (package-manager-error)
  ((version :initarg :version :reader package-version-error-version)
   (requirement :initarg :requirement
                :reader package-version-error-requirement))
  (:report (lambda (condition stream)
             (format stream "包 ~a 的版本 ~a 不满足约束 ~a。"
                     (package-manager-error-name condition)
                     (package-version-error-version condition)
                     (package-version-error-requirement condition)))))

(define-condition package-dependency-error (package-manager-error)
  ((requirement :initarg :requirement
                :reader package-dependency-error-requirement)
   (reason :initarg :reason :reader package-dependency-error-reason))
  (:report (lambda (condition stream)
             (format stream "包 ~a 的依赖 ~a 无法满足：~a"
                     (package-manager-error-name condition)
                     (package-dependency-error-requirement condition)
                     (package-dependency-error-reason condition)))))

(define-condition package-cycle-error (error)
  ((chain :initarg :chain :reader package-cycle-error-chain))
  (:report (lambda (condition stream)
             (format stream "包的依赖成环：~{~a~^ → ~}"
                     (package-cycle-error-chain condition)))))

(define-condition package-delete-error (package-manager-error)
  ((dependents :initarg :dependents :reader package-delete-error-dependents))
  (:report (lambda (condition stream)
             (format stream "不能删除包 ~a：~{~a~^, ~} 还依赖它。"
                     (package-manager-error-name condition)
                     (package-delete-error-dependents condition)))))

(define-condition package-install-error (package-manager-error)
  ((cause :initarg :cause :reader package-install-error-cause))
  (:report (lambda (condition stream)
             (format stream "安装包 ~a 失败，已回滚：~a"
                     (package-manager-error-name condition)
                     (package-install-error-cause condition)))))

;;; ---------------------------------------------------------------------------
;;; 依赖
;;; ---------------------------------------------------------------------------

(defstruct (package-requirement
             (:constructor make-package-requirement (name &optional version)))
  "一条依赖：NAME 是包名，VERSION 是约束字符串（NIL 表示任意版本）。"
  (name "" :read-only t :type string)
  (version nil :read-only t))

(defun normalize-requirement (item)
  "把清单里的一项依赖化成 PACKAGE-REQUIREMENT。

接受 \"base\"、(base \"1.0\")、(\"base\" \">=1.0\") 和 (:name \"base\" :version \"1.0\")。"
  (etypecase item
    ((or string symbol)
     (make-package-requirement (string-downcase (string item))))
    (cons
     (cond
       ((keywordp (first item))
        (make-package-requirement
         (string-downcase (string (getf item :name)))
         (getf item :version)))
       (t
        (make-package-requirement
         (string-downcase (string (first item)))
         (second item)))))))

(defun normalize-requires (requires)
  (when requires
    (mapcar #'normalize-requirement requires)))

;;; ---------------------------------------------------------------------------
;;; plist 读取
;;; ---------------------------------------------------------------------------

(defparameter +package-manifest-name+ "eikonal-package.sexp"
  "包目录里的清单文件名。")

(defun %manifest-value (plist key &optional default)
  (let ((cell (member key plist :test #'eq)))
    (if cell (second cell) default)))

(defun %string-list (value)
  (when value
    (mapcar (lambda (item) (string item)) value)))

(defun %provides-value (provides key)
  (when provides
    (let ((cell (member key provides :test #'eq)))
      (when cell (second cell)))))

(defun read-sexp-data (pathname &key (package (find-package '#:keyword)))
  "按数据读一个顶层形式：*READ-EVAL* 绑 NIL，*PACKAGE* 绑 PACKAGE。

默认 KEYWORD，裸符号读成关键字；锁文件传 CL-USER，让写出的裸 NIL/() 仍读成空表，
而不是关键字 :NIL。"
  (with-open-file (stream pathname :direction :input
                                    :external-format :utf-8)
    (let ((*read-eval* nil)
          (*package* package))
      (let ((form (read stream nil :eof)))
        (when (eq form :eof)
          (error "清单是空的：~a" pathname))
        (let ((trailing (read stream nil :eof)))
          (when (not (eq trailing :eof))
            (error "清单只能有一个顶层形式：~a" pathname)))
        form))))

(defun find-package-manifest (directory)
  "在 DIRECTORY 里找清单文件；没有就 NIL。"
  (let ((path (merge-pathnames +package-manifest-name+
                               (uiop:ensure-directory-pathname directory))))
    (and (probe-file path) path)))

(defun %package-kind (plist systems themes)
  (or (%manifest-value plist :kind)
      (cond ((and systems themes) :bundle)
            (systems :runtime)
            (themes :theme)
            (t :data))))

(defun read-package-descriptor (pathname &key archive builtin-p directory)
  "读一个包描述符。

PATHNAME 可以是清单文件或包目录。ARCHIVE 是来源归档名，BUILTIN-P 标成随树发布的包
（不可删除、安装时不需要复制）。"
  (let* ((pathname (if (uiop:directory-pathname-p pathname)
                       (or (find-package-manifest pathname)
                           (error 'package-not-found-error
                                  :name (namestring pathname)))
                       pathname))
         (directory (or directory
                        (uiop:pathname-directory-pathname pathname)))
         (plist (read-sexp-data pathname))
         (name (or (%manifest-value plist :name)
                   (error "包清单缺少 :NAME：~a" pathname))))
    (unless (and (listp plist) (evenp (length plist)))
      (error "包清单必须是 plist：~a" pathname))
    (let* ((name (string-downcase (string name)))
           (version (%manifest-value plist :version))
           (systems (%string-list (%manifest-value plist :systems)))
           (themes (%string-list (%manifest-value plist :themes)))
           (provides (%manifest-value plist :provides))
           (api-version (%manifest-value plist :api-version))
           (entry-system (%manifest-value plist :entry-system))
           (hooks (or (%string-list (%manifest-value plist :hooks))
                      (%string-list (%provides-value provides :hooks))))
           (commands (or (%string-list (%manifest-value plist :commands))
                         (%string-list (%provides-value provides :commands))))
           ;; SE1.4: optional capability/permission declarations.  They are kept
           ;; as data; the capability registry normalizes them when the package
           ;; loads.  Older manifests simply have NIL here.
           (capabilities (%manifest-value plist :capabilities))
           (permissions (%manifest-value plist :permissions))
           (agent-tools (%manifest-value plist :agent-tools))
           (extensions (%manifest-value plist :extensions))
           (description (%manifest-value plist :description))
           (summary (or (%manifest-value plist :summary) description)))
      (unless version
        (error "包 ~a 缺少 :VERSION：~a" name pathname))
      (%make-package-desc
       :name name
       :version (version-join version)
       :summary summary
       :description description
       :requires (normalize-requires (%manifest-value plist :requires))
       :systems systems
       :entry-system (and entry-system (string entry-system))
       :themes themes
       :api-version api-version
       :hooks hooks
       :commands commands
       :provides provides
       :modes (or (%string-list (%manifest-value plist :modes))
                  (%string-list (%provides-value provides :modes)))
       :file-types (or (%string-list (%manifest-value plist :file-types))
                       (%string-list (%provides-value provides :file-types)))
       :capabilities capabilities
       :permissions permissions
       :agent-tools agent-tools
       :extensions extensions
       :kind (%package-kind plist systems themes)
       :directory (uiop:ensure-directory-pathname directory)
       :archive archive
       :builtin-p builtin-p
       :installed-p (%manifest-value plist :installed-p nil)
       :source pathname))))

(defun package-source-string (descriptor)
  "DESCRIPTOR 的来源写成字符串：清单路径或 SBCL 定义来源。"
  (let ((source (package-desc-source descriptor)))
    (typecase source
      (pathname (namestring source))
      (string source)
      (null nil)
      ; swallow-ok: package source 位置字符串回落；包描述数据不变
      (t (or (ignore-errors (base:source-location-string source))
             (princ-to-string source))))))

(defun package-dir-info (directory &key archive builtin-p)
  "把 DIRECTORY 读成包描述符；没有清单给 NIL。"
  (let ((manifest (find-package-manifest directory)))
    (when manifest
      (read-package-descriptor manifest
                               :archive archive
                               :builtin-p builtin-p
                               :directory directory))))

;;; ---------------------------------------------------------------------------
;;; 包描述符
;;; ---------------------------------------------------------------------------

(defstruct (package-desc
             (:constructor %make-package-desc
                 (&key name version summary description requires systems
                       entry-system themes api-version hooks commands provides
                       modes file-types capabilities permissions agent-tools
                       extensions kind directory archive
                       builtin-p installed-p source status error loaded-p
                       enabled-p hook-snapshots)))
  "一个可安装/已安装的包。"
  (name "" :read-only t :type string)
  (version "0.0.0" :type string)
  (summary nil)
  (description nil)
  (requires '())
  (systems '() :read-only t)
  (entry-system nil)
  (themes '() :read-only t)
  (api-version nil)
  (hooks '() :read-only t)
  (commands '() :read-only t)
  (provides '())
  (modes '() :read-only t)
  (file-types '() :read-only t)
  ;; SE1.4 capability declarations (raw manifest data; normalized on load).
  (capabilities '())
  (permissions '())
  (agent-tools '())
  (extensions '())
  (kind :runtime :read-only t)
  (directory nil)
  (archive nil)
  (builtin-p nil)
  (installed-p nil)
  (source nil :read-only t)
  ;; Runtime state: one descriptor, two phases.
  (status :declared)
  (error nil)
  (loaded-p nil)
  (enabled-p t)
  (hook-snapshots nil))
