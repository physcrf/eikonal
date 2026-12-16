;;; C-h 命令族：describe-* / where-is / describe-bindings / apropos。
;;; 按键读取见 HELP-COMMANDS.LISP，帮助缓冲区导航见 HELP-BUFFER-COMMANDS.LISP。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(define-internal-command (com-help-for-help :name "Help for help"
                 :command-table global-table) ()
  "帮助总览：列出 C-h 一族与帮助缓冲区里的导航键（C-h ? / C-h C-h）。"
  (with-help-errors (:label "打开帮助总览失败")
    (help-show-topic (list :help))))

(define-internal-command (com-describe-function :name "Describe function"
                 :command-table global-table) ()
  "C-h f：描述一个函数或命令（名字、签名、文档、按键、源码位置）。"
  (with-help-errors (:label "描述函数失败")
    (let* ((default (help-symbol-at-point))
           (name (help-read-name "Describe function: "
                                 (help-function-name-candidates)
                                 :default default)))
      (when name
        (let ((symbol (help-find-symbol name :kind :function)))
          (unless symbol
            (help-out-missing-note name "函数"))
          (help-show-topic (list :function symbol)))))))

(define-user-command (describe-function :from com-describe-function :name "Describe function"
                 :command-table global-table) ()
  "用户入口：描述一个函数或命令（C-h f）。")

(defun help-out-missing-note (name kind)
  "找不到时给一句迷你缓冲提示，而不是把帮助缓冲区切成空白。"
  (eikonal.clim:beep)
  (display-message "没有找到这个~a：~a" kind name)
  nil)

(define-internal-command (com-describe-variable :name "Describe variable"
                 :command-table global-table) ()
  "C-h v：描述一个变量（值、文档、源码位置）。"
  (with-help-errors (:label "描述变量失败")
    (let* ((default (help-symbol-at-point))
           (name (help-read-name "Describe variable: "
                                 (help-variable-name-candidates)
                                 :default default)))
      (when name
        (let ((symbol (help-find-symbol name :kind :variable)))
          (unless symbol
            (help-out-missing-note name "变量"))
          (when symbol
            (help-show-topic (list :variable symbol))))))))

(define-internal-command (com-describe-symbol :name "Describe symbol"
                 :command-table global-table) ()
  "C-h o：一个符号能说的全说（函数、变量、类、模式）。"
  (with-help-errors (:label "描述符号失败")
    (let* ((default (help-symbol-at-point))
           (name (help-read-name "Describe symbol: "
                                 (help-symbol-name-candidates)
                                 :default default)))
      (when name
        (let ((symbol (help-find-symbol name)))
          (unless symbol
            (help-out-missing-note name "符号"))
          (when symbol
            (help-show-topic (list :symbol symbol))))))))

(define-internal-command (com-describe-key :name "Describe key"
                 :command-table global-table) ()
  "C-h k：读一串键，描述它绑定到哪条命令。"
  (with-help-errors (:label "描述按键失败")
    (multiple-value-bind (sequence binding table)
        (help-read-key-for-command :prompt "Describe key: ")
      (declare (ignore binding))
      (when sequence
        (help-show-topic (list :key table sequence))))))

(define-internal-command (com-describe-key-briefly :name "Describe key briefly"
                 :command-table global-table) ()
  "C-h c：读一串键，只在迷你缓冲报「序列 → 命令」。"
  (with-help-errors (:label "描述按键失败")
    (multiple-value-bind (sequence binding table)
        (help-read-key-for-command :prompt "Describe key briefly: ")
      (declare (ignore table))
      (cond ((null sequence) nil)
            (binding
             (let ((command (help-binding-command binding)))
               (if command
                   (display-message
                    "~a 绑定到 ~a"
                    (help-sequence-string sequence)
                    (help-command-user-name command))
                   (display-message "~a 绑定到一个非命令项。"
                                         (help-sequence-string sequence)))))
            (t
             (display-message "~a 没有绑定。"
                                   (help-sequence-string sequence)))))))

(define-internal-command (com-where-is :name "Where is command"
                 :command-table global-table) ()
  "C-h w：一条命令绑在哪些键上。"
  (with-help-errors (:label "查找按键失败")
    (let* ((default (help-symbol-at-point))
           (name (help-read-name "Where is command: "
                                 (help-command-name-candidates)
                                 :default default)))
      (when name
        (let ((symbol (help-find-symbol name :kind :function)))
          (if (null symbol)
              (help-out-missing-note name "命令")
              (help-show-where-is symbol)))))))

