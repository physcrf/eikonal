;;; 聊天面板上方的 dock：目标条（goal bar）、计划徽章（plan chip）、待办摘要。
;;;
;;; 照 DSH Web 的 composer 上下文卡片做，但落在这棵树自己的几何里：dock 是聊天 vrack 里
;;; **状态行与输入卡片之间**的一条固定高度窗格。一行显示当前会话的协作状态，没有内容时
;;; 写一行用法提示，而不是把高度收成 0。
;;;
;;; **为什么固定一行、不做动态高度**：`CLIM.STREAM-PANE` 的 COMPOSE-SPACE 把输出历史
;;; 算成 min-height，目标清掉后即使把用户高度设成 0，vrack 仍可能按旧的最小高度留着
;;; （实测 region 停在旧值）；把窗格从 rack 上摘下来再按新高度接回去，布局也不一定重算。
;;; 固定一行没有这个问题，而且「目标 / 计划 / 待办」本来就可以并成一句：目标正文 + 计划
;;; 徽章 + 待办计数，比三张卡片更省输入框上面的地方。
;;;
;;; 数据全部来自 `CHAT-BACKEND-STATUS' 的 `:GOAL' / `:PLAN' / `:TODOS' 三个字段
;;; （见 EIKONAL.CHAT.HARNESS 的 HARNESS-STATUS.LISP），写操作走两个命令泛函
;;; （CHAT-BACKEND-GOAL-COMMAND / CHAT-BACKEND-SET-PLAN-MODE）。
;;;
;;; 交互：
;;;
;;;   * 计划徽章：点「计划」按钮退出计划模式（DSH 的 chip 也是这个动作）；
;;;   * 目标条：暂停 / 恢复 / 编辑 / 清除四个按钮，编辑走迷你缓冲；
;;;   * `/goal …`、`/plan …`、`/todo` 在输入框里直接执行，不花模型回合
;;;     （输入框那一侧见 CHAT-INPUT.LISP 的 CHAT-INPUT-SEND）。
;;;
;;; 命令与点击的处理在 CHAT-GOAL-COMMANDS.LISP：绘制只算「这一帧画什么」，写后端、
;;; 读迷你缓冲是另一半。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 尺寸与外观
;;; ---------------------------------------------------------------------------

(defparameter +chat-dock-row-height+ (round (* 34 *ui-scale*))
  "dock 那一行的高度（像素）：22pt 字一行加一点上下气口。")

(defparameter +chat-dock-padding+ (round (* 4 *ui-scale*))
  "dock 上下各留的像素。")

(defparameter +chat-dock-height+ (+ (* 2 +chat-dock-padding+)
                                    +chat-dock-row-height+)
  "dock 固定高度：一行字 + 上下留白。**不随内容变化**，见文件头。")

(defparameter +chat-dock-margin+ (round (* 16 *ui-scale*))
  "dock 文字离面板左沿的像素：与对话区正文、状态行同一个 16。")

(defparameter +chat-dock-right-margin+
    (+ +chat-dock-margin+ +chat-transcript-right-ink-slack+)
  "dock 右边留的像素：16 + 墨外溢余量，跟输入卡片 / 正文页区对齐。")

(defparameter +chat-dock-button-gap+ (round (* 10 *ui-scale*))
  "同一行里两个按钮之间的缝。")

(defparameter +chat-dock-empty-hint+
  "目标 / 计划 / 待办：/goal · /plan · /todo"
  "dock 没有内容时写的用法提示：一行就把三条命令教了。")

(defparameter +chat-dock-text-style+
  (eikonal.clim:make-text-style :fix :roman (max 14 (round (* 22 *ui-scale*))))
  "dock 的字号：与 AI 状态栏 / 状态行统计同一档。")

(defun chat-dock-default-ink ()
  (eikonal.rich-text:content-face-ink :default eikonal.clim:+black+))

(defun chat-dock-meta-ink ()
  (eikonal.rich-text:content-face-ink :shadow eikonal.clim:+gray40+))

(defun chat-dock-link-ink ()
  (eikonal.rich-text:content-face-ink :link eikonal.clim:+blue+))

(defun chat-dock-phase-ink (phase)
  "目标阶段对应的墨色：进行中黑、暂停/受阻灰。"
  (if (eq phase :active) (chat-dock-default-ink) (chat-dock-meta-ink)))

;;; ---------------------------------------------------------------------------
;;; 窗格
;;; ---------------------------------------------------------------------------

(defclass chat-dock-pane (eikonal.clim:application-pane)
  ((%rows :initform nil :accessor chat-dock-rows)
   (%regions :initform nil :accessor chat-dock-regions))
  (:default-initargs
   :background eikonal.clim:+white+
   :text-style +chat-dock-text-style+
   :height +chat-dock-height+
   :min-height +chat-dock-height+
   :max-height +chat-dock-height+
   :display-function 'display-chat-dock
   :display-time t
   :incremental-redisplay nil)
  (:documentation
   "目标 / 计划 / 待办那条 dock。ROWS 是已经算好的行（见 CHAT-DOCK-ROWS-FOR），
REGIONS 是这一帧画出来的可点区。"))

(defmethod eikonal.clim:compose-space ((pane chat-dock-pane)
                                       &key width height)
  "dock 固定一行高，**不按输出历史**（见文件头）。
宽度交给父 rack：min 1、max 填满。"
  (declare (ignore width height))
  (eikonal.clim:make-space-requirement
   :width 1 :min-width 1 :max-width eikonal.clim:+fill+
   :height +chat-dock-height+
   :min-height +chat-dock-height+
   :max-height +chat-dock-height+))

(defun make-chat-dock-pane ()
  (eikonal.clim:make-pane 'chat-dock-pane))

;;; ---------------------------------------------------------------------------
;;; 行：纯数据，审计直接调
;;; ---------------------------------------------------------------------------

(defun chat-dock-goal-buttons (goal)
  "目标条右侧的按钮：暂停/恢复按阶段与激活状态挑，编辑、清除总在。"
  (let* ((phase (getf goal :phase))
         (activation (getf goal :activation))
         (buttons '()))
    (cond
      ((eq phase :active)
       (if (eq activation :armed)
           (push (list :kind :goal :action :pause :label "暂停") buttons)
           (push (list :kind :goal :action :resume :label "恢复") buttons)))
      ((member phase '(:paused :blocked))
       (push (list :kind :goal :action :resume :label "恢复") buttons)))
    (push (list :kind :goal :action :edit :label "编辑") buttons)
    (push (list :kind :goal :action :clear :label "清除") buttons)
    (nreverse buttons)))

(defun chat-dock-todo-summary (todos)
  "待办那一截：`待办 1/3 · 正在做的那条'。"
  (let* ((total (length todos))
         (done (count :completed todos :key (lambda (todo) (getf todo :status))))
         (current (or (find :in-progress todos
                            :key (lambda (todo) (getf todo :status)))
                      (find :pending todos
                            :key (lambda (todo) (getf todo :status))))))
    (format nil "待办 ~d/~d~@[ · ~a~]"
            done total (and current (getf current :content)))))

