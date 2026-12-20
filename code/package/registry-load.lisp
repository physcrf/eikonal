;;; 列举、API 检查、加载、禁用与卸载。
;;; 运行时表见 REGISTRY.LISP，状态见 REGISTRY-STATE.LISP。
(cl:in-package #:eikonal.package)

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
        ; swallow-ok: hook 快照查找失败时该 hook 按无快照处理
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

先递归加载 `:REQUIRES`（eikon → math，latex → ebib），再按 `:SYSTEMS`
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
        ;; 加载失败时失败点上挂 `:skip`：人/agent 可以跳过这个包继续启动，
        ;; 而不是整个启动被一个坏包挡住。
        (restart-case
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
                  ;; 不再对“已加载”的系统强制重编译：ASDF 自己会按 fasl
                  ;; 新鲜度决定加载/编译。以前这里 :force reload-p 会在每次启动
                  ;; 把 markdown/math/eikon 等依赖整包重编译（GUI 冷启动 ~6.8s
                  ;; 的包启动主要耗在这里）。显式 force 仍然强制。
                  (dolist (system (package-desc-systems descriptor))
                    ;; 需要“重新跑一遍”时先 CLEAR-SYSTEM，再按正常路径加载：
                    ;; 这样 fasl 新鲜时只 load、不重新编译；显式 FORCE 才会编。
                    (when reload-p
                      (asdf:clear-system system))
                    (asdf:load-system system :force force))
                  (let ((loaded (find-runtime-package
                                 (package-desc-name descriptor))))
                    (setf (package-desc-status loaded) :loading)
                    (runtime-initialize loaded)
                    (setf (package-desc-status loaded) :loaded
                          (package-desc-loaded-p loaded) t
                          (package-desc-error loaded) nil)
                    ;; SE1.4: keep the capability catalog in sync with the
                    ;; runtime package lifecycle (load registers, unload/retire
                    ;; clears).  Declaring a capability is not yet exposing a
                    ;; tool; the harness checks owner approval separately.
                    (eikonal.selfmod:selfmod-register-package-capabilities
                     (package-desc-name loaded)
                     (package-desc-capabilities loaded)
                     :version (package-desc-version loaded)
                     :source (package-source-string loaded)
                     :permissions (package-desc-permissions loaded)
                     :agent-tools (package-desc-agent-tools loaded))
                    (return-from load-package loaded)))
              (error (condition)
                (let ((failed (find-runtime-package
                               (package-desc-name descriptor))))
                  (when failed
                    (setf (package-desc-status failed) :failed
                          (package-desc-error failed) (princ-to-string condition)
                          (package-desc-loaded-p failed) nil))
                  ; swallow-ok: 加载失败时注销部分已注册 capabilities 的清理
                  (ignore-errors
                    (eikonal.selfmod:selfmod-unregister-package-capabilities
                     (package-desc-name descriptor))))
                (error condition)))
          (:skip ()
            :report "跳过这个包，继续启动"
            (let ((failed (find-runtime-package
                           (package-desc-name descriptor))))
              (when failed
                (setf (package-desc-status failed) :failed
                      (package-desc-error failed) "skipped by restart"
                      (package-desc-loaded-p failed) nil))
              failed)))))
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
                                 ; swallow-ok: 退役时移除运行时命令是尽力而为清理
                                 (ignore-errors (funcall table-name table)))
            do (when (and designator
                          ; swallow-ok: 退役时移除运行时命令是尽力而为清理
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
        ; swallow-ok: 退役时清理钩子查找与能力注销是尽力而为清理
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
    ;; SE1.4: the capability catalog follows the same retire path.
    ; swallow-ok: 退役时清理钩子查找与能力注销是尽力而为清理
    (ignore-errors
      (eikonal.selfmod:selfmod-unregister-package-capabilities
       (package-desc-name descriptor)))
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
