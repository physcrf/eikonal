;;; 选择/折叠/命令入口（GB1：从 CHAT-COMMANDS.LISP 拆出）。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 输出面板那张命令表：光标在对话区上时按键查它
;;; ---------------------------------------------------------------------------
;;;
;;; 面板不是文本窗格（没有缓冲区、没有 point），所以不继承 fundamental-table：那里
;;; 的插入/删除/按词移动对它没有意义。它只继承 global-table（C-x 一族、C-c C-c 这些
;;; 全局键照旧），另加下面那一组（上下左右四个方向、Tab、Escape、吞字符）。焦点怎么
;;; 落到面板上见 CHAT-TRANSCRIPT-FOCUS：
;;; ---------------------------------------------------------------------------
;;; C-g 取消选区
;;; ---------------------------------------------------------------------------
;;;
;;; C-g 在 *ABORT-GESTURES* 里，命令处理器**查命令表之前**就把它吃掉了，所以「C-g 取消
;;; 选区」不能靠键绑定，只能挂在 abort 钩子上（见 COMMAND-PROCESSING.LISP 的
;;; *ABORT-HOOKS*）。编辑区和聊天面板的选区一起清。

(defun chat-clear-selection (frame)
  "清掉聊天 surface 的选区与 mark，返回真的清了没有。

**只清选区，不清光标** —— C-g 退出选区模式之后光标还要留在原处，接着按方向键就是
普通移动。"
  (let ((pane (and (typep frame 'eikonal)
                   (chat-surface-pane frame))))
    (when (and pane (document-surface-session pane))
      (let ((changed (or (document-surface-mark pane)
                         (document-surface-selection pane))))
        (when changed
          (setf (document-surface-mark pane) nil)
          (document-surface-set-selection pane nil)
          (with-noted-errors () (chat-transcript-buffer-redraw frame pane)))
        (and changed t)))))

(defun cancel-selection (&optional command-processor)
  "C-g：取消窗口里所有的选区（编辑区、页面、聊天面板），光标留在原处。

**按窗格清，不按「当前窗格」清**：Shift+方向键进的是 document surface 的选区（锚点
`DOCUMENT-SURFACE-MARK` + view-state 的 selection 范围），而 `.eikon`/`.md` 页面根本
没有 buffer，`edit:deactivate-mark` 对它们一个字都不做 —— 页面上 Shift 选完按 C-g 没
反应（2026-11-26 用户报告）。焦点当时在聊天框时「当前窗格」还是聊天区，只清当前窗格
同样会漏掉页面；C-g 的语义是「取消」，哪块有选区就清哪块。
"
  (let ((frame (or (and (typep command-processor 'eikonal) command-processor)
                   (and (boundp 'eikonal.clim:*application-frame*)
                        eikonal.clim:*application-frame*))))
    (when (typep frame 'eikonal)
      (let ((cleared (chat-clear-selection frame)))
        (dolist (pane (%frame-document-panes frame))
          (when (and (typep pane 'document-surface-pane)
                     (or (document-surface-mark pane)
                         (document-surface-selection pane)))
            (document-surface-clear-mark pane)
            (document-surface-refresh pane)
            (setf cleared t)))
        (when cleared
          (display-message "已取消选区。")))
      ;; 缓冲区自己的 mark（C-SPC / shift-select 在 buffer 后端上的那一份）也停用。
      (let ((buffer (with-noted-errors () (current-buffer))))
        (when buffer
          (with-noted-errors () (edit:perform buffer 'edit:deactivate-mark)))))))

(pushnew 'cancel-selection eikonal.esclados.command-processor:*abort-hooks*)

;;; 点面板、或者按 C-c C-p；从面板按 Escape 回输入框。
;;; 主聊天面板的 surface 命令表：先继承只读 document surface 的查看/移动/复制，
;;; 再挂聊天自己的折叠与跟底。
(eikonal.clim:define-command-table chat-surface-table
  :inherit-from (document-surface-table global-table))

(defmethod eikonal.editor.base:document-surface-unit-range
    ((pane chat-transcript-surface-pane))
  "聊天 surface 的「当前单位」是**一条消息**（摊平投影里它的全部节点）。

C-c C-w 因此复制整条消息，而不是光标所在的那一个 run。"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session))))
    (or (and document
             (multiple-value-bind (message role)
                 (chat-surface-message-at-caret pane)
               (declare (ignore role))
               (and message (chat-surface-message-range
                             document message))))
        (call-next-method))))

(defun chat-surface-toggle-fold (frame)
  "在聊天 surface 里翻当前消息的展开/略缩；返回消息下标（没翻成给 NIL）。

摊平投影里光标落在一个 run 上，消息归属看 `:MESSAGE` 属性（旧路径的 message-node 块
仍然认，实时思考/回答还是块）。折叠会重建 session，所以翻完把光标放回同一条消息。"
  (let* ((pane (and (typep frame 'eikonal)
                    (frame-chat-transcript-surface-pane frame)))
         (session (and pane (document-surface-session pane)))
         (document (and session (base:session-document session)))
         (chat-session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (when (and pane document chat-session)
      (let* ((caret (document-surface-caret pane))
             (index (doc:document-position-index caret))
             (node (and (< index (doc:document-node-count document))
                        (doc:document-node-at document index)))
             (attributes (and node (doc:node-attributes node)))
             (group-p (and attributes (getf attributes :group)))
             (target
               (cond ((typep node 'eikonal.chat:message-node)
                      (position (eikonal.chat:message-node-message node)
                                (eikonal.chat:chat-session-messages chat-session)))
                     (t (chat-surface-message-at-caret pane)))))
        ;; 实时思考是**不进会话**的块（没有 :MESSAGE 下标）：直接翻它自己，折叠键
        ;; 固定到 :LIVE-REASONING，刷新后状态还在（见 CHAT-MESSAGE-FOLD-KEY）。
        (when (and (typep node 'eikonal.chat:message-node)
                   (getf attributes :live)
                   (null target))
          (toggle-chat-message (eikonal.chat:message-node-message node))
          (chat-transcript-surface-refresh frame)
          (eikonal.esclados.minibuffer:display-message "已切换消息折叠")
          (return-from chat-surface-toggle-fold nil))
        ;; 光标在**过程串**那一行上：翻的是整串（键是串里第一条消息）。
        (when (and group-p target)
          (let ((key (nth target (eikonal.chat:chat-session-messages chat-session))))
            (toggle-chat-group key)
            (chat-transcript-surface-refresh frame)
            ;; **展开 / 收起之后立刻整块直画一遍**：节点数一下子变了，靠输出记录的
            ;; 「坏掉区域」重放修不好那一块（实测展开之后那几行留在屏幕上的是旧的、
            ;; 空白的样子，光标扫过去才被局部重绘补上 —— 用户 2026-11-02 报）。
            ;; `document-surface-repaint-rect` 是**直接画**的那条路（不走记录重放），
            ;; 整块重画一遍就对了。
            (let ((pane (chat-surface-pane frame)))
              (when pane
                (with-noted-errors ()
                 (document-surface-repaint-rect pane (eikonal.clim:sheet-region pane)))))
            (let* ((new-session (document-surface-session pane))
                   (new-document (and new-session
                                      (base:session-document new-session))))
              (when new-document
                (let ((range (chat-surface-message-range new-document target)))
                  (when range
                    (document-surface-set-caret
                     pane (doc:document-range-start range))
                    (document-surface-ensure-caret-visible pane)))))
            (eikonal.esclados.minibuffer:display-message "已切换过程折叠")
            (return-from chat-surface-toggle-fold target)))
        (when target
          (toggle-chat-message (nth target
                                    (eikonal.chat:chat-session-messages chat-session)))
          (chat-transcript-surface-refresh frame)
          ;; 投影重建了：新 session 里把光标放回同一条消息的开头。
          (let* ((new-session (document-surface-session pane))
                 (new-document (and new-session
                                    (base:session-document new-session))))
            (when new-document
              (let ((range (chat-surface-message-range
                            new-document target :skip-group-header t)))
                (when range
                  (document-surface-set-caret
                   pane (doc:document-range-start range))
                  (document-surface-ensure-caret-visible pane)))))
          (eikonal.esclados.minibuffer:display-message "已切换消息折叠")
          target)))))

(eikonal.editor.base:define-internal-command
    (com-chat-surface-toggle-fold
     :name "Toggle chat message fold in surface"
     :command-table chat-surface-table)
    ()
  "在聊天 surface 里翻当前消息的展开/略缩。"
  (or (chat-surface-toggle-fold eikonal.clim:*application-frame*)
      (eikonal.esclados.minibuffer:display-message "光标不在消息上")))

(eikonal.editor.base:define-internal-command
    (com-chat-surface-follow
     :name "Follow chat bottom in surface"
     :command-table chat-surface-table)
    ()
  "聊天 surface 跟到底部。"
  (let* ((frame eikonal.clim:*application-frame*)
         (pane (and (typep frame 'eikonal)
                    (frame-chat-transcript-surface-pane frame)))
         (session (and pane (document-surface-session pane)))
         (document (and session (base:session-document session))))
    (when (and pane document)
      (setf (chat-transcript-surface-follow-p pane) t)
      (let ((end (doc:document-end-position document)))
        (base:session-set-caret session end)
        (chat-transcript-surface-scroll-bottom pane)
        (chat-transcript-surface-refresh frame)
        (eikonal.esclados.minibuffer:display-message "已跟到底部")))))

(bind-key 'chat-surface-table '(#\Tab) 'com-chat-surface-toggle-fold)
(bind-key 'chat-surface-table '((#\c :control) (#\f :control))
          'com-chat-surface-follow)

;;; 面板里 Escape 回输入框。
;;;
;;; **这条以前只有注释没有绑定**：chat-surface-table 继承 document-surface-table，于是
;;; Escape 落到 `com-document-surface-quit`（`frame-exit`）—— 在对话区按一下 Escape 就把
;;; 整个窗口关掉。表格与输入框两边都把 Escape 换成了自己的动作，中间这块漏了。
(eikonal.editor.base:define-internal-command (com-chat-focus-input
                                              :name "Focus the chat input"
                                              :command-table chat-surface-table)
    ()
  "把焦点交回聊天输入框（面板里的 Escape）；输入卡片收着时**不**展开，返回 NIL。

回合在跑时卡片是收着的（任务条占位 / 整块消失），这是导航路径（`:TO-CHAT`）；要打字
走 `:TYPE`（点卡片 / C-M-R）。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'eikonal)
      (chat-layout-intent frame :to-chat))))


;;; 输出面板 / 输入框之间那道门：C-c C-p 去面板（p = panel），面板里 Escape / C-M-R 回
;;; 输入框。C-c C-p 在 C-c 前缀下还没有主（那条前缀目前只有 C-c C-c）。
(eikonal.editor.base:define-internal-command (com-chat-focus-transcript
                              :name "Focus the chat output"
                              :command-table global-table) ()
  "把焦点交给输出面板：方向键移动光标（上下按行、左右按字），Tab 展开光标下的折叠框。"
  (let ((frame eikonal.clim:*application-frame*))
    (if (and (typep frame 'eikonal)
             (chat-transcript-buffer-shown-p frame))
        (chat-layout-intent frame :to-transcript)
        (display-message "还没有对话面板"))))

(set-key 'chat-focus-transcript 'global-table '((#\c :control) (#\p :control)))

;;; 反方向：编辑区里按 Escape 回聊天输入框（编辑区保持打开）。Escape 在编辑区原本没有
;;; 直接绑定，只被 `TBL:SET-KEY` 给 M-方向键补的 ESC 前缀占着，于是按一下会变成「在等
;;; 下一个键」或者报 `ESCAPE is not bound`。这一条给它一个明确的落点，顺便让
;;; 「聊天 ESC -> 编辑区、编辑区 ESC -> 聊天」成为一条闭环。
(eikonal.editor.base:define-internal-command (com-focus-chat-input
                              :name "Focus the chat input"
                              :command-table global-table) ()
  "把焦点交给聊天输入框（M-x 用；编辑区里的 Escape 现在管聊天面板的开/收）。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'eikonal)
      (chat-layout-intent frame :type))))

(eikonal.editor.base:define-internal-command (com-toggle-chat-panel
                              :name "Toggle the chat panel (Escape)"
                              :command-table global-table) ()
  "编辑区里按 Escape：开/收聊天列。放回来时**光标跟着进聊天**（收得了字就输入框，
收着就给对话区）；收起时焦点留在编辑区。都不展开输入卡片（用户 2026-11-16/19/21）。"
  (chat-layout-intent eikonal.clim:*application-frame* :toggle-chat))

(eikonal.editor.base:define-user-command (toggle-chat-panel :from com-toggle-chat-panel
                                              :name "Toggle the chat panel (Escape)"
                                              :command-table global-table) ()
  "用户入口：显示/隐藏聊天列（Escape）。")

;;; ---------------------------------------------------------------------------
;;; M-x Chat usage：上一回合的步数与 token 账
;;; ---------------------------------------------------------------------------
;;;
;;; 数据都在会话上（CHAT-SESSION-TURN-USAGE / -STEPS / -CONTEXT / -DURATION，由
;;; HARNESS-LIVE-POLL 在回合收尾时写），这里只做格式化。没有数据就明说「没有」，
;;; 不拿 0 冒充。

(define-command (com-chat-usage :name "Chat usage (last turn)"
                                :command-table eikonal) ()
  "Show the last turn's steps, duration, and provider token buckets."
  (let* ((frame (and (boundp 'eikonal.clim:*application-frame*)
                     eikonal.clim:*application-frame*))
         (session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (cond
      ((null session)
       (display-message "还没有对话。"))
      (t
       (let ((usage (eikonal.chat:chat-session-turn-usage session))
             (steps (eikonal.chat:chat-session-turn-steps session))
             (duration (eikonal.chat:chat-session-turn-duration session))
             (context (eikonal.chat:chat-session-turn-context session)))
         (if (null usage)
             (display-message "上一回合没有用量数据（没跑完，或后端没报）。")
             (let* ((input (or (getf usage :input-tokens) 0))
                    (output (or (getf usage :output-tokens) 0))
                    (read (or (getf usage :cache-read-tokens) 0))
                    (write (or (getf usage :cache-write-tokens) 0))
                    (total (or (getf usage :total-tokens)
                               (+ input output read write)))
                    (used (getf context :used))
                    (window (getf context :window)))
               (display-message
                "上一回合：~@[~d 步 ~]~@[~,1f 秒；~]输入 ~:d，输出 ~:d，缓存读 ~:d~@[，缓存写 ~:d~]，合计 ~:d~@[；上下文 ~:d / ~:d~]"
                steps duration input output read
                (and (plusp write) write)
                total
                used window))))))))