(defun chat-dock-rows-for (status)
  "把 CHAT-BACKEND-STATUS 的 plist 翻成 dock 的行。

**一行**，各部分用 `  ·  ` 隔开：计划（开着或正在切换时）、目标（不是 `complete' 时；
完成的目标是历史，DSH 的 GoalBar 也不画）、待办（非空时）。有内容时返回一个元素的
列表，没有内容时 NIL —— 绘制那一层在没有行时写用法提示。

纯函数：审计不建窗口也能验这些口径。"
  (let ((plan (getf status :plan))
        (goal (getf status :goal))
        (todos (getf status :todos))
        (parts '())
        (buttons '()))
    (when (and plan (or (getf plan :active) (getf plan :pending)))
      (push (if (getf plan :pending)
                "计划模式切换中…"
                "计划模式已开启")
            parts)
      (push (list :kind :plan :action :off
                  :label (if (getf plan :pending) "计划…" "计划"))
            buttons))
    (when (and goal (not (eq (getf goal :phase) :complete)))
      (push (format nil "目标 · ~a · ~a"
                    (case (getf goal :phase)
                      (:active "进行中")
                      (:paused "已暂停")
                      (:blocked "受阻")
                      (t (string-downcase
                          (symbol-name (getf goal :phase)))))
                    (getf goal :objective))
            parts)
      (setf buttons (append (chat-dock-goal-buttons goal) buttons)))
    (when (and todos (plusp (length todos)))
      (push (chat-dock-todo-summary todos) parts))
    (when parts
      (list (list :kind :dock
                  :text (format nil "~{~a~^  ·  ~}" (nreverse parts))
                  :buttons buttons)))))

;;; ---------------------------------------------------------------------------
;;; 画
;;; ---------------------------------------------------------------------------

(defun chat-dock-string-width (pane string)
  (eikonal.clim:stream-string-width pane string))

(defun chat-dock-fit-text (pane text width)
  "把 TEXT 截到 WIDTH 像素以内，末尾补省略号。"
  (if (or (<= width 0) (<= (chat-dock-string-width pane text) width))
      text
      (let ((low 0) (high (length text)))
        (loop while (< low high)
              for middle = (ceiling (+ low high) 2)
              do (if (<= (chat-dock-string-width pane (subseq text 0 middle)) width)
                     (setf low middle)
                     (setf high (1- middle))))
        (concatenate 'string (subseq text 0 (max 1 (1- low))) "…"))))

(defun chat-dock-button-label (label)
  (format nil "[~a]" label))

(defun chat-dock-draw-row (pane row y)
  "画 ROW 在 Y（行顶）这一行；按钮区间记进 `CHAT-DOCK-REGIONS'。"
  (let* ((buttons (getf row :buttons))
         (right (- (or (round (eikonal.clim:bounding-rectangle-width pane))
                       *window-width*)
                   +chat-dock-right-margin+))
         (x +chat-dock-margin+)
         (center-y (+ y (floor +chat-dock-row-height+ 2)))
         (button-width (loop for button in buttons
                             sum (+ (chat-dock-string-width
                                     pane (chat-dock-button-label
                                           (getf button :label)))
                                    +chat-dock-button-gap+)))
         (text-width (max 0 (- right x button-width)))
         (text (chat-dock-fit-text pane (or (getf row :text) "") text-width))
         (ink (chat-dock-default-ink)))
    (eikonal.clim:draw-text* pane text x center-y
                             :align-y :center :ink ink)
    (incf x (+ (chat-dock-string-width pane text) +chat-dock-button-gap+))
    (dolist (button buttons)
      (let* ((label (chat-dock-button-label (getf button :label)))
             (width (chat-dock-string-width pane label)))
        (eikonal.clim:draw-text* pane label x center-y
                                 :align-y :center :ink (chat-dock-link-ink))
        (push (list :kind (getf button :kind)
                    :action (getf button :action)
                    :x1 x :x2 (+ x width)
                    :y1 y :y2 (+ y +chat-dock-row-height+))
              (chat-dock-regions pane))
        (incf x (+ width +chat-dock-button-gap+))))))

