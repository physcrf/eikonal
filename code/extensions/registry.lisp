;;; 扩展清单与按需加载（EIKONAL.EXTENSIONS）。
;;;
;;; BASE 里的 `DEFINE-EXTENSION` 只登记元数据，不碰 ASDF；这一层补上「拿清单去
;;; `ASDF:LOAD-SYSTEM`」的那一步。于是「有哪些扩展」和「怎么加载」分开：
;;;
;;;   (eikonal.extensions:list-extensions)        ; 清单
;;;   (eikonal.extensions:load-extension "math")  ; 按需加载
;;;   (eikonal.extensions:load-default-extensions); 默认那一档（现在是空的）
;;;
;;; 这是 Lem 的 `lem-site-init.asd` / extension-manager 在 eikonal 里的对应物：同一条
;;; `eikonal.extensions` 系统既声明清单，也提供加载入口；但加载仍然是 ASDF，不是另造
;;; 一套包管理器。
(cl:defpackage #:eikonal.extensions
  (:use #:common-lisp)
  (:local-nicknames
   (#:base #:eikonal.base))
  (:export
   #:*default-extensions*
   #:*known-extensions*
   #:register-known-extension
   #:list-extensions
   #:load-extension
   #:load-extensions
   #:load-default-extensions
   #:extension-loaded-p
   #:extension-enabled-p
   #:disable-extension
   #:enable-extension
   #:unload-extension
   #:retire-extension
   #:extension-disabled-error))

(in-package #:eikonal.extensions)

(define-condition extension-disabled-error (error)
  ((name :initarg :name :reader extension-disabled-error-name))
  (:report (lambda (condition stream)
             (format stream "扩展 ~a 已被禁用；ENABLE-EXTENSION 之后才能加载。"
                     (extension-disabled-error-name condition)))))

(defparameter *known-extensions*
  '(("math"
     :description "TeX 数学排版：公式对象与行内公式视图"
     :systems ("eikonal.math")
     :modes ()
     :file-types ())
    ("rich-text"
     :description "富文本对象：缓冲区之外的属性表与行内对象"
     :systems ("eikonal.rich-text")
     :modes ()
     :file-types ())
    ("image"
     :description "图片对象：文档里的 image-object，按路径延迟解码"
     :systems ("eikonal.image")
     :modes ()
     :file-types ()))
  "随树发布的扩展清单；每项是 `(名字 :DESCRIPTION ... :SYSTEMS ...)`。

这里只登记元数据。真正的模式/文件类型由各扩展系统在自己的 `DEFINE-MODE` /
`DEFINE-FILE-TYPE` 里登记；清单里的 `:MODES` 是给人看的目录，不代替那些定义。")

(defparameter *default-extensions* '()
  "`LOAD-DEFAULT-EXTENSIONS` 要加载的名字；默认空，和「扩展默认不加载」一致。")

(defun register-known-extension (spec)
  "登记一条**已知但可能还没加载**的扩展声明 SPEC，返回 EXTENSION。

SPEC 是 `(名字 :DESCRIPTION ... :SYSTEMS ... :MODES ... :FILE-TYPES ... :HOOKS ...
:COMMANDS ...)`，与 `*KNOWN-EXTENSIONS*` 里的一项同形。导出它是为了让第三方扩展在
自己的安装代码里登记，而不必改本文件的中央表 —— 否则「先有鸡还是先有蛋」：不加载
系统就查不到扩展，不登记又加载不了。"
  (destructuring-bind (name &key description systems modes file-types hooks commands)
      spec
    (base:register-extension
     (base:make-extension
      :name name
      :description description
      :systems systems
      :modes modes
      :file-types file-types
      :hooks hooks
      :commands commands
      :source nil))))

(dolist (spec *known-extensions*)
  (register-known-extension spec))

(defun list-extensions ()
  "列出清单里的扩展名与状态，一行一个；返回名字列表。"
  (let ((names '()))
    (dolist (extension (base:all-extensions) (nreverse names))
      (let ((name (base:extension-name extension))
            (status (cond ((not (base:extension-enabled-p extension)) "禁用")
                          ((base:extension-loaded-p extension) "已加载")
                          (t "未加载"))))
        (push name names)
        (format t "~&~a~30t~a ~@[— ~a~]~%"
                name status (base:extension-description extension))))
    names))

(defun load-extension (name &key force)
  "按清单加载扩展 NAME（字符串或符号），返回 EXTENSION。

按 `:SYSTEMS` 的顺序 `ASDF:LOAD-SYSTEM`；已经加载过且 FORCE 为 NIL 就直接返回。
系统名不在 ASDF 里时让 ASDF 的错误原样抛出——加载失败不该被吞成「没这个扩展」。"
  (let ((extension (base:find-extension name :errorp t)))
    (unless (base:extension-enabled-p extension)
      (error 'extension-disabled-error :name (base:extension-name extension)))
    (unless (and (base:extension-loaded-p extension) (not force))
      (dolist (system (base:extension-systems extension))
        (asdf:load-system system))
      ;; 扩展系统可能在加载时自己 DEFINE-EXTENSION，把表里那份换成新对象；加载状态
      ;; 要记在**现在表里那份**上，否则 LOADED-P 会写在旧对象上。
      (let ((loaded (base:find-extension name)))
        (setf (base:extension-loaded-p loaded) t)
        (return-from load-extension loaded)))
    extension))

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
自动模式不再选中它。"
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
    count))

(defun disable-extension (name)
  "禁用扩展 NAME，返回它。

只改清单里的 `ENABLED-P`：已加载进镜像的代码不会消失（ASDF 没有 unload），
但 `LOAD-EXTENSION` 会拒绝再加载它；已经定义的模式/命令仍在。要撤掉模式/文件类型/
钩子的注册，用 `RETIRE-EXTENSION`（或 `UNLOAD-EXTENSION`，它会先 retire）。
重启仍是最干净的卸载。"
  (let ((extension (base:find-extension name :errorp t)))
    (setf (base:extension-enabled-p extension) nil)
    extension))

(defun enable-extension (name)
  "重新允许加载扩展 NAME，返回它；不会自动加载。"
  (let ((extension (base:find-extension name :errorp t)))
    (setf (base:extension-enabled-p extension) t)
    extension))

(defun unload-extension (name)
  "把扩展 NAME 标成禁用且未加载，并摘掉它登记的模式/文件类型/钩子，返回它。

这是**半套卸载**：ASDF 没有 unload，代码还在镜像里；命令表里的命令也撤不掉。
`LOAD-EXTENSION` 之后不会再碰它，除非先 `ENABLE-EXTENSION`。"
  (let ((extension (base:find-extension name :errorp t)))
    (retire-extension name)
    (setf (base:extension-enabled-p extension) nil
          (base:extension-loaded-p extension) nil)
    extension))

(defun extension-loaded-p (name)
  "NAME 这个扩展是不是已经通过本系统加载过。"
  (let ((extension (base:find-extension name)))
    (and extension (base:extension-loaded-p extension))))

(defun extension-enabled-p (name)
  "NAME 这个扩展现在允许加载吗。"
  (let ((extension (base:find-extension name)))
    (and extension (base:extension-enabled-p extension))))
