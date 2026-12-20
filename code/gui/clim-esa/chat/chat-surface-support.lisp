;;; 聊天 surface 的刷新、焦点、锁与镜像（T8c-3③：旧自绘窗格删除后的唯一实现）。
;;;
;;; 原来这一层住在 CHAT-TRANSCRIPT-CARET.LISP 里，围着旧窗格转；现在只剩两条：
;;;   * 把会话重新投影成 surface 的 session（CHAT-TRANSCRIPT-SURFACE-REFRESH）；
;;;   * 焦点/滚动/锁这些和「哪块窗格」无关的杂事。
;;; 旧窗格的方向键、命中、折叠几何随窗格一起删了，这里不再有那些入口。

(cl:in-package #:eikonal.editor.chat)

;; CHAT-GOAL-INPUT 在本文件之后加载；焦点进对话区要取消目标编辑。
(declaim (ftype (function (t) t) eikonal.editor.chat:chat-goal-input-mode-p)
         (ftype (function (t) t) eikonal.editor.chat:chat-goal-cancel-if-active))

;;; ---------------------------------------------------------------------------
;;; 锁与重画
;;; ---------------------------------------------------------------------------

(defun chat-pane-lock (frame)
  "FRAME 的面板重画锁：每窗口一把，frame 造出来时就建好（见 GUI.LISP 的 frame 槽）。"
  (frame-chat-pane-lock frame))

(defmacro with-chat-pane-lock ((frame) &body body)
  "在 FRAME 的面板锁下运行 BODY。

对话区、状态行、问题选择框共用同一把不递归的锁；调用点只写语义。持锁时不要再调会拿
同一把锁的刷新函数。"
  `(eikonal.clim.sys:with-lock-held ((chat-pane-lock ,frame))
     ,@body))

(defparameter +chat-transcript-selection-ink+ (eikonal.clim:make-rgb-color 0.80 0.88 1.00)
  "选区底色：主题没有 `region' face 时的回落值。")

(defun chat-transcript-selection-ink ()
  "聊天选区底色：优先主题的 `region' face。"
  (or (with-noted-errors () (eikonal.theme:face-ink :region :background nil))
      +chat-transcript-selection-ink+))

;;; ---------------------------------------------------------------------------
;;; 窗格
;;; ---------------------------------------------------------------------------

(defun chat-surface-pane (frame)
  "FRAME 的聊天 surface 窗格（没有给 NIL）。"
  (and (typep frame 'eikonal) (frame-chat-transcript-surface-pane frame)))

(defun chat-transcript-buffer-shown-p (frame)
  "FRAME 的聊天转录区是否挂在窗口上。"
  (let ((pane (chat-surface-pane frame)))
    (and pane (eikonal.clim:sheet-grafted-p pane))))

(defun chat-transcript-buffer-redraw (frame pane)
  "重画聊天窗格；它还没挂到窗口上时（离屏测试 / 刚造出来）什么也不做。"
  (when (and pane (eikonal.clim:sheet-grafted-p pane))
    (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))

(defun chat-transcript-buffer-focus (frame)
  "把焦点交给对话面板，返回 T。

焦点沿用 `FRAME-CHAT-TRANSCRIPT-ACTIVE` 开关：GUI 的 FIND-APPLICABLE-COMMAND-TABLE
看到它就把按键交给 `CHAT-SURFACE-TABLE`，输入框/编辑区的光标也会在这一帧重画时灭掉。"
  (when (typep frame 'eikonal)
    ;; 进对话区就是离开输入框：目标编辑要取消并恢复草稿，否则下一次回车会把聊到
    ;; 一半的话当成目标提交（2026-11-16 全量审查）。
    (when (eikonal.editor.chat:chat-goal-input-mode-p frame)
      (eikonal.editor.chat:chat-goal-cancel-if-active frame))
    ;; 面板被 Escape 收起来时，先把聊天列放回来，否则焦点标记指向一块看不见的窗格。
    (unless (frame-chat-visible-p frame)
      (set-chat-visible frame t))
    (let ((old (focus-target-caret-pane (eikonal.editor.surface:focus-target frame))))
      (eikonal.editor.surface:focus-frame-on frame :transcript)
      (let ((pane (chat-surface-pane frame)))
      (when pane
        ;; 焦点进来时把光标放到**看得见的地方**：跟底时就是最后一条消息的末尾。
        ;; 光标记在文档开头 (0,0)、而视图滚在底部时，方向键怎么按都在屏幕外，
        ;; 看上去就是「光标不能移动」（用户 2026-11-02 报）。
        ;;
        ;; **但光标已经看得见时别动它**：人刚把光标挪到上面某一行，去输入框打一句、
        ;; 再按 M-↓ 回来，又给跳回末尾 —— 等于白挪（用户 2026-11-02 报）。
        ;;
        ;; 另有一种「看不见」不是滚出视口，而是光标落点根本没有可画的格子
        ;; （(0,0) 这种块起点，CARET-RECT 是 NIL）。只做 ENSURE-VISIBLE 不会把
        ;; 它救回来，所以没有 rect 时直接退回文档末尾（用户 2026-11-24：
        ;; 光标进入对话区就消失）。
        (let ((caret-rect (eikonal.editor.surface:document-surface-caret-rect pane)))
          (unless (and caret-rect
                       (eikonal.editor.surface:document-surface-caret-in-viewport-p pane))
            (when (or (chat-transcript-surface-follow-p pane)
                      (null caret-rect))
              (let* ((session (eikonal.editor.surface:document-surface-session pane))
                     (document (and session (base:session-document session))))
                (when document
                  (with-noted-errors ()
                    (eikonal.editor.surface:document-surface-set-caret
                     pane (doc:document-end-position document))))))
            (eikonal.editor.surface:document-surface-ensure-caret-visible pane)))
        ;; 旧焦点窗格的光标灭掉、对话区亮起、模式行改过来（CH1-C：不整帧重放）。
        (eikonal.editor.surface:refresh-focus-panes frame old pane))
      t))))

(defun chat-transcript-scrolled-up-p (frame)
  "读者是不是翻在旧消息上（不在最新一条）。"
  (let ((pane (chat-surface-pane frame)))
    (and pane (not (chat-transcript-surface-follow-p pane)))))

(defun chat-transcript-caret-at-end-p (pane)
  "PANE 的光标是不是还贴着文档末尾 —— 只有这时才该跟底。

用户 2026-12-11 报「连续按上依然残影，中间还有内容不显示」。实测（活窗口，光标停在
文档 index 934）：每次聊天区刷新滚动量都往前推，`VIEW-STATE-SCROLL' 从 26738 涨到
28297，而光标在屏幕上的 y 从 +737 掉到 -800 —— 视图一直被拽到底部，光标早就不在窗格
里了。于是按上键只是在一块看不见的区域里挪光标、擦不到任何东西（屏上残留方块），
视图又在追底部（中间整片没重绘）。跟底的前提是「读者还在末尾」。"
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (document (and session (base:session-document session)))
         (caret (and session (base:view-state-caret
                              (base:session-view-state session)))))
    (and document caret
         (doc:position<= (doc:document-end-position document) caret))))

(defmethod eikonal.editor.surface:document-surface-caret-moved
    ((pane eikonal.editor.chat:chat-transcript-surface-pane) direction)
  "光标离开文档末尾就停跟底，回到文档末尾就恢复跟底；「人在动」的时刻由默认方法记。

以前只有往**上**走才关 FOLLOW：下一次流式刷新仍把滚动条拉回底部，光标留在上面看不见，
手感就是「按了上，画面又弹回去」（用户 2026-11-11 报）。但左右/下也会把光标移到旧行；
只要它不在文档末尾，下一片流式刷新就不该把视图抢回底部，否则光标会随着刷新消失
（用户 2026-11-24）。

以前往下走也不自动恢复跟底（停跟底后只能按 C-c C-f 或滚到底）。用户 2026-12-16 要
「光标回到页面末尾就自动开始跟随」：现在跟底开关就跟着「光标是否在文档末尾」走，回到
末尾（按 ↓/End/翻回末尾）流式内容就重新自动跟进。"
  (declare (ignore direction))
  (setf (chat-transcript-surface-follow-p pane)
        (chat-transcript-caret-at-end-p pane))
  (call-next-method))

;;; ---------------------------------------------------------------------------
;;; 刷新
;;; ---------------------------------------------------------------------------

(defun chat-minibuffer-reading-p ()
  "minibuffer 那头是不是正在读输入（M-x 读命令名等）。"
  (and (boundp '*reading-extended-command*) *reading-extended-command*))

;;; --- 内容指纹：内容没变就不再整段重排 -------------------------------------------
;;;
;;; 一次整段刷新在 frame 线程上要 200ms 左右（投影 ≈89ms + 重放 ≈100ms，2026-12-14
;;; 实测）。流式期间同一份内容会被反复请求：补拍时钟、显隐同步、切焦点各来一次，
;;; 于是启动那几秒和回合进行中，按键全排在这些重复刷新后面（用户报「刚启动输入框
;;; 打字都卡，等一会就好」）。转录文档是**只追加**的（实时思考/回答在 CHAT-LIVE-PANE，
;;; 投影传 :LIVE NIL），所以条数 + 展开条数 + 窗格高度 + 跟底就能认出「内容没变」。

(defvar *chat-transcript-content-keys* (make-hash-table :test #'eq)
  "FRAME -> 上一次真正整段重排过的内容指纹（见 `CHAT-TRANSCRIPT-CONTENT-CHANGED-P`）。")

(defun chat-transcript-content-key (frame)
  "转录区内容的便宜指纹；拿不到会话/窗格时给 NIL（调用方就不做跳过）。

**不含滚动量**：滚动由 `DOCUMENT-SURFACE-SCROLL-TO` 自己重画，把滚动量算进指纹会让
流式跟底期间每一片分片都换键，缓存立刻失效。"
  ; swallow-ok: 聊天 surface 的缓存键/尺寸探测；失败触发重绘/回落，不丢消息
  (let ((session (ignore-errors (frame-chat-session frame)))
        ; swallow-ok: 聊天 surface 的缓存键/尺寸探测；失败触发重绘/回落，不丢消息
        (pane (ignore-errors (frame-chat-transcript-surface-pane frame))))
    (when (and session pane)
      (list session
            ; swallow-ok: 聊天 surface 的缓存键/尺寸探测；失败触发重绘/回落，不丢消息
            (ignore-errors (eikonal.chat:chat-session-message-count session))
            (let ((state (and (boundp '*chat-expanded-messages*)
                              *chat-expanded-messages*)))
              (and state
                   ; swallow-ok: 聊天 surface 的缓存键/尺寸探测；失败触发重绘/回落，不丢消息
                   (ignore-errors
                     (hash-table-count (eikonal.fold::fold-state-table state)))))
            ; swallow-ok: 聊天 surface 的缓存键/尺寸探测；失败触发重绘/回落，不丢消息
            (ignore-errors (round (eikonal.clim:bounding-rectangle-height pane)))
            (chat-transcript-surface-follow-p pane)
            ;; 实时思考开始时转录末尾会多一条带计时的“思考”占位行；内容指纹要认得它，
            ;; 否则实时框已经展开、窗格高度没变时这次刷新会被当成“内容没变”跳过。
            ; swallow-ok: 聊天 surface 的缓存键/尺寸探测；失败触发重绘/回落，不丢消息
            (ignore-errors
              (eikonal.chat:chat-session-live-reasoning-start session))))))

(defun chat-transcript-content-changed-p (frame)
  "内容指纹与上一次真正重排过的不同就回答 T。"
  (let ((key (chat-transcript-content-key frame)))
    (and key (not (equal key (gethash frame *chat-transcript-content-keys*))))))

(defun note-chat-transcript-content (frame)
  "记下这一次真正重排过的内容指纹（只在画完之后调）。"
  (let ((key (chat-transcript-content-key frame)))
    (when key
      (setf (gethash frame *chat-transcript-content-keys*) key)))
  frame)

(defun refresh-chat-transcript (frame &key follow force-follow full immediate)
  "重画聊天 surface（并更新 `C-c C-t` 的纯文本镜像）。

FOLLOW 是流式刷新的跟底请求：只有光标还在文档末尾时才重新打开跟底（读历史时
别把视图拽走）。FORCE-FOLLOW 是显式「回到最新」（切换会话、助手提问、命令）：先把
光标移到文档末尾再跟底，避免视图贴底而光标留在原处。FULL 为真时先丢掉转录 document
缓存，从会话消息重新建整棵树 —— 流式期间拆开的代码围栏已经写进缓存文档，只重画
不会重新分块。IMMEDIATE 为真时跳过输入让路/间隔限流（用户刚发出去的消息必须立刻
出现），内容指纹没变时仍不重画。"
  ;; 先清「已排队」标记，再决定画不画：读命令名期间跳过重画时也得把标记放下，
  ;; 否则后面每一次流式刷新都以为还有一条在排队，再也不会排新的（实时框就此冻住）。
  (eikonal.clim.sys:with-lock-held ((frame-chat-ui-lock frame))
    (setf (frame-chat-refresh-queued frame) nil))
  ;; 读命令名期间**一律不重画对话区**：M-x 的提示就在那一块，重画会把它盖掉。
  (when (chat-minibuffer-reading-p)
    (return-from refresh-chat-transcript frame))
  ;; 流式限流（用户 2026-12-11「弹出选择框，卡顿太严重，按了很多键隔很久才开始发应」）：
  ;; 以前一条流式记录就整段重画一次，真窗口量到**一次 87ms**（1679 条 record），分片
  ;; 比这密 → frame 线程被占满，按键全排在后面。现在按 max(60ms, 4×上次耗时) 合并；
  ;; 人刚编辑/移光标时整帧让路，停手后由那口钟补画
  ;; （CHAT-TRANSCRIPT-REFRESH-FLUSH，见 CHAT-LIVE-REFRESH.LISP）。
  ;; 显式刷新照旧立刻画：FULL（切会话、回合收尾要重分块）、FORCE-FOLLOW（回到最新）
  ;; 与 IMMEDIATE（用户刚发出去的那条消息必须马上出现，不能等编辑让路窗口过去）。
  (unless (or full force-follow immediate)
    (unless (chat-transcript-refresh-due-p frame (get-internal-real-time))
      (return-from refresh-chat-transcript frame)))
  ;; **内容没变就不再整段重排**：一次整段刷新在 frame 线程上约 200ms（投影 ≈89ms +
  ;; 重放 ≈100ms，2026-12-14 实测）。流式期间同一份内容会被反复请求（补拍时钟、
  ;; 显隐同步、切焦点），启动那几秒尤其密集 —— 按键全排在这些重复刷新后面，用户看到
  ;; 的就是「刚启动打字都卡，等一会就好」。FULL（切会话/回合收尾要重新分块）与
  ;; FORCE-FOLLOW（显式回到最新）照旧立刻刷新。
  (unless (or full force-follow (chat-transcript-content-changed-p frame))
    (return-from refresh-chat-transcript frame))
  (when full
    (setf (frame-chat-transcript-document frame) nil
          (frame-chat-transcript-document-session frame) nil))
  (with-noted-errors () (eikonal.editor.chat:maybe-enable-chat-transcript-surface frame))
  ;; 切会话 / 回合收尾时，实时小窗格的显隐要跟着当前会话走（它显示的是实时槽，
  ;; 不是转录 document）。这一步**在重画之前**：先按需重排聊天列，同一次刷新就按
  ;; 新高度画，不会先画一遍旧尺寸再改。
  (with-noted-errors () (eikonal.editor.chat:chat-live-sync-shown frame))
  ;; 表面 document 原地更新、session 不换（CH1-D），所以这里不用再抢在同步前记末尾。
  (with-noted-errors () (eikonal.editor.chat:update-chat-transcript-buffer frame))
  (let ((pane (chat-surface-pane frame)))
    (when pane
      ;; 显式「回到最新」（切会话/助手提问/命令）：先把光标移到末尾再跟底，否则
      ;; 视图贴底而光标留在原处，又会变成 2026-12-11 那次「光标 y=-800、中间空白」。
      (when force-follow
        (let* ((session (eikonal.editor.surface:document-surface-session pane))
               (document (and session (base:session-document session)))
               (end (and document (doc:document-end-position document))))
          (when end
            (eikonal.editor.surface:document-surface-apply-caret
             pane end :side nil :refresh :none :ensure nil))
          (setf (chat-transcript-surface-follow-p pane) t)))
      ;; 流式 FOLLOW 只有读者还在文档末尾时才重新打开跟底。以前 FOLLOW 一来就设 T，把
      ;; `DOCUMENT-SURFACE-CARET-MOVED' 里「离开末尾就停跟底」当场推翻：视图被拽回
      ;; 底部、光标留在原处（用户 2026-12-11 实测光标屏幕 y 掉到 -800），屏上留下
      ;; 残影、中间整片内容不重绘。光标在末尾时行为和以前完全一样。
      (when (and follow (not force-follow)
                 (chat-transcript-caret-at-end-p pane))
        (setf (chat-transcript-surface-follow-p pane) t))
      ;; 记一次整段重画的耗时：限流间隔靠它自适应（max(60ms, 2×耗时)）。
      (let ((start (get-internal-real-time)))
        (unwind-protect
             (eikonal.editor.chat:chat-transcript-surface-refresh frame)
          (note-chat-transcript-refresh-duration frame start)))
      ;; 整段重放再直画一遍：输出记录的裁剪区可能还停在上一帧的几行上，
      ;; 代码块只画第一行、其余留白就是这种残影（用户 2026-11-11 截图）。
      (when full
        (eikonal.editor.surface:document-surface-repaint-rect pane (eikonal.clim:sheet-region pane)))
      (with-noted-errors () (refresh-ai-status-bar frame))
      (note-chat-transcript-content frame)))
  frame)
