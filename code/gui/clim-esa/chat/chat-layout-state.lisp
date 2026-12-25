;;; 聊天面板的布局/焦点状态：一个快照，一张意图表，一层转移。
;;;
;;; 面板上有四个互相约束的量：
;;;   * 聊天列可见（FRAME-CHAT-VISIBLE-P）
;;;   * 编辑区可见（FRAME-EDITOR-VISIBLE-P）
;;;   * 输入卡片：展开 / 收起（FRAME-CHAT-COMPOSER-EXPANDED-P；收起可能只剩任务条或 0 行）
;;;   * 焦点：编辑区 / 对话区 / 输入框（FOCUS-TARGET）
;;;
;;; **写只有一个入口**：`CHAT-LAYOUT-INTENT`。用户动作先翻成一个意图，意图再决定动哪
;;; 几个量；别处不再自己拼 SET-CHAT-VISIBLE / SET-EDITOR-VISIBLE / SET-EXPANDED /
;;; (SETF FOCUS-TARGET)（2026-11-21 收口：之前 9 个入口各拼一套，「回聊天」的两条路
;;; 一条展开卡片、一条不展开，用户说「像拼凑的」）。
;;;
;;; | 意图             | 谁按                                     | 聊天列 | 编辑区 | 卡片 | 焦点 |
;;; | :TYPE            | 点输入框/展开卡片留白、C-M-R、目标编辑、M-x | 放回   | 不动   | 展开 | 输入框 |
;;; | :TO-CHAT         | M-左、M-上（编辑区）                       | 放回   | 不动   | 不动 | 能收字的那个（收着就给对话区） |
;;; | :TO-TRANSCRIPT   | C-c C-p、Shift-Tab、M-上（输入框）         | 放回   | 不动   | 不动 | 对话区 |
;;; | :TO-EDITOR       | M-右、M-下（输入框）、Esc（对话区·输入收着） | 不动   | 放回   | 不动 | 编辑区 |
;;; | :TOGGLE-EDITOR   | Esc（输入框）                              | 放回   | 开/收  | 不动 | 开：编辑区；收：留原处 |
;;; | :TOGGLE-CHAT     | Esc（编辑区）                              | 开/收  | 保证开 | 不动 | 放回：进聊天（收着就给对话区）；收起：编辑区 |
;;; | :TURN-END        | 回合结束（COM-CHAT-COMPOSER-RESTORE）      | 不动   | 不动   | 展开 | 对话区→输入框；其它不动 |
;;;
;;; 三条不变量（审计按「意图 × 起始状态」验，见 CHECK-CHAT-SURFACE）：
;;;   1. 两列不能都不可见；
;;;   2. 焦点永不落在不可见 / 0 行的窗格上；
;;;   3. 卡片只因 `:TYPE` 展开 —— **导航永不展开**（用户 2026-11-21 定：M-左 只搬
;;;      焦点，想打字走点输入框/展开卡片留白 / C-M-R）；点任务条不触发 :TYPE。
;;;
;;; 低层仍留 `CHAT-LAYOUT-TRANSITION`（`:START-TYPING` / `:STOP-TYPING` / `:RESTORE`）：
;;; 那是 CHAT-INPUT-START-TYPING / CHAT-COMPOSER-COLLAPSE 用的「推一格状态」，不面向
;;; 用户动作；用户动作一律走意图。
;;;
;;; `C-x e` 是例外，且是**有意的**：它只改布局、不搬焦点（开着编辑器继续在聊天里打字）。
;;; `Esc`（输入框）才是「开编辑区、字交过去」。
(cl:in-package #:eikonal.editor.chat)

;; 输入框/对话区的机械动作在别的文件里（CHAT-INPUT 在本文件之后加载）：先声明签名，
;; 免得编译期一堆 undefined function。
(declaim (ftype (function (t) t) eikonal.editor.chat:chat-input-focus)
         (ftype (function (t) t) eikonal.editor.chat:chat-input-start-typing)
         (ftype (function (t) t) eikonal.editor.chat:chat-input-leave)
         (ftype (function (t) t) eikonal.editor.chat:chat-input-toggle-editor)
         (ftype (function (t) t) eikonal.editor.chat:chat-transcript-buffer-focus)
         (ftype (function (t) t) eikonal.editor.chat:chat-transcript-buffer-shown-p)
         ;; 下面几个意图互相调用（:TURN-END 会再叫 :TYPE）。
         (ftype (function (t t) t) chat-layout-intent))

(defstruct (chat-layout (:constructor %make-chat-layout))
  "一帧聊天布局的只读快照；字段与画面上那几块一一对应。"
  (visible nil)
  (composer-expanded nil)
  (input-hidden t)
  (focus nil)
  (editor-visible nil)
  (transcript-shown nil))

(defun chat-layout (frame)
  "FRAME 的聊天布局快照；不是 eikonal frame 时答 NIL。

只读既有信号，不新增状态：`INPUT-HIDDEN` 就是 COMPOSE-SPACE 那一套的答案
（`CHAT-COMPOSER-INPUT-LINES`，`:PEEK`，命令路径里不碰后端），其余是四个访问器。
改一个量只走 `CHAT-LAYOUT-INTENT`。
"
  (when (typep frame 'eikonal)
    (let ((composer (frame-chat-composer frame)))
      (%make-chat-layout
       :visible (frame-chat-visible-p frame)
       :composer-expanded (frame-chat-composer-expanded-p frame)
       :input-hidden (and composer
                          (zerop (eikonal.editor.chat:chat-composer-input-lines composer)))
       :focus (eikonal.editor.surface:focus-target-kind (eikonal.editor.surface:focus-target frame))
       :editor-visible (frame-editor-visible-p frame)
       :transcript-shown (eikonal.editor.chat:chat-transcript-buffer-shown-p frame)))))

(defun chat-pane-live-p (pane)
  "PANE 现在接在布局里吗；NIL 表示它被摘下了窗格树（聊天列收起时整列都这样）。

摘下来之后没有 port：量宽度、取 layout、写输出都会报 `Sheet ... is not grafted`。
凡是「量 / 画 / 滚」之前都先问这一条，别每处各写一遍（用户 2026-11-21 在终端见过
两行这种错，见 CHAT-FIT-PROCESS-SUMMARY / CHAT-TRANSCRIPT-SURFACE-SCROLL-BOTTOM）。"
  (and pane (eikonal.clim:sheet-grafted-p pane) t))

(defun chat-composer-input-hidden-p (frame)
  "输入卡片收着、输入区一行都没有：回合在跑，字没有地方可打（兼容入口）。

答案由 `CHAT-LAYOUT` 算（见那里的 `INPUT-HIDDEN`），这里只把快照读回来；布局与
「输入框看不见」因此永远是同一份判断。
"
  (let ((layout (chat-layout frame)))
    (and layout (chat-layout-input-hidden layout))))

(defun chat-layout-input-focusable-p (frame)
  "输入卡片现在收得了字吗：聊天列可见、卡片展开、输入区不是 0 行。

导航路径（Esc、面板回输入框）只看这一个判断；想打字的路走 `CHAT-LAYOUT-INTENT :TYPE`，
它会先展开。两者分开正是用户 2026-11-19 报的「思考的时候按 ESC，输入框重新出现」的
修法 —— 判断从命令返回值搬到这里，审计可以直接看。
"
  (let ((layout (chat-layout frame)))
    (and layout
         (chat-layout-visible layout)
         (chat-layout-composer-expanded layout)
         (not (chat-layout-input-hidden layout))
         (chat-input-usable-p frame)
         t)))

;;; ---------------------------------------------------------------------------
;;; 低层：推一格状态（只给输入框 / 卡片的机械动作用）
;;; ---------------------------------------------------------------------------

(defun chat-layout-transition (frame transition)
  "把 FRAME 的聊天布局推进一步；返回值只表示「执行了这个转移」。

  `:START-TYPING`  「我要打字」：放回聊天列（如果收着）→ 展开卡片 → 焦点给输入框。
                  机械动作是 CHAT-INPUT-START-TYPING；面向用户的那一层是
                  `CHAT-LAYOUT-INTENT :TYPE`（它再加一次局部重画）。
  `:STOP-TYPING`   卡片收起（发完一条），返回 SET-EXPANDED 的「有没有变」。
  `:RESTORE`       卡片展开（回合结束），返回「有没有变」。

写仍然调用原 setter；这里只负责顺序与前置条件，所以任何一条转移都不会出现「先设了
焦点、卡片还是 0 行」这种半截状态。
"
  (case transition
    (:start-typing
     (unless (frame-chat-visible-p frame)
       (set-chat-visible frame t))
     (eikonal.editor.chat:chat-composer-set-expanded frame t)
     (eikonal.editor.surface:focus-frame-on frame :input)
     t)
    (:stop-typing
     (eikonal.editor.chat:chat-composer-set-expanded frame nil))
    (:restore
     (eikonal.editor.chat:chat-composer-set-expanded frame t))
    (t
     (error "未知的聊天布局转移：~s" transition))))

;;; ---------------------------------------------------------------------------
;;; 意图：用户动作唯一的那一层
;;; ---------------------------------------------------------------------------

(defun chat-layout-show-chat (frame)
  "把聊天列放回来（已经开着就不动），返回 T。"
  (unless (frame-chat-visible-p frame)
    (set-chat-visible frame t))
  t)

(defun chat-layout-show-editor (frame)
  "把编辑区放回来（已经开着就不动），返回 T。"
  (unless (frame-editor-visible-p frame)
    (set-editor-visible frame t))
  t)

(defun chat-layout-to-chat (frame)
  "去聊天：放回聊天列，焦点交给**现在收得了字的那块**；收不了字就给对话区。

不展开卡片（用户 2026-11-21）：导航只搬焦点，想打字走 `:TYPE`。所以「思考中按 M-左」
得到的是「面板回来、光标在对话区」，不是「输入框又冒出来」。返回 T/NIL 表示焦点有没有
落到聊天里；聊天区还没建出来时给 NIL，调用方自己决定要不要退到编辑区。"
  (chat-layout-show-chat frame)
  (or (eikonal.editor.chat:chat-input-focus frame)
      (and (eikonal.editor.chat:chat-transcript-buffer-shown-p frame)
           (eikonal.editor.chat:chat-transcript-buffer-focus frame))
      nil))

(defun chat-layout-to-transcript (frame)
  "去对话区：放回聊天列，焦点给转录 surface。还没建出来时给 NIL。"
  (chat-layout-show-chat frame)
  (and (eikonal.editor.chat:chat-transcript-buffer-shown-p frame)
       (eikonal.editor.chat:chat-transcript-buffer-focus frame)))

(defun chat-layout-to-editor (frame)
  "回编辑区：编辑区收着就先放回来，再把字交给它。

和 `:TO-CHAT` 对称：M-左 会把聊天列放回来，M-右 也会把编辑区放回来 —— 以前这里只
提示「C-x e」，于是同一个方向键在两边行为不一样（2026-11-21 收口）。"
  (chat-layout-show-editor frame)
  (eikonal.editor.chat:chat-input-leave frame)
  t)

(defun chat-layout-toggle-chat (frame)
  "开/收聊天列（Esc 在编辑区）。

放回来时**光标跟着进聊天**（用户 2026-11-21 晚间，取代当天早些时候「只还宽度」的口径）：
落点复用 `:TO-CHAT` —— 输入框收得了字就去输入框，收着（回合在跑）就去对话区。收起时
焦点留在编辑区。"
  (let ((was-open (frame-chat-visible-p frame)))
    (set-chat-visible frame (not was-open))
    (unless (frame-editor-visible-p frame)
      (set-editor-visible frame t))
    (if was-open
        (eikonal.editor.surface:focus-frame-on frame :editor)
        (chat-layout-to-chat frame))
    t))

(defun chat-layout-toggle-editor (frame)
  "开/收编辑区（Esc 在输入框）：开的时候把字交过去，收的时候焦点留在原处。"
  (eikonal.editor.chat:chat-input-toggle-editor frame)
  t)

(defun chat-layout-turn-end (frame)
  "回合结束：卡片展开；光标原在对话区就交回输入框。

用户 2026-11-15：自动抢焦点会打断正在敲的字（编辑区）；用户 2026-12-17：思考时人在读
对话，答完再把光标交回输入框。编辑区/输入框里的焦点不动。
"
  (let ((return-to-input-p (eq (frame-chat-focus frame) :transcript)))
    (chat-layout-transition frame :restore)
    (when return-to-input-p
      (eikonal.editor.chat:chat-input-start-typing frame)))
  t)

(defun chat-layout-intent (frame intent)
  "聊天面板状态的**唯一写入口**：把用户意图 INTENT 推进一步，返回 T/NIL。

七个意图与它们的完整效果见文件头的表。FRAME 不是 eikonal frame 时什么也不做。
"
  (when (typep frame 'eikonal)
    (ecase intent
      (:type (progn (eikonal.editor.chat:chat-input-start-typing frame) t))
      (:to-chat (chat-layout-to-chat frame))
      (:to-transcript (chat-layout-to-transcript frame))
      (:to-editor (chat-layout-to-editor frame))
      (:toggle-editor (chat-layout-toggle-editor frame))
      (:toggle-chat (chat-layout-toggle-chat frame))
      (:turn-end (chat-layout-turn-end frame)))))
