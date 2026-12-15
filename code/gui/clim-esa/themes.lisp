;;; 主题界面：M-x list-themes / load-theme / disable-theme / describe-theme。
;;;
;;; 主题系统（EIKONAL.THEME）是编辑器核心的依赖（editor.base 依赖它），所以这里直接
;;; 调用，不像插件/包管理器那样按运行时符号找。主题文件本身仍是可选的：没有加载任何
;;; 主题时，defface 的默认值照常工作。
(cl:in-package #:eikonal.editor.base)

(defun theme-names ()
  "当前查找路径里能看见的主题名。"
  (eikonal.theme:available-theme-names))

(defun theme-list-lines ()
  "主题列表的文本行：表头、每个主题一行、空行与用法说明。"
  (append (eikonal.theme:theme-summary-lines)
          (list ""
                "M-x load-theme / disable-theme 按名字启用或停用；g 重画本窗口。"
                "当前启用："
                (format nil "  ~{~a~^, ~}"
                        (or (eikonal.theme:custom-enabled-themes) '("（无，使用默认 face）"))))))

(defun theme-list-document ()
  "主题列表作为一个 document；每次重画现造，所以加载/停用后按 g 看到新状态。"
  (let ((lines (theme-list-lines))
        (nodes '()))
    (loop for line in lines
          for index from 0
          do (push (doc:make-text-run
                    line
                    :attributes (when (zerop index)
                                  (list :text-style
                                        (eikonal.clim:make-text-style
                                         :fix :bold nil))))
                   nodes)
             (push (doc:make-line-break) nodes))
    (doc:make-simple-document :nodes (nreverse nodes))))
(defvar *theme-list-window* nil
  "最近打开的主题列表窗口；还活着就复用。")

(defun show-theme-list-window ()
  "打开或复用主题列表窗口，返回那个 frame。"
  (let ((frame *theme-list-window*))
    (if (and frame
             (member (eikonal.clim:frame-state frame) '(:enabled :shrunk)))
        (progn
          (eikonal.clim:raise-frame frame)
          (eikonal.editor.surface:document-surface-refresh frame)
          frame)
        (setf *theme-list-window*
              (eikonal.editor.surface:open-read-only-document-session
               (theme-list-document) :title "*Themes*")))))

(define-internal-command (com-list-themes :name "List themes" :command-table global-table) ()
  "列出查找路径里的主题：名字、版本、状态、说明。

打开一个只读 document 窗口；列表每次重画时从主题注册表现造。"
  (handler-case
      (progn
        (show-theme-list-window)
        (display-message "主题列表窗口已打开"))
    (error (condition)
      (display-message "列主题失败：~a" condition))))

(defun read-theme-name (&key auto-submit (names (theme-names)) (prompt "Load theme: "))
  "Pick a theme with CLIM CHOOSE-ONE; NIL when cancelled or NAMES is empty."
  (when names
    (multiple-value-bind (name cancelled)
        (choose-one names :prompt prompt
                          :default (first names)
                          :auto-submit auto-submit)
      (unless cancelled name))))

(defun theme-choice-items (names)
  "主题选择卡条目：名字 + 状态/说明，已启用的带 :CURRENT-P。"
  (loop for name in names
        for enabled = (eikonal.theme:theme-enabled-p name)
        for description = (eikonal.theme::theme-description name)
        collect (list :label name
                      :value name
                      :description (format nil "~a~@[ · ~a~]"
                                           (if enabled "已启用" "可用")
                                           (and description
                                                (plusp (length description))
                                                description))
                      :current-p enabled)))

(defun choose-theme-and (names title action)
  "用共用卡片让用户选主题，选中后调用 ACTION；无 overlay host 时回退 choose-one。"
  (unless names (return-from choose-theme-and nil))
  (let* ((frame eikonal.clim:*application-frame*)
         (items (theme-choice-items names)))
    (if (and (typep frame 'eikonal)
             (extended-command-overlay-parent frame))
        (choose-from-list
         items
         :eyebrow "主题"
         :title title
         :filter-p t
         :default-index (or (position-if #'chooser-item-current-p items) 0)
         :callback (lambda (name cancelled)
                     (unless cancelled (funcall action name))))
        (let ((name (read-theme-name :names names
                                    :prompt (format nil "~a: " title))))
          (when name (funcall action name))))))

(define-internal-command (com-load-theme :name "Load theme" :command-table global-table) ()
  "按名字加载并启用一个主题（之后所有窗格的 face 立即重算）。"
  (handler-case
      (choose-theme-and
       (theme-names) "加载主题"
       (lambda (name)
         (handler-case
             (progn
               (eikonal.theme:load-theme name)
               (display-message "已启用主题 ~a" name))
           (error (condition)
             (display-message "加载主题失败：~a" condition)))))
    (error (condition)
      (display-message "加载主题失败：~a" condition))))

(define-internal-command (com-disable-theme :name "Disable theme" :command-table global-table) ()
  "停用一个已启用的主题；后面的主题与默认 face 自动回落。"
  (handler-case
      (choose-theme-and
       (eikonal.theme:custom-enabled-themes) "停用主题"
       (lambda (name)
         (handler-case
             (if (eikonal.theme:disable-theme name)
                 (display-message "已停用主题 ~a" name)
                 (display-message "主题 ~a 当前没有启用" name))
           (error (condition)
             (display-message "停用主题失败：~a" condition)))))
    (error (condition)
      (display-message "停用主题失败：~a" condition))))

(define-internal-command (com-describe-theme :name "Describe theme" :command-table global-table) ()
  "显示一个主题的状态、文件、face/变量数量与说明。"
  (handler-case
      (choose-theme-and
       (theme-names) "描述主题"
       (lambda (name)
         (handler-case
             (let ((lines (eikonal.theme:describe-theme-lines name)))
               (eikonal.editor.surface:open-document-window
                nil
                :builder (lambda ()
                           (let ((nodes '()))
                             (loop for line in lines
                                   do (push (doc:make-text-run line) nodes)
                                      (push (doc:make-line-break) nodes))
                             (doc:make-simple-document
                              :nodes (nreverse nodes))))
                :title (format nil "*Theme ~a*" name)))
           (error (condition)
             (display-message "描述主题失败：~a" condition)))))
    (error (condition)
      (display-message "描述主题失败：~a" condition))))


;;; 用户入口：旧 COM-* 只做实现，M-x 里只出现无前缀名字。
(define-user-command (list-themes :name "List themes" :command-table global-table
                   :from com-list-themes) ()
  "用户入口：列出查找路径里的主题。")

(define-user-command (load-theme :from com-load-theme :name "Load theme" :command-table global-table) ()
  "用户入口：按名字加载并启用一个主题。")

(define-user-command (disable-theme :from com-disable-theme :name "Disable theme" :command-table global-table) ()
  "用户入口：停用一个已启用的主题。")

(define-user-command (describe-theme :from com-describe-theme :name "Describe theme" :command-table global-table) ()
  "用户入口：显示一个主题的状态、文件和 face 数量。")
