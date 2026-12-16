;;; 各主题的渲染（函数/变量/类/模式/按键/绑定/lossage）与 apropos。
;;; 输出原语见 HELP-RENDER.LISP，按键格式见 HELP-KEYS.LISP。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 主题渲染
;;; ---------------------------------------------------------------------------

(defun help-out-function-summary (out symbol &key (heading "命令"))
  "把 SYMBOL 作为函数/命令写进 OUT。"
  (let ((commandp (help-command-symbol-p symbol))
        (user-name (and (help-command-symbol-p symbol)
                        (help-command-user-name symbol)))
        (doc (documentation symbol 'function))
        (signature (help-function-signature symbol)))
    (help-out-title out (format nil "帮助：~a"
                                (or user-name (help-symbol-string symbol))))
    (help-out-field out (if commandp heading "函数")
                    (or user-name (help-symbol-string symbol)))
    (help-out-field out "所属包" (or (and (symbol-package symbol)
                                          (package-name (symbol-package symbol)))
                                    "（没有包）"))
    (when signature
      (help-out-field out "签名" signature))
    (help-out-source out symbol :kind :function)
    (help-out-command-keys out symbol)
    (help-out-line out "")
    (help-out-doc out doc)
    symbol))

(defun help-out-variable-summary (out symbol)
  "把 SYMBOL 作为变量写进 OUT。"
  (help-out-title out (format nil "帮助：~a" (help-symbol-string symbol)))
  (help-out-field out "变量" (help-symbol-string symbol))
  (help-out-field out "所属包" (or (and (symbol-package symbol)
                                        (package-name (symbol-package symbol)))
                                  "（没有包）"))
  (when (constantp symbol)
    (help-out-field out "属性" "常量"))
  (if (boundp symbol)
      (help-out-format out "  当前值：~a~%" (help-prin1 (symbol-value symbol)))
      (help-out-field out "当前值" "（未绑定）"))
  (help-out-source out symbol :kind :anything)
  (help-out-line out "")
  (help-out-doc out (documentation symbol 'variable)
                "（没有变量文档字符串）")
  symbol)

(defun help-out-class-summary (out symbol)
  "把 SYMBOL 作为类写进 OUT；不是类给 NIL。"
  (let ((class (find-class symbol nil)))
    (when class
      (help-out-title out (format nil "帮助：类 ~a" (help-symbol-string symbol)))
      (help-out-field out "类" (string-downcase (symbol-name (class-name class))))
      (help-out-format out "  直接超类：~{~a~^、~}~%"
                       (mapcar #'class-name
                               (with-noted-errors ()
                                 (sb-mop:class-direct-superclasses class))))
      (let ((slots (with-noted-errors () (sb-mop:class-direct-slots class))))
        (when slots
          (help-out-format out "  直接槽：~{~a~^、~}~%"
                           (mapcar (lambda (slot)
                                     (sb-mop:slot-definition-name slot))
                                   slots))))
      (help-out-source out symbol :kind :class)
      (help-out-line out "")
      (let ((doc (or (with-noted-errors () (documentation class t))
                     (with-noted-errors () (documentation symbol 'type)))))
        (help-out-doc out doc "（没有类文档）"))
      class)))

(defun help-out-mode-summary (out mode buffer)
  "把 MODE（在 BUFFER 上）写进 OUT。"
  (let ((name (base:mode-name mode))
        (description (base:mode-description mode))
        (source (base:mode-source mode))
        (minor-modes (and buffer (base:active-minor-modes buffer))))
    (help-out-title out (format nil "帮助：模式 ~a" name))
    (help-out-field out "模式" (if description
                                    (format nil "~a（~a）" name description)
                                    (format nil "~a" name)))
    (help-out-field out "种类" (if (typep mode 'base:minor-mode)
                                   "minor mode"
                                   "major mode"))
    (help-out-field out "类" (format nil "~a" (class-name (class-of mode))))
    (when (base:mode-parent mode)
      (help-out-text out "  父模式：")
      (help-out-link out (base:mode-name (base:mode-parent mode))
                     (list :mode (base:mode-parent mode) buffer))
      (help-out-line out ""))
    (when (base:mode-dependencies mode)
      (help-out-field out "依赖"
                      (mapcar #'base:mode-name (base:mode-dependencies mode))))
    (help-out-field out "priority" (base:mode-priority mode))
    (when (base:mode-lighter mode)
      (help-out-field out "lighter" (base:mode-lighter mode)))
    (when (base:mode-state-class mode)
      (help-out-field out "state 类" (base:mode-state-class mode)))
    (when (base:mode-comment-syntax mode)
      (help-out-field out "注释前缀" (prin1-to-string
                                      (base:mode-comment-syntax mode))))
    (when (base:mode-hook mode)
      (help-out-field out "进入钩子" (base:mode-hook mode)))
    (when (base:mode-leave-hook mode)
      (help-out-field out "离开钩子" (base:mode-leave-hook mode)))
    (when (base:mode-command-table mode)
      (help-out-field out "命令表" (base:mode-command-table mode)))
    (if source
        (let ((path (base:source-location-string source)))
          (if path
              (help-out-field out "定义于" path)
              (help-out-field out "定义于" "（SBCL 没有记录来源）")))
        (help-out-field out "定义于" "（没有登记来源）"))
    (let ((variables (remove-duplicates
                      (append (mapcar #'car (base:mode-variables mode))
                              (loop for one in minor-modes
                                    append (mapcar #'car (base:mode-variables one))))
                      :test #'eq)))
      (when (and buffer variables)
        (help-out-line out "")
        (help-out-line out "变量：")
        (dolist (variable variables)
          (multiple-value-bind (value presentp)
              (with-noted-errors ()
                (let ((marker (list :missing)))
                  (let ((value (base:editor-variable buffer variable marker)))
                    (values value (not (eq value marker))))))
            (help-out-format out "  ~a = ~a~%" variable
                             (if presentp
                                 (help-prin1 value)
                                 "（取不到）"))))))
    (when minor-modes
      (help-out-line out "")
      (help-out-line out "开着的 minor mode：")
      (dolist (one minor-modes)
        (help-out-text out "  ")
        (help-out-link out (or (base:mode-description one)
                               (base:mode-name one))
                       (list :mode one buffer))
        (help-out-format out "（~a）~%" (base:mode-name one))))
    (help-out-line out "")
    (if buffer
        (progn
          (help-out-text out "  完整按键表：")
          (help-out-link out "C-h b"
                         (list :bindings (effective-command-table buffer)
                               (with-noted-errors () (eikonal.clim.esa.utils:name buffer))))
          (help-out-line out ""))
        (help-out-line out "  没有关联缓冲区，无法列出按键表。"))
    (help-out-doc out (and (symbolp (base:mode-name mode))
                           (documentation (base:mode-name mode) 'function))
                  "（模式没有文档字符串；字段就是它的说明）")
    mode))

(defun help-out-mode-topic (out mode &optional buffer)
  "写一个模式主题；BUFFER 只是为了让「变量当前值」问对地方。"
  (help-out-mode-summary out mode (or buffer (help-mode-buffer mode)))
  mode)

(defun help-out-symbol-summary (out symbol)
  "C-h o：一个符号能说的全说。"
  (let ((anything nil))
    (when (fboundp symbol)
      (help-out-function-summary out symbol :heading "函数")
      (setf anything t))
    (when (or (boundp symbol) (documentation symbol 'variable))
      (help-out-variable-summary out symbol)
      (setf anything t))
    (when (find-class symbol nil)
      (help-out-class-summary out symbol)
      (setf anything t))
    (let ((mode (base:find-mode symbol)))
      (when mode
        (help-out-mode-topic out mode (help-mode-buffer mode))
        (setf anything t)))
    (unless anything
      (help-out-title out (format nil "帮助：~a" (help-symbol-string symbol)))
      (help-out-field out "符号" (help-symbol-string symbol))
      (help-out-field out "说明" "这个符号没有函数、变量、类或模式定义。"))
    symbol))

;;; ---------------------------------------------------------------------------
;;; 按键记录（C-h l）
;;; ---------------------------------------------------------------------------

(defparameter *help-lossage* '()
  "最近的命令循环手势（新的在前），最多 `*HELP-LOSSAGE-LIMIT*` 条。")

(defparameter *help-lossage-limit* 300)

;;; ---------------------------------------------------------------------------
;;; 各主题怎么渲染
;;; ---------------------------------------------------------------------------

(defun help-out-xref (out symbol)
  "M-? 的引用页：每处引用一行，行首是可点的「文件:行」；没有引用时也说明。

  数据是 HELP-XREF-REFERENCES（已加载系统的源文件 + 七个同级包），不建索引；
  跳转仍是 HELP-OPEN-SOURCE，与 M-. 同一条路。"
  (let ((hits (help-xref-references symbol :include-packages t)))
    (help-out-title out (format nil "xref：~a" (help-symbol-string symbol)))
    (help-out-field out "引用" (format nil "~d 处" (length hits)))
    (help-out-line out "（已加载系统 + 七个包源码；RET 跳转，q/ESC 退出）")
    (help-out-line out "")
    (if (null hits)
        (help-out-line out "  （没有引用）")
        (dolist (hit hits)
          (destructuring-bind (path line text) hit
            (help-out-link out (format nil "~a:~a" (file-namestring path) line)
                           (list :source path nil line))
            (help-out-text out "  ")
            (help-out-format out "~a~%"
                             (string-trim '(#\Space #\Tab)
                                          (subseq text 0 (min (length text) 120))))))))
  symbol)

(defun help-out-hook-summary (out hook)
  "把 HOOK 的签名、文档与 handler 列表写进 OUT。"
  (help-out-title out (format nil "帮助：钩子 ~a" (base:hook-name hook)))
  (help-out-field out "钩子" (base:hook-name hook))
  (when (base:hook-signature hook)
    (help-out-field out "签名" (format nil "~s" (base:hook-signature hook))))
  (when (base:hook-documentation hook)
    (help-out-line out "")
    (help-out-doc out (base:hook-documentation hook) "（没有文档）"))
  (let ((functions (base:hook-functions hook)))
    (help-out-line out "")
    (help-out-line out "handlers：")
    (if (null functions)
        (help-out-line out "  （没有）")
        (dolist (function functions)
          (help-out-format out "  ~s~%" function))))
  hook)

(defun help-render-topic (topic)
  "按 TOPIC 造一个 HELP-OUTPUT。"
  (let ((out (make-help-output)))
    (help-out-line out "帮助 · q / ESC 退出 · l/r 后退/前进 · RET 跟随链接 · TAB/S-TAB 链接 · C-h ? 全部帮助")
    (help-out-line out "")
    (case (first topic)
      (:help
       (help-render-help-for-help out))
      (:function
       (let ((symbol (second topic)))
         (if (and symbol (fboundp symbol))
             (help-out-function-summary out symbol)
             (help-out-missing out "函数" symbol))))
      (:variable
       (let ((symbol (second topic)))
         (if (and symbol
                  (or (boundp symbol) (documentation symbol 'variable)))
             (help-out-variable-summary out symbol)
             (help-out-missing out "变量" symbol))))
      (:symbol
       (let ((symbol (second topic)))
         (if symbol
             (help-out-symbol-summary out symbol)
             (help-out-missing out "符号" symbol))))
      (:mode
       (let ((mode (second topic))
             (buffer (third topic)))
         (if mode
             (help-out-mode-topic out mode buffer)
             (help-out-missing out "模式" mode))))
      (:hook
       (let ((hook (second topic)))
         (if hook
             (help-out-hook-summary out hook)
             (help-out-missing out "钩子" hook))))
      (:bindings
       (let ((table (second topic))
             (label (third topic)))
         (help-render-bindings out table label)))
      (:key
       (help-render-key out (second topic) (third topic)))
      (:apropos
       (help-render-apropos out (second topic) (third topic)))
      (:where-is
       (help-render-where-is out (second topic)))
      (:lossage
       (help-render-lossage out))
      (:error-inbox
       (help-render-error-inbox out))
      (:resources
       (help-render-resources out))
      (:xref
       (let ((symbol (second topic)))
         (if symbol
             (help-out-xref out symbol)
             (help-out-missing out "符号" symbol))))
      (otherwise
       (help-out-title out "帮助")
       (help-out-field out "未知主题" (help-prin1 topic))))
    out))

(defun help-render-error-inbox (out)
  "B9/T4：吞掉的错误历史 + 用户可见错误（第一行中文摘要）。"
  (help-out-title out "错误收件箱")
  (let ((entries (eikonal.conditions:error-inbox))
        (limit eikonal.conditions:*error-inbox-limit*))
    (if (null entries)
        (help-out-line out "没有记录到被吞掉的错误。")
        (progn
          (help-out-field out "条数" (format nil "~d（上限 ~d）"
                                            (length entries) limit))
          (help-out-line out "重复站点只抓第一次的 backtrace；EIKONAL_NOTED_ERRORS=all 可让每站点每次都写 stderr，M-x eikonal.editor.platform:reset-noted-errors 清去重表。")
          (dolist (entry entries)
            (help-out-line out "")
            (help-out-title out (getf entry :context))
            (help-out-field out "类型" (getf entry :class))
            (help-out-field out "消息" (getf entry :message))
            (let ((backtrace (getf entry :backtrace)))
              (if backtrace
                  (dolist (line (uiop:split-string backtrace
                                                   :separator '(#\Newline)))
                    (help-out-line out line))
                  (help-out-line out "（重复站点：沿用第一次的现场，本次不重抓 backtrace）"))))))
    ;; T4: the user-facing side of the same inbox.  The first line is the
    ;; catalog summary; the detail and single action follow it.
    (let ((user-errors (eikonal.base:user-error-inbox)))
      (help-out-line out "")
      (help-out-title out "用户可见错误")
      (if (null user-errors)
          (help-out-line out "没有用户可见错误。")
          (dolist (error user-errors)
            (help-out-line out "")
            (help-out-field out "摘要" (eikonal.base:user-error-summary error))
            (help-out-field out "详情" (eikonal.base:user-error-detail error))
            (help-out-field out "动作" (or (eikonal.base:user-error-action error)
                                           "（无）"))
            (help-out-field out "id" (format nil "~a"
                                             (eikonal.base:user-error-id error)))
            (help-out-field out "分类" (format nil "~a"
                                               (eikonal.base:user-error-category error)))
            (help-out-field out "时间" (format nil "~a"
                                               (eikonal.base:user-error-time error))))))
    out))

(define-user-command (copy-error-inbox :name "Copy error inbox"
                                        :command-table global-table
                                        :safety :read
                                        :approval :never
                                        :undo-group nil
                                        :agent-callable :no)
    ()
  "Copy the current error inbox (noted errors + user-visible errors) to the kill ring.

The text is the same shape the help topic renders, so a bug report can paste it
as-is.  It does not clear the inbox; M-x eikonal.editor.platform:reset-noted-errors and the user-error
contract keep their own lifetimes."
  (let* ((noted (eikonal.conditions:error-inbox))
         (user (eikonal.base:user-error-inbox))
         (text (with-output-to-string (out)
                 (format out "error inbox: noted=~d user=~d~%"
                         (length noted) (length user))
                 (dolist (entry noted)
                   (format out "~%noted  ~a~%  ~a~%  ~a~%"
                           (getf entry :context)
                           (getf entry :class)
                           (getf entry :message)))
                 (dolist (error user)
                   (format out "~%user   ~a~%  ~a~%  ~a~%  动作：~a~%"
                           (eikonal.base:user-error-id error)
                           (eikonal.base:user-error-summary error)
                           (eikonal.base:user-error-detail error)
                           (or (eikonal.base:user-error-action error) "（无）"))))))
    (base:kill-ring-push text :origin "error inbox")
    (display-message "已复制 ~d 条 noted + ~d 条 user error 到 kill ring"
                     (length noted) (length user))))

(defun user-error-report-text (error)
  "Copyable one-error debug report: id, summary, detail, action, category, time."
  (format nil "id: ~a~%summary: ~a~%detail: ~a~%action: ~a~%category: ~a~%time: ~a~%"
          (eikonal.base:user-error-id error)
          (eikonal.base:user-error-summary error)
          (eikonal.base:user-error-detail error)
          (or (eikonal.base:user-error-action error) "")
          (eikonal.base:user-error-category error)
          (eikonal.base:user-error-time error)))

(define-user-command (copy-user-error :name "Copy one user error"
                                       :command-table global-table
                                       :safety :read
                                       :approval :never
                                       :undo-group nil
                                       :agent-callable :no)
    ((index integer :prompt "第几条用户错误（0 = 最新）"))
  "Copy one user-visible error (id/summary/detail/action/category) to the kill ring."
  (let ((errors (eikonal.base:user-error-inbox)))
    (cond
      ((null errors)
       (display-message "错误收件箱是空的。"))
      ((or (minusp index) (>= index (length errors)))
       (display-message "没有第 ~d 条用户错误（共 ~d 条）。" index (length errors)))
      (t
       (let ((text (user-error-report-text (nth index errors))))
         (base:kill-ring-push text :origin "user error")
         (display-message "已复制用户错误 ~d（~d 字符）。" index (length text)))))))

(define-user-command (user-error-drill :name "User error drill"
                                        :command-table global-table
                                        :safety :read
                                        :approval :never
                                        :undo-group nil
                                        :agent-callable :no)
    ()
  "Seed the six known user-error faces and open the inbox (T4 drill).

This is the manual acceptance path: each row has the Chinese summary, raw
detail, one action and the S1 category; M-x copy-error-inbox copies the table.
It does not trigger the underlying failures, so a real save/theme/package/image
failure is still the stronger drill."
  (dolist (id '(:chat/save :autosave :package/load :theme/load :eval :image/load))
    (eikonal.base:present-user-error
     id :detail (format nil "T4 drill seed for ~a" id) :show nil))
  (help-show-topic '(:error-inbox)))

(defun help-out-missing (out kind thing)
  "写一个「没有这个 KIND」的失败页。"
  (help-out-title out "帮助")
  (help-out-field out kind (format nil "~a" thing))
  (help-out-error out "没有找到。")
  (help-out-line out "补全表是按名字来的；包限定的名字也可以敲（例如 `clim:draw-line*`）。")
  out)

(defun help-render-help-for-help (out)
  "C-h ? / C-h C-h 的总览页。"
  (help-out-title out "帮助总览（仿 Emacs 的 C-h）")
  (help-out-line out "这些键在编辑区、聊天输入框和帮助缓冲区里都有效：")
  (help-out-line out "")
  (flet ((row (key label target description &key (link t))
           (help-out-text out "  ")
           (help-out-text out key)
           (help-out-text out (make-string (max 1 (- 18 (length key)))
                                           :initial-element #\Space))
           ;; 当前页不挂成链接：点了不会换页，用户会以为链接坏了。
           (if link
               (help-out-link out label target)
               (help-out-text out label))
           (help-out-format out "  ~a~%" description)))
    (row "C-h C-h" "帮助总览" '(:help) "就是这一页" :link nil)
    (row "C-h ?" "帮助总览" '(:help) "同上" :link nil)
    (row "C-h f" "describe-function" '(:function describe-function) "描述一个函数或命令")
    (row "C-h v" "describe-variable" '(:function describe-variable) "描述一个变量")
    (row "C-h o" "describe-symbol" '(:function eikonal.editor.platform:lisp-describe-symbol) "符号能说的全说")
    (row "C-h k" "describe-key" '(:function describe-key) "描述一个按键绑定")
    (row "C-h c" "describe-key-briefly" '(:function describe-key-briefly) "只在迷你缓冲报一条按键")
    (row "C-h w" "where-is" '(:function where-is) "一条命令绑在哪些键上")
    (row "C-h b" "describe-bindings" '(:function describe-bindings) "当前缓冲区的全部按键")
    (row "C-h m" "describe-mode" '(:function describe-mode) "当前缓冲区的模式")
    (row "C-h a" "apropos-command" '(:function apropos-command) "按正则/子串找命令")
    (row "C-h l" "view-lossage" '(:function view-lossage) "最近的按键")
    (row "M-." "xref-find-definition" '(:function xref-find-definition) "跳到符号定义")
    (row "M-?" "xref-find-references" '(:function xref-find-references) "列出符号在源码里的引用")
    (row "M-," "xref-pop" '(:function xref-pop) "回到上次跳转前的位置"))
  (help-out-line out "")
  (help-out-line out "帮助缓冲区里：")
  (help-out-line out "")
  (flet ((row (key description)
           (help-out-text out "  ")
           (help-out-text out key)
           (help-out-text out (make-string (max 1 (- 18 (length key)))
                                           :initial-element #\Space))
           (help-out-line out description)))
    (row "RET" "跟随光标下的链接")
    (row "TAB / S-TAB" "下一个 / 上一个链接")
    (row "l / r" "后退 / 前进（Emacs help-mode 的 help-go-back/forward）")
    (row "s" "打开当前主题的源码")
    (row "q" "关掉这块帮助")
    (row "ESC" "关掉这块帮助（同 q）"))
  (help-out-line out "")
  (help-out-field out "M-x" "所有命令都能用 `M-x 名字` 执行；C-h f 也会列出命令的显示名")
  out)

(defun help-render-bindings (out table label)
  "C-h b：一张命令表里的全部按键。"
  (let ((bindings (help-table-bindings table)))
    (help-out-title out (format nil "按键绑定~@[：~a~]" label))
    (help-out-field out "命令表" (or (with-noted-errors ()
                                      (eikonal.clim:command-table-name table))
                                    table))
    (help-out-field out "绑定数" (length bindings))
    (help-out-line out "")
    (help-out-line out "按键                         命令")
    (help-out-line out "---------------------------- ------------------------------")
    (let ((max-key-width 28))
      (dolist (binding bindings)
        (let* ((key (help-sequence-string (help-binding-sequence binding)))
               (command (help-binding-command binding)))
          (help-out-text out "  ")
          (help-out-text out key)
          (help-out-text out (make-string
                              (max 1 (- max-key-width (length key)))
                              :initial-element #\Space))
          (cond (command
                 (help-out-link out (help-command-user-name command)
                                (list :function command)))
                (t
                 (help-out-format out "（~a）"
                                  (with-noted-errors ()
                                    (eikonal.clim:command-menu-item-type
                                     (help-binding-item binding))))))
          (help-out-line out))))
    (help-out-line out "")
    (help-out-line out "提示：在帮助缓冲区里按 s 打开当前主题的源码。")))

(defun help-find-binding-for (table sequence)
  "在 TABLE 里找 SEQUENCE 对应的那条绑定；没有给 NIL。"
  (help-find-binding sequence (help-table-bindings table)))

(defun help-render-key (out table sequence)
  "C-h k：一条按键序列绑定到什么。"
  (let ((binding (and table (help-find-binding-for table sequence))))
    (help-out-title out (format nil "按键：~a"
                                (help-sequence-string sequence)))
    (if binding
        (let ((command (help-binding-command binding)))
          (cond ((and command (fboundp command))
                 (let ((user-name (help-command-user-name command)))
                   (help-out-field out "命令" user-name)
                   (help-out-text out "  ")
                   (help-out-link out user-name
                                  (list :function command)))
                 (help-out-line out "  （查看完整文档）")
                 (help-out-line out "")
                 (help-out-doc out (documentation command 'function)))
                (t
                 (help-out-field out "绑定到"
                                 (format nil "~a（~a）"
                                         (with-noted-errors ()
                                           (eikonal.clim:command-menu-item-value
                                            (help-binding-item binding)))
                                         (with-noted-errors ()
                                           (eikonal.clim:command-menu-item-type
                                            (help-binding-item binding))))))))
        (help-out-field out "绑定" "没有命令。它可能不是一个前缀键，或者根本没人绑。"))
    (help-out-line out "")
    (help-out-line out "用 C-h b 看当前缓冲区的完整按键表。")
    out))

(defun help-render-lossage (out)
  "C-h l：最近的按键。"
  (help-out-title out "最近的按键")
  (if *help-lossage*
      (progn
        (help-out-field out "条数" (length *help-lossage*))
        (help-out-line out "")
        (loop for sequence in (reverse *help-lossage*)
              for count from 1
              do (help-out-format out "  ~3d  ~a~%" count
                                  (help-sequence-string sequence))))
      (help-out-line out "还没有记录到按键。"))
  (help-out-line out "")
  (help-out-line out "只记命令循环收到的键；迷你缓冲里输入的正文不在内。")
  out)
