;;; 聊天面板的布局/焦点状态：一个快照，一个判断，两个转移。
;;;
;;; 面板有五个互相约束的量：聊天列可见、输入卡片展开、输入区还剩几行、焦点归谁、
;;; 转录区是否占着编辑窗格。它们以前由 CHAT-INPUT-FOCUS / FRAME-CHAT-VISIBLE-P /
;;; COMPOSE-SPACE 各自读取，Esc 那条路甚至用「命令返回值是不是 NIL」当分支 ——
;;; 状态机只存在于 interaction-state.md 与审计里。
;;;
;;; 这里给它们一个拥有者：
;;;   * `CHAT-LAYOUT`       读：五个量一次的只读快照；
;;;   * `CHAT-LAYOUT-INPUT-FOCUSABLE-P`  导航路径唯一的「收得了字吗」判断；
;;;   * `CHAT-LAYOUT-TRANSITION`        写：两个用户可见的状态推进。
;;; 底层 setter（SET-CHAT-VISIBLE / CHAT-COMPOSER-SET-EXPANDED / FOCUS-TARGET /
;;; SET-EDITOR-VISIBLE）仍留在原文件，这里只规定顺序与前置条件，不新增第二份真相。
(cl:in-package #:eikonal.editor.base)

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
改一个量仍然只走原来那个函数。
"
  (when (typep frame 'eikonal)
    (let ((composer (frame-chat-composer frame)))
      (%make-chat-layout
       :visible (frame-chat-visible-p frame)
       :composer-expanded (frame-chat-composer-expanded-p frame)
       :input-hidden (and composer
                          (zerop (chat-composer-input-lines composer)))
       :focus (focus-target-kind (focus-target frame))
       :editor-visible (frame-editor-visible-p frame)
       :transcript-shown (chat-transcript-buffer-shown-p frame)))))

(defun chat-composer-input-hidden-p (frame)
  "输入卡片收着、输入区一行都没有：回合在跑，字没有地方可打（兼容入口）。

答案由 `CHAT-LAYOUT` 算（见那里的 `INPUT-HIDDEN`），这里只把快照读回来；布局与
「输入框看不见」因此永远是同一份判断。
"
  (let ((layout (chat-layout frame)))
    (and layout (chat-layout-input-hidden layout))))

(defun chat-layout-input-focusable-p (frame)
  "输入卡片现在收得了字吗：聊天列可见、卡片展开、输入区不是 0 行。

导航路径（Esc、面板回输入框）只看这一个判断；想打字的路走 `CHAT-INPUT-START-TYPING`，
它会先展开。两者分开正是用户 2026-11-19 报的「思考的时候按 ESC，输入框重新出现」的
修法 —— 判断从命令返回值搬到这里，审计可以直接看。
"
  (let ((layout (chat-layout frame)))
    (and layout
         (chat-layout-visible layout)
         (chat-layout-composer-expanded layout)
         (not (chat-layout-input-hidden layout))
         t)))

(defun chat-layout-transition (frame transition)
  "把 FRAME 的聊天布局推进一步；返回值只表示「执行了这个转移」。

  `:START-TYPING`  「我要打字」：放回聊天列（如果收着）→ 展开卡片 → 焦点给输入框。
                  点卡片 / 点任务条 / C-M-R / M-方向键 / 目标编辑 / 回合结束恢复都走它。
  `:SHOW-EDITOR`   打开编辑区（已经开着就不动）。焦点与重画仍由 CHAT-INPUT-LEAVE
                  负责：它要先拿到旧焦点窗格才能只重画三块。

写仍然调用原 setter；这里只负责顺序与前置条件，所以任何一条转移都不会出现「先设了
焦点、卡片还是 0 行」这种半截状态。
"
  (case transition
    (:start-typing
     (unless (frame-chat-visible-p frame)
       (set-chat-visible frame t))
     (chat-composer-set-expanded frame t)
     (setf (focus-target frame) :input)
     t)
    (:show-editor
     (unless (frame-editor-visible-p frame)
       (set-editor-visible frame t))
     t)
    ;; 卡片收起/放回也走这里：返回 SET-EXPANDED 的「有没有变」，调用方据此决定
    ;; 要不要补一次重排（见 COM-CHAT-COMPOSER-HIDE）。
    (:stop-typing
     (chat-composer-set-expanded frame nil))
    (:restore
     (chat-composer-set-expanded frame t))
    (t
     (error "未知的聊天布局转移：~s" transition))))
