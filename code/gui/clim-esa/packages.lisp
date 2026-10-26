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
        (mini:display-message "包菜单已打开"))
    (error (condition)
      (mini:display-message "列包失败：~a" condition))))

(define-internal-command (com-refresh-package-contents
                 :name "Refresh package contents"
                 :command-table global-table) ()
  "重新扫描包归档（本地目录归档 / 内置归档）。"
  (handler-case
      (let ((count (package-manager-call "PACKAGE-REFRESH-CONTENTS")))
        (mini:display-message "归档已刷新：~d 个包版本" count))
    (error (condition)
      (mini:display-message "刷新归档失败：~a" condition))))

(define-internal-command (com-install-package :name "Install package" :command-table global-table) ()
  "按名字安装包；依赖会先装，用户请求的包进入 selected。"
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (name (read-minibuffer-line (eikonal.clim:frame-standard-input frame)
                                         "Install package: "
                                         :completions (package-names-for-completion))))
        (when (and name (plusp (length name)))
          (let ((descriptor (package-manager-call "PACKAGE-INSTALL" name)))
            (mini:display-message "已安装 ~a ~a"
                                  (funcall (find-symbol "PACKAGE-DESC-NAME"
                                                        "EIKONAL.PACKAGE")
                                           descriptor)
                                  (funcall (find-symbol "PACKAGE-DESC-VERSION"
                                                        "EIKONAL.PACKAGE")
                                           descriptor)))))
    (error (condition)
      (mini:display-message "安装包失败：~a" condition))))

(define-internal-command (com-load-package :name "Load package" :command-table global-table) ()
  "按名字加载一个包（运行它的初始化；安装与加载是两步）。"
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (name (read-minibuffer-line (eikonal.clim:frame-standard-input frame)
                                         "Load package: "
                                         :completions (package-names-for-completion))))
        (when (and name (plusp (length name)))
          (package-manager-call "PACKAGE-LOAD" name)
          (mini:display-message "已加载包 ~a" name)))
    (error (condition)
      (mini:display-message "加载包失败：~a" condition))))

(define-internal-command (com-unload-package :name "Unload package" :command-table global-table) ()
  "卸载一个包的运行时注册；ASDF 代码仍在镜像里。"
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (name (read-minibuffer-line (eikonal.clim:frame-standard-input frame)
                                         "Unload package: "
                                         :completions (package-names-for-completion))))
        (when (and name (plusp (length name)))
          (package-manager-call "PACKAGE-UNLOAD" name)
          (mini:display-message "已卸载包 ~a" name)))
    (error (condition)
      (mini:display-message "卸载包失败：~a" condition))))

(define-internal-command (com-delete-package :name "Delete package" :command-table global-table) ()
  "删除一个已安装包；有其它包依赖它时拒绝。"
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (name (read-minibuffer-line (eikonal.clim:frame-standard-input frame)
                                         "Delete package: "
                                         :completions
                                         (installed-package-names-for-completion))))
        (when (and name (plusp (length name)))
          (package-manager-call "PACKAGE-DELETE" name)
          (mini:display-message "已删除包 ~a" name)))
    (error (condition)
      (mini:display-message "删除包失败：~a" condition))))

(define-internal-command (com-upgrade-package :name "Upgrade package" :command-table global-table) ()
  "把已安装包升级到归档里的最高版本。"
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (name (read-minibuffer-line (eikonal.clim:frame-standard-input frame)
                                         "Upgrade package: "
                                         :completions
                                         (installed-package-names-for-completion))))
        (when (and name (plusp (length name)))
          (let ((descriptor (package-manager-call "PACKAGE-UPGRADE" name)))
            (if descriptor
                (mini:display-message "已升级包 ~a" name)
                (mini:display-message "包 ~a 已经是最新版本" name)))))
    (error (condition)
      (mini:display-message "升级包失败：~a" condition))))

(defun describe-package-window (name)
  "打开 NAME 的描述 document 窗口。"
  (let ((lines (package-manager-call "DESCRIBE-PACKAGE-LINES" name)))
    (open-document-window
     nil
     :builder (lambda ()
                (let ((nodes '()))
                  (loop for line in lines
                        do (push (eikonal.document:make-text-run line) nodes)
                           (push (eikonal.document:make-line-break) nodes))
                  (eikonal.document:make-simple-document
                   :nodes (nreverse nodes))))
     :title (format nil "*Package ~a*" name))))

(define-internal-command (com-describe-package :name "Describe package" :command-table global-table) ()
  "显示一个包的版本、状态、依赖、系统与目录。"
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (name (read-minibuffer-line (eikonal.clim:frame-standard-input frame)
                                         "Describe package: "
                                         :completions (package-names-for-completion))))
        (when (and name (plusp (length name)))
          (describe-package-window name)))
    (error (condition)
      (mini:display-message "描述包失败：~a" condition))))

