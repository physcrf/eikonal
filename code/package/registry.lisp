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
    (when (and old
               (not (eq old descriptor))
               (package-desc-source old)
               (package-desc-source descriptor)
               (not (equal (package-source-string old)
                           (package-source-string descriptor))))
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

;;; ---------------------------------------------------------------------------
;;; 禁用状态落盘
;;; ---------------------------------------------------------------------------

(defun runtime-package-state-disabled-p (name)
  "NAME 是否在状态文件里被标成禁用。"
  (member (string-downcase (string name)) *disabled-runtime-packages*
          :test #'string=))

(defun %read-runtime-package-state (file)
  (when (probe-file file)
    (handler-case
        (with-open-file (in file :direction :input :if-does-not-exist nil)
          (when in
            (let ((*read-eval* nil))
              (read in nil nil))))
      (error () nil))))

(defun load-runtime-package-state (&key (file *runtime-package-state-file*))
  "读 FILE 里的禁用包名；返回禁用列表。坏文件当空表。"
  (let* ((state (%read-runtime-package-state file))
         (names (and (listp state)
                     (mapcar (lambda (name) (string-downcase (string name)))
                             (getf state :disabled)))))
    (setf *disabled-runtime-packages* (remove-duplicates names :test #'string=))
    (dolist (descriptor (all-runtime-packages))
      (when (runtime-package-state-disabled-p
             (package-desc-name descriptor))
        (setf (package-desc-enabled-p descriptor) nil
              (package-desc-status descriptor) :disabled)))
    *disabled-runtime-packages*))

(defun save-runtime-package-state (&key (file *runtime-package-state-file*))
  "把禁用列表写回 FILE；临时文件 + rename，写一半不会留下坏文件。"
  (ensure-directories-exist file)
  (let ((temporary (merge-pathnames
                    (format nil ".runtime-packages-~a.tmp" (random 1000000))
                    (uiop:pathname-directory-pathname file))))
    (with-open-file (out temporary :direction :output
                                  :if-exists :supersede
                                  :if-does-not-exist :create)
      (let ((*print-pretty* t))
        (prin1 `(:format 1 :disabled
                 ,(sort (copy-list *disabled-runtime-packages*) #'string<))
               out)
        (terpri out)))
    (uiop:rename-file-overwriting-target temporary file)
    file))

(defun %note-runtime-package-disabled (name &key (disabled t))
  "更新内存状态并落盘；DISABLED 为 NIL 表示重新启用。"
  (let ((key (string-downcase (string name))))
    (if disabled
        (pushnew key *disabled-runtime-packages* :test #'string=)
        (setf *disabled-runtime-packages*
              (remove key *disabled-runtime-packages* :test #'string=)))
    (ignore-errors (save-runtime-package-state))
    key))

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

;;; ---------------------------------------------------------------------------
;;; 加载 / 禁用 / 卸载
;;; ---------------------------------------------------------------------------

(defun %check-package-api (descriptor)
  (let ((required (package-desc-api-version descriptor)))
    (unless (runtime-api-compatible-p required)
      (setf (package-desc-status descriptor) :failed
            (package-desc-error descriptor)
            (format nil "要求 API ~a，当前 ~a" required +runtime-api-version+))
      (error 'runtime-api-incompatible-error
             :package descriptor
             :required required
             :supported +runtime-api-version+))))

(defun %system-loaded-p (name)
  "ASDF 系统 NAME 是否已经在当前镜像里加载过。"
  (let ((system (asdf:find-system name nil)))
    (and system (asdf:component-loaded-p system))))

(defun %snapshot-hooks (descriptor)
  "记下 DESCRIPTOR 的钩子在包初始化前的函数列表。"
  (loop for designator in (package-desc-hooks descriptor)
        for hook = (ignore-errors (base:find-hook designator))
        collect (cons designator
                     (and hook (copy-list (base:hook-functions hook))))))

(defun %load-requirement (requirement seen force)
  "加载 REQUIREMENT 指向的运行时包；已加载/正在加载就跳过。"
  (let* ((name (package-requirement-name requirement))
         (version (package-requirement-version requirement))
         (descriptor (or (find-runtime-package name)
                         (package-available-package name version))))
    (unless descriptor
      (error 'package-dependency-error
             :name name :requirement version
             :reason (format nil "~a 依赖它，但归档里没有" name)))
    (unless (%constraints-satisfied-p descriptor (list requirement))
      (error 'package-version-error
             :name name
             :version (package-desc-version descriptor)
             :requirement version))
    (unless (or (package-desc-loaded-p descriptor)
                (member (package-desc-name descriptor) seen :test #'string=))
      (load-package (package-desc-name descriptor)
                    :force force :seen seen))
    descriptor))

(defun load-package (name &key force seen)
  "按清单加载运行时包 NAME；返回 PACKAGE-DESC。

先递归加载 `:REQUIRES`（eikon → link/math/image，latex → ebib），再按 `:SYSTEMS`
顺序 ASDF:LOAD-SYSTEM；成功后调用初始化函数并置 :LOADED。SEEN 只用于依赖环。"
  (let ((descriptor (find-runtime-package name :errorp t)))
    (unless (package-desc-enabled-p descriptor)
      (error 'package-disabled-error :name (package-desc-name descriptor)))
    (%check-package-api descriptor)
    (unless (member (package-desc-name descriptor) seen :test #'string=)
      (dolist (requirement (package-desc-requires descriptor))
        (%load-requirement requirement
                           (cons (package-desc-name descriptor) seen)
                           force)))
    (when (member (package-desc-name descriptor) seen :test #'string=)
      (return-from load-package descriptor))
    (unless (and (package-desc-loaded-p descriptor) (not force))
      (let ((reload-p (or force
                          (some #'%system-loaded-p
                                (package-desc-systems descriptor)))))
        (setf (package-desc-status descriptor) :loading
              (package-desc-error descriptor) nil)
        (handler-case
            (progn
              ;; **快照要在 ASDF 加载之前取**：包在文件加载时（documented norm，见
              ;; extension-protocol.md §4.8）就往 hook 上挂函数。加载之后再快照，这些
              ;; 函数会被当成「用户预先挂的基线」，RETIRE-PACKAGE 永远不会摘掉它们
              ;; （markdown 的 markdown-mode-hook / before-save-hook 就是这样漏的）。
              ;; 已有快照（重复 load / force 重载）时保留第一次的基线，别把上一轮装进去
              ;; 的函数算成用户函数。
              (let ((current (find-runtime-package
                              (package-desc-name descriptor))))
                (when (and current
                           (null (package-desc-hook-snapshots current)))
                  (setf (package-desc-hook-snapshots current)
                        (%snapshot-hooks current))))
              (dolist (system (package-desc-systems descriptor))
                (asdf:load-system system :force reload-p))
              (let ((loaded (find-runtime-package
                             (package-desc-name descriptor))))
                (setf (package-desc-status loaded) :loading)
                (runtime-initialize loaded)
                (setf (package-desc-status loaded) :loaded
                      (package-desc-loaded-p loaded) t
                      (package-desc-error loaded) nil)
                (return-from load-package loaded)))
          (error (condition)
            (let ((failed (find-runtime-package
                           (package-desc-name descriptor))))
              (when failed
                (setf (package-desc-status failed) :failed
                      (package-desc-error failed) (princ-to-string condition)
                      (package-desc-loaded-p failed) nil)))
            (error condition)))))
    descriptor))

(defun load-runtime-packages (names &key force)
  "依次加载 NAMES，返回加载到的包描述符列表。"
  (loop for name in names collect (load-package name :force force)))

(defun load-default-runtime-packages (&key force)
  "加载 `*DEFAULT-RUNTIME-PACKAGES*` 里没被禁用的包。"
  (load-runtime-packages
   (remove-if-not #'package-enabled-p *default-runtime-packages*)
   :force force))

(defun %find-command-symbol (name &optional descriptor)
  "把清单里的命令名（字符串/符号）化成当前镜像里的命令符号。

有 DESCRIPTOR 时先到它自己的系统包里找；同名命令在别的包也定义了时，不会先撞上
别的包那个符号。
"
  (if (symbolp name)
      name
      (or (and descriptor
               (loop for system in (package-desc-systems descriptor)
                     for package = (find-package (string-upcase system))
                     for symbol = (and package
                                       (find-symbol (string-upcase (string name))
                                                    package))
                     when (and symbol (fboundp symbol))
                       return symbol))
          (loop for package in (list-all-packages)
                for symbol = (find-symbol (string-upcase (string name)) package)
                when (and symbol (fboundp symbol))
                  return symbol))))

(defun %remove-runtime-command (name &optional descriptor)
  "从所有已知命令表里摘掉命令 NAME；返回摘掉的表数。"
  (let* ((symbol (%find-command-symbol name descriptor))
         (clim (find-package "EIKONAL.CLIM"))
         (remove (and clim (find-symbol "REMOVE-COMMAND-FROM-COMMAND-TABLE" clim)))
         (table-name (and clim (find-symbol "COMMAND-TABLE-NAME" clim)))
         (tables (or (and clim (find-symbol "*COMMAND-TABLES*" clim))
                     (let ((internals (find-package "EIKONAL.CLIM.INTERNALS")))
                       (and internals
                            (find-symbol "*COMMAND-TABLES*" internals)))))
         (removed 0))
    (when (and symbol remove (fboundp remove) tables (boundp tables))
      (loop for table being the hash-values of (symbol-value tables)
            for designator = (and table-name
                                 (fboundp table-name)
                                 (ignore-errors (funcall table-name table)))
            do (when (and designator
                          (ignore-errors
                           (funcall remove symbol designator :errorp nil)))
                 (incf removed))))
    removed))

(defun retire-package (name)
  "把包 NAME 已登记的注册摘掉：模式、文件类型、钩子、命令；返回摘掉的条数。"
  (let ((descriptor (find-runtime-package name :errorp t))
        (count 0))
    (dolist (mode (package-desc-modes descriptor))
      (when (base:unregister-mode mode) (incf count)))
    (dolist (type (package-desc-file-types descriptor))
      (incf count (base:unregister-file-type type)))
    ;; 包加载时 REGISTER-DOCUMENT-FORMAT 留下的后缀；退役时按包名摘掉。
    (dolist (system (package-desc-systems descriptor))
      (incf count (base:unregister-document-formats-for-package system)))
    (let ((snapshots (package-desc-hook-snapshots descriptor)))
      (dolist (designator (package-desc-hooks descriptor))
        (let ((hook (ignore-errors (base:find-hook designator))))
          (when hook
            (if snapshots
                (let ((baseline (cdr (assoc designator snapshots :test #'equal))))
                  (dolist (function (base:hook-functions hook))
                    (unless (member function baseline :test #'eq)
                      (base:remove-hook hook function)
                      (incf count))))
                ;; 没有快照 = 这个包不是经 LOAD-PACKAGE 加载的（或被重建过描述符）。
                ;; 这时整张清空会连**用户自己** add-hook 的函数一起删掉；宁可留下包的
                ;; 函数，也不能删用户的（以前 check-package-runtime 只测了有快照那条）。
                (warn "包 ~a 没有钩子快照；跳过 ~a 的清理（不确定哪些是包加的）"
                      (package-desc-name descriptor) designator)))))
      (setf (package-desc-hook-snapshots descriptor) nil))
    (dolist (command (package-desc-commands descriptor))
      (incf count (%remove-runtime-command command descriptor)))
    (setf (package-desc-status descriptor) :disabled)
    count))

(defun disable-package (name)
  "禁用包 NAME，返回它；不会卸载已加载的代码。"
  (let ((descriptor (find-runtime-package name :errorp t)))
    (setf (package-desc-enabled-p descriptor) nil
          (package-desc-status descriptor) :disabled)
    (%note-runtime-package-disabled (package-desc-name descriptor))
    descriptor))

(defun enable-package (name)
  "重新允许加载包 NAME，返回它；不会自动加载。"
  (let ((descriptor (find-runtime-package name :errorp t)))
    (setf (package-desc-enabled-p descriptor) t
          (package-desc-status descriptor)
          (if (package-desc-loaded-p descriptor) :loaded :declared))
    (%note-runtime-package-disabled (package-desc-name descriptor)
                                    :disabled nil)
    descriptor))

(defun package-dependents (name)
  "哪些已加载的运行时包 `:REQUIRES` NAME（用于卸载保护）。"
  (let ((key (string-downcase (string name))))
    (loop for descriptor in (all-runtime-packages)
          when (and (package-desc-loaded-p descriptor)
                    (member key (package-desc-requires descriptor)
                            :key (lambda (requirement)
                                   (string-downcase
                                    (package-requirement-name requirement)))
                            :test #'string=))
            collect (package-desc-name descriptor))))

(defun unload-package (name &key force)
  "卸载包 NAME：teardown、摘注册、标成禁用且未加载。

有已加载的包依赖它时拒绝，除非 FORCE。"
  (let* ((descriptor (find-runtime-package name :errorp t))
         (dependents (package-dependents (package-desc-name descriptor))))
    (when (and dependents (not force))
      (error 'package-dependency-error
             :name (package-desc-name descriptor)
             :requirement nil
             :reason (format nil "被已加载的包依赖：~{~a~^, ~}" dependents)))
    ;; **teardown 不看 LOADED-P**：加载中途失败时 loaded-p 会被置回 NIL，但包在
    ;; load 文件阶段已经登记过 kind / resolver / provider（documented norm）。按
    ;; loaded-p 跳过 teardown 会把这些半截注册永远留在镜像里（只能重启）。没加载过
    ;; 的包本来就没登记 teardown（登记发生在它的 Lisp 代码里），这一次调用是空操作。
    (handler-case
        (runtime-teardown descriptor)
      (error (condition)
        (warn "包 ~a 的 teardown 出错：~a"
              (package-desc-name descriptor) condition)))
    (retire-package (package-desc-name descriptor))
    (setf (package-desc-enabled-p descriptor) nil
          (package-desc-loaded-p descriptor) nil
          (package-desc-status descriptor) :disabled)
    (%note-runtime-package-disabled (package-desc-name descriptor))
    descriptor))
