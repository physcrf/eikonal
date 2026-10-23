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
;;; 插件列表：一个 document
;;;
;;; Phase 3 起它不再是缓冲区：`M-x list-plugins` 开一个只读 document 窗口
;;; （见 DOCUMENT-WINDOW.LISP），每次重画都从注册表现建一个 simple-document。
;;; 列表本身只有文本与一个加粗的表头，正好是「纯文本是退化 document」那种形状。
;;; ---------------------------------------------------------------------------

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

(defun plugin-list-lines ()
  "列表的文本行：表头、每个插件一行、空行与用法说明。"
  (append (plugin-manager-call "PLUGIN-SUMMARY-LINES")
          (list ""
                "M-x load-plugin / unload-plugin 按名字加载或卸载；g 重画本窗口。")))

(defun plugin-list-document ()
  "插件列表作为一个 document：第一行（表头）加粗，其余是普通文本。

窗口的 builder 每次重画都调用它，所以 load/unload 之后按 g 看到的是新状态。"
  (let ((lines (plugin-list-lines))
        (nodes '()))
    (loop for line in lines
          for index from 0
          do (push (eikonal.document:make-text-run
                    line
                    :attributes (when (zerop index)
                                  (list :text-style
                                        (eikonal.clim:make-text-style
                                         :fix :bold nil))))
                   nodes)
             (push (eikonal.document:make-line-break) nodes))
    (eikonal.document:make-simple-document :nodes (nreverse nodes))))

(defun plugin-list-text ()
  "插件列表的纯文本投影；审计与别处问「列表长什么样」时用它。"
  (eikonal.document:document-plain-text (plugin-list-document)))

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(defvar *plugin-list-window* nil
  "最近打开的插件列表窗口；再按 M-x list-plugins 时复用它（窗口还活着的话）。")

(defun show-plugin-list-window ()
  "打开或复用插件列表窗口，返回那个 frame。

窗口的源是 builder：每次重画现造 document，所以列表永远跟注册表一致。复用时先
RAISE 再强制重画一次。"
  (let ((frame *plugin-list-window*))
    (if (and frame
             (member (eikonal.clim:frame-state frame) '(:enabled :shrunk)))
        (progn
          (ignore-errors (eikonal.clim:raise-frame frame))
          (ignore-errors
           (eikonal.clim:redisplay-frame-pane
            frame (document-window-document-pane frame) :force-p t))
          frame)
        (setf *plugin-list-window*
              (open-document-window nil
                                    :builder #'plugin-list-document
                                    :title "*Plugins*")))))

(define-command (com-list-plugins :name "List plugins" :command-table global-table) ()
  "列出内置与用户插件：名字、版本、状态、说明。

打开的是一个只读的 document 窗口；列表内容每次重画时从注册表现建，没有缓冲区副本。"
  (handler-case
      (progn
        (show-plugin-list-window)
        (mini:display-message "插件列表窗口已打开"))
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
          (mini:display-message "已加载插件 ~a（插件列表窗口按 g 重画）" name)))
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
          (mini:display-message "已卸载插件 ~a（插件列表窗口按 g 重画）" name)))
    (error (condition)
      (mini:display-message "卸载插件失败：~a" condition))))
