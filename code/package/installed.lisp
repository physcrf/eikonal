;;; 已安装表：扫描 ~/.eikonal.d/packages/、登记 ASDF 系统、读写 selected 列表。
;;;
;;; 和 Emacs 一样，安装状态以**目录**为准：package-directory 下每个子目录是一个已安装
;;; 包，清单在目录里；内存里的 `*PACKAGE-ALIST*` 是它的投影。这样不需要单独维护一份
;;; 容易和磁盘漂移的数据库。
(cl:in-package #:eikonal.package)

(defvar *package-alist* (make-hash-table :test #'equalp)
  "已安装包名 → 描述符。")

(defvar *package-initialized-p* nil)

(defparameter *package-selected-packages* '()
  "用户显式安装的包名（依赖不自动进入这个列表），照 Emacs 的 package-selected-packages。")

(defvar *package-change-hook* nil
  "Called with an action keyword before a package/config change (B6 checkpoint hook).

The package system does not depend on the editor, so the GUI installs the hook;
the hook is a checkpoint boundary, so its errors block the change.")
(defun note-package-change (action)
  (when *package-change-hook*
    ;; The installed hook captures the package directory for revert; failing
    ;; to capture it means the change cannot be rolled back, so report it to
    ;; the caller instead of silently installing without a checkpoint.
    (funcall *package-change-hook* action)))

(defun package-selected-file ()
  "selected 列表的落盘位置：<package-directory>/selected.sexp。"
  (merge-pathnames "selected.sexp" (package-directory)))

(defun package-initialized-p ()
  *package-initialized-p*)

(defun %installed-package-directories ()
  (let ((root (package-directory)))
    (if (uiop:directory-exists-p root)
        (remove-if (lambda (directory)
                     (let ((name (car (last (pathname-directory directory)))))
                       (or (null name) (char= (char name 0) #\.))))
                   (uiop:subdirectories root))
        '())))

(defun package-load-descriptor (directory)
  "把 DIRECTORY 里的清单读成「已安装」描述符；没有清单给 NIL。"
  (let ((descriptor (package-dir-info directory :builtin-p nil)))
    (when descriptor
      (setf (package-desc-installed-p descriptor) t)
      descriptor)))

(defun %register-asdf-directory (directory)
  "把 DIRECTORY 顶层的 .asd 注册进 ASDF，并把它加到 central registry。

只定义系统，不加载依赖；真正 LOAD 仍由 EIKONAL.PACKAGE.RUNTIME 的 LOAD-PLUGIN 做。"
  (pushnew directory asdf:*central-registry* :test #'equal)
  ; swallow-ok: ASDF 目录扫描是可选的包元数据
  (dolist (asd (ignore-errors (directory (merge-pathnames "*.asd" directory))))
    (handler-case
        (asdf:load-asd asd)
      (error (condition)
        (warn "登记包系统 ~a 失败：~a" asd condition)))))

(defun package-initialize (&key force)
  "扫描安装目录，填 `*PACKAGE-ALIST*`，登记 ASDF 系统与运行时清单。

只登记，不加载任何包代码；加载仍走 `EIKONAL.PACKAGE.RUNTIME:LOAD-PACKAGE`。重复调用是
幂等的（FORCE 时重新扫描）。"
  (when (or force (not *package-initialized-p*))
    (let ((table (make-hash-table :test #'equalp))
          (directories (%installed-package-directories)))
      (dolist (directory directories)
        (handler-case
            (let ((descriptor (package-load-descriptor directory)))
              (when descriptor
                (setf (gethash (package-desc-name descriptor) table) descriptor)
                (%register-asdf-directory directory)))
          (error (condition)
            (warn "跳过安装目录 ~a：~a" directory condition))))
      (setf *package-alist* table
            *package-initialized-p* t)
      ;; 让包发现器看见已安装包 + `*PACKAGE-DIRECTORIES*`（默认含环境包路径、
      ;; 内置主题）的清单；只登记，不加载。
      (eikonal.conditions:with-noted-errors
        ("package: startup discovery")
        (discover-packages))
      (package-load-selected))
    (values *package-alist*)))

(defun package-installed-p (name &optional requirement)
  "NAME 是否已安装；给了 REQUIREMENT 时还要求版本满足。"
  (package-initialize)
  (let ((descriptor (gethash (string-downcase (string name)) *package-alist*)))
    (and descriptor
         (version-requirement-satisfied-p
          (package-desc-version descriptor)
          requirement))))

(defun package-load (name &key force)
  "加载已安装/内置包 NAME（运行它的运行时初始化）；返回运行时包对象。

安装（PACKAGE-INSTALL）只把代码放到安装目录并登记；加载是另一步，和 Emacs 的
package 安装/激活分开一样。"
  (package-initialize)
  (load-package name :force force))

(defun package-unload (name &key force)
  "卸载包 NAME 的运行时注册；有依赖者时拒绝，除非 FORCE。ASDF 代码仍在镜像里。"
  (package-initialize)
  (unload-package name :force force))

(defun package-runtime-status (name)
  "包 NAME 的运行时状态字符串；没有对应运行时包就 NIL。"
  (let ((descriptor (find-runtime-package name)))
    (when descriptor
      (cond ((eq (package-desc-status descriptor) :failed) "failed")
            ((package-desc-loaded-p descriptor) "loaded")
            ((eq (package-desc-status descriptor) :loading) "loading")
            ((not (package-desc-enabled-p descriptor)) "disabled")
            (t "declared")))))

(defun package-installed-packages ()
  "所有已安装包，按名字排序。"
  (package-initialize)
  (sort (loop for descriptor being the hash-values of *package-alist*
              collect descriptor)
        #'string-lessp :key #'package-desc-name))

(defun package-installed-names ()
  (mapcar #'package-desc-name (package-installed-packages)))

;;; ---------------------------------------------------------------------------
;;; selected 列表
;;; ---------------------------------------------------------------------------
(defun package-load-selected ()
  "读 selected.sexp；文件不在或读不动就当空表，不挡启动。"
  (let ((path (probe-file (package-selected-file))))
    (when path
      (handler-case
          (let ((form (read-sexp-data path)))
            (setf *package-selected-packages*
                  (mapcar (lambda (name) (string-downcase (string name)))
                          (getf form :selected))))
        (error (condition)
          (warn "读 selected 列表 ~a 失败：~a" path condition))))
    *package-selected-packages*))

(defun package-save-selected ()
  "把 selected 列表写回 selected.sexp（临时文件 + rename，避免写一半）。"
  (let* ((path (package-selected-file))
         (temporary (merge-pathnames
                     (format nil ".selected-~a.tmp" (get-universal-time))
                     (package-directory))))
    (ensure-directories-exist path)
    (with-open-file (stream temporary :direction :output
                                       :if-exists :supersede
                                       :if-does-not-exist :create
                                       :external-format :utf-8)
      (let ((*print-pretty* t)
            (*print-circle* nil))
        (format stream "(:format 1~% :selected (~{\"~a\"~^ ~}))~%"
                (sort (copy-list *package-selected-packages*) #'string-lessp))))
    (uiop:rename-file-overwriting-target temporary path)
    path))

(defun package-selected-packages ()
  "用户显式安装的包名列表（依赖不自动进入）。"
  (package-initialize)
  *package-selected-packages*)

(defun package-select (name)
  (let ((name (string-downcase (string name))))
    (note-package-change :select)
    (pushnew name *package-selected-packages* :test #'equal)
    (package-save-selected)
    name))

(defun package-deselect (name)
  (let ((name (string-downcase (string name))))
    (note-package-change :deselect)
    (setf *package-selected-packages*
          (remove name *package-selected-packages* :test #'equal))
    (package-save-selected)
    name))
