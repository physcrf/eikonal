;;; 帮助的交互命令：读按键序列、C-h 一族命令、apropos/describe 命令与帮助模式键。
;;;
;;; 从 HELP.LISP 的 `;;; 读一个按键序列` 分节拆出；前面的帮助缓冲区、主题渲染、
;;; 链接/历史都在 HELP.LISP 里，本文件加载在它之后。除帮助命令本身外没有外部调用者。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 读一个按键序列
;;; ---------------------------------------------------------------------------

(defun help-abort-gesture-p (gesture)
  "C-g / Escape：取消这次按键读取。"
  (or (and (characterp gesture)
           (or (char= gesture #\Escape)
               (char= gesture #\Bell)))
      (and (typep gesture 'eikonal.clim:keyboard-event)
           (let ((char (eikonal.clim:keyboard-event-character gesture))
                 (name (eikonal.clim:keyboard-event-key-name gesture))
                 (modifiers (ignore-errors
                              (eikonal.clim:event-modifier-state gesture))))
             (or (eq name :escape)
                 (and (characterp char) (char= char #\Escape))
                 (and (characterp char)
                      (char-equal char #\g)
                      modifiers
                      (logtest modifiers
                               (eikonal.clim:make-modifier-state :control))))))))

(defun help-keyboard-gesture-p (gesture)
  "是不是键盘手势（帮助的按键读取要忽略鼠标事件）。"
  (or (typep gesture 'eikonal.clim:keyboard-event)
      (characterp gesture)
      (symbolp gesture)))

(defun help-read-key-sequence (&key (prompt "按键："))
  "在当前窗格上读一串按键，返回 (VALUES 序列 绑定 表)。

读到命令绑定就返回；读到不可能是任何绑定的前缀就返回 NIL 绑定；C-g / Esc 取消。"
  (let* ((frame eikonal.clim:*application-frame*)
         (table (or (ignore-errors (frame:find-applicable-command-table frame))
                    (ignore-errors (effective-command-table (current-buffer)))
                    (ignore-errors (eikonal.clim:find-command-table
                                    'global-table :errorp nil))))
         (bindings (and table (help-table-bindings table)))
         (pane (or (ignore-errors (frame:present-window frame))
                   (ignore-errors (eikonal.clim:frame-standard-input frame))))
         (sequence '()))
    (loop
      (mini:display-message "~a~:[~;（C-g 取消）~]~a"
                            prompt t
                            (help-sequence-string (reverse sequence)))
      (let ((gesture (eikonal.clim:read-gesture :stream pane)))
        (cond
          ((help-abort-gesture-p gesture)
           (mini:display-message "取消。")
           (return (values nil nil table)))
          ((not (help-keyboard-gesture-p gesture))
           nil)
          (t
           (let ((spec (help-gesture-spec gesture)))
             (when spec
               (push spec sequence))
             (let* ((read-so-far (reverse sequence))
                    (exact (and bindings (help-find-binding read-so-far bindings)))
                    (prefixp (and bindings
                                  (some (lambda (binding)
                                          (help-sequence-prefix-p
                                           read-so-far
                                           (help-binding-sequence binding)))
                                        bindings))))
               (cond (exact
                      (mini:display-message "")
                      (return (values read-so-far exact table)))
                     (prefixp
                      nil)
                     (t
                      (mini:display-message "~a 没有绑定。"
                                            (help-sequence-string read-so-far))
                      (return (values read-so-far nil table))))))))))))

(defun help-read-key-for-command (&key (prompt "按键："))
  "读一串键，返回 (VALUES 序列 绑定 表)；取消时序列是 NIL。"
  (help-read-key-sequence :prompt prompt))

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

(define-user-command (describe-function :name "Describe function"
                 :command-table global-table) ()
  "用户入口：描述一个函数或命令（C-h f）。"
  (com-describe-function))

(defun help-out-missing-note (name kind)
  "找不到时给一句迷你缓冲提示，而不是把帮助缓冲区切成空白。"
  (eikonal.clim:beep)
  (mini:display-message "没有找到这个~a：~a" kind name)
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
                   (mini:display-message
                    "~a 绑定到 ~a"
                    (help-sequence-string sequence)
                    (help-command-user-name command))
                   (mini:display-message "~a 绑定到一个非命令项。"
                                         (help-sequence-string sequence)))))
            (t
             (mini:display-message "~a 没有绑定。"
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
                             (or (ignore-errors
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
    (let* ((buffer (or (current-buffer) (frame:current-buffer)))
           (table (and buffer (effective-command-table buffer))))
      (if table
          (help-show-topic (list :bindings table
                                 (and buffer (ignore-errors
                                               (utils:name buffer)))))
          (mini:display-message "没有当前缓冲区。")))))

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
(define-user-command (help-for-help :name "Help for help" :command-table global-table) ()
  "用户入口：帮助总览（C-h ? / C-h C-h）。"
  (com-help-for-help))

(define-user-command (describe-variable :name "Describe variable" :command-table global-table) ()
  "用户入口：描述一个变量（C-h v）。"
  (com-describe-variable))

(define-user-command (describe-symbol :name "Describe symbol" :command-table global-table) ()
  "用户入口：描述一个符号（C-h o）。"
  (com-describe-symbol))

(define-user-command (describe-key :name "Describe key" :command-table global-table) ()
  "用户入口：描述一个按键绑定（C-h k）。"
  (com-describe-key))

(define-user-command (describe-key-briefly :name "Describe key briefly" :command-table global-table) ()
  "用户入口：只在迷你缓冲报告按键绑定（C-h c）。"
  (com-describe-key-briefly))

(define-user-command (where-is :name "Where is command" :command-table global-table) ()
  "用户入口：查一条命令绑在哪些键上（C-h w）。"
  (com-where-is))

(define-user-command (describe-bindings :name "Describe bindings" :command-table global-table) ()
  "用户入口：列出当前缓冲区的按键（C-h b）。"
  (com-describe-bindings))

(define-user-command (view-lossage :name "View lossage" :command-table global-table) ()
  "用户入口：查看最近的按键（C-h l）。"
  (com-view-lossage))

(define-user-command (apropos-command :name "Apropos commands" :command-table global-table) ()
  "用户入口：按正则/子串找命令（C-h a）。"
  (com-apropos-command))

(define-user-command (apropos-symbols :name "Apropos" :command-table global-table) ()
  "用户入口：按正则/子串找所有符号。"
  (com-apropos))

;;; ---------------------------------------------------------------------------
;;; 帮助缓冲区自己的按键：跟随、前后、链接、源码、退出
;;; ---------------------------------------------------------------------------

(defun help-link-at-position (buffer line column)
  "BUFFER 里 (LINE, COLUMN) 处的链接；不在任何链接上给 NIL。"
  (loop for span in (help-link-spans buffer)
        when (and (or (> line (help-span-start-line span))
                      (and (= line (help-span-start-line span))
                           (>= column (help-span-start-column span))))
                  (or (< line (help-span-end-line span))
                      (and (= line (help-span-end-line span))
                           (< column (help-span-end-column span)))))
          return span))

(defun help-link-at-point (&optional (buffer (current-buffer)))
  "当前光标下的链接；没有给 NIL。"
  (when (typep buffer 'help-buffer)
    (let ((point (ignore-errors (edit:point buffer))))
      (when point
        (let ((span (help-link-at-position
                     buffer
                     (eikonal.cluffer:line-number point)
                     (eikonal.cluffer:cursor-position point))))
          (and span (help-span-link span)))))))

(defun help-follow (link)
  "跟随一个 HELP-LINK。返回被打开的目标（或 NIL）。"
  (let ((target (and link (help-link-target link))))
    (when target
      (case (first target)
        (:source
         (destructuring-bind (path offset line) (rest target)
           (declare (ignore offset))
           (help-open-source path line)))
        (otherwise
         (help-show-topic target))))
    target))

(defun help-open-source (path &optional line)
  "在编辑区打开 PATH，光标落在 LINE（1 起）；返回缓冲区或 NIL。"
  (when path
    (let ((object (ignore-errors (open-path (namestring path)))))
      (when object
        (let ((buffer (find-buffer-for-object object)))
          (when (and buffer line (plusp line))
            (ignore-errors
              (edit:move-cursor-to-line (edit:point buffer) (1- line) 0))
            (show-buffer buffer))
          (when line
            (mini:display-message "~a:~a" (file-namestring path) line))
          buffer)))))

(defun help-goto-position (line column)
  "把帮助缓冲区的光标挪到 (LINE, COLUMN) 并重画。"
  (let ((buffer (current-buffer)))
    (when (typep buffer 'help-buffer)
      (let ((point (edit:point buffer)))
        (edit:move-cursor-to-line point line column)
        (refresh-current-pane)
        t))))

(defun help-position< (line-a column-a line-b column-b)
  (or (< line-a line-b)
      (and (= line-a line-b) (< column-a column-b))))

(define-command (com-help-follow-link :name "Follow help link"
                 :command-table help-table) ()
  "RET：跟随光标下的帮助链接。"
  (with-help-errors (:label "跟随链接失败")
    (let ((link (help-link-at-point)))
      (if link
          (help-follow link)
          (mini:display-message "光标处没有链接。")))))

(define-internal-command (com-help-follow-link-at :name "Follow help link (mouse)"
                 :command-table global-table)
    ((link 'help-link :prompt "link"))
  "鼠标点帮助链接时走这条命令。"
  (with-help-errors (:label "跟随链接失败")
    (help-follow link)))

(define-user-command (help-follow-link-at :name "Follow help link (mouse)"
                 :command-table global-table)
    ((link 'help-link :prompt "link"))
  "用户入口：跟随帮助链接（鼠标 presentation）。"
  (com-help-follow-link-at link))

(eikonal.clim:define-presentation-to-command-translator
    help-link->help-follow-link-at
    (help-link help-follow-link-at global-table
     :gesture :select :priority 1)
    (object)
  (list object))

(define-command (com-help-next-link :name "Next help link"
                 :command-table help-table) ()
  "TAB：把光标挪到下一个帮助链接；到末尾绕回第一个。"
  (with-help-errors (:label "移动链接失败")
    (let* ((buffer (current-buffer))
           (spans (and (typep buffer 'help-buffer) (help-link-spans buffer)))
           (point (and buffer (edit:point buffer))))
      (cond ((null spans)
             (mini:display-message "这块帮助没有链接。"))
            (t
             (let* ((line (eikonal.cluffer:line-number point))
                    (column (eikonal.cluffer:cursor-position point))
                    (next (or (find-if (lambda (span)
                                         (help-position<
                                          line column
                                          (help-span-start-line span)
                                          (help-span-start-column span)))
                                       spans)
                              (first spans))))
               (help-goto-position (help-span-start-line next)
                                   (help-span-start-column next))))))))

(define-command (com-help-previous-link :name "Previous help link"
                 :command-table help-table) ()
  "S-TAB：把光标挪到上一个帮助链接；到开头绕回最后一个。"
  (with-help-errors (:label "移动链接失败")
    (let* ((buffer (current-buffer))
           (spans (and (typep buffer 'help-buffer) (help-link-spans buffer)))
           (point (and buffer (edit:point buffer))))
      (cond ((null spans)
             (mini:display-message "这块帮助没有链接。"))
            (t
             (let* ((line (eikonal.cluffer:line-number point))
                    (column (eikonal.cluffer:cursor-position point))
                    (previous (or (car (last (remove-if-not
                                              (lambda (span)
                                                (help-position<
                                                 (help-span-start-line span)
                                                 (help-span-start-column span)
                                                 line column))
                                              spans)))
                                  (car (last spans)))))
               (help-goto-position (help-span-start-line previous)
                                   (help-span-start-column previous))))))))

(defun help-history-back (buffer)
  "Pop BUFFER's help back stack, answer T when a topic was shown."
  (let ((back (help-back-stack buffer)))
    (when back
      (let ((topic (first back)))
        (setf (help-back-stack buffer) (rest back))
        (when (help-current-topic buffer)
          (push (help-current-topic buffer) (help-forward-stack buffer)))
        (setf (help-current-topic buffer) topic)
        (help-render-output buffer (help-render-topic topic))
        (help-present-buffer buffer)
        t))))

(defun help-history-forward (buffer)
  (let ((forward (help-forward-stack buffer)))
    (when forward
      (let ((topic (first forward)))
        (setf (help-forward-stack buffer) (rest forward))
        (when (help-current-topic buffer)
          (push (help-current-topic buffer) (help-back-stack buffer)))
        (setf (help-current-topic buffer) topic)
        (help-render-output buffer (help-render-topic topic))
        (help-present-buffer buffer)
        t))))

(define-command (com-help-back :name "Help go back"
                 :command-table help-table) ()
  "l：回到上一个帮助主题。"
  (with-help-errors (:label "帮助后退失败")
    (let ((buffer (current-buffer)))
      (if (not (typep buffer 'help-buffer))
          (mini:display-message "当前不是帮助缓冲区。")
          (unless (help-history-back buffer)
            (mini:display-message "没有更早的帮助主题。"))))))

(define-command (com-help-forward :name "Help go forward"
                 :command-table help-table) ()
  "r：前进到下一个帮助主题。"
  (with-help-errors (:label "帮助前进失败")
    (let ((buffer (current-buffer)))
      (if (not (typep buffer 'help-buffer))
          (mini:display-message "当前不是帮助缓冲区。")
          (unless (help-history-forward buffer)
            (mini:display-message "没有更晚的帮助主题。"))))))

(define-command (com-help-view-source :name "View help source"
                 :command-table help-table) ()
  "s：打开当前帮助主题的源码。"
  (with-help-errors (:label "打开源码失败")
    (let* ((buffer (current-buffer))
           (topic (and (typep buffer 'help-buffer) (help-current-topic buffer))))
      (cond
        ((null topic)
         (mini:display-message "这块帮助没有主题。"))
        ((eq (first topic) :function)
         (multiple-value-bind (path offset line)
             (help-symbol-source-info (second topic) :kind :function)
           (declare (ignore offset))
           (if path
               (help-open-source path line)
               (mini:display-message "这条命令没有源码位置。"))))
        ((eq (first topic) :variable)
         (multiple-value-bind (path offset line)
             (help-symbol-source-info (second topic) :kind :variable)
           (declare (ignore offset))
           (if path
               (help-open-source path line)
               (mini:display-message "这个变量没有源码位置。"))))
        ((member (first topic) '(:symbol :where-is) :test #'eq)
         (multiple-value-bind (path offset line)
             (help-symbol-source-info (second topic))
           (declare (ignore offset))
           (if path
               (help-open-source path line)
               (mini:display-message "当前主题没有源码位置。"))))
        ((eq (first topic) :key)
         (let* ((table (second topic))
                (sequence (third topic))
                (binding (help-find-binding-for table sequence))
                (command (and binding (help-binding-command binding))))
           (if command
               (multiple-value-bind (path offset line)
                   (help-symbol-source-info command :kind :function)
                 (declare (ignore offset))
                 (if path
                     (help-open-source path line)
                     (mini:display-message "这条按键没有源码位置。")))
               (mini:display-message "这条按键背后没有命令。"))))
        ((eq (first topic) :mode)
         (let* ((mode (second topic))
                (class (class-of mode)))
           (multiple-value-bind (path offset line)
               (help-source-info class)
             (declare (ignore offset))
             (if path
                 (help-open-source path line)
                 (mini:display-message "这个模式没有源码位置。")))))
        (t (mini:display-message "当前主题没有源码。"))))))

(define-command (com-help-quit :name "Quit help"
                 :command-table help-table) ()
  "q：关掉帮助缓冲区；不是最后一块标签时才关。"
  (with-help-errors (:label "关闭帮助失败")
    ;; 用 FIND-HELP-BUFFER，不要 CURRENT-BUFFER：帮助页占满窗口后 FRAME:CURRENT-WINDOW
    ;; 可能指到另一块 view，CURRENT-BUFFER 会拿到 *scratch*，q 就关错缓冲区、也找不到
    ;; 布局恢复状态（用户报过「q 之后聊天列没回来」）。
    (let* ((frame eikonal.clim:*application-frame*)
           (layout-buffer
             (loop for candidate being the hash-keys of *help-layout-states*
                   when (typep candidate 'help-buffer)
                     return candidate))
           (editor (editor-window frame))
           (buffer (or layout-buffer
                       (and editor (buffer-of-pane editor))
                       (find-help-buffer frame)
                       (current-buffer))))
      (if (typep buffer 'help-buffer)
          (let ((state (gethash buffer *help-layout-states*)))
            (if state
                (progn
                  (setf *pending-help-quit* (cons frame buffer))
                  (schedule-help-layout-watch frame))
                (close-buffer buffer)))
          (mini:display-message "当前不是帮助缓冲区。")))))

;;; ---------------------------------------------------------------------------
;;; 按键记录（C-h l）
;;; ---------------------------------------------------------------------------

(defun help-log-gesture (gesture)
  "把 GESTURE 记进 lossage；非键盘事件忽略。"
  (when (help-keyboard-gesture-p gesture)
    (let ((spec (help-gesture-spec gesture)))
      (when spec
        (push spec *help-lossage*)
        (when (> (length *help-lossage*) *help-lossage-limit*)
          (setf *help-lossage*
                (subseq *help-lossage* 0 *help-lossage-limit*))))))
  gesture)

(defmethod cmd:process-gesture :before ((processor cmd:command-processor) gesture)
  "命令循环每收到一个键就记一笔（帮助的 view-lossage）。"
  (declare (ignore processor))
  (help-log-gesture gesture))

;;; ---------------------------------------------------------------------------
;;; 按键
;;; ---------------------------------------------------------------------------
;;;
;;; C-h 是 Emacs 的老前缀。`TBL:SET-KEY` 对多手势序列会自动建子表，所以这里直接写
;;; `C-h f` 这样的两段，不用另手造一张 help 前缀表。

(tbl:set-key 'help-for-help 'global-table '((#\h :control) (#\h :control)))
(tbl:set-key 'help-for-help 'global-table '((#\h :control) (#\?)))
(tbl:set-key 'describe-function 'global-table '((#\h :control) (#\f)))
(tbl:set-key 'describe-variable 'global-table '((#\h :control) (#\v)))
(tbl:set-key 'describe-symbol 'global-table '((#\h :control) (#\o)))
(tbl:set-key 'describe-key 'global-table '((#\h :control) (#\k)))
(tbl:set-key 'describe-key-briefly 'global-table '((#\h :control) (#\c)))
(tbl:set-key 'where-is 'global-table '((#\h :control) (#\w)))
(tbl:set-key 'describe-bindings 'global-table '((#\h :control) (#\b)))
(tbl:set-key 'view-lossage 'global-table '((#\h :control) (#\l)))
(tbl:set-key 'apropos-command 'global-table '((#\h :control) (#\a)))

;;; help-mode：Emacs help-mode 的那几个字母。
(eikonal.editor.base:define-command (com-show-help-document
                                :name "Show help as document"
                                :command-table help-table) ()
  "把当前帮助缓冲区按 document 视图开到一个独立窗口（链接仍回帮助缓冲区里按）。"
  (let ((buffer (current-buffer)))
    (if (null buffer)
        (mini:display-message "没有帮助缓冲区")
        (progn
          (help-show-document-window buffer)
          (mini:display-message "帮助的 document 窗口已打开")))))

;;; 帮助 document 窗口里的键盘链接：Tab / Shift-Tab 选择，RET 跟随，l/r 后退/前进。
(defun help-document-frame-source (frame)
  "帮助 document 视图的源：旧 document-window 或新的只读 document session。"
  (cond ((typep frame 'document-window) (document-window-source frame))
        ((typep frame 'document-editor) (document-editor-source frame))
        (t nil)))

(defun help-document-window-spans (frame)
  (let ((source (help-document-frame-source frame)))
    (and (typep source 'help-buffer) (help-link-spans source))))

(eikonal.clim:define-command-table help-document-table
  :inherit-from (document-surface-table global-table))

(defun help-document-window-select-link (frame delta)
  (let* ((spans (help-document-window-spans frame))
         (count (length spans)))
    (when (plusp count)
      (let ((index (mod (+ (if (typep frame 'document-editor)
                               (document-editor-help-link-index frame)
                               (document-window-help-link-index frame))
                           delta)
                        count)))
        (if (typep frame 'document-editor)
            (setf (document-editor-help-link-index frame) index)
            (setf (document-window-help-link-index frame) index))
        (let* ((span (nth index spans))
               (source (help-document-frame-source frame)))
          (if (typep frame 'document-editor)
              (let* ((pane (document-surface-pane-of-frame frame))
                     (start (eikonal.base:buffer-document-position
                             source
                             (help-span-start-line span)
                             (help-span-start-column span)))
                     (end (eikonal.base:buffer-document-position
                           source
                           (help-span-end-line span)
                           (help-span-end-column span))))
                (document-surface-set-caret pane end)
                (document-surface-set-selection
                 pane (eikonal.document:make-document-range start end))
                (document-surface-ensure-caret-visible pane)
                (document-surface-refresh frame))
              (document-window-scroll-to
               frame (* (help-span-start-line span) 20)))
          (mini:display-message "帮助链接 ~d/~d" (1+ index) count))))))

(eikonal.clim:define-command (com-document-window-next-help-link
                              :name "Next help link in document window"
                              :command-table document-window) ()
  (help-document-window-select-link eikonal.clim:*application-frame* 1))

(eikonal.clim:define-command (com-document-window-previous-help-link
                              :name "Previous help link in document window"
                              :command-table document-window) ()
  (help-document-window-select-link eikonal.clim:*application-frame* -1))

(eikonal.clim:define-command (com-document-window-follow-help-link
                              :name "Follow help link in document window"
                              :command-table document-window) ()
  (let* ((frame eikonal.clim:*application-frame*)
         (spans (help-document-window-spans frame)))
    (when (plusp (length spans))
      (let ((span (nth (document-window-help-link-index frame) spans)))
        (help-follow (help-span-link span))
        (mini:display-message "已跟随帮助链接。")))))

(bind-key 'document-window '(#\Tab) 'com-document-window-next-help-link)
(bind-key 'document-window '(:backtab) 'com-document-window-previous-help-link)
(bind-key 'document-window '(#\Return) 'com-document-window-follow-help-link)
(eikonal.clim:define-command (com-document-window-help-back
                              :name "Help back in document window"
                              :command-table document-window) ()
  (let* ((frame eikonal.clim:*application-frame*)
         (source (and (typep frame 'document-window)
                      (document-window-source frame))))
    (when (typep source 'help-buffer)
      (unless (help-history-back source)
        (mini:display-message "没有更早的帮助主题。")))))

(eikonal.clim:define-command (com-document-window-help-forward
                              :name "Help forward in document window"
                              :command-table document-window) ()
  (let* ((frame eikonal.clim:*application-frame*)
         (source (and (typep frame 'document-window)
                      (document-window-source frame))))
    (when (typep source 'help-buffer)
      (unless (help-history-forward source)
        (mini:display-message "没有更晚的帮助主题。")))))

(bind-key 'document-window '(#\l) 'com-document-window-help-back)
(bind-key 'document-window '(#\r) 'com-document-window-help-forward)

;;; 只读 document session 里的帮助链接键。
(eikonal.editor.base:define-internal-command
    (com-help-document-next-link
     :name "Next help link in document session"
     :command-table help-document-table)
    ()
  (help-document-window-select-link eikonal.clim:*application-frame* 1))

(eikonal.editor.base:define-internal-command
    (com-help-document-previous-link
     :name "Previous help link in document session"
     :command-table help-document-table)
    ()
  (help-document-window-select-link eikonal.clim:*application-frame* -1))

(eikonal.editor.base:define-internal-command
    (com-help-document-follow-link
     :name "Follow help link in document session"
     :command-table help-document-table)
    ()
  (let* ((frame eikonal.clim:*application-frame*)
         (spans (help-document-window-spans frame)))
    (when (plusp (length spans))
      (let ((span (nth (document-editor-help-link-index frame) spans)))
        (help-follow (help-span-link span))
        (ignore-errors (document-surface-refresh frame))
        (mini:display-message "已跟随帮助链接。")))))

(eikonal.editor.base:define-internal-command
    (com-help-document-back
     :name "Help back in document session"
     :command-table help-document-table)
    ()
  (let* ((frame eikonal.clim:*application-frame*)
         (source (help-document-frame-source frame)))
    (if (and (typep source 'help-buffer) (help-history-back source))
        (progn
          (ignore-errors (document-surface-refresh frame))
          (mini:display-message "已后退"))
        (mini:display-message "没有更早的帮助主题。"))))

(eikonal.editor.base:define-internal-command
    (com-help-document-forward
     :name "Help forward in document session"
     :command-table help-document-table)
    ()
  (let* ((frame eikonal.clim:*application-frame*)
         (source (help-document-frame-source frame)))
    (if (and (typep source 'help-buffer) (help-history-forward source))
        (progn
          (ignore-errors (document-surface-refresh frame))
          (mini:display-message "已前进"))
        (mini:display-message "没有更晚的帮助主题。"))))

(bind-key 'help-document-table '(#\Tab) 'com-help-document-next-link)
(bind-key 'help-document-table '(:backtab) 'com-help-document-previous-link)
(bind-key 'help-document-table '(#\Return) 'com-help-document-follow-link)
(bind-key 'help-document-table '(#\l) 'com-help-document-back)
(bind-key 'help-document-table '(#\r) 'com-help-document-forward)

(tbl:set-key 'com-help-quit 'help-table '((#\q)))
;;; C-c C-h 不再默认打开独立的帮助 document 窗口：帮助本身已经切到当前页的只读
;;; *Help* 缓冲区。要那个视图只能显式 M-x show help as document。
(tbl:set-key 'com-help-follow-link 'help-table '((#\Return)))
(tbl:set-key 'com-help-next-link 'help-table '((#\Tab)))
(tbl:set-key 'com-help-previous-link 'help-table '((#\Tab :shift)))
(tbl:set-key 'com-help-back 'help-table '((#\l)))
(tbl:set-key 'com-help-forward 'help-table '((#\r)))
(tbl:set-key 'com-help-view-source 'help-table '((#\s)))
(tbl:set-key 'com-help-for-help 'help-table '((#\?)))
(tbl:set-key 'com-help-back 'help-table '((#\c :control) (#\b :control)))
(tbl:set-key 'com-help-forward 'help-table '((#\c :control) (#\f :control)))

;;; C-h m 走模式帮助：命令本身在 MODE.LISP（那里也保留没有帮助时的单行退路）。
(tbl:set-key 'describe-mode 'global-table '((#\h :control) (#\m)))
