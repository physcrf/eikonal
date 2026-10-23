;;; 扩展清单（EXTENSION）：一个可选系统对外声明「我带来哪些模式、文件类型、钩子」。
;;;
;;; 这不是运行时插件容器（那是 eikonal.harness 的事），也不是 ASDF 的替代品：它只是
;;; 一张**可查询的清单**。ASDF 回答「这个系统怎么编译、依赖谁」，扩展清单回答
;;; 「这个扩展叫什么、装进来会多出哪些模式/关联/钩子、它从哪个文件声明」。
;;;
;;; 参考的是 Lem 的 `LEM-SITE-INIT.ASD` + extension-manager 的 `EXTENSION` 结构，
;;; 以及 Emacs 的 `PACKAGE-ALIST`：三者都把「已安装/可加载的东西」做成可枚举的数据，
;;; 而不是让人去猜目录里有什么。
;;;
;;; 加载动作不在这里（base 不依赖 ASDF）：EIKONAL.EXTENSIONS 系统拿这张清单去
;;; `ASDF:LOAD-SYSTEM`，见 code/plugin-manager/registry.lisp。
(cl:in-package #:eikonal.base)

(defstruct (extension
             (:constructor make-extension
                 (&key name description version api-version systems entry-system
                       modes file-types hooks commands requires provides
                       path source status error
                       (loaded-p nil) (enabled-p t))))
  "一个扩展/插件的声明。

NAME 是清单键（字符串，小写）；SYSTEMS 是 ASDF 系统名（字符串）。
VERSION 是插件自己的版本；API-VERSION 是它要求的插件 API 版本。
PATH 是插件目录（清单发现的插件才有；加载时自登记的扩展可能是 NIL）。
STATUS 是生命周期状态：:DECLARED / :LOADING / :LOADED / :FAILED / :DISABLED。
ERROR 保存最近一次加载失败的条件或说明，给 LIST-PLUGINS 看。"
  (name "" :read-only t :type string)
  (description nil)
  (version nil)
  (api-version nil)
  (systems '())
  (entry-system nil)
  (modes '())
  (file-types '())
  (hooks '())
  (commands '())
  ;; 插件间依赖：((名字 ">=0.2") ...)；Phase 1 只登记，解析留给下一阶段。
  (requires '())
  ;; 清单里的 :PROVIDES plist，保留原样供诊断/审计。
  (provides '())
  (path nil)
  (source nil)
  (status :declared)
  (error nil)
  (loaded-p nil)
  ;; 禁用只改这一格：已经加载进镜像的代码不会消失（ASDF 没有 unload），
  ;; 但 LOAD-EXTENSION 会拒绝再加载它。见 EIKONAL.EXTENSIONS。
  (enabled-p t))

(defvar *extensions* (make-hash-table :test #'equalp)
  "扩展名（字符串，不分大小写）→ EXTENSION。")

(defun extension-key (name)
  (string-downcase (string name)))

(defun register-extension (extension)
  "登记 EXTENSION，返回它。

同名扩展来自另一个文件会发 warning；重载同一个声明文件不报。注册表只保留最新一份。

**加载/禁用状态跟着名字走**：扩展系统在 ASDF 加载时通常会用 `DEFINE-EXTENSION` 重新登记
一次；如果这里把旧对象的 `LOADED-P` / `ENABLED-P` 丢掉，加载器刚写上的状态就会被覆盖。
所以旧对象的状态与生命周期阶段搬过来，清单里的新元数据（版本、系统、路径）以新对象为准。"
  (check-type extension extension)
  (let* ((key (extension-key (extension-name extension)))
         (old (gethash key *extensions*)))
    (when (and old
               (not (eq old extension))
               (source-location-p (extension-source old))
               (source-location-p (extension-source extension))
               (not (equal (source-location-string (extension-source old))
                           (source-location-string (extension-source extension)))))
      (warn "扩展 ~a 已经在 ~a 声明过，现在又被 ~a 覆盖。"
            key
            (source-location-string (extension-source old))
            (source-location-string (extension-source extension))))
    (when old
      ;; 已经禁用的扩展被重新声明时保留禁用状态；否则加载时自己的
      ;; DEFINE-EXTENSION 会把用户的禁用悄悄撤销。
      (unless (extension-enabled-p old)
        (setf (extension-enabled-p extension) nil))
      ;; 自登记发生在 ASDF 加载期间：把 LOADING / LOADED 带过去，加载器收尾时
      ;; 才找得到正确的对象。FAILED/ERROR 也保留，除非新声明明确换了状态。
      (when (or (eq (extension-status extension) :declared)
                (eq (extension-status old) :loading))
        (setf (extension-status extension) (extension-status old)))
      (when (and (extension-loaded-p old)
                 (null (extension-loaded-p extension)))
        (setf (extension-loaded-p extension) t))
      (when (and (extension-error old)
                 (null (extension-error extension)))
        (setf (extension-error extension) (extension-error old)))
      ;; 清单里那些自登记时通常没有的元数据：新对象没带就沿用旧的。
      (when (and (null (extension-version extension))
                 (extension-version old))
        (setf (extension-version extension) (extension-version old)))
      (when (and (null (extension-api-version extension))
                 (extension-api-version old))
        (setf (extension-api-version extension) (extension-api-version old)))
      (when (and (null (extension-entry-system extension))
                 (extension-entry-system old))
        (setf (extension-entry-system extension) (extension-entry-system old)))
      (when (and (null (extension-requires extension))
                 (extension-requires old))
        (setf (extension-requires extension) (extension-requires old)))
      (when (and (null (extension-provides extension))
                 (extension-provides old))
        (setf (extension-provides extension) (extension-provides old)))
      ;; 清单发现的 PATH 比自登记时更具体；新对象没带就沿用旧的。
      (when (and (null (extension-path extension))
                 (extension-path old))
        (setf (extension-path extension) (extension-path old))))
    (setf (gethash key *extensions*) extension)
    extension))

(defun find-extension (name &key (errorp nil))
  "按名字找扩展；没有就 NIL（ERRORP 为真则报错）。"
  (or (gethash (extension-key name) *extensions*)
      (when errorp
        (error "没有这个扩展：~a" name))))

(defun all-extensions ()
  "所有已声明的扩展，按名字排序。"
  (sort (loop for extension being the hash-values of *extensions*
              collect extension)
        #'string-lessp :key #'extension-name))

(defun extension-source-string (extension)
  (source-location-string (extension-source extension)))

(defmacro define-extension (name &key description version api-version systems
                                      entry-system modes file-types hooks commands
                                      requires provides path)
  "声明一个扩展 NAME（字符串或符号），把它登记进 `*EXTENSIONS*`。

SYSTEMS         ASDF 系统名列表；加载由 EIKONAL.EXTENSIONS 负责。
ENTRY-SYSTEM    入口系统名；NIL 时取 SYSTEMS 的第一个。
MODES           这个扩展带来的模式符号列表（只作清单/诊断用）。
FILE-TYPES      可选的后缀关联（供审计；实际关联仍由扩展自己 DEFINE-FILE-TYPE）。
HOOKS           扩展提供的钩子名列表。
COMMANDS        扩展提供的命令名列表。
VERSION         插件版本字符串；API-VERSION 是要求的插件 API 版本。
REQUIRES        插件间依赖；PROVIDES 是清单里的 :PROVIDES plist。
PATH            插件目录（清单发现时由插件管理器填入）。
"
  `(register-extension
    (make-extension
     :name ,(extension-key name)
     :description ,description
     :version ,version
     :api-version ,api-version
     :systems ',systems
     :entry-system ,entry-system
     :modes ',modes
     :file-types ',file-types
     :hooks ',hooks
     :commands ',commands
     :requires ',requires
     :provides ',provides
     :path ,path
     :source (definition-source))))
