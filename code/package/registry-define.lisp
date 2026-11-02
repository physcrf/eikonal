;;; DEFINE-RUNTIME-PACKAGE、已知声明登记与启动时的状态/发现。
;;; 表与生命周期见 REGISTRY.LISP，落盘见 REGISTRY-STATE.LISP。
(cl:in-package #:eikonal.package)

;;; ---------------------------------------------------------------------------
;;; 直接登记（没有清单文件的第三方）
;;; ---------------------------------------------------------------------------

(defmacro define-runtime-package (name &key description version api-version
                                       systems entry-system modes file-types
                                       hooks commands requires provides path)
  "声明一个运行时包 NAME（字符串或符号），登记为 PACKAGE-DESC。

  SYSTEMS 是 ASDF 系统名；MODES/FILE-TYPES/HOOKS/COMMANDS 是清单/审计用的元数据。
  PATH 是包目录（通常由清单发现填入）。"
  `(register-runtime-package
    (%make-package-desc
     :name ,(string-downcase (string name))
     :description ,description
     :version (or ,version "0.0.0")
     :api-version ,api-version
     :systems ',systems
     :entry-system ,entry-system
     :modes ',modes
     :file-types ',file-types
     :hooks ',hooks
     :commands ',commands
     :requires ',requires
     :provides ',provides
     :directory ,path
     :kind :runtime
     :source (base:definition-source))))

(defun register-known-package (spec)
  "登记一条**已知但可能还没加载**的运行时包声明 SPEC，返回 PACKAGE-DESC。"
  (destructuring-bind (name &key description version api-version systems
                            entry-system modes file-types hooks commands
                            requires provides path)
      spec
    (let ((descriptor
            (%make-package-desc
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
             :directory path
             :kind :runtime
             :source nil)))
      (when (runtime-package-state-disabled-p name)
        (setf (package-desc-enabled-p descriptor) nil
              (package-desc-status descriptor) :disabled))
      (register-runtime-package descriptor))))

(dolist (spec *known-runtime-packages*)
  (register-known-package spec))

;; 先读禁用状态，再发现；发现时 register-package-manifest 会按状态把 ENABLED-P 置 NIL。
(load-runtime-package-state)

;; 内置与安装目录里的 eikonal-package.sexp。只登记元数据，不加载代码。
(discover-packages)

;;; ---------------------------------------------------------------------------
;;; 列举
;;; ---------------------------------------------------------------------------

(defun list-runtime-packages ()
  "列出所有运行时包与状态，一行一个；返回名字列表。"
  (dolist (line (runtime-package-summary-lines))
    (format t "~&~a~%" line))
  (mapcar #'package-desc-name (all-runtime-packages)))

