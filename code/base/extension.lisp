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
;;; `ASDF:LOAD-SYSTEM`，见 code/extensions/registry.lisp。
(cl:in-package #:eikonal.base)

(defstruct (extension
             (:constructor make-extension
                 (&key name description systems modes file-types hooks commands
                       source (loaded-p nil) (enabled-p t))))
  "一个扩展的声明。NAME 是清单键（字符串，小写）；SYSTEMS 是 ASDF 系统名（字符串）。"
  (name "" :read-only t :type string)
  (description nil)
  (systems '())
  (modes '())
  (file-types '())
  (hooks '())
  (commands '())
  (source nil)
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

同名扩展来自另一个文件会发 warning；重载同一个声明文件不报。注册表只保留最新一份，
旧对象上的 `LOADED-P` 不自动搬过来——加载状态归 EIKONAL.EXTENSIONS 管。"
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
    ;; 已经禁用的扩展被重新声明（比如它的系统又被加载了一次）时保留禁用状态；
    ;; 否则加载时自己的 DEFINE-EXTENSION 会把用户的禁用悄悄撤销。
    (when (and old (not (extension-enabled-p old)))
      (setf (extension-enabled-p extension) nil))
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

(defmacro define-extension (name &key description systems modes file-types
                                      hooks commands)
  "声明一个扩展 NAME（字符串或符号），把它登记进 `*EXTENSIONS*`。

SYSTEMS         ASDF 系统名列表；加载由 EIKONAL.EXTENSIONS 负责。
MODES           这个扩展带来的模式符号列表（只作清单/诊断用）。
FILE-TYPES      可选的后缀关联（供审计；实际关联仍由扩展自己 DEFINE-FILE-TYPE）。
HOOKS           扩展提供的钩子名列表。
COMMANDS        扩展提供的命令名列表。
"
  `(register-extension
    (make-extension
     :name ,(extension-key name)
     :description ,description
     :systems ',systems
     :modes ',modes
     :file-types ',file-types
     :hooks ',hooks
     :commands ',commands
     :source (definition-source))))
