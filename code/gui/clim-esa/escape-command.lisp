;;; 焦点感知的 Esc：所有交互表面共用一个转移点。
;;;
;;; 以前每张命令表各绑一个 Esc：输入框绑开/收编辑区，编辑面板绑开/收聊天列，line view
;;; 绑回 surface，临时窗口绑关清单，只读文档窗口绑退出。任何一条漏改，Esc 就会落到继承
;;; 链上的其它动作（最严重的是 FRAME-EXIT）。这里把「Esc 现在该做什么」收成一个命令，
;;; 由 FOCUS-TARGET、临时窗口栈、帮助/补全状态决定；具体命令表只负责把键指过来。
;;;
;;; 真键盘的 Esc 是键名 :ESCAPE（SDL3 编辑键没有字符），合成按键/审计是 #\Escape；
;;; 两种形状都绑。
(cl:in-package #:eikonal.editor.base)

(defvar *focus-escape-handlers* '()
  "Package escape handlers, run before the built-in focus routing.

Each handler is a function of no arguments that either handles the current Esc
itself (returning the command symbol it ran) or returns NIL to let the built-in
routing continue.  A package registers one instead of the core knowing about
it: `eikonal.math` uses this to leave a focused formula first (MI1).")

(defun register-focus-escape-handler (function)
  "Register FUNCTION as a package Esc handler; returns FUNCTION."
  (pushnew function *focus-escape-handlers* :test #'eq)
  function)

(defun unregister-focus-escape-handler (function)
  (setf *focus-escape-handlers* (remove function *focus-escape-handlers*))
  function)

(defun run-focus-escape-handlers ()
  "Run the registered handlers in order; the first non-NIL result wins."
  (loop for handler in *focus-escape-handlers*
        for result = (with-noted-errors ()
                       (funcall handler))
        when result
          return result))

(defun focus-escape-owner (target)
  "这一下 Esc 该由谁处理。

FM4 起 owner 的第一来源是 focus manager 的 active path 策略，而普通窗格的策略写的是
`:OWNER :PANE`（意思是「一个普通窗格」）—— 它**不表示焦点在哪**。对话区/输入框的
target 默认 owner 本来是 `:CHAT-TRANSCRIPT` / `:CHAT-INPUT`，被 path 的 `:PANE` 盖掉
之后 `FOCUS-ESCAPE` 里那两个分支成了死代码：在聊天面板按 Esc 会掉进编辑区分支跑
`:TOGGLE-CHAT`，把聊天列收起来，而不是开/收编辑区（用户 2026-12-13 报「聊天面板按
ESC 变成开关聊天面板」）。

所以 `:PANE` 按焦点种类还原成它的含义；其它 owner（补全/帮助/临时窗口/模态 path 显式
声明的）原样尊重 —— 那些是**真的**说了谁在上面。"
  (let ((owner (focus-target-owner target)))
    (if (eq owner :pane)
        (ecase (eikonal.editor.surface:focus-target-kind target)
          (:transcript :chat-transcript)
          (:input :chat-input)
          (:editor :editor))
        owner)))

(defun focus-escape-thinking-p (frame)
  "回合在跑、输入卡片收着（收不了字）——用户说的「思考的时候」。

这一趟 Esc 只开/收编辑区，不管焦点在对话区还是编辑区。否则焦点在编辑区时第一下
走的是「开/收聊天列」，会把整列聊天收掉；第二下放回来又把焦点搬进对话区；第三下
才变成开/收编辑区 —— 用户 2026-12-15 报「连着按 ESC 的行为不太对」。"
  (let ((session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (and session
         (eq (eikonal.chat:chat-session-state session) :running)
         (not (eikonal.editor.chat:chat-layout-input-focusable-p frame)))))

(defun focus-escape (frame)
  "按当前焦点给 Esc 一个落点；返回实际执行的命令符号（给审计看）。

顺序是**模态优先**：补全/帮助/临时窗口先收；然后是聊天焦点（转录区 → 输入框；回合
在跑、输入框收着时这一层没了，就开/收编辑区列）；最后才是编辑区
（line view → 可编辑 surface，编辑面板 → 开/收聊天列：放回时光标进聊天，收起时回编辑区）。
这样 Esc 永远只处理「最上面那一层」，不会从输入框一步退到 frame-exit。"
  (cond
    ((null frame)
     (display-message "Esc：没有活动窗口")
     nil)
    ;; 独立 document 窗口（不是主 frame）：Esc 仍是关窗。
    ((and (not (typep frame 'eikonal))
          (typep frame 'document-editor))
     (eikonal.editor.surface:com-document-surface-quit)
     'eikonal.editor.surface:com-document-surface-quit)
    ((not (typep frame 'eikonal))
     (display-message "Esc：这个窗口没有可处理的焦点")
     nil)
    ;; 一个 owner 决定这一下 Esc 归谁；模态层优先，其次聊天焦点，最后编辑区。
    (t
     (let* ((target (eikonal.editor.surface:focus-target frame))
            ;; 这一下 Esc 归谁：见 FOCUS-ESCAPE-OWNER（path 策略的 `:PANE` 要按焦点种类
            ;; 还原，否则聊天面板里的 Esc 会跑成 `:TOGGLE-CHAT`）。
            (owner (focus-escape-owner target)))
       (case owner
         (:completion
          (com-completion-cancel)
          'com-completion-cancel)
         (:help
          (com-help-quit)
          'com-help-quit)
         (:temporary
          (close-temporary-page frame)
          'close-temporary-page)
         (:chat-transcript
          ;; 回输入框是**导航**（`:TO-CHAT`，不展开卡片）。卡片收着（回合在跑）时这一层
          ;; 没了，Esc 落到编辑区列：**收着就开、开着就收**（用户 2026-11-22：以前这一支
          ;; 只会「开」，于是在聊天面板里按 Esc 关不掉编辑区，非得回到输入框）。
          (if (eikonal.editor.chat:chat-layout-input-focusable-p frame)
              (progn
                (eikonal.editor.chat:chat-layout-intent frame :to-chat)
                'eikonal.editor.chat:com-chat-focus-input)
              (progn
                (eikonal.editor.chat:chat-layout-intent frame :toggle-editor)
                'eikonal.editor.chat:com-chat-toggle-editor)))
         (:chat-input
          (eikonal.editor.chat:chat-layout-intent frame :toggle-editor)
          'eikonal.editor.chat:com-chat-toggle-editor)
         (t
          (or (run-focus-escape-handlers)
              (cond
                ;; 帮助页显示在普通缓冲区里（没占满窗口）时，owner 仍是 :EDITOR。
                ((typep (current-buffer) 'help-buffer)
                 (com-help-quit)
                 'com-help-quit)
                ((and (eikonal.editor.chat:chats-buffer-p (current-buffer))
                      (eikonal.editor.chat:chats-frame))
                 (eikonal.editor.chat:com-chats-quit)
                 'eikonal.editor.chat:com-chats-quit)
                ((frame-main-surface-line-view-p frame)
                 (eikonal.editor.surface:open-main-document-surface frame)
                 'eikonal.editor.surface:main-line-view-resume-editing)
                ((typep frame 'document-editor)
                 (eikonal.editor.surface:com-document-surface-quit)
                 'eikonal.editor.surface:com-document-surface-quit)
                ;; 思考中：焦点落在编辑区也不能收聊天列（会先整列消失、再把焦点搬走，
                ;; 连着按就变成另一件事）。和对话区分支一样只开/收编辑区。
                ((and (focus-escape-thinking-p frame)
                      (frame-chat-visible-p frame))
                 (eikonal.editor.chat:chat-layout-intent frame :toggle-editor)
                 'eikonal.editor.chat:com-chat-toggle-editor)
                (t
                 ;; 编辑区按 Esc：打开聊天列前先按**当前页面的锚点**重选会话
                 ;; （祖先目录有会话就继承，没有就在当前目录建）。只在「打开」这一
                 ;; 步做；已经开着时 Esc 仍然是收起来。
                 (let ((was-open (frame-chat-visible-p frame)))
                   (unless was-open
                     (when (fboundp 'eikonal.editor.chat:refresh-chat-panel)
                       (eikonal.editor.chat:refresh-chat-panel frame)))
                   (eikonal.editor.chat:chat-layout-intent frame :toggle-chat)
                   (unless was-open
                     (let* ((page (and (fboundp 'eikonal.editor.chat:editor-page-description)
                                       (with-noted-errors ()
                                         (eikonal.editor.chat:editor-page-description frame))))
                            (path (getf page :path)))
                       (when path
                         (display-message
                          "当前文件：~a（对话 ~a）"
                          (file-namestring (pathname path))
                          (namestring (eikonal.editor.chat:frame-chat-anchor frame))))))
                   'eikonal.editor.chat:toggle-chat-panel))))))))))

(define-internal-command (com-focus-escape
                          :name "Escape: act on the current focus"
                          :command-table fundamental-table)
    ()
  "焦点感知的 Esc；见 FOCUS-ESCAPE。"
  (focus-escape eikonal.clim:*application-frame*))

;;; 所有会接收 Esc 的交互表都指到同一个命令。补全表保留自己的取消命令：补全会话
;;; 没建立时 Esc 仍应是「取消补全」而不是落到别的层。
(dolist (table '(fundamental-table
                 main-document-surface-table
                 main-line-view-table
                 document-surface-table
                 chat-input-table
                 chat-surface-table
                 eikonal.editor.chat:chats-table
                 help-table))
  (bind-key table '(:escape) 'com-focus-escape)
  (bind-key table '(#\Escape) 'com-focus-escape))
