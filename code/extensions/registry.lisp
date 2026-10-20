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
   #:list-extensions
   #:load-extension
   #:load-extensions
   #:load-default-extensions
   #:extension-loaded-p))

(in-package #:eikonal.extensions)

(defparameter *known-extensions*
  '(("math"
     :description "TeX 数学排版：公式对象与行内公式视图"
     :systems ("eikonal.math")
     :modes ()
     :file-types ())
    ("rich-text"
     :description "富文本对象：缓冲区之外的属性表与行内对象"
     :systems ("eikonal.rich.text")
     :modes ()
     :file-types ()))
  "随树发布的扩展清单；每项是 `(名字 :DESCRIPTION ... :SYSTEMS ...)`。

这里只登记元数据。真正的模式/文件类型由各扩展系统在自己的 `DEFINE-MODE` /
`DEFINE-FILE-TYPE` 里登记；清单里的 `:MODES` 是给人看的目录，不代替那些定义。")

(defparameter *default-extensions* '()
  "`LOAD-DEFAULT-EXTENSIONS` 要加载的名字；默认空，和「扩展默认不加载」一致。")

(defun %register-known-extension (spec)
  (destructuring-bind (name &key description systems modes file-types) spec
    (base:register-extension
     (base:make-extension
      :name name
      :description description
      :systems systems
      :modes modes
      :file-types file-types
      :source nil))))

(dolist (spec *known-extensions*)
  (%register-known-extension spec))

(defun list-extensions ()
  "列出清单里的扩展名与加载状态，一行一个；返回名字列表。"
  (let ((names '()))
    (dolist (extension (base:all-extensions) (nreverse names))
      (push (base:extension-name extension) names)
      (format t "~&~a~30t~:[未加载~;已加载~] ~@[— ~a~]~%"
              (base:extension-name extension)
              (base:extension-loaded-p extension)
              (base:extension-description extension)))
    names))

(defun load-extension (name &key force)
  "按清单加载扩展 NAME（字符串或符号），返回 EXTENSION。

按 `:SYSTEMS` 的顺序 `ASDF:LOAD-SYSTEM`；已经加载过且 FORCE 为 NIL 就直接返回。
系统名不在 ASDF 里时让 ASDF 的错误原样抛出——加载失败不该被吞成「没这个扩展」。"
  (let ((extension (base:find-extension name :errorp t)))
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
  "加载 `*DEFAULT-EXTENSIONS*`（默认空），返回加载到的 EXTENSION 列表。"
  (load-extensions *default-extensions* :force force))

(defun extension-loaded-p (name)
  "NAME 这个扩展是不是已经通过本系统加载过。"
  (let ((extension (base:find-extension name)))
    (and extension (base:extension-loaded-p extension))))
