;;; 扩展清单、插件发现与按需加载（EIKONAL.EXTENSIONS）。
;;;
;;; BASE 里的 `DEFINE-EXTENSION` 只登记元数据，不碰 ASDF；这一层补上「拿清单去
;;; `ASDF:LOAD-SYSTEM`」的那一步，以及插件的生命周期：
;;;
;;;   (eikonal.extensions:list-extensions)        ; 清单
;;;   (eikonal.extensions:load-plugin "math")     ; 按需加载
;;;   (eikonal.extensions:load-default-extensions); 默认那一档（现在是空的）
;;;
;;; 这是 Lem 的 `lem-site-init.asd` / extension-manager 在 eikonal 里的对应物：同一条
;;; `eikonal.extensions` 系统既声明清单，也提供加载入口；但加载仍然是 ASDF，不是另造
;;; 一套包管理器。
;;;
;;; 发现：内置 `code/extensions/*/eikonal-plugin.sexp`、用户 `~/.eikonal.d/plugins/`
;;; 以及 `EIKONAL_PLUGIN_PATH`。清单只登记 :DECLARED，不加载代码。
(cl:in-package #:eikonal.extensions)

(define-condition extension-disabled-error (error)
  ((name :initarg :name :reader extension-disabled-error-name))
  (:report (lambda (condition stream)
             (format stream "扩展 ~a 已被禁用；ENABLE-EXTENSION 之后才能加载。"
                     (extension-disabled-error-name condition)))))

(defparameter *known-extensions* '()
  "随树发布的扩展清单。

内置插件现在由各自的 `eikonal-plugin.sexp` 发现（见 MANIFEST.LISP），所以这张表
默认是空的。保留它是为了两条兼容路径：第三方在安装代码里 `REGISTER-KNOWN-EXTENSION`，
以及没有清单文件的旧扩展。
")

(defparameter *default-extensions* '()
  "`LOAD-DEFAULT-EXTENSIONS` 要加载的名字；默认空，和「扩展默认不加载」一致。")

;;; ---------------------------------------------------------------------------
;;; 生命周期函数
;;; ---------------------------------------------------------------------------

(defvar *plugin-initializers* (make-hash-table :test #'equalp)
  "插件名（小写字符串）→ 加载后要调的函数。")

(defvar *plugin-teardowns* (make-hash-table :test #'equalp)
  "插件名（小写字符串）→ 卸载前要调的函数。")

(defun %plugin-key (name)
  (string-downcase (string name)))

(defun register-plugin-lifecycle (name &key initialize teardown)
  "登记插件 NAME 的生命周期函数。

插件在自己的 ASDF 系统加载时调用它；管理器在 `ASDF:LOAD-SYSTEM` 返回后、把状态置成
:LOADED 之前调用 INITIALIZE，在 `UNLOAD-PLUGIN` 摘注册之前调用 TEARDOWN。两个函数都
接收扩展对象。函数可以给符号或函数对象。返回 NAME。"
  (let ((key (%plugin-key name)))
    (when initialize
      (setf (gethash key *plugin-initializers*) initialize))
    (when teardown
      (setf (gethash key *plugin-teardowns*) teardown))
    name))

(defun plugin-initialize (extension)
  "调用 EXTENSION 登记的初始化函数（如果有），返回 EXTENSION。"
  (let ((function (gethash (base:extension-name extension)
                           *plugin-initializers*)))
    (when function
      (funcall function extension)))
  extension)

(defun plugin-teardown (extension)
  "调用 EXTENSION 登记的清理函数（如果有），返回 EXTENSION。"
  (let ((function (gethash (base:extension-name extension)
                           *plugin-teardowns*)))
    (when function
      (funcall function extension)))
  extension)

;;; ---------------------------------------------------------------------------
;;; 兼容的清单登记
;;; ---------------------------------------------------------------------------

(defun register-known-extension (spec)
  "登记一条**已知但可能还没加载**的扩展声明 SPEC，返回 EXTENSION。

SPEC 是 `(名字 :DESCRIPTION ... :VERSION ... :API-VERSION ... :SYSTEMS ...
:MODES ... :FILE-TYPES ... :HOOKS ... :COMMANDS ... :REQUIRES ... :PROVIDES ...)`
的 plist。内置插件现在走 `eikonal-plugin.sexp`；这个函数留给第三方在安装代码里登记，
或没有清单文件的旧扩展。
"
  (destructuring-bind (name &key description version api-version systems
                            entry-system modes file-types hooks commands
                            requires provides path)
      spec
    (base:register-extension
     (base:make-extension
      :name name
      :description description
      :version version
      :api-version api-version
      :systems systems
      :entry-system entry-system
      :modes modes
      :file-types file-types
      :hooks hooks
      :commands commands
      :requires requires
      :provides provides
      :path path
      :source nil))))

(dolist (spec *known-extensions*)
  (register-known-extension spec))

;; 内置与用户目录里的 eikonal-plugin.sexp。只登记元数据，不加载代码。
(discover-plugins)

;;; ---------------------------------------------------------------------------
;;; 列举
;;; ---------------------------------------------------------------------------

(defun list-extensions ()
  "列出所有扩展/插件与状态，一行一个；返回名字列表。"
  (dolist (line (plugin-summary-lines))
    (format t "~&~a~%" line))
  (mapcar #'base:extension-name (base:all-extensions)))

(defun list-plugins ()
  "`LIST-EXTENSIONS` 的插件叫法；返回名字列表。"
  (list-extensions))

;;; ---------------------------------------------------------------------------
;;; 加载 / 禁用 / 卸载
;;; ---------------------------------------------------------------------------

(defun %check-plugin-api (extension)
  (let ((required (base:extension-api-version extension)))
    (unless (plugin-api-compatible-p required)
      (setf (base:extension-status extension) :failed
            (base:extension-error extension)
            (format nil "要求 API ~a，当前 ~a" required +plugin-api-version+))
      (error 'plugin-api-incompatible-error
             :extension extension
             :required required
             :supported +plugin-api-version+))))

(defun %system-loaded-p (name)
  "ASDF 系统 NAME 是否已经在当前镜像里加载过。"
  (let ((system (asdf:find-system name nil)))
    (and system (asdf:component-loaded-p system))))

(defun load-extension (name &key force)
  "按清单加载扩展 NAME（字符串或符号），返回 EXTENSION。

按 `:SYSTEMS` 的顺序 `ASDF:LOAD-SYSTEM`；已经加载过且 FORCE 为 NIL 就直接返回。
加载成功后调用插件登记的初始化函数，把状态置成 :LOADED；失败时状态 :FAILED、错误写进
`EXTENSION-ERROR`，并把条件重新抛出。系统名不在 ASDF 里时让 ASDF 的错误原样抛出——
加载失败不该被吞成「没这个扩展」。
"
  (let ((extension (base:find-extension name :errorp t)))
    (unless (base:extension-enabled-p extension)
      (error 'extension-disabled-error :name (base:extension-name extension)))
    (%check-plugin-api extension)
    (unless (and (base:extension-loaded-p extension) (not force))
      ;; 卸载会摘掉模式/文件类型，但 ASDF 里的代码还在。下次重新加载时如果系统已经
      ;; 是 loaded，ASDF 默认不会再跑顶层形式，注册就回不来；所以系统已加载而扩展
      ;; 未加载时要强制重放系统。首次加载时系统还没 loaded，不做多余的重编译。
      (let ((reload-p (or force
                          (some #'%system-loaded-p
                                (base:extension-systems extension)))))
        (setf (base:extension-status extension) :loading
              (base:extension-error extension) nil)
        (handler-case
            (progn
              (dolist (system (base:extension-systems extension))
                (asdf:load-system system :force reload-p))
            ;; 扩展系统可能在加载时自己 DEFINE-EXTENSION，把表里那份换成新对象；
            ;; 加载状态与初始化都要落在**现在表里那份**上。
            (let ((loaded (base:find-extension (base:extension-name extension))))
              (setf (base:extension-status loaded) :loading)
              (plugin-initialize loaded)
              (setf (base:extension-status loaded) :loaded
                    (base:extension-loaded-p loaded) t
                    (base:extension-error loaded) nil)
              (return-from load-extension loaded)))
        (error (condition)
          (let ((failed (base:find-extension (base:extension-name extension))))
            (when failed
              (setf (base:extension-status failed) :failed
                    (base:extension-error failed) (princ-to-string condition)
                    (base:extension-loaded-p failed) nil)))
          (error condition)))))
    extension))

(defun load-plugin (name &key force)
  "`LOAD-EXTENSION` 的插件叫法；返回扩展对象。"
  (load-extension name :force force))

(defun load-extensions (names &key force)
  "依次加载 NAMES，返回加载到的 EXTENSION 列表。"
  (loop for name in names
        collect (load-extension name :force force)))

(defun load-default-extensions (&key force)
  "加载 `*DEFAULT-EXTENSIONS*` 里**没被禁用**的扩展，返回加载到的列表。"
  (load-extensions (remove-if-not #'extension-enabled-p *default-extensions*)
                   :force force))

(defun retire-extension (name)
  "把扩展 NAME **已登记的注册**摘掉：模式、文件类型、钩子；返回摘掉的条数。

ASDF 没有 unload，代码还在镜像里；能撤的是注册表里的东西。命令表里的命令没有通用的
反注册 API（CLIM 的 DEFINE-COMMAND 是全局的），所以这里不碰命令 —— 文档里说清楚，
不假装卸载得干干净净。

已经打开着的缓冲区仍持有旧模式对象；`unregister-mode` 只让**之后**的 FIND-MODE /
自动模式不再选中它。
"
  (let ((extension (base:find-extension name :errorp t))
        (count 0))
    (dolist (mode (base:extension-modes extension))
      (when (base:unregister-mode mode) (incf count)))
    (dolist (type (base:extension-file-types extension))
      (incf count (base:unregister-file-type type)))
    (dolist (hook (base:extension-hooks extension))
      (when (base:find-hook hook)
        (base:clear-hook hook)
        (incf count)))
    (setf (base:extension-status extension) :disabled)
    count))

(defun disable-extension (name)
  "禁用扩展 NAME，返回它。

只改清单里的 `ENABLED-P`：已加载进镜像的代码不会消失（ASDF 没有 unload），
但 `LOAD-EXTENSION` 会拒绝再加载它；已经定义的模式/命令仍在。要撤掉模式/文件类型/
钩子的注册，用 `RETIRE-EXTENSION`（或 `UNLOAD-EXTENSION`，它会先 retire）。
重启仍是最干净的卸载。
"
  (let ((extension (base:find-extension name :errorp t)))
    (setf (base:extension-enabled-p extension) nil
          (base:extension-status extension) :disabled)
    extension))

(defun enable-extension (name)
  "重新允许加载扩展 NAME，返回它；不会自动加载。"
  (let ((extension (base:find-extension name :errorp t)))
    (setf (base:extension-enabled-p extension) t
          (base:extension-status extension)
          (if (base:extension-loaded-p extension) :loaded :declared))
    extension))

(defun unload-extension (name)
  "卸载扩展 NAME：先跑 TEARDOWN，再摘注册，最后标成禁用且未加载。

这是**半套卸载**：ASDF 没有 unload，代码还在镜像里；命令表里的命令也撤不掉。
`LOAD-EXTENSION` 之后不会再碰它，除非先 `ENABLE-EXTENSION`。
"
  (let ((extension (base:find-extension name :errorp t)))
    (when (base:extension-loaded-p extension)
      (handler-case
          (plugin-teardown extension)
        (error (condition)
          (warn "插件 ~a 的 teardown 出错：~a"
                (base:extension-name extension) condition))))
    (retire-extension (base:extension-name extension))
    (setf (base:extension-enabled-p extension) nil
          (base:extension-loaded-p extension) nil
          (base:extension-status extension) :disabled)
    extension))

(defun unload-plugin (name)
  "`UNLOAD-EXTENSION` 的插件叫法；返回扩展对象。"
  (unload-extension name))

(defun extension-loaded-p (name)
  "NAME 这个扩展是不是已经通过本系统加载过。"
  (let ((extension (base:find-extension name)))
    (and extension (base:extension-loaded-p extension))))

(defun extension-enabled-p (name)
  "NAME 这个扩展现在允许加载吗。"
  (let ((extension (base:find-extension name)))
    (and extension (base:extension-enabled-p extension))))
