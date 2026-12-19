;;; EIKONAL.PACKAGE 的包：包的描述符、归档、依赖事务与安装/删除/升级。
;;;
;;; 分层：ASDF 负责构建；本系统同时管 Emacs package.el 那套「归档 → 依赖解析 →
;;; 安装事务 → 已装表」和已安装包的运行时清单/加载/生命周期。分发与运行时共用
;;; 同一个 PACKAGE-DESC；它不重新发明包格式，也不接管 ASDF 的编译。
(cl:defpackage #:eikonal.package
  (:use #:common-lisp)
  (:local-nicknames
   (#:base #:eikonal.base))

  (:export
   ;; 版本与约束
   #:version-to-list
   #:version-list<
   #:version-list=
   #:version<
   #:version=
   #:version-join
   #:version-requirement-satisfied-p
   #:normalize-version-requirement

   ;; 依赖
   #:package-requirement
   #:package-requirement-name
   #:package-requirement-version
   #:make-package-requirement

   ;; 包描述符
   #:package-desc
   #:package-desc-name
   #:package-desc-version
   #:package-desc-summary
   #:package-desc-description
   #:package-desc-requires
   #:package-desc-systems
   #:package-desc-entry-system
   #:package-desc-themes
   #:package-desc-api-version
   #:package-desc-hooks
   #:package-desc-commands
   #:package-desc-provides
   #:package-desc-capabilities
   #:package-desc-permissions
   #:package-desc-agent-tools
   #:package-desc-extensions
   #:package-desc-modes
   #:package-desc-file-types
   #:package-desc-kind
   #:package-desc-status
   #:package-desc-error
   #:package-desc-loaded-p
   #:package-desc-enabled-p
   #:package-desc-hook-snapshots
   #:package-desc-directory
   #:package-desc-archive
   #:package-desc-builtin-p
   #:package-desc-installed-p
   #:package-desc-source
   #:package-source-string
   #:read-package-descriptor
   #:package-dir-info
   #:package-manifest-path
   #:+package-manifest-name+

   ;; 目录与归档
   #:package-directory
   #:*package-directory*
   #:package-archives
   #:*package-archives*
   #:package-archive
   #:make-package-archive
   #:package-archive-name
   #:package-archive-locations
   #:package-archive-priority
   #:archive-priority
   #:builtin-package-roots
   #:archive-contents-file
   #:read-archive-contents
   #:package-refresh-contents
   #:package-archive-contents
   #:*package-archive-contents*

   ;; 已安装表
   #:*package-alist*
   #:package-initialize
   #:package-initialized-p
   #:package-load-descriptor
   #:package-installed-p
   #:package-installed-packages
   #:package-available-packages
   #:package-available-package
   #:package-installed-names
   #:package-available-names
   #:package-selected-packages
   #:*package-selected-packages*
   #:package-selected-file
   #:package-save-selected
   #:package-load-selected
   #:package-select
   #:package-deselect

   ;; 锁文件
   #:package-lock-file
   #:package-lock
   #:package-lock-format
   #:package-lock-generated
   #:package-lock-entries
   #:package-lock-entry
   #:package-lock-entry-name
   #:package-lock-entry-version
   #:package-lock-entry-systems
   #:package-lock-entry-requires
   #:package-read-lock
   #:package-write-lock
   #:package-verify-lock
   #:package-lock-report
   #:package-lock-report-status
   #:package-lock-report-file
   #:package-lock-report-generated
   #:package-lock-report-issues
   #:package-lock-report-entries
   #:package-lock-issue
   #:package-lock-issue-kind
   #:package-lock-issue-name
   #:package-lock-issue-detail
   #:package-lock-status-string
   #:package-lock-summary-line
   #:package-lock-verification-lines
   #:package-check-lock
   #:package-lock-error
   #:package-lock-error-file
   #:package-lock-error-reason

   ;; 事务与安装
   #:package-compute-transaction
   #:package-install
   #:package-delete
   #:package-upgrade
   #:package-reinstall
   #:package-load
   #:package-unload
   #:package-runtime-status
   ;; SE1.4: transaction snapshots and dev-extension paths
   #:package-runtime-snapshot
   #:package-runtime-restore
   #:package-transactional-load
   #:package-transactional-unload
   #:package-dev-directory
   #:package-dev-p
   #:package-promote

   ;; 启动自动加载
   #:*package-auto-load-mode*
   #:package-auto-load-mode
   #:package-set-auto-load-mode
   #:package-auto-load-file
   #:load-package-auto-load-state
   #:package-auto-load-candidates
   #:package-auto-load
   #:package-startup

   ;; 运行时注册、发现与激活
   #:*runtime-packages*
   #:find-runtime-package
   #:register-runtime-package
   #:all-runtime-packages
   #:register-known-package
   #:define-runtime-package
   #:list-runtime-packages
   #:load-package
   #:load-runtime-packages
   #:load-default-runtime-packages
   #:unload-package
   #:disable-package
   #:enable-package
   #:retire-package
   #:package-loaded-p
   #:package-dependents
   #:package-enabled-p
   #:package-disabled-error
   #:package-disabled-error-name
   #:runtime-initialize
   #:runtime-teardown
   #:register-package-lifecycle
   #:discover-packages
   #:builtin-package-directory
   #:installed-package-directory
   #:environment-package-directories
   #:default-package-directories
   #:*package-directories*
   #:runtime-package-summary-lines
   #:+runtime-api-version+
   #:runtime-api-version
   #:runtime-api-compatible-p
   #:runtime-api-incompatible-error
   #:runtime-api-incompatible-error-package
   #:runtime-api-incompatible-error-required
   #:runtime-api-incompatible-error-supported
   #:*known-runtime-packages*
   #:*default-runtime-packages*
   #:*runtime-package-state-file*
   #:load-runtime-package-state
   #:save-runtime-package-state
   #:runtime-package-state-disabled-p

   ;; 界面/诊断
   #:package-summary-lines
   #:describe-package-lines
   #:package-names

   ;; 条件
   #:package-manager-error
   #:package-manager-error-name
   #:package-not-found-error
   #:package-version-error
   #:package-version-error-version
   #:package-version-error-requirement
   #:package-dependency-error
   #:package-dependency-error-requirement
   #:package-dependency-error-reason
   #:package-cycle-error
   #:package-cycle-error-chain
   #:package-delete-error
   #:package-delete-error-dependents
   #:package-install-error
   #:package-install-error-cause
   #:*recommended-packages*
   #:install-recommended-packages))
