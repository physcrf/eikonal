;;; 输入框窗格：焦点/输入/清空（GB1：从 CHAT-INPUT.LISP 拆出）。
(cl:in-package #:eikonal.editor.chat)

;;; ---------------------------------------------------------------------------
;;; 输入框：一块真窗格，点进去就能写（Trae 的输入框）
;;; ---------------------------------------------------------------------------
;;;
;;; 它**不是**「先起个提示、再等一行」的迷你缓冲，也没有另一个模式开关：输入框自己就是
;;; 一块文本窗格加一个缓冲区。「打进哪个光标、按键查哪张表」只由**当前窗格**一件事决定
;;; （见 GUI.LISP 的 PRESENT-WINDOW 与下面的 CHAT-INPUT-START-TYPING）—— 于是插入、退格、
;;; 移动、多行、C-k 全都走编辑器现成那套命令，这里一个字都不用另写。
;;;
;;; 输入框那个缓冲区带 `CHAT-INPUT-MODE`（见文件末尾），于是按键查的是 CHAT-INPUT-TABLE：
;;; 它继承 fundamental-table（编辑键照旧有效），只把回车换成「发出去」、Escape 换成
;;; 「交给编辑器」。
;;;
;;; 它在面板里占三行，前面那条 12 像素的窄边与编辑窗格一样（底色的一条空白，
;;; 见 MAKE-GUTTER-PANE）；正文从那条窄边右边 6 像素的内边距起，没有提示符。

(defun chat-input-start-typing (frame)
  "把字交给输入框，必要时先把它放出来：「我要打字」的动作。

聊天列被 Escape 收起时先放回来（否则 PRESENT-WINDOW 仍指向编辑区，标记设了也打不进
去）；收着的卡片展开回三行。点输入框 / 展开卡片的留白 / C-M-R / 目标编辑 / 回合结束
恢复都走这里；点任务条本身不展开输入框。

顺带把**输出面板的焦点**摘掉（两者互斥）：面板上那根光标由 CHAT.LISP 画，不摘的话
一次 POST 之后输入框与面板各亮一根，看不出字会打到哪里。"
  (unless (chat-input-usable-p frame)
    (return-from chat-input-start-typing nil))
  (let ((old (focus-target-caret-pane (eikonal.editor.surface:focus-target frame))))
    ;; 状态推进只有这一个入口（放回聊天列 → 展开 → 焦点），见 CHAT-LAYOUT-TRANSITION。
    (eikonal.editor.chat:chat-layout-transition frame :start-typing)
    ;; 只重画旧光标窗格、输入框与模式行；不再整帧重放（CH1-C）。
    (eikonal.editor.chat:chat-input-invalidate frame :mode :focus :old-caret-pane old)
    (eikonal.editor.chat:chat-input-after-edit frame)))

(defun chat-input-focus (frame)
  "把焦点交给输入框，**只在它现在收得了字时**；收着（0 行）就什么都不做，返回 NIL。

回合在跑时输入卡片是收着的（任务条占位，或整块消失把地方还给对话区）：这是**导航**
路径（Esc、面板回输入框）该用的入口，它们不能把刚收起的卡片又展开回来。想打字的
路走 CHAT-INPUT-START-TYPING。

两个入口分开，是因为「聚焦」和「展开」是两件事：以前合成一个 CHAT-INPUT-FOCUS，
导航路径一调就把卡片展开回三行 —— 用户 2026-11-19 报的「思考时按 Esc，输入框又冒
出来」。判断用 CHAT-COMPOSER-INPUT-HIDDEN-P，和布局是同一个答案。"
  (when (eikonal.editor.chat:chat-layout-input-focusable-p frame)
    (chat-input-start-typing frame)
    t))

(defun chat-input-leave (frame)
  "交回编辑器：字再打进编辑窗格那块缓冲区（点编辑区也一样）。

输出面板的焦点也在这里一并摘掉 —— 点编辑区是「两边都不要」的那个动作。
目标编辑中点编辑区按取消处理：恢复草稿，但不把焦点抢回输入框。
"
  (when (eikonal.editor.chat:chat-goal-input-mode-p frame)
    (eikonal.editor.chat:chat-goal-input-cancel frame :focus nil))
  (let* ((old (focus-target-caret-pane (eikonal.editor.surface:focus-target frame)))
         (changed (or (eq (frame-chat-focus frame) :input)
                      (eq (frame-chat-focus frame) :transcript))))
    (when changed
      (eikonal.editor.surface:focus-frame-on frame :editor)
      ;; 旧焦点窗格的光标灭掉、编辑区亮起、模式行改回来 —— 三块，不是整帧。
      (eikonal.editor.surface:refresh-focus-panes frame old (focus-target-caret-pane (eikonal.editor.surface:focus-target frame))))))

(defun chat-input-toggle-editor (frame)
  "ESC 的落点：编辑区收着就打开，已经展开就收起它。

收起时字仍留在原处（不把焦点推走），聊天面板恢复整幅；展开时**只在焦点本来在
输入框里**才走 CHAT-INPUT-LEAVE 把字交回编辑器 —— 那是「我要去编辑区打字」。

**从对话区唤起编辑面板时焦点留在对话区**（用户 2026-12-10：「在编辑面板唤起的时候
出现按上键无法移动的情况」）：对话区的 Esc 只是改布局，人还在读对话；把焦点交给
编辑区以后，上/下键跑去挪编辑区那根光标（还在文档开头时一点不动），看起来就是
「按上键没反应」。编辑区那根光标本来也不该由一次布局变化抢走。

**只在这里替 ESC 开/收编辑区**：点编辑区、M-方向键那些路仍按原来的「收着就提示
C-x e」处理，免得一个点击顺手改了布局。"
  (when (typep frame 'eikonal)
    (if (frame-editor-visible-p frame)
        (set-editor-visible frame nil)
        (let ((was-input
                (eq (eikonal.editor.surface:focus-target-kind
                     (eikonal.editor.surface:focus-target frame))
                    :input)))
          ;; SET-EDITOR-VISIBLE 显回来时会顺手把焦点交给编辑区；从对话区进来的这一路
          ;; 要把它收回去，所以下面按 WAS-INPUT 决定焦点回哪。
          (set-editor-visible frame t)
          (if was-input
              (chat-input-leave frame)
              (when (eq (eikonal.editor.surface:focus-target-kind
                         (eikonal.editor.surface:focus-target frame))
                        :editor)
                (eikonal.editor.chat:chat-transcript-buffer-focus frame)))))))

(defun chat-input-sync-session-caret (buffer end-p &optional frame)
  "输入框缓冲区被整段换过之后，把 surface 的光标摆到开头/末尾。

`CHAT-INPUT-SET-TEXT` / `CHAT-INPUT-CLEAR` 直接改 buffer，surface 的 view state 不
会自动跟；不同步的话翻历史之后光标还停在上一处，isearch 的 Esc 也恢复不到末尾。"
  (let* ((frame (or frame
                    (and (boundp 'eikonal.clim:*application-frame*)
                         eikonal.clim:*application-frame*)))
         (pane (and (typep frame 'eikonal) (frame-chat-input frame))))
    (when (and pane
               (eq buffer (frame-chat-input-buffer frame))
               (eikonal.editor.surface:document-surface-session pane))
      (let* ((session (eikonal.editor.surface:document-surface-session pane))
             (document (base:session-document session))
             (flat (if end-p
                       (length (doc:document-plain-text document))
                       0))
             (position (if end-p
                           (eikonal.editor.surface:document-surface-position-from-flat document flat)
                           (doc:make-document-position 0 0))))
        ;; 唯一写入口：它规范化位置并同步 buffer point（flat→行列的换算也只在这里）。
        (with-noted-errors ()
          (eikonal.editor.surface:document-surface-set-caret pane position))
        (eikonal.editor.surface:document-surface-invalidate-layout pane)))))

(defun call-with-chat-input-edit (buffer function)
  "Run FUNCTION while it edits BUFFER, suspending a transaction on another document.

命令循环在**当前缓冲区**上开事务；输入框是另一块 document。目标编辑、切会话时的
草稿恢复都可能从编辑器/`*Chats*` 的命令里改输入框，直接编辑会报「事务不能跨
document 嵌套」。外层事务不属于 BUFFER 时先挂起，FUNCTION 里的编辑按自己的事务
提交；外层事务随后恢复。BUFFER 自己就是外层事务的 document 时照旧并进去。
"
  (let ((transaction (doc:current-document-transaction)))
    (if (and transaction
             (not (eq (doc:document-transaction-document transaction)
                      buffer)))
        (doc:call-with-document-transaction-suspended function buffer)
        (funcall function))))

(defun chat-input-clear (buffer)
  "清空输入缓冲区（只留一个空行），光标回到开头。

按整块 document 区间删（`DOCUMENT-DELETE`），不管光标停在哪；装饰平移与只读检查
由 document 层做。整段替换是一个事务（命令已在同一 document 上开事务时并进去）。
"
  (call-with-chat-input-edit
   buffer
   (lambda ()
     (doc:with-document-transaction (buffer)
       (doc:document-delete
        buffer
        (doc:make-document-range
         (doc:make-document-position 0 0)
         (doc:document-end-position buffer))))
     (edit:move-cursor-to-line (edit:point buffer) 0 0)
     (chat-input-sync-session-caret buffer nil))))

(defun chat-restroke-composer-decoration-of (pane)
  "PANE 是卡片输入列里的窗格（输入窗格 / 视图口 / 滚条）时，把卡片装饰补一遍。

为什么要连视图口和滚条一起挂：composer 的子树是

    CHAT-COMPOSER-PANE → SCROLLER-PANE → VIEWPORT-PANE → CHAT-INPUT-PANE

输入窗格只画自己的矩形（从 `(1+ INSET, 1+ INSET-Y)` 起，宽高各减两倍留白），而卡片外圈
的**弧**正好拐进那块矩形：上左角弧占 x ∈ [OUTER-L, OUTER-L+RADIUS]、y ∈ [OUTER-T,
OUTER-T+RADIUS]。**直边**不重叠 —— 左直边只占 x = OUTER-L 那一列、上直边只占
y = OUTER-T 那一行，都在输入窗格之外；下面两个弧也在输入窗格下边之下。所以丢掉的正
好是「上面两个圆角、每条弧靠内的那一半」。

用户 2026-12-11 的截图逐像素正是如此：上沿、左沿都在，左上角只剩 2 个像素，接着 4 行空白
（那 4 行正好是输入窗格从 y = OUTER-T+2、x = OUTER-L+1 起的地方），再往下才是左沿。

只挂输入窗格不够（实测装上去之后真窗里上两个圆角照旧断）：视图口/滚条把自己（连同子窗格
画好的内容）合成到卡片上的那一遍在输入窗格之后。三处都挂，最后跑的那一遍负责把弧补回
去。装饰画在 composer 的 medium 上，不会再触发这些窗格的重绘，不会递归。"
  (let ((composer (chat-composer-ancestor pane)))
    (when composer
      (chat-restroke-composer-decoration composer :task-bar nil))))

;;; 输入框里的正文是**直接**画进 medium 的（document surface 那一遍，走的是
;;; `HANDLE-REPAINT`，不是 `REPAINT-SHEET` 的递归），所以两条路都要挂：只挂
;;; `REPAINT-SHEET` 时真窗里（2026-12-11 实测）上两个圆角照旧断。
(defmethod eikonal.clim:handle-repaint :after ((pane chat-input-pane) region)
  (declare (ignore region))
  (chat-restroke-composer-decoration-of pane))

(defmethod eikonal.clim:repaint-sheet :after ((pane chat-input-pane) region)
  (declare (ignore region))
  (chat-restroke-composer-decoration-of pane))

;;; 视图口自己也会 `HANDLE-REPAINT`（把子窗格/自己的内容合到卡片上），这条路同样会把
;;; 落在输入矩形里的那半段弧盖掉，所以 `HANDLE-REPAINT` 也要挂。
(defmethod eikonal.clim:handle-repaint :after ((pane eikonal.clim.extensions:viewport-pane) region)
  (declare (ignore region))
  (chat-restroke-composer-decoration-of pane))

(defmethod eikonal.clim:repaint-sheet :after ((pane eikonal.clim.extensions:viewport-pane) region)
  (declare (ignore region))
  (chat-restroke-composer-decoration-of pane))

(defmethod eikonal.clim:repaint-sheet :after ((pane eikonal.clim:scroller-pane) region)
  (declare (ignore region))
  (chat-restroke-composer-decoration-of pane))
;;; FM1-LEGACY: direct caret/point writes remain; see dev/cursor-writes.json.
