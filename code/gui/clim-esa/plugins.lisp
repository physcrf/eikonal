;;; 插件界面：M-x list-plugins / load-plugin / unload-plugin。
;;;
;;; 插件管理器（EIKONAL.EXTENSIONS）是可选系统，核心编辑器不依赖它。这里按名字在运行时
;;; 找它的符号，第一次用时才 `ASDF:LOAD-SYSTEM`，于是：
;;;
;;;   * 不开插件时编辑器仍然按原样构建；
;;;   * M-x list-plugins 第一次调用会把管理器拉进来，不需要先设 EIKONAL_EXTENSIONS。
;;;
;;; 管理器只做发现/加载/生命周期，界面留在这里。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 插件列表缓冲区
;;; ---------------------------------------------------------------------------

(eikonal.clim:define-command-table plugin-list-table
  :inherit-from (eikonal.editor.fundamental-view:fundamental-table))

(base:define-mode plugin-list-mode
    (:description "Plugins"
     :lighter "Plugins"
     :command-table 'plugin-list-table)
  nil)

(defun ensure-plugin-manager ()
  "确保 EIKONAL.EXTENSIONS 已加载；返回 T。"
  (unless (find-package '#:eikonal.extensions)
    (asdf:load-system "eikonal.extensions"))
  t)

(defun plugin-manager-call (name &rest arguments)
  "调用插件管理器导出的函数 NAME（字符串），参数原样传过去。"
  (ensure-plugin-manager)
  (let ((symbol (find-symbol name "EIKONAL.EXTENSIONS")))
    (unless (and symbol (fboundp symbol))
      (error "插件管理器没有函数 ~a" name))
    (apply (symbol-function symbol) arguments)))

(defun plugin-names ()
  "当前已登记（不一定已加载）的插件名，按名字排序。"
  (mapcar #'base:extension-name (base:all-extensions)))

(defun plugin-list-text ()
  "插件列表缓冲区的正文。"
  (with-output-to-string (out)
    (dolist (line (plugin-manager-call "PLUGIN-SUMMARY-LINES"))
      (write-string line out)
      (terpri out))
    (terpri out)
    (format out "RET 之外：M-x load-plugin / unload-plugin 按名字加载或卸载。~%")))

(defun find-plugin-list-buffer (&optional (frame eikonal.clim:*application-frame*))
  (find-if (lambda (buffer)
             (string= (or (ignore-errors (utils:name buffer)) "") "*Plugins*"))
           (frame:buffers frame)))

(defun refresh-plugin-list-buffer (buffer)
  "原地刷新插件列表；BUFFER 是只读的，临时放开写权限。"
  (when buffer
    (let ((base:*allow-read-only-edit* t))
      (replace-buffer-text buffer (plugin-list-text) :record-undo-p nil)))
  buffer)

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(define-command (com-list-plugins :name "List plugins" :command-table global-table) ()
  "列出内置与用户插件：名字、版本、状态、说明。"
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (buffer (or (find-plugin-list-buffer frame)
                         (base:make-empty-standard-buffer))))
        (setf (utils:name buffer) "*Plugins*")
        (set-buffer-mode buffer plugin-list-mode nil)
        (refresh-plugin-list-buffer buffer)
        (base:enable-minor-mode buffer base:read-only-mode)
        (show-buffer buffer frame))
    (error (condition)
      (mini:display-message "列插件失败：~a" condition))))

(define-command (com-load-plugin :name "Load plugin" :command-table global-table) ()
  "按名字加载一个插件（会运行它的初始化函数）。"
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (name (read-minibuffer-line (eikonal.clim:frame-standard-input frame)
                                         "Load plugin: "
                                         :completions (plugin-names))))
        (when (and name (plusp (length name)))
          (plugin-manager-call "LOAD-PLUGIN" name)
          (mini:display-message "已加载插件 ~a" name)
          (refresh-plugin-list-buffer (find-plugin-list-buffer frame))))
    (error (condition)
      (mini:display-message "加载插件失败：~a" condition))))

(define-command (com-unload-plugin :name "Unload plugin" :command-table global-table) ()
  "按名字卸载一个插件（先跑清理函数，再摘掉模式/文件类型/钩子）。"
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (name (read-minibuffer-line (eikonal.clim:frame-standard-input frame)
                                         "Unload plugin: "
                                         :completions (plugin-names))))
        (when (and name (plusp (length name)))
          (plugin-manager-call "UNLOAD-PLUGIN" name)
          (mini:display-message "已卸载插件 ~a" name)
          (refresh-plugin-list-buffer (find-plugin-list-buffer frame))))
    (error (condition)
      (mini:display-message "卸载插件失败：~a" condition))))

(define-command (com-plugin-list-quit :name "Quit plugin list"
                                      :command-table plugin-list-table) ()
  "q：关掉 *Plugins* 缓冲区。"
  (close-buffer-tab (frame:current-buffer)))

(tbl:set-key 'com-plugin-list-quit 'plugin-list-table '((#\q)))
(tbl:set-key 'com-list-plugins 'plugin-list-table '((#\g)))
