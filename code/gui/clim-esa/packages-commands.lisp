;;; 包管理的用户入口与 document 菜单命令。
;;; 实现见 PACKAGES*.LISP。
(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-package-menu-document
                          :name "Show package menu as document"
                          :command-table global-table) ()
  "M-x：把包列表开成只读 document session。"
  (package-menu-show-document eikonal.clim:*application-frame*))

(define-user-command (package-menu-document :from com-package-menu-document
                      :name "Show package menu as document"
                      :command-table global-table) ()
  "用户入口：只读 document 形式的包列表。")

(define-internal-command (com-set-package-auto-load-mode
                 :name "Set package auto-load mode"
                 :command-table global-table) ()
  "设置启动时自动加载 :none / :selected / :all，并写入 auto-load.sexp。"
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (current (package-manager-call "PACKAGE-AUTO-LOAD-MODE"))
             (text (read-minibuffer-line
                    (eikonal.clim:frame-standard-input frame)
                    (format nil "Auto-load mode (~a): " current)
                    :default (string-downcase (string current))))
             (mode (and text (plusp (length text))
                        (intern (string-upcase text) "KEYWORD"))))
        (when mode
          (package-manager-call "PACKAGE-SET-AUTO-LOAD-MODE" mode)
          (package-menu-message "启动自动加载模式：~a" (string-downcase (string mode)))))
    (error (condition)
      (package-menu-message "设置自动加载模式失败：~a" condition))))

(define-internal-command (com-package-write-lock
                 :name "Write package lock"
                 :command-table global-table) ()
  "把当前已安装包写成 <package-directory>/package-lock.sexp。"
  (handler-case
      (let ((path (package-manager-call "PACKAGE-WRITE-LOCK")))
        (mini:display-message "已写包锁文件：~a" (namestring path)))
    (error (condition)
      (mini:display-message "写包锁文件失败：~a" condition))))

(define-internal-command (com-package-verify-lock
                 :name "Verify package lock"
                 :command-table global-table) ()
  "核对 package-lock.sexp 与当前已安装包；有差异时打开报告窗口。"
  (handler-case
      (let* ((report (package-manager-call "PACKAGE-VERIFY-LOCK"))
             (status (package-manager-call "PACKAGE-LOCK-REPORT-STATUS"
                                           report))
             (summary (package-manager-call "PACKAGE-LOCK-SUMMARY-LINE"
                                            report)))
        (unless (eq status :ok)
          (package-lock-report-window report))
        (mini:display-message "~a" summary))
    (error (condition)
      (mini:display-message "检查包锁文件失败：~a" condition))))

(tbl:set-key 'com-next-line 'package-menu-table '(#\n))
(tbl:set-key 'com-previous-line 'package-menu-table '(#\p))


;;; 用户入口：包管理全局命令。包菜单的标记键仍是内部命令（key-only）。
(define-user-command (list-packages :from com-list-packages :name "List packages" :command-table global-table) ()
  "用户入口：列出归档与已安装的包。")

(define-user-command (refresh-package-contents :from com-refresh-package-contents :name "Refresh package contents"
                                                :command-table global-table) ()
  "用户入口：重新扫描包归档。")

(define-internal-command (com-install-recommended-packages
                 :name "Install recommended packages"
                 :command-table global-table) ()
  "安装推荐包集：markdown/math/image/link/smex/eikon（依赖事务自动带出）。"
  (handler-case
      (let ((names (package-manager-call "INSTALL-RECOMMENDED-PACKAGES")))
        (mini:display-message "推荐包已处理：~{~a~^, ~}" names))
    (error (condition)
      (mini:display-message "安装推荐包失败：~a" condition))))

(define-user-command (install-recommended-packages :from com-install-recommended-packages
                      :name "Install recommended packages"
                      :command-table global-table) ()
  "用户入口：安装推荐包集。")

(define-user-command (install-package :from com-install-package :name "Install package" :command-table global-table) ()
  "用户入口：按名字安装包。")

(define-user-command (load-package :from com-load-package :name "Load package" :command-table global-table) ()
  "用户入口：按名字加载包。")

(define-user-command (unload-package :from com-unload-package :name "Unload package" :command-table global-table) ()
  "用户入口：卸载包的运行时注册。")

(define-user-command (delete-installed-package :from com-delete-package
                                               :name "Delete package"
                                               :command-table global-table) ()
  "用户入口：删除一个已安装包。")

(define-user-command (upgrade-package :from com-upgrade-package :name "Upgrade package" :command-table global-table) ()
  "用户入口：升级已安装包。")

(define-user-command (describe-package :from com-describe-package
                                       :name "Describe package"
                                       :command-table global-table) ()
  "用户入口：显示包的描述。")

(define-user-command (set-package-auto-load-mode :from com-set-package-auto-load-mode :name "Set package auto-load mode"
                                                  :command-table global-table) ()
  "用户入口：设置启动自动加载模式。")

(define-user-command (package-write-lock :from com-package-write-lock :name "Write package lock"
                                         :command-table global-table) ()
  "用户入口：把当前已安装包写成 package-lock.sexp。")

(define-user-command (package-verify-lock :from com-package-verify-lock :name "Verify package lock"
                                          :command-table global-table) ()
  "用户入口：核对锁文件与已安装包。")
