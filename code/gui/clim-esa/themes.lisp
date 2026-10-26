;;; 主题界面：M-x list-themes / load-theme / disable-theme / describe-theme。
;;;
;;; 主题系统（EIKONAL.THEME）是编辑器核心的依赖（editor.base 依赖它），所以这里直接
;;; 调用，不像插件/包管理器那样按运行时符号找。主题文件本身仍是可选的：没有加载任何
;;; 主题时，defface 的默认值照常工作。
(cl:in-package #:eikonal.editor.base)

(defun theme-names ()
  "当前查找路径里能看见的主题名。"
  (theme:available-theme-names))

(defun theme-list-lines ()
  "主题列表的文本行：表头、每个主题一行、空行与用法说明。"
  (append (theme:theme-summary-lines)
          (list ""
                "M-x load-theme / disable-theme 按名字启用或停用；g 重画本窗口。"
                "当前启用："
                (format nil "  ~{~a~^, ~}"
                        (or (theme:custom-enabled-themes) '("（无，使用默认 face）"))))))

(defun theme-list-document ()
  "主题列表作为一个 document；每次重画现造，所以加载/停用后按 g 看到新状态。"
  (let ((lines (theme-list-lines))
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

(defun theme-list-text ()
  "主题列表的纯文本投影；审计用它，不必开窗。"
  (eikonal.document:document-plain-text (theme-list-document)))

(defvar *theme-list-window* nil
  "最近打开的主题列表窗口；还活着就复用。")

(defun show-theme-list-window ()
  "打开或复用主题列表窗口，返回那个 frame。"
  (let ((frame *theme-list-window*))
    (if (and frame
             (member (eikonal.clim:frame-state frame) '(:enabled :shrunk)))
        (progn
          (ignore-errors (eikonal.clim:raise-frame frame))
          (ignore-errors
           (eikonal.clim:redisplay-frame-pane
            frame (document-window-document-pane frame) :force-p t))
          frame)
        (setf *theme-list-window*
              (open-document-window nil
                                    :builder #'theme-list-document
                                    :title "*Themes*")))))

(define-internal-command (com-list-themes :name "List themes" :command-table global-table) ()
  "列出查找路径里的主题：名字、版本、状态、说明。

打开一个只读 document 窗口；列表每次重画时从主题注册表现造。"
  (handler-case
      (progn
        (show-theme-list-window)
        (mini:display-message "主题列表窗口已打开"))
    (error (condition)
      (mini:display-message "列主题失败：~a" condition))))

(define-internal-command (com-load-theme :name "Load theme" :command-table global-table) ()
  "按名字加载并启用一个主题（之后所有窗格的 face 立即重算）。"
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (name (read-minibuffer-line (eikonal.clim:frame-standard-input frame)
                                         "Load theme: "
                                         :completions (theme-names))))
        (when (and name (plusp (length name)))
          (theme:load-theme name)
          (mini:display-message "已启用主题 ~a" name)))
    (error (condition)
      (mini:display-message "加载主题失败：~a" condition))))

(define-internal-command (com-disable-theme :name "Disable theme" :command-table global-table) ()
  "停用一个已启用的主题；后面的主题与默认 face 自动回落。"
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (enabled (theme:custom-enabled-themes))
             (name (read-minibuffer-line (eikonal.clim:frame-standard-input frame)
                                         "Disable theme: "
                                         :completions enabled)))
        (when (and name (plusp (length name)))
          (if (theme:disable-theme name)
              (mini:display-message "已停用主题 ~a" name)
              (mini:display-message "主题 ~a 当前没有启用" name))))
    (error (condition)
      (mini:display-message "停用主题失败：~a" condition))))

(define-internal-command (com-describe-theme :name "Describe theme" :command-table global-table) ()
  "显示一个主题的状态、文件、face/变量数量与说明。"
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (name (read-minibuffer-line (eikonal.clim:frame-standard-input frame)
                                         "Describe theme: "
                                         :completions (theme-names))))
        (when (and name (plusp (length name)))
          (let ((lines (theme:describe-theme-lines name)))
            (open-document-window
             nil
             :builder (lambda ()
                        (let ((nodes '()))
                          (loop for line in lines
                                do (push (eikonal.document:make-text-run line) nodes)
                                   (push (eikonal.document:make-line-break) nodes))
                          (eikonal.document:make-simple-document
                           :nodes (nreverse nodes))))
             :title (format nil "*Theme ~a*" name)))))
    (error (condition)
      (mini:display-message "描述主题失败：~a" condition))))


;;; 用户入口：旧 COM-* 只做实现，M-x 里只出现无前缀名字。
(define-user-command (list-themes :name "List themes" :command-table global-table) ()
  "用户入口：列出查找路径里的主题。"
  (com-list-themes))

(define-user-command (load-theme :name "Load theme" :command-table global-table) ()
  "用户入口：按名字加载并启用一个主题。"
  (com-load-theme))

(define-user-command (disable-theme :name "Disable theme" :command-table global-table) ()
  "用户入口：停用一个已启用的主题。"
  (com-disable-theme))

(define-user-command (describe-theme :name "Describe theme" :command-table global-table) ()
  "用户入口：显示一个主题的状态、文件和 face 数量。"
  (com-describe-theme))
