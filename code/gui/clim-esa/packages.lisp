;;; 2026-11-02 LF1：本文件保留包管理的高层命令；菜单见 PACKAGES-MENU.LISP，
;;; 菜单命令见 PACKAGES-MENU-COMMANDS.LISP，只读 document 会话见
;;; PACKAGES-DOCUMENT.LISP，其余用户入口见 PACKAGES-COMMANDS.LISP。
;;; 包管理器界面：M-x list-packages / install-package / delete-package /
;;; upgrade-package / describe-package。
;;;
;;; EIKONAL.PACKAGE 是可选系统，核心编辑器不依赖它。这里按运行时符号调用，第一次用时
;;; 才 ASDF:LOAD-SYSTEM；没装包管理器时编辑器仍按原样构建。
(cl:in-package #:eikonal.editor.base)

(defun ensure-package-manager ()
  (unless (find-package '#:eikonal.package)
    (asdf:load-system "eikonal.package"))
  t)

(defun package-manager-call (name &rest arguments)
  (ensure-package-manager)
  (let ((symbol (find-symbol name "EIKONAL.PACKAGE")))
    (unless (and symbol (fboundp symbol))
      (error "包管理器没有函数 ~a" name))
    (apply (symbol-function symbol) arguments)))

(defun package-names-for-completion ()
  (package-manager-call "PACKAGE-NAMES"))

(defun installed-package-names-for-completion ()
  (package-manager-call "PACKAGE-INSTALLED-NAMES"))

(define-internal-command (com-list-packages :name "List packages" :command-table global-table) ()
  "列出归档与已安装的包；第一次打开会刷新归档内容。"
  (handler-case
      (progn
        (package-manager-call "PACKAGE-REFRESH-CONTENTS")
        (package-menu-show)
        (display-message "包菜单已打开"))
    (error (condition)
      (display-message "列包失败：~a" condition))))

(define-internal-command (com-refresh-package-contents
                 :name "Refresh package contents"
                 :command-table global-table) ()
  "重新扫描包归档（本地目录归档 / 内置归档）。"
  (handler-case
      (let ((count (package-manager-call "PACKAGE-REFRESH-CONTENTS")))
        (display-message "归档已刷新：~d 个包版本" count))
    (error (condition)
      (display-message "刷新归档失败：~a" condition))))

(defun read-package-name (prompt names &key auto-submit)
  "Pick one package from NAMES with CLIM CHOOSE-ONE; NIL when empty/cancelled."
  (when names
    (multiple-value-bind (name cancelled)
        (choose-one names :prompt prompt :default (first names)
                          :auto-submit auto-submit)
      (unless cancelled name))))

(defun package-choice-items (names)
  (loop for name in names
        collect (list :label name :value name)))

(defun choose-package-and (prompt names action)
  "用共用卡片选一个包，选中后调用 ACTION；无 overlay host 时回退 choose-one。"
  (unless names (return-from choose-package-and nil))
  (let* ((frame eikonal.clim:*application-frame*)
         (items (package-choice-items names)))
    (if (and (typep frame 'eikonal)
             (extended-command-overlay-parent frame))
        (choose-from-list
         items
         :eyebrow "包"
         :title prompt
         :filter-p t
         :default-index 0
         :callback (lambda (name cancelled)
                     (unless cancelled (funcall action name))))
        (let ((name (read-package-name prompt names)))
          (when name (funcall action name))))))

(define-internal-command (com-install-package :name "Install package" :command-table global-table) ()
  "按名字安装包；依赖会先装，用户请求的包进入 selected。"
  (handler-case
      (choose-package-and
       "Install package: " (package-names-for-completion)
       (lambda (name)
         (handler-case
             (let ((descriptor (package-manager-call "PACKAGE-INSTALL" name)))
               (display-message "已安装 ~a ~a"
                                (funcall (find-symbol "PACKAGE-DESC-NAME"
                                                      "EIKONAL.PACKAGE")
                                         descriptor)
                                (funcall (find-symbol "PACKAGE-DESC-VERSION"
                                                      "EIKONAL.PACKAGE")
                                         descriptor)))
           (error (condition)
             (display-message "安装包失败：~a" condition)))))
    (error (condition)
      (display-message "安装包失败：~a" condition))))

(define-internal-command (com-load-package :name "Load package" :command-table global-table) ()
  "按名字加载一个包（运行它的初始化；安装与加载是两步）。"
  (handler-case
      (choose-package-and
       "Load package: " (package-names-for-completion)
       (lambda (name)
         (handler-case
             (progn
               (package-manager-call "PACKAGE-LOAD" name)
               (display-message "已加载包 ~a" name))
           (error (condition)
             (display-message "加载包失败：~a" condition)))))
    (error (condition)
      (display-message "加载包失败：~a" condition))))

(define-internal-command (com-unload-package :name "Unload package" :command-table global-table) ()
  "卸载一个包的运行时注册；ASDF 代码仍在镜像里。"
  (handler-case
      (choose-package-and
       "Unload package: " (package-names-for-completion)
       (lambda (name)
         (handler-case
             (progn
               (package-manager-call "PACKAGE-UNLOAD" name)
               (display-message "已卸载包 ~a" name))
           (error (condition)
             (display-message "卸载包失败：~a" condition)))))
    (error (condition)
      (display-message "卸载包失败：~a" condition))))

(define-internal-command (com-delete-package :name "Delete package" :command-table global-table) ()
  "删除一个已安装包；有其它包依赖它时拒绝。"
  (handler-case
      (choose-package-and
       "Delete package: " (installed-package-names-for-completion)
       (lambda (name)
         (handler-case
             (progn
               (package-manager-call "PACKAGE-DELETE" name)
               (display-message "已删除包 ~a" name))
           (error (condition)
             (display-message "删除包失败：~a" condition)))))
    (error (condition)
      (display-message "删除包失败：~a" condition))))

(define-internal-command (com-upgrade-package :name "Upgrade package" :command-table global-table) ()
  "把已安装包升级到归档里的最高版本。"
  (handler-case
      (choose-package-and
       "Upgrade package: " (installed-package-names-for-completion)
       (lambda (name)
         (handler-case
             (let ((descriptor (package-manager-call "PACKAGE-UPGRADE" name)))
               (if descriptor
                   (display-message "已升级包 ~a" name)
                   (display-message "包 ~a 已经是最新版本" name)))
           (error (condition)
             (display-message "升级包失败：~a" condition)))))
    (error (condition)
      (display-message "升级包失败：~a" condition))))

(defun describe-package-window (name)
  "打开 NAME 的描述 document 窗口。"
  (let ((lines (package-manager-call "DESCRIBE-PACKAGE-LINES" name)))
    (eikonal.editor.surface:open-document-window
     nil
     :builder (lambda ()
                (let ((nodes '()))
                  (loop for line in lines
                        do (push (doc:make-text-run line) nodes)
                           (push (doc:make-line-break) nodes))
                  (doc:make-simple-document
                   :nodes (nreverse nodes))))
     :title (format nil "*Package ~a*" name))))

(defun package-lock-report-window (report)
  "把锁检查 REPORT 开成普通的摘要 document 窗口（内容全是文本）。"
  (let ((lines (package-manager-call "PACKAGE-LOCK-VERIFICATION-LINES" report)))
    (eikonal.editor.surface:open-document-window
     nil
     :builder (lambda ()
                (let ((nodes '()))
                  (loop for line in lines
                        do (push (doc:make-text-run line) nodes)
                           (push (doc:make-line-break) nodes))
                  (doc:make-simple-document
                   :nodes (nreverse nodes))))
     :title "*Package Lock*")))

(define-internal-command (com-describe-package :name "Describe package" :command-table global-table) ()
  "显示一个包的版本、状态、依赖、系统与目录。"
  (handler-case
      (choose-package-and
       "Describe package: " (package-names-for-completion)
       (lambda (name)
         (handler-case
             (describe-package-window name)
           (error (condition)
             (display-message "描述包失败：~a" condition)))))
    (error (condition)
      (display-message "描述包失败：~a" condition))))