;;; ---------------------------------------------------------------------------
;;; 包菜单：可标记的批量操作（M-x list-packages）
;;; ---------------------------------------------------------------------------
;;;
;;; document 列表只能看；批量升级/删除需要“当前行 + 标记”。这里用普通文本缓冲区
;;; + package-menu-mode：i 标记安装、d 标记删除、U 标记全部可升级、u 取消当前标记、
;;; x 执行、g 刷新、RET 描述、q 退出。标记只存在缓冲区本地，不写盘。

(defvar *package-menu-message-function* #'mini:display-message
  "包菜单的提示出口；审计可以绑一个收集器，不依赖 frame。")

(defun package-menu-message (control &rest arguments)
  (apply *package-menu-message-function* control arguments))

(eikonal.clim:define-command-table package-menu-table
  :inherit-from (global-table))

;; DEFINE-COMMAND 的 :COMMAND-TABLE 参数是符号求值后再被引用；给命令表一个同名变量。
(defparameter package-menu-table 'package-menu-table)

(base:define-mode package-menu-mode
    (:description "Package menu"
     :lighter "Packages"
     :priority 10
     :command-table package-menu-table)
  nil)

(defun package-menu-buffer-p (buffer)
  (eq (ignore-errors (base:buffer-mode buffer)) package-menu-mode))

(defun find-package-menu-buffer (&optional (frame eikonal.clim:*application-frame*))
  (find-if #'package-menu-buffer-p (frame:buffers frame)))

(defun package-menu-marks (buffer)
  (or (base:buffer-local-value buffer :package-menu-marks)
      (setf (base:buffer-local-value buffer :package-menu-marks)
            (make-hash-table :test #'equalp))))

(defun package-menu-names (buffer)
  (base:buffer-local-value buffer :package-menu-names '()))

(defun package-menu-mark-label (mark)
  (case mark
    (:install "i")
    (:delete "d")
    (:upgrade "U")
    (otherwise " ")))

(defun package-menu-lines (buffer)
  "返回 (LINES . NAMES)；LINES 第一行是表头，NAMES 与后续行一一对应。"
  (let* ((summaries (package-manager-call "PACKAGE-SUMMARY-LINES"))
         (names (package-manager-call "PACKAGE-NAMES"))
         (marks (package-menu-marks buffer))
         (header (or (first summaries) "Name"))
         (lines (list (format nil "  ~a" header))))
    (loop for name in names
          for summary in (rest summaries)
          do (push (format nil "~a ~a"
                           (package-menu-mark-label (gethash name marks))
                           summary)
                   lines))
    (cons (nreverse lines) names)))

(defun package-menu-render (buffer)
  "按当前归档/安装状态和标记重画 BUFFER；保留光标所在行。"
  (let* ((line (max 0 (min (1- (max 1 (length (package-menu-names buffer))))
                           (1- (max 1 (current-line-number buffer))))))
         (pair (package-menu-lines buffer))
         (lines (car pair))
         (names (cdr pair))
         (text (with-output-to-string (out)
                 (dolist (item lines)
                   (write-string item out)
                   (terpri out)))))
    (base:with-undo-suppressed
      (let ((base:*allow-read-only-edit* t)
            (cursor (edit:point buffer)))
        (erase-buffer-document buffer)
        (base:clear-decorations buffer)
        (insert-characters buffer cursor text)
        (edit:move-cursor-to-line cursor (min line (max 0 (1- (length lines)))) 0)
        (base:clear-undo-history buffer)
        (base:note-buffer-saved buffer)))
    (setf (base:buffer-local-value buffer :package-menu-names) names)
    buffer))

(defun ensure-package-menu-buffer (&optional (frame eikonal.clim:*application-frame*))
  (or (find-package-menu-buffer frame)
      (let ((buffer (base:make-empty-standard-buffer)))
        (setf (utils:name buffer) (unique-buffer-name frame "*Packages*"))
        (set-buffer-mode buffer package-menu-mode nil)
        (base:enable-minor-mode buffer base:read-only-mode)
        buffer)))

(defun package-menu-show (&optional (frame eikonal.clim:*application-frame*))
  (let ((buffer (ensure-package-menu-buffer frame)))
    (package-menu-render buffer)
    (show-buffer buffer frame)
    (package-menu-message
     "包菜单：i 安装 · d 删除 · U 全部升级 · u 取消标记 · x 执行 · g 刷新 · RET 描述 · q 退出")
    buffer))

(defun package-menu-current-name (&optional (buffer (current-buffer)))
  (let* ((line (current-line-number buffer))
         (names (package-menu-names buffer))
         (index (and line (1- line))))
    (and index (>= index 0) (< index (length names))
         (nth index names))))

(defun package-menu-mark (mark &optional (buffer (current-buffer)))
  (let ((name (package-menu-current-name buffer)))
    (unless name
      (package-menu-message "这一行不是包")
      (return-from package-menu-mark nil))
    (setf (gethash name (package-menu-marks buffer)) mark)
    (package-menu-render buffer)
    (package-menu-message "~a 标记为 ~a"
                          name (string-downcase (string mark)))
    name))

(defun package-menu-unmark-current (&optional (buffer (current-buffer)))
  (let ((name (package-menu-current-name buffer)))
    (when name
      (remhash name (package-menu-marks buffer))
      (package-menu-render buffer)
      (package-menu-message "已取消 ~a 的标记" name))
    name))

(defun package-menu-mark-all-upgrades (&optional (buffer (current-buffer)))
  (let ((marks (package-menu-marks buffer))
        (count 0))
    (dolist (name (package-menu-names buffer))
      (let* ((package (find-package "EIKONAL.PACKAGE"))
             (symbol (and package (find-symbol "PACKAGE-STATUS-STRING" package))))
        (when (and symbol
                   (string= "newer" (funcall symbol name)))
          (setf (gethash name marks) :upgrade)
          (incf count))))
    (package-menu-render buffer)
    (package-menu-message "标记了 ~d 个可升级包" count)
    count))

(defun package-menu-refresh-current (&optional (buffer (current-buffer)))
  (package-manager-call "PACKAGE-REFRESH-CONTENTS")
  (package-menu-render buffer)
  (package-menu-message "包归档已刷新")
  buffer)

(defun package-menu-execute-current (&optional (buffer (current-buffer)))
  "执行 BUFFER 里的标记：先安装/升级，再删除；逐条报告错误并继续。"
  (let ((marks (package-menu-marks buffer))
        (done 0)
        (failed 0)
        (errors '()))
    (flet ((run (name mark)
             (handler-case
                 (progn
                   (case mark
                     (:install (package-manager-call "PACKAGE-INSTALL" name))
                     (:upgrade (package-manager-call "PACKAGE-UPGRADE" name))
                     (:delete (package-manager-call "PACKAGE-DELETE" name)))
                   (incf done))
               (error (condition)
                 (incf failed)
                 (push (format nil "~a: ~a" name condition) errors)))))
      ;; 安装/升级在前，删除在后，避免先删掉本次依赖。
      (dolist (mark '(:install :upgrade :delete))
        (dolist (name (sort (loop for name being the hash-keys of marks
                                  when (eq (gethash name marks) mark)
                                    collect name)
                            #'string-lessp))
          (run name mark))))
    (clrhash marks)
    (package-manager-call "PACKAGE-REFRESH-CONTENTS")
    (package-menu-render buffer)
    (if errors
        (package-menu-message "执行完成：成功 ~d，失败 ~d；~{~a~^; ~}"
                              done failed (subseq errors 0 (min 3 (length errors))))
        (package-menu-message "执行完成：成功 ~d 个" done))
    (values done failed)))

(defun package-menu-describe-current (&optional (buffer (current-buffer)))
  (let ((name (package-menu-current-name buffer)))
    (if name
        (describe-package-window name)
        (package-menu-message "这一行不是包"))))

(defun package-menu-quit-current (&optional (buffer (current-buffer)))
  (close-buffer buffer)
  (package-menu-message "包菜单已关闭"))

(define-internal-command (com-package-menu-install :name "Package menu install"
                                          :command-table package-menu-table) ()
  (package-menu-mark :install))

(define-internal-command (com-package-menu-delete :name "Package menu delete"
                                         :command-table package-menu-table) ()
  (package-menu-mark :delete))

(define-internal-command (com-package-menu-mark-upgrades :name "Package menu mark upgrades"
                                                :command-table package-menu-table) ()
  (package-menu-mark-all-upgrades))

(define-internal-command (com-package-menu-unmark :name "Package menu unmark"
                                         :command-table package-menu-table) ()
  (package-menu-unmark-current))

(define-internal-command (com-package-menu-execute :name "Package menu execute"
                                          :command-table package-menu-table) ()
  (package-menu-execute-current))

(define-internal-command (com-package-menu-refresh :name "Package menu refresh"
                                          :command-table package-menu-table) ()
  (package-menu-refresh-current))

(define-internal-command (com-package-menu-describe :name "Package menu describe"
                                           :command-table package-menu-table) ()
  (package-menu-describe-current))

(define-internal-command (com-package-menu-quit :name "Package menu quit"
                                       :command-table package-menu-table) ()
  (package-menu-quit-current))

(define-user-command (package-menu-install :name "Package menu install"
                                           :command-table package-menu-table) ()
  "用户入口：标记安装当前行。"
  (com-package-menu-install))

(define-user-command (package-menu-delete :name "Package menu delete"
                                          :command-table package-menu-table) ()
  "用户入口：标记删除当前行。"
  (com-package-menu-delete))

(define-user-command (package-menu-mark-upgrades :name "Package menu mark upgrades"
                                                 :command-table package-menu-table) ()
  "用户入口：标记全部可升级包。"
  (com-package-menu-mark-upgrades))

(define-user-command (package-menu-unmark :name "Package menu unmark"
                                          :command-table package-menu-table) ()
  "用户入口：取消当前行的标记。"
  (com-package-menu-unmark))

(define-user-command (package-menu-execute :name "Package menu execute"
                                           :command-table package-menu-table) ()
  "用户入口：执行当前包菜单里的标记。"
  (com-package-menu-execute))

(define-user-command (package-menu-refresh :name "Package menu refresh"
                                           :command-table package-menu-table) ()
  "用户入口：刷新包菜单。"
  (com-package-menu-refresh))

(define-user-command (package-menu-describe :name "Package menu describe"
                                            :command-table package-menu-table) ()
  "用户入口：描述当前行的包。"
  (com-package-menu-describe))

(define-user-command (package-menu-quit :name "Package menu quit"
                                        :command-table package-menu-table) ()
  "用户入口：关闭包菜单。"
  (com-package-menu-quit))

(tbl:set-key 'package-menu-install 'package-menu-table '(#\i))
(tbl:set-key 'package-menu-delete 'package-menu-table '(#\d))
(tbl:set-key 'package-menu-mark-upgrades 'package-menu-table '(#\U))
(tbl:set-key 'package-menu-unmark 'package-menu-table '(#\u))
(tbl:set-key 'package-menu-execute 'package-menu-table '(#\x))
(tbl:set-key 'package-menu-refresh 'package-menu-table '(#\g))
(tbl:set-key 'package-menu-describe 'package-menu-table '(#\Return))
(tbl:set-key 'package-menu-quit 'package-menu-table '(#\q))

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
(tbl:set-key 'com-next-line 'package-menu-table '(#\n))
(tbl:set-key 'com-previous-line 'package-menu-table '(#\p))


;;; 用户入口：包管理全局命令。包菜单的标记键仍是内部命令（key-only）。
(define-user-command (list-packages :name "List packages" :command-table global-table) ()
  "用户入口：列出归档与已安装的包。"
  (com-list-packages))

(define-user-command (refresh-package-contents :name "Refresh package contents"
                                                :command-table global-table) ()
  "用户入口：重新扫描包归档。"
  (com-refresh-package-contents))

(define-user-command (install-package :name "Install package" :command-table global-table) ()
  "用户入口：按名字安装包。"
  (com-install-package))

(define-user-command (load-package :name "Load package" :command-table global-table) ()
  "用户入口：按名字加载包。"
  (com-load-package))

(define-user-command (unload-package :name "Unload package" :command-table global-table) ()
  "用户入口：卸载包的运行时注册。"
  (com-unload-package))

(define-user-command (delete-installed-package :name "Delete package" :command-table global-table) ()
  "用户入口：删除一个已安装包。"
  (com-delete-package))

(define-user-command (upgrade-package :name "Upgrade package" :command-table global-table) ()
  "用户入口：升级已安装包。"
  (com-upgrade-package))

(define-user-command (describe-package :name "Describe package" :command-table global-table) ()
  "用户入口：显示包的描述。"
  (com-describe-package))

(define-user-command (set-package-auto-load-mode :name "Set package auto-load mode"
                                                  :command-table global-table) ()
  "用户入口：设置启动自动加载模式。"
  (com-set-package-auto-load-mode))