(defun display-chat-dock (frame pane)
  "把 dock 画出来；没有行时写一行用法提示（但窗格高度不变）。"
  (declare (ignore frame))
  (setf (chat-dock-regions pane) nil)
  (let ((rows (chat-dock-rows pane)))
    (if rows
        (loop for row in rows
              for index from 0
              for y = (+ +chat-dock-padding+
                         (* index +chat-dock-row-height+))
              do (chat-dock-draw-row pane row y))
        (eikonal.clim:draw-text* pane +chat-dock-empty-hint+
                                 +chat-dock-margin+
                                 (+ +chat-dock-padding+
                                    (floor +chat-dock-row-height+ 2))
                                 :align-y :center
                                 :ink (chat-dock-meta-ink)))))

;;; ---------------------------------------------------------------------------
;;; 刷新
;;; ---------------------------------------------------------------------------

(defun chat-dock-status (frame)
  "当前会话的后端状态；没有会话 / 后端时给 NIL。"
  (let* ((session (and (typep frame 'eikonal) (frame-chat-session frame)))
         (backend (and session (eikonal.chat:chat-session-backend session))))
    (when (and session backend)
      (eikonal.chat:chat-backend-status backend session))))

(defun refresh-chat-dock (frame)
  "重算 dock 的行并重画；高度固定，不碰布局。

没有内容时照样重画：那一行会显示用法提示（`/goal · /plan · /todo`），比留一条空白
更容易发现这些命令。"
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-dock frame)))
         (status (and pane (chat-dock-status frame)))
         (rows (and pane (chat-dock-rows-for status))))
    (when pane
      (setf (chat-dock-rows pane) rows)
      (when (eikonal.clim:sheet-grafted-p pane)
        (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))
    (length rows)))
