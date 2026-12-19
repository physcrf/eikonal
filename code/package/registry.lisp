;;; 2026-11-02 LF1：本文件保留运行时表、注册/查询与生命周期函数；
;;; 禁用状态落盘见 REGISTRY-STATE.LISP，声明宏见 REGISTRY-DEFINE.LISP，
;;; 加载/禁用/卸载见 REGISTRY-LOAD.LISP。
;;; 运行时包的注册、生命周期与按需加载。
;;;
;;; 与包管理器共用 `PACKAGE-DESC`：同一个描述符既描述“装什么版本/依赖什么”，
;;; 也描述“加载后有什么系统/模式/钩子、现在是什么状态”。加载仍然走 ASDF。
(cl:in-package #:eikonal.package)

(define-condition package-disabled-error (error)
  ((name :initarg :name :reader package-disabled-error-name))
  (:report (lambda (condition stream)
             (format stream "包 ~a 已被禁用；ENABLE-PACKAGE 之后才能加载。"
                     (package-disabled-error-name condition)))))

(defparameter *known-runtime-packages* '()
  "直接登记、没有清单文件的运行时包声明；内置包走 eikonal-package.sexp。")

(defparameter *runtime-package-state-file*
  (merge-pathnames ".eikonal.d/runtime-packages.sexp" (user-homedir-pathname))
  "禁用/启用状态的落盘位置；只记名字，不记代码或安装目录。")

(defvar *disabled-runtime-packages* '()
  "从状态文件读出的禁用包名（小写）。")

(defparameter *default-runtime-packages* '()
  "`LOAD-DEFAULT-RUNTIME-PACKAGES` 要加载的名字；默认空。")

;;; ---------------------------------------------------------------------------
;;; 运行时表
;;; ---------------------------------------------------------------------------

(defvar *runtime-packages* (make-hash-table :test #'equalp)
  "运行时包名（小写字符串）→ PACKAGE-DESC。")

(defun runtime-package-key (name)
  (string-downcase (string name)))

(defun register-runtime-package (descriptor)
  "登记 DESCRIPTOR（一个 PACKAGE-DESC），返回它。

同名包重新登记时保留按名字走的状态（loaded/disabled）和自登记时通常没有的清单
元数据；注册表只保留最新一份。
"
  (check-type descriptor package-desc)
  (let* ((key (runtime-package-key (package-desc-name descriptor)))
         (old (gethash key *runtime-packages*)))
    ;; 同一个包在清单（eikonal-package.sexp）和入口源码（如 eikonal.math 的
    ;; math-objects.lisp）里各声明一次是正常结构：源码那次要把 :COMMANDS 等元数据
    ;; 登记齐全。只有版本/系统真的不一致时才值得警告，否则每次加载都会报“覆盖”。
    (when (and old
               (not (eq old descriptor))
               (package-desc-source old)
               (package-desc-source descriptor)
               (not (equal (package-source-string old)
                           (package-source-string descriptor)))
               (not (and (equal (package-desc-version old)
                                (package-desc-version descriptor))
                         (equal (package-desc-systems old)
                                (package-desc-systems descriptor)))))
      (warn "运行时包 ~a 已经在 ~a 声明过，现在又被 ~a 覆盖。"
            key
            (package-source-string old)
            (package-source-string descriptor)))
    (when old
      (unless (package-desc-enabled-p old)
        (setf (package-desc-enabled-p descriptor) nil))
      (when (or (eq (package-desc-status descriptor) :declared)
                (eq (package-desc-status old) :loading))
        (setf (package-desc-status descriptor) (package-desc-status old)))
      (when (and (package-desc-loaded-p old)
                 (null (package-desc-loaded-p descriptor)))
        (setf (package-desc-loaded-p descriptor) t))
      (when (and (package-desc-error old)
                 (null (package-desc-error descriptor)))
        (setf (package-desc-error descriptor) (package-desc-error old)))
      (when (and (null (package-desc-version descriptor))
                 (package-desc-version old))
        (setf (package-desc-version descriptor) (package-desc-version old)))
      (when (and (null (package-desc-api-version descriptor))
                 (package-desc-api-version old))
        (setf (package-desc-api-version descriptor)
              (package-desc-api-version old)))
      (when (and (null (package-desc-entry-system descriptor))
                 (package-desc-entry-system old))
        (setf (package-desc-entry-system descriptor)
              (package-desc-entry-system old)))
      (when (and (null (package-desc-requires descriptor))
                 (package-desc-requires old))
        (setf (package-desc-requires descriptor) (package-desc-requires old)))
      (when (and (null (package-desc-provides descriptor))
                 (package-desc-provides old))
        (setf (package-desc-provides descriptor) (package-desc-provides old)))
      (when (and (null (package-desc-capabilities descriptor))
                 (package-desc-capabilities old))
        (setf (package-desc-capabilities descriptor)
              (package-desc-capabilities old)))
      (when (and (null (package-desc-permissions descriptor))
                 (package-desc-permissions old))
        (setf (package-desc-permissions descriptor)
              (package-desc-permissions old)))
      (when (and (null (package-desc-agent-tools descriptor))
                 (package-desc-agent-tools old))
        (setf (package-desc-agent-tools descriptor)
              (package-desc-agent-tools old)))
      (when (and (null (package-desc-extensions descriptor))
                 (package-desc-extensions old))
        (setf (package-desc-extensions descriptor)
              (package-desc-extensions old)))
      (when (and (null (package-desc-directory descriptor))
                 (package-desc-directory old))
        (setf (package-desc-directory descriptor) (package-desc-directory old)))
      ;; HOOK-SNAPSHOTS 是「加载前用户已有的 hook 函数」基线；重建描述符（package-
      ;; initialize :force / install / delete 都会走）时必须保留，否则下一次 unload
      ;; 会把包的 hook 当成用户函数留下来，或者在没有基线时误清用户 hook。
      (when (and (null (package-desc-hook-snapshots descriptor))
                 (package-desc-hook-snapshots old))
        (setf (package-desc-hook-snapshots descriptor)
              (package-desc-hook-snapshots old))))
    (setf (gethash key *runtime-packages*) descriptor)
    descriptor))

(defun find-runtime-package (name &key (errorp nil))
  "按名字找运行时包；没有就 NIL（ERRORP 为真则报错）。"
  (or (gethash (runtime-package-key name) *runtime-packages*)
      (when errorp
        (error "没有这个运行时包：~a" name))))

(defun all-runtime-packages ()
  "所有已声明的运行时包，按名字排序。"
  (sort (loop for descriptor being the hash-values of *runtime-packages*
              collect descriptor)
        #'string-lessp :key #'package-desc-name))

(defun package-loaded-p (name)
  "NAME 这个运行时包是不是已经通过本系统加载过。"
  (let ((descriptor (find-runtime-package name)))
    (and descriptor (package-desc-loaded-p descriptor))))

(defun package-enabled-p (name)
  "NAME 这个运行时包现在允许加载吗。"
  (let ((descriptor (find-runtime-package name)))
    (and descriptor (package-desc-enabled-p descriptor))))

;;; ---------------------------------------------------------------------------
;;; 生命周期函数
;;; ---------------------------------------------------------------------------

(defvar *package-initializers* (make-hash-table :test #'equalp)
  "包名（小写字符串）→ 加载后要调的函数。")

(defvar *package-teardowns* (make-hash-table :test #'equalp)
  "包名（小写字符串）→ 卸载前要调的函数。")

(defun %package-key (name)
  (string-downcase (string name)))

(defun register-package-lifecycle (name &key initialize teardown)
  "登记包 NAME 的生命周期函数；函数接收 PACKAGE-DESC。返回 NAME。"
  (let ((key (%package-key name)))
    (when initialize
      (setf (gethash key *package-initializers*) initialize))
    (when teardown
      (setf (gethash key *package-teardowns*) teardown))
    name))

(defun runtime-initialize (descriptor)
  "调用 DESCRIPTOR 登记的初始化函数（如果有），返回 DESCRIPTOR。"
  (let ((function (gethash (package-desc-name descriptor)
                           *package-initializers*)))
    (when function
      (funcall function descriptor)))
  descriptor)

(defun runtime-teardown (descriptor)
  "调用 DESCRIPTOR 登记的清理函数（如果有），返回 DESCRIPTOR。"
  (let ((function (gethash (package-desc-name descriptor)
                           *package-teardowns*)))
    (when function
      (funcall function descriptor)))
  descriptor)

