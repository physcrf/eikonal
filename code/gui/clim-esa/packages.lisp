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

(defun package-lock-report-window (report)
  "把锁检查 REPORT 开成普通的摘要 document 窗口（内容全是文本）。"
  (let ((lines (package-manager-call "PACKAGE-LOCK-VERIFICATION-LINES" report)))
    (open-document-window
     nil
     :builder (lambda ()
                (let ((nodes '()))
                  (loop for line in lines
                        do (push (eikonal.document:make-text-run line) nodes)
                           (push (eikonal.document:make-line-break) nodes))
                  (eikonal.document:make-simple-document
                   :nodes (nreverse nodes))))
     :title "*Package Lock*")))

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
  (and frame
       (typep frame 'eikonal)
       (find-if #'package-menu-buffer-p (frame:buffers frame))))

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

(defun package-status-face (status)
  "包状态 → 主题 face；包列表只经 rich-text 解析颜色。"
  (cond ((string= status "newer") :warning)
        ((string= status "installed") :success)
        ((string= status "builtin") :shadow)
        ((string= status "available") :link)
        (t :error)))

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
        ;; 内容样式走 rich-text 的 content face：表头加粗，状态列按状态着色；
        ;; 不在这里另造 :ink/:text-style 表。
        (loop for item in lines
              for index from 0
              do (if (zerop index)
                     (when (plusp (length item))
                       (base:add-decoration
                        buffer index 0 index (length item)
                        (list :text-style
                              (eikonal.rich-text:content-face-text-style
                               :strong))))
                     (let* ((name (nth (1- index) names))
                            (status (and name
                                         (ignore-errors
                                           (package-manager-call
                                            "PACKAGE-STATUS-STRING" name))))
                            (start (and status (search status item))))
                       (when start
                         (base:add-decoration
                          buffer index start index (+ start (length status))
                          (list :ink
                                (eikonal.rich-text:content-face-ink
                                 (package-status-face status)
                                 eikonal.clim:+black+)))))))
        (eikonal.document:document-clear-undo-history buffer)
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

(defun package-menu-show-line (&optional (frame eikonal.clim:*application-frame*))
  "旧的包菜单行视图；保留作 fallback。"
  (let ((buffer (ensure-package-menu-buffer frame)))
    (package-menu-render buffer)
    (show-buffer buffer frame)
    (package-menu-message
     "包菜单（行视图）：i 安装 · d 删除 · U 全部升级 · u 取消标记 · x 执行 · g 刷新 · RET 描述 · q 退出")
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

;;; ---------------------------------------------------------------------------
;;; 包列表的只读 document session（Phase G）
;;; ---------------------------------------------------------------------------

(eikonal.clim:define-command-table package-document-table
  :inherit-from (document-surface-table global-table))

(defvar *package-menu-document-window* nil
  "最近打开的只读包列表 surface；还活着就复用。")

(defun package-menu-document-current-buffer (&optional
                                             (frame eikonal.clim:*application-frame*))
  (let ((session (and (typep frame 'document-editor)
                      (document-editor-session frame))))
    (let ((document (and session (eikonal.base:session-document session))))
      (and (typep document 'eikonal.base:buffer) document))))

(defun package-menu-document-current-name (&optional
                                           (frame eikonal.clim:*application-frame*))
  "读 surface 光标所在行对应的包名（第一行是表头，给 NIL）。"
  (let* ((buffer (package-menu-document-current-buffer frame))
         (session (and buffer (document-editor-session frame)))
         (pane (and session (document-surface-pane-of-frame frame))))
    (when (and buffer session pane)
      (let ((caret (document-surface-caret pane)))
        (multiple-value-bind (line column)
            (eikonal.base:document-position-buffer-location buffer caret)
          (declare (ignore column))
          (let ((index (1- line))
                (names (package-menu-names buffer)))
            (and (>= index 0) (< index (length names))
                 (nth index names))))))))

(defun package-menu-document-refresh (&optional
                                      (frame eikonal.clim:*application-frame*))
  (let ((buffer (package-menu-document-current-buffer frame)))
    (when (and buffer (document-surface-pane-of-frame frame))
      (document-surface-refresh frame)))
  frame)

(defun package-menu-document-mark (mark
                                   &optional (frame eikonal.clim:*application-frame*))
  (let* ((buffer (package-menu-document-current-buffer frame))
         (name (package-menu-document-current-name frame)))
    (unless name
      (package-menu-message "这一行不是包")
      (return-from package-menu-document-mark nil))
    (setf (gethash name (package-menu-marks buffer)) mark)
    (package-menu-render buffer)
    (package-menu-document-refresh frame)
    (package-menu-message "~a 标记为 ~a"
                          name (string-downcase (string mark)))
    name))

(defun package-menu-document-all-upgrades (&optional
                                           (frame eikonal.clim:*application-frame*))
  (let ((buffer (package-menu-document-current-buffer frame)))
    (when buffer
      (package-menu-mark-all-upgrades buffer)
      (package-menu-document-refresh frame))))

(defun package-menu-document-unmark (&optional
                                     (frame eikonal.clim:*application-frame*))
  (let* ((buffer (package-menu-document-current-buffer frame))
         (name (package-menu-document-current-name frame)))
    (when name
      (remhash name (package-menu-marks buffer))
      (package-menu-render buffer)
      (package-menu-document-refresh frame)
      (package-menu-message "已取消 ~a 的标记" name))))

(defun package-menu-document-execute (&optional
                                      (frame eikonal.clim:*application-frame*))
  (let ((buffer (package-menu-document-current-buffer frame)))
    (when buffer
      (package-menu-execute-current buffer)
      (package-menu-document-refresh frame))))

(defun package-menu-document-refresh-contents
    (&optional (frame eikonal.clim:*application-frame*))
  (let ((buffer (package-menu-document-current-buffer frame)))
    (when buffer
      (package-menu-refresh-current buffer)
      (package-menu-document-refresh frame))))

(defun package-menu-document-describe
    (&optional (frame eikonal.clim:*application-frame*))
  (let* ((buffer (package-menu-document-current-buffer frame))
         (name (package-menu-document-current-name frame)))
    (if name
        (describe-package-window name)
        (package-menu-message "这一行不是包"))))

(defun package-menu-document-quit
    (&optional (frame eikonal.clim:*application-frame*))
  (when (typep frame 'document-editor)
    (ignore-errors (eikonal.clim:frame-exit frame))))

(defun package-menu-show-document (&optional
                                   (frame eikonal.clim:*application-frame*))
  "把包列表开成只读 document session；行级标记仍作用于同一个 *Packages* 缓冲区。"
  (let ((window *package-menu-document-window*))
    (if (and window
             (member (eikonal.clim:frame-state window) '(:enabled :shrunk)))
        (progn
          (ignore-errors (eikonal.clim:raise-frame window))
          (package-menu-document-refresh window)
          window)
        (let* ((buffer (ensure-package-menu-buffer frame))
               (new (progn
                      (package-menu-render buffer)
                      (open-read-only-document-session
                       buffer :title "*Packages*"
                              :command-table 'package-document-table))))
          (setf *package-menu-document-window* new)
          (package-menu-message
           "包列表：i 安装 · d 删除 · U 全部升级 · u 取消标记 · x 执行 · g 刷新 · RET 描述 · q 退出")
          new))))

(defun package-menu-show (&optional (frame eikonal.clim:*application-frame*))
  "默认包菜单：只读 document session（Phase G）；行视图用 PACKAGE-MENU-SHOW-LINE。"
  (package-menu-show-document frame))

(eikonal.editor.base:define-internal-command
    (com-package-document-install
     :name "Package document install"
     :command-table package-document-table)
    ()
  (package-menu-document-mark :install))

(eikonal.editor.base:define-internal-command
    (com-package-document-delete
     :name "Package document delete"
     :command-table package-document-table)
    ()
  (package-menu-document-mark :delete))

(eikonal.editor.base:define-internal-command
    (com-package-document-mark-upgrades
     :name "Package document mark upgrades"
     :command-table package-document-table)
    ()
  (package-menu-document-all-upgrades))

(eikonal.editor.base:define-internal-command
    (com-package-document-unmark
     :name "Package document unmark"
     :command-table package-document-table)
    ()
  (package-menu-document-unmark))

(eikonal.editor.base:define-internal-command
    (com-package-document-execute
     :name "Package document execute"
     :command-table package-document-table)
    ()
  (package-menu-document-execute))

(eikonal.editor.base:define-internal-command
    (com-package-document-refresh
     :name "Package document refresh"
     :command-table package-document-table)
    ()
  (package-menu-document-refresh-contents))

(eikonal.editor.base:define-internal-command
    (com-package-document-describe
     :name "Package document describe"
     :command-table package-document-table)
    ()
  (package-menu-document-describe))

(eikonal.editor.base:define-internal-command
    (com-package-document-quit
     :name "Package document quit"
     :command-table package-document-table)
    ()
  (package-menu-document-quit))

(bind-key 'package-document-table '(#\i) 'com-package-document-install)
(bind-key 'package-document-table '(#\d) 'com-package-document-delete)
(bind-key 'package-document-table '(#\U) 'com-package-document-mark-upgrades)
(bind-key 'package-document-table '(#\u) 'com-package-document-unmark)
(bind-key 'package-document-table '(#\x) 'com-package-document-execute)
(bind-key 'package-document-table '(#\g) 'com-package-document-refresh)
(bind-key 'package-document-table '(#\Return) 'com-package-document-describe)
(bind-key 'package-document-table '(#\q) 'com-package-document-quit)

(define-internal-command (com-package-menu-document
                          :name "Show package menu as document"
                          :command-table global-table) ()
  "M-x：把包列表开成只读 document session。"
  (package-menu-show-document eikonal.clim:*application-frame*))

(define-user-command (package-menu-document
                      :name "Show package menu as document"
                      :command-table global-table) ()
  "用户入口：只读 document 形式的包列表。"
  (com-package-menu-document))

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
(define-user-command (list-packages :name "List packages" :command-table global-table) ()
  "用户入口：列出归档与已安装的包。"
  (com-list-packages))

(define-user-command (refresh-package-contents :name "Refresh package contents"
                                                :command-table global-table) ()
  "用户入口：重新扫描包归档。"
  (com-refresh-package-contents))

(define-internal-command (com-install-recommended-packages
                 :name "Install recommended packages"
                 :command-table global-table) ()
  "安装推荐包集：markdown/math/image/link/smex/eikon（依赖事务自动带出）。"
  (handler-case
      (let ((names (package-manager-call "INSTALL-RECOMMENDED-PACKAGES")))
        (mini:display-message "推荐包已处理：~{~a~^, ~}" names))
    (error (condition)
      (mini:display-message "安装推荐包失败：~a" condition))))

(define-user-command (install-recommended-packages
                      :name "Install recommended packages"
                      :command-table global-table) ()
  "用户入口：安装推荐包集。"
  (com-install-recommended-packages))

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

(define-user-command (package-write-lock :name "Write package lock"
                                         :command-table global-table) ()
  "用户入口：把当前已安装包写成 package-lock.sexp。"
  (com-package-write-lock))

(define-user-command (package-verify-lock :name "Verify package lock"
                                          :command-table global-table) ()
  "用户入口：核对锁文件与已安装包。"
  (com-package-verify-lock))