(defun help-render-where-is (out symbol)
  "写「命令 → 按键」；没绑定也明说。"
  (let ((bindings (help-command-bindings symbol))
        (user-name (help-command-user-name symbol)))
    (help-out-title out (format nil "Where is：~a" user-name))
    (help-out-text out "  ")
    (help-out-link out user-name (list :function symbol))
    (help-out-line out "  （查看完整文档）")
    (help-out-line out "")
    (if bindings
        (progn
          (help-out-field out "绑定数" (length bindings))
          (dolist (binding bindings)
            (help-out-text out "  ")
            (help-out-link out (help-sequence-string
                                (help-binding-sequence binding))
                           (list :key (help-binding-table binding)
                                 (help-binding-sequence binding)))
            (help-out-format out "  （~a）~%"
                             (or (with-noted-errors ()
                                   (eikonal.clim:command-table-name
                                    (help-binding-table binding)))
                                 "命令表"))))
        (help-out-line out "没有绑定。仍然可以用 M-x 按显示名或符号名执行。"))
    (help-out-line out ""))
  out)

(defun help-show-where-is (symbol)
  "把「命令 → 按键」显示在帮助缓冲区。"
  (help-show-topic (list :where-is symbol)))

(define-internal-command (com-describe-bindings :name "Describe bindings"
                 :command-table global-table) ()
  "C-h b：列出当前缓冲区的全部按键绑定。"
  (with-help-errors (:label "列出按键失败")
    (let* ((buffer (or (current-buffer) (eikonal.clim.esa.frame:current-buffer)))
           (table (and buffer (effective-command-table buffer))))
      (if table
          (help-show-topic (list :bindings table
                                 (and buffer (with-noted-errors ()
                                               (eikonal.clim.esa.utils:name buffer)))))
          (display-message "没有当前缓冲区。")))))

(define-internal-command (com-view-lossage :name "View lossage"
                 :command-table global-table) ()
  "C-h l：最近 300 个命令循环收到的键。"
  (with-help-errors (:label "打开按键记录失败")
    (help-show-topic (list :lossage))))

(define-internal-command (com-apropos-command :name "Apropos commands"
                 :command-table global-table) ()
  "C-h a：按正则/子串找命令。"
  (with-help-errors (:label "Apropos 失败")
    (let ((pattern (help-read-name "Apropos commands (regexp): " '() :allow-empty t)))
      (when pattern
        (help-show-topic (list :apropos pattern :commands))))))

(define-internal-command (com-apropos :name "Apropos"
                 :command-table global-table) ()
  "按正则/子串找所有符号（函数、变量、类、模式）。"
  (with-help-errors (:label "Apropos 失败")
    (let ((pattern (help-read-name "Apropos (regexp): " '() :allow-empty t)))
      (when pattern
        (help-show-topic (list :apropos pattern :symbols))))))

;;; 用户入口：无 COM- 前缀；内部 COM-* 只做实现。
(define-user-command (help-for-help :from com-help-for-help :name "Help for help" :command-table global-table) ()
  "用户入口：帮助总览（C-h ? / C-h C-h）。")

(define-user-command (describe-variable :from com-describe-variable
                                       :name "Describe variable"
                                       :command-table global-table) ()
  "用户入口：描述一个变量（C-h v）。")

(define-user-command (describe-symbol :from com-describe-symbol :name "Describe symbol" :command-table global-table) ()
  "用户入口：描述一个符号（C-h o）。")

(defun help-hook-name-candidates ()
  (mapcar (lambda (hook)
            (string-downcase (symbol-name (base:hook-name hook))))
          (base:all-hooks)))

(define-internal-command (com-describe-hook :name "Describe hook"
                 :command-table global-table) ()
  "描述一个钩子：签名、文档与 handler 列表。"
  (with-help-errors (:label "描述钩子失败")
    (let ((name (help-read-name "Describe hook: " (help-hook-name-candidates))))
      (when name
        (let ((hook (base:find-hook name)))
          (unless hook
            (help-out-missing-note name "钩子"))
          (when hook
            (help-show-topic (list :hook hook))))))))

(define-user-command (describe-hook :from com-describe-hook
                                    :name "Describe hook"
                                    :command-table global-table) ()
  "用户入口：描述一个钩子（签名、文档、handler 列表）。")

(define-user-command (describe-key :from com-describe-key :name "Describe key" :command-table global-table) ()
  "用户入口：描述一个按键绑定（C-h k）。")

(define-user-command (describe-key-briefly :from com-describe-key-briefly
                                           :name "Describe key briefly"
                                           :command-table global-table) ()
  "用户入口：只在迷你缓冲报告按键绑定（C-h c）。")

(define-user-command (where-is :from com-where-is :name "Where is command" :command-table global-table) ()
  "用户入口：查一条命令绑在哪些键上（C-h w）。")

(define-user-command (describe-bindings :from com-describe-bindings
                                        :name "Describe bindings"
                                        :command-table global-table) ()
  "用户入口：列出当前缓冲区的按键（C-h b）。")

(define-user-command (view-lossage :from com-view-lossage :name "View lossage" :command-table global-table) ()
  "用户入口：查看最近的按键（C-h l）。")

(define-user-command (apropos-command :from com-apropos-command :name "Apropos commands" :command-table global-table) ()
  "用户入口：按正则/子串找命令（C-h a）。")

(define-user-command (eikonal.editor.platform:apropos-symbols :from com-apropos :name "Apropos" :command-table global-table) ()
  "用户入口：按正则/子串找所有符号。")
