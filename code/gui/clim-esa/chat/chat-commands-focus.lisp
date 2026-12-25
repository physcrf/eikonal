;;; 窗口焦点命令（GB1：从 CHAT-COMMANDS.LISP 拆出）。
(cl:in-package #:eikonal.editor.chat)

;;; ---------------------------------------------------------------------------
;;; M-方向键：在聊天框与编辑区之间搬焦点
;;; ---------------------------------------------------------------------------
;;;
;;; 这个 frame 只有两块「窗」：左边聊天面板、右边编辑区（见 GUI.LISP 的 :LAYOUTS）。
;;; 用户 2026-10-23 要 M-方向键切换，举的例子是「M-上 光标进聊天框，M-下 切回来」。
;;;
;;; 落点按**语义**分，不按屏幕坐标：聊天输入框在面板**底下**、编辑区是整幅高的，编辑区
;;; 「上面」并没有窗格（几何上算的话 M-上 哪里也去不了）。所以：
;;;
;;;   M-上   编辑区 -> 聊天输入框；输入框 -> 对话区；对话区已在最上面，不动
;;;   M-下   对话区 -> 输入框（收着时不展开，见下）；输入框 -> 编辑区；编辑区已经在最下面，不动
;;;   M-左   去聊天（从编辑区进输入框；已经在聊天里就不动）
;;;   M-右   回编辑区（从输入框或对话区离开）
;;;
;;; 「编辑区 -> M-上 -> 写一句 -> 回车 -> M-下 -> 接着编辑」因此是一条闭环；聊天面板内部
;;; 的上下也是一条：输入框 M-上 看对话、对话区 M-下 回输入框。Escape / C-c C-p 那条老路
;;; 一个字没动（见 CHAT-INPUT-START-TYPING 与 COM-CHAT-TRANSCRIPT-LEAVE）。
;;;
;;; 键名用 `(:up :meta)` 这种写法：SDL3 把箭头报成**键名**（:UP），不是 #\Up 字符（同
;;; MOTION-TABLE 里的说明）。`TBL:SET-KEY` 还会顺带补上 ESC 前缀那一串，终端里送
;;; ESC ↑ 也认。

(defun focus-editor-area (frame)
  "把字交回编辑区（收着就先放回来），返回 T。

以前这里「编辑区收着时只提示 C-x e」，和 M-左 那边「聊天列收着就放回来」不对称；
现在两边都走 `CHAT-LAYOUT-INTENT`：M-右 也会把编辑区放回来（2026-11-21）。"
  (eikonal.editor.chat:chat-layout-intent frame :to-editor))

(defun chat-input-focused-p (frame)
  "字是不是已经打在聊天输入框里（答案来自布局快照的 FOCUS，见 CHAT-LAYOUT-STATE）。

编辑区收着时焦点 KIND 也是 :INPUT（输入框是唯一可见的收字窗格）；以前这里靠
「PRESENT-WINDOW 是不是输入框」补一条，现在那两种情形已经在焦点对象里合成一个答案。
"
  (let ((layout (eikonal.editor.chat:chat-layout frame)))
    (and layout (eq (chat-layout-focus layout) :input))))

;;; M-方向键：**导航**。只搬焦点、把需要的列放回来，**不展开输入卡片**（用户 2026-11-21）：
;;; 想打字走点输入框/展开卡片留白 / C-M-R（`:TYPE`）。焦点落点见 CHAT-LAYOUT-INTENT 的表。

(defun window-focus-up (frame)
  "M-上：编辑区 -> 聊天（能收字就输入框，否则对话区）；已经在输入框就上到对话区。"
  (cond ((eq (frame-chat-focus frame) :transcript) nil)
        ((chat-input-focused-p frame)
         (eikonal.editor.chat:chat-layout-intent frame :to-transcript))
        (t (eikonal.editor.chat:chat-layout-intent frame :to-chat))))

(defun window-focus-down (frame)
  "M-下：对话区 -> 输入框（收着就留在对话区，**不把它展开**）；输入框 -> 编辑区。

  这里走 `:TO-CHAT`（导航意图），不走 `:TYPE`：`:TYPE` 是「我要打字」，它会把收起的
  卡片展开回三行。M-下 只是搬焦点，回合在跑（输入框零行）时按它不是「输入框又冒出来」
  ——和 Esc / M-左 同一条口径（用户 2026-11-19 报 Esc、2026-12-08 报 M-下，
  同一个病：导航路径调了打字的意图）。"
  (cond ((eq (frame-chat-focus frame) :transcript)
         (eikonal.editor.chat:chat-layout-intent frame :to-chat))
        ((chat-input-focused-p frame)
         (eikonal.editor.chat:chat-layout-intent frame :to-editor))
        (t nil)))

(defun window-focus-left (frame)
  "M-左：去聊天面板（列收着就放回来，焦点交给收得了字的那块）。"
  (cond ((or (eq (frame-chat-focus frame) :transcript)
             (chat-input-focused-p frame))
         nil)
        (t (eikonal.editor.chat:chat-layout-intent frame :to-chat))))

(defun window-focus-right (frame)
  "M-右：回编辑区（编辑区收着就放回来）。"
  (cond ((or (eq (frame-chat-focus frame) :transcript)
             (chat-input-focused-p frame))
         (eikonal.editor.chat:chat-layout-intent frame :to-editor))
        (t nil)))

(eikonal.editor.base:define-command (com-window-focus-up
                              :name "Move focus up (editor / chat)"
                              :command-table global-table) ()
  "M-上：编辑区 -> 聊天输入框，输入框 -> 对话区。"
  (window-focus-up eikonal.clim:*application-frame*))

(eikonal.editor.base:define-command (com-window-focus-down
                              :name "Move focus down (chat / editor)"
                              :command-table global-table) ()
  "M-下：对话区 -> 输入框，输入框 -> 编辑区（都不展开收起中的输入卡片）。"
  (window-focus-down eikonal.clim:*application-frame*))

(eikonal.editor.base:define-command (com-window-focus-left
                              :name "Move focus left (to the chat)"
                              :command-table global-table) ()
  "M-左：去左边的聊天输入框。"
  (window-focus-left eikonal.clim:*application-frame*))

(eikonal.editor.base:define-command (com-window-focus-right
                              :name "Move focus right (to the editor)"
                              :command-table global-table) ()
  "M-右：回右边的编辑区。"
  (window-focus-right eikonal.clim:*application-frame*))

(bind-key 'global-table '(:up :meta) 'com-window-focus-up)
(bind-key 'global-table '(:down :meta) 'com-window-focus-down)
(bind-key 'global-table '(:left :meta) 'com-window-focus-left)
(bind-key 'global-table '(:right :meta) 'com-window-focus-right)

;;; 上面那组全局 M-方向键在输入框里够不到：输入框的表继承
;;; TEXT-EDITING-TABLE -> DOCUMENT-SURFACE-TABLE，后者把 M-方向键绑给了块结构命令。
;;; 输入框里 M-up 于是跑了 COM-STRUCTURE-MOVE-UP，答一句“光标不在块里。”，而不是
;;; 移到对话记录（用户 2026-11-24）。在这张表里覆盖四个方向键，让窗口焦点导航在
;;; 真正打字的地方赢；文档页面保留自己的块移动键。
(bind-key 'chat-input-table '(:up :meta) 'com-window-focus-up)
(bind-key 'chat-input-table '(:down :meta) 'com-window-focus-down)
(bind-key 'chat-input-table '(:left :meta) 'com-window-focus-left)
(bind-key 'chat-input-table '(:right :meta) 'com-window-focus-right)

;;; 对话区同样继承了 DOCUMENT-SURFACE-TABLE 的块结构 M-方向键：M-down 原来跑
;;; COM-STRUCTURE-MOVE-DOWN，回不到输入框（用户 2026-11-24）。把窗口焦点导航也
;;; 直接绑在 CHAT-SURFACE-TABLE 上；文档页面的块移动键仍然不变。
(bind-key 'chat-surface-table '(:up :meta) 'com-window-focus-up)
(bind-key 'chat-surface-table '(:down :meta) 'com-window-focus-down)
(bind-key 'chat-surface-table '(:left :meta) 'com-window-focus-left)
(bind-key 'chat-surface-table '(:right :meta) 'com-window-focus-right)

;;; 编辑区的 M-left 绑在 MAIN-DOCUMENT-SURFACE-TABLE 上（见 MAIN-SURFACE.LISP）：
;;; 继承链里的 M-left 是前缀项，绑在 DOCUMENT-EDITOR 上会被它盖住。

;;; Shift-Tab 从输入框直接上到面板（Tab 在输入框里是补全/缩进，不动它）。这样不开鼠标
;;; 也能进面板：C-c C-p，或者 Shift-Tab。
(bind-key 'chat-input-table '(:backtab) 'eikonal.editor.chat:chat-focus-transcript)
(bind-key 'chat-input-table '(:iso-left-tab) 'eikonal.editor.chat:chat-focus-transcript)

;;; 输出面板的光标/选区/翻页命令：它们自己就只重画该重画的那一块（方向键只动光标格，
;;; 选区变化重画这一页，翻页改页偏移后重画），不必让 EXECUTE-FRAME-COMMAND 再整帧
;;; REDISPLAY-FRAME-PANES 一遍 —— 那一遍会把编辑区与输入框的 UPDATE-VIEW 也跑一次，
;;; 实测每个方向键多出约 70ms。焦点不在面板上时这些命令本来也不会进来。
(defmethod eikonal.clim.esa.frame:command-inhibits-frame-redisplay-p ((frame eikonal) command)
  (declare (ignore frame))
  (and (consp command)
       (member (first command)
               '(eikonal.editor.chat:chat-focus-transcript
                 ;; document surface 的移动/选区/翻页：命令自己已经
                 ;; DOCUMENT-SURFACE-REFRESH 了那块窗格（见 DOCUMENT-SURFACE-MOVE-CARET），
                 ;; 命令边界再整帧重放一遍纯属浪费 —— 实测一次方向键 +30ms，按键就卡。
                 eikonal.editor.surface:com-document-surface-up
                 eikonal.editor.surface:com-document-surface-down
                 eikonal.editor.surface:com-document-surface-left
                 eikonal.editor.surface:com-document-surface-right
                 eikonal.editor.surface:com-document-surface-extend-selection
                 eikonal.editor.surface:com-document-surface-line-start
                 eikonal.editor.surface:com-document-surface-line-end
                 com-motion-word-forward
                 com-motion-word-backward
                 eikonal.editor.surface:com-motion-word-extend
                 eikonal.editor.surface:com-motion-mark-word
                 eikonal.editor.surface:com-document-surface-forward-paragraph
                 eikonal.editor.surface:com-document-surface-backward-paragraph
                 eikonal.editor.surface:com-document-surface-scroll-up
                 eikonal.editor.surface:com-document-surface-scroll-down
                 eikonal.editor.surface:com-document-surface-page-up
                 eikonal.editor.surface:com-document-surface-page-down
                 eikonal.editor.surface:com-document-surface-scroll-top
                 eikonal.editor.surface:com-document-surface-scroll-bottom
                 eikonal.editor.surface:com-document-surface-select-all
                 eikonal.editor.surface:com-document-surface-clear-mark
                 eikonal.editor.surface:com-document-surface-copy
                 eikonal.editor.surface:com-document-surface-copy-selection-or-node
                 ;; 文档编辑命令：%DOCUMENT-EDITOR-AFTER-EDIT 已经重画了变了的行带并刷了
                 ;; 底栏（见那里）。命令边界再整帧 REDISPLAY-FRAME-PANES 一次是白付；
                 ;; 连续退格/删行时它会把按键队列排长，后面的方向键排队等，看上去一起卡。
                 eikonal.editor.surface:com-document-editor-insert
                 eikonal.editor.surface:com-document-editor-backspace
                 eikonal.editor.surface:com-document-editor-delete
                 eikonal.editor.surface:com-document-editor-newline
                 eikonal.editor.surface:com-document-editor-kill-word
                 eikonal.editor.surface:com-document-editor-erase-word
                 eikonal.editor.surface:com-document-editor-kill-whole-line
                 eikonal.editor.surface:com-document-editor-kill-line
                 eikonal.editor.surface:com-document-editor-kill-region
                 eikonal.editor.surface:com-document-editor-yank
                 eikonal.editor.surface::com-document-editor-yank-pop
                 ;; 聊天 surface 的折叠/跟底自己已经重画了那块窗格。
                 eikonal.editor.chat:com-chat-surface-toggle-fold
                 eikonal.editor.chat:com-chat-surface-follow
                 ;; M-方向键换焦点：两条路各自已经做完整帧重画（CHAT-INPUT-START-TYPING /
                 ;; CHAT-INPUT-LEAVE / CHAT-TRANSCRIPT-BUFFER-FOCUS），命令边界再来一遍
                 ;; 只会让「按一下 M-上」多花一次整帧重放。
                 com-window-focus-up
                 com-window-focus-down
                 com-window-focus-left
                 com-window-focus-right
                 ;; 回合线程/那口钟排来的刷新：各自已经重画了自己那块窗格或记录，
                 ;; 不必再让命令边界做一次整帧 redisplay（鲸鱼 20fps 时这一下最贵）。
                 com-chat-refresh
                 com-chat-refresh-all
                 com-chat-refresh-live
                 com-chat-refresh-status
                 com-chat-animate-whale))))
