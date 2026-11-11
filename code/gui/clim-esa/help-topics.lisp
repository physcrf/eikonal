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
                               (with-noted-errors ("help-out-class-summary:57")
                                 (sb-mop:class-direct-superclasses class))))
      (let ((slots (with-noted-errors ("help-out-class-summary:59") (sb-mop:class-direct-slots class))))
        (when slots
          (help-out-format out "  直接槽：~{~a~^、~}~%"
                           (mapcar (lambda (slot)
                                     (sb-mop:slot-definition-name slot))
                                   slots))))
      (help-out-source out symbol :kind :class)
      (help-out-line out "")
      (let ((doc (or (with-noted-errors ("help-out-class-summary:67") (documentation class t))
                     (with-noted-errors ("help-out-class-summary:68") (documentation symbol 'type)))))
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
        (let ((path (eikonal.base:source-location-string source)))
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
              (with-noted-errors ("help-out-mode-summary:121")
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
                               (with-noted-errors ("help-out-mode-summary:144") (utils:name buffer))))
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

  数据是 HELP-XREF-REFERENCES（已加载系统的源文件 + 九个同级包），不建索引；
  跳转仍是 HELP-OPEN-SOURCE，与 M-. 同一条路。"
  (let ((hits (help-xref-references symbol :include-packages t)))
    (help-out-title out (format nil "xref：~a" (help-symbol-string symbol)))
    (help-out-field out "引用" (format nil "~d 处" (length hits)))
    (help-out-line out "（已加载系统 + 九个包源码；RET 跳转，q/ESC 退出）")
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
      (:xref
       (let ((symbol (second topic)))
         (if symbol
             (help-out-xref out symbol)
             (help-out-missing out "符号" symbol))))
      (otherwise
       (help-out-title out "帮助")
       (help-out-field out "未知主题" (help-prin1 topic))))
    out))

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
    (row "C-h o" "describe-symbol" '(:function describe-symbol) "符号能说的全说")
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
    (help-out-field out "命令表" (or (with-noted-errors ("help-render-bindings:327")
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
                                  (with-noted-errors ("help-render-bindings:348")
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
                                         (with-noted-errors ("help-render-key:378")
                                           (eikonal.clim:command-menu-item-value
                                            (help-binding-item binding)))
                                         (with-noted-errors ("help-render-key:381")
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

;;; ---------------------------------------------------------------------------
;;; Apropos
;;; ---------------------------------------------------------------------------

(defun help-pattern-match-p (pattern text)
  "按 Emacs 的习惯做大小写不敏感的正则匹配；正则写坏了就退回字面子串。"
  (cond ((or (null text) (zerop (length pattern))) t)
        (t (handler-case
               (not (null (cl-ppcre:scan
                           (cl-ppcre:create-scanner pattern
                                                    :case-insensitive-mode t)
                           text)))
             (error ()
               (not (null (search (string-downcase pattern)
                                  (string-downcase text)))))))))

(defun help-doc-first-line (symbol &optional (kind 'function))
  "SYMBOL 的文档第一行；没有给 NIL。"
  (let ((doc (with-noted-errors ("help-doc-first-line:423") (documentation symbol kind))))
    (when doc
      (let ((first (first (help-split-lines doc))))
        (and first (plusp (length (string-trim '(#\Space #\Tab) first)))
             first)))))

(defun help-apropos-match-p (pattern symbol &key (scope :commands))
  "SYMBOL 是否匹配 PATTERN；SCOPE 决定查名字/显示名/哪种文档。"
  (or (help-pattern-match-p pattern (symbol-name symbol))
      (let ((user-name (with-noted-errors ("help-apropos-match-p:432") (help-command-user-name symbol))))
        (and user-name (help-pattern-match-p pattern user-name)))
      (case scope
        (:commands
         (help-pattern-match-p pattern
                               (or (documentation symbol 'function) "")))
        (:variables
         (help-pattern-match-p pattern
                               (or (documentation symbol 'variable) "")))
        (otherwise
         (or (help-pattern-match-p pattern
                                   (or (documentation symbol 'function) ""))
             (help-pattern-match-p pattern
                                   (or (documentation symbol 'variable) "")))))))

(defun help-apropos-candidates (&key (scope :commands))
  "APROPOS 的候选符号。"
  (case scope
    (:commands (help-all-commands))
    (:variables
     (loop for package in (help-packages)
           append (loop for symbol being the symbols of package
                        when (and (eq (symbol-package symbol) package)
                                  (boundp symbol))
                          collect symbol)))
    (otherwise
     (loop for package in (help-packages)
           append (loop for symbol being the symbols of package
                        when (and (eq (symbol-package symbol) package)
                                  (or (fboundp symbol)
                                      (boundp symbol)
                                      (find-class symbol nil)
                                      (base:find-mode symbol)))
                          collect symbol)))))

(defun help-symbol-kind-string (symbol)
  "符号在帮助语言里的类型名。"
  (cond ((help-command-symbol-p symbol) "command")
        ((fboundp symbol) "function")
        ((find-class symbol nil) "class")
        ((base:find-mode symbol) "mode")
        ((or (boundp symbol) (documentation symbol 'variable)) "variable")
        (t "symbol")))

(defun help-out-apropos-result (out symbol scope)
  "写一条 apropos 结果：可点的名字 + 类型 + 文档第一行。"
  (help-out-text out "  ")
  (help-out-link out (if (help-command-symbol-p symbol)
                         (help-command-user-name symbol)
                         (help-symbol-string symbol))
                 (if (help-command-symbol-p symbol)
                     (list :function symbol)
                     (list :symbol symbol)))
  (help-out-text out "  ")
  (help-out-text out (help-symbol-kind-string symbol))
  (help-out-text out "  ")
  (help-out-text out (or (help-doc-first-line
                          symbol
                          (cond ((eq scope :variables) 'variable)
                                ((fboundp symbol) 'function)
                                ((boundp symbol) 'variable)
                                (t 'function)))
                         ""))
  (help-out-line out)
  out)

(defun help-render-apropos (out pattern scope)
  "C-h a / M-x apropos 的结果页。"
  (let ((candidates (help-apropos-candidates :scope scope))
        (matches '()))
    (dolist (symbol candidates)
      (when (help-apropos-match-p pattern symbol :scope scope)
        (push symbol matches)))
    (setf matches (sort (remove-duplicates matches :test #'eq)
                        #'string-lessp :key #'symbol-name))
    (help-out-title out (format nil "Apropos：~a（~a）" pattern
                                (case scope
                                  (:commands "命令")
                                  (:variables "变量")
                                  (otherwise "所有符号"))))
    (if matches
        (progn
          (help-out-field out "匹配数" (length matches))
          (help-out-line out "")
          (dolist (symbol matches)
            (help-out-apropos-result out symbol scope)))
        (help-out-line out "没有匹配。"))
    (help-out-line out "")
    (help-out-line out "匹配的是符号名、命令显示名和文档；正则语法与 Emacs 的 apropos 一样。")
    out))
