;;;; chat-task-bar.lisp --- 输入框收起后，原位那条「目标 / 待办 / 计划」任务条。
;;;;
;;;; 用户 2026-11-15 要「输入完成之后输入框就收起；如果有目标等任务，就在原位置显示任务条，
;;;; 格式参考 dsh web」。格式取自 dsh web 的 composer dock：
;;;;
;;;;   packages/client/ui-goal/src/client/GoalBar.tsx      —— 图标 + 阶段标签 + 目标正文 +
;;;;                                                        暂停/恢复/编辑/清除四个图标动作
;;;;   packages/client/ui-conversation/.../TodoPanel.tsx   —— 「1/4 completed · 当前条目」
;;;;
;;;; 这里把它们并成一行（Eikonal 的聊天列只有 560 宽，拆成两张卡会把对话区挤没）：
;;;;
;;;;   [靶心] 进行中的目标  目标正文（超出省略）   待办 2/5  计划  [⏸] [✎] [🗑]
;;;;
;;;; * 图标与阶段标签照 dsh web 的措辞：进行中的目标 / 待继续的目标（disarmed）/
;;;;   已暂停的目标 / 受阻的目标；完成的目标不显示。
;;;; * 动作只属于**目标**（暂停、恢复、编辑、清除），和 dsh web 一致；没有目标时只有
;;;;   待办/计划两段文字，不带动作。
;;;; * 点条上任何**不是动作按钮**的地方 = 展开输入框并聚焦（见 CHAT-INPUT-START-TYPING）。
;;;; * 什么时候显示由 CHAT-TASK-BAR-VISIBLE-P 决定：输入卡片收着、而且确实有任务。
;;;;
;;;; 数据走 `CHAT-BACKEND-STATUS` 的 `:GOAL` / `:PLAN` / `:TODOS`（和顶栏同一份投影），
;;;; 每秒最多问后端一次（见 CHAT-BACKEND-STATUS-CACHED）。

(cl:in-package #:eikonal.editor.chat)

(defparameter +chat-task-bar-text-scale+ 0.8
  "任务条文字相对正文的缩放。dsh web 是 13px 正文配 16px 页面（0.81），照这个比例。")

(defun chat-task-bar-text-style ()
  (eikonal.clim:make-text-style
   :sans-serif :roman (max 10 (round (* +chat-task-bar-text-scale+ *font-size*)))))

(defparameter +chat-task-bar-pad-x+ (round (* 12 *ui-scale*))
  "任务条内容离卡片内沿的左右留白。")

(defparameter +chat-task-bar-gap+ (round (* 8 *ui-scale*))
  "任务条里相邻两段之间的缝。")

(defparameter +chat-task-bar-glyph-size+ (round (* 18 *ui-scale*))
  "行首图标（靶心 / 清单 / 旗子）的方框边长。")

(defparameter +chat-task-bar-icon-size+ (round (* 15 *ui-scale*))
  "动作按钮里那个图标画多大。")

(defparameter +chat-task-bar-button-size+ (round (* 24 *ui-scale*))
  "动作按钮的命中方框边长（比图标大一圈，好点）。")

(defparameter +chat-task-bar-button-gap+ (round (* 6 *ui-scale*))
  "动作按钮之间的缝。")

(defparameter +chat-task-bar-chip-gap+ (round (* 10 *ui-scale*))
  "文字段与状态小标签（待办 2/5、计划）之间的缝。")

(defparameter +chat-task-bar-detail-min-width+ (round (* 44 *ui-scale*))
  "目标正文至少留这么宽才画；再窄就只剩省略号，不如不画，把地方让给标签。")

;;; ---------------------------------------------------------------------------
;;; 数据：后端状态的缓存与任务条内容
;;; ---------------------------------------------------------------------------

(defparameter +chat-status-cache-seconds+ 1.0
  "后端状态（目标/计划/待办）最多缓存多久。顶栏一秒刷一次，任务条搭同一趟车。")

(defun chat-backend-status-cached (frame &key force peek)
  "FRAME 当前会话的后端状态 plist；最多每 +CHAT-STATUS-CACHE-SECONDS+ 秒问一次后端。

PEEK 为真时**只用缓存**，过期也不问 —— 布局/绘制路径用这个：COMPOSE-SPACE、
ALLOCATE-SPACE 里不能去敲后端（那可能是几十毫秒的投影查询）。没缓存就给 NIL，
下一拍 tick 会填上。

缓存按会话认：换了会话立刻重问，不会把上一条对话的目标画到这一条上。"
  (when (typep frame 'eikonal)
    (let* ((session (frame-chat-session frame))
           (backend (and session (eikonal.chat:chat-session-backend session)))
           (now (get-internal-real-time))
           (cache (frame-chat-status-cache frame))
           (fresh (and cache
                       (eq (getf cache :session) session)
                       (<= (- now (getf cache :time))
                           (* +chat-status-cache-seconds+
                              internal-time-units-per-second)))))
      (cond
        ((null session) nil)
        ((and fresh (not force)) (getf cache :status))
        (peek (and cache (eq (getf cache :session) session) (getf cache :status)))
        (t
         (let ((status (and backend
                            (with-noted-errors ()
                              (eikonal.chat:chat-backend-status backend session)))))
           (setf (frame-chat-status-cache frame)
                 (list :time now :session session :status status))
           status))))))

(defun chat-task-bar-goal-label (goal)
  "目标条上的阶段标签，措辞照 dsh web 的中文字典；完成的目标没有标签。"
  (case (getf goal :phase)
    (:active (if (eq (getf goal :activation) :disarmed)
                 "待继续的目标"
                 "进行中的目标"))
    (:paused "已暂停的目标")
    (:blocked "受阻的目标")
    (t nil)))

(defun chat-task-bar-todo-done-count (todos)
  (count :completed todos :key (lambda (todo) (getf todo :status))))

(defun chat-task-bar-todo-fraction (model)
  "0..1 completion fraction carried by MODEL, or 0 when it has no todos."
  (let ((total (getf model :todo-total))
        (done (getf model :todo-done)))
    (if (and total (plusp total))
        (/ (min done total) total)
        0)))

(defun chat-task-bar-todo-current (todos)
  "当前该做的那条待办：第一条 in-progress，没有就第一条 pending。"
  (or (find :in-progress todos :key (lambda (todo) (getf todo :status)))
      (find :pending todos :key (lambda (todo) (getf todo :status)))))

(defun chat-task-bar-plan-label (plan)
  "计划模式标签；没开就不画。"
  (when (and plan (or (getf plan :active) (getf plan :pending)))
    (if (getf plan :pending) "计划…" "计划")))

(defun chat-task-bar-model (frame &key peek)
  "任务条要显示的内容；没有任何任务时给 NIL。

    (:kind :goal|:todos|:plan  :label 主标签  :detail 正文（可省略）
     :todo-chip \"待办 2/5\"     :plan  \"计划\")

优先级：目标 > 待办 > 计划（dsh web 的顺序也是 GoalBar 在 TodoPanel 上面）。"
  (let* ((status (chat-backend-status-cached frame :peek peek))
         (goal (getf status :goal))
         (plan (getf status :plan))
         (todos (getf status :todos))
         (goal-label (and goal (chat-task-bar-goal-label goal)))
         (plan-label (chat-task-bar-plan-label plan))
         (todos-p (and todos (plusp (length todos)))))
    (cond
      (goal-label
       (list :kind :goal
             :label goal-label
             :detail (getf goal :objective)
             :todo-chip (and todos-p
                             (format nil "待办 ~d/~d"
                                     (chat-task-bar-todo-done-count todos)
                                     (length todos)))
             :todo-done (and todos-p (chat-task-bar-todo-done-count todos))
             :todo-total (and todos-p (length todos))
             :plan plan-label
             :goal goal))
      (todos-p
       (let ((current (chat-task-bar-todo-current todos)))
         (list :kind :todos
               :label "待办"
               :detail (and current (getf current :content))
               :todo-chip (format nil "~d/~d"
                                  (chat-task-bar-todo-done-count todos)
                                  (length todos))
               :todo-done (chat-task-bar-todo-done-count todos)
               :todo-total (length todos)
               :plan plan-label)))
      (plan-label
       (list :kind :plan :label "计划" :detail "下一次请求先出计划" :plan plan-label))
      (t nil))))

(defun chat-task-bar-signature-of (model)
  "任务条内容的指纹：变了才重画。"
  (when model
    (list (getf model :kind) (getf model :label) (getf model :detail)
          (getf model :todo-chip) (getf model :plan))))

(defun chat-composer-input-empty-p (frame)
  "输入框里没有非空白内容。只看「有没有草稿」，不管光标。

任务条**只在输入框空着时**占位：用户已经打了一半的字（收起的单行输入框里）时把输入框
藏掉、换成任务条，草稿就看不见了 —— 那比少一条任务条糟得多。"
  (let ((buffer (frame-chat-input-buffer frame)))
    (or (null buffer)
        (let ((text (base:buffer-text buffer)))
          (or (null text)
              (zerop (length (string-trim '(#\Space #\Tab #\Newline #\Return)
                                          text))))))))

(defun chat-task-bar-visible-p (frame &key peek)
  "输入卡片收着、输入框空着、而且确实有任务要显示时，任务条占住那一行。

PEEK 同 CHAT-BACKEND-STATUS-CACHED：布局里传 T，别在 COMPOSE-SPACE 里问后端。"
  (and (typep frame 'eikonal)
       (not (frame-chat-composer-expanded-p frame))
       (chat-composer-input-empty-p frame)
       (not (null (chat-task-bar-model frame :peek peek)))))

;;; ---------------------------------------------------------------------------
;;; 量文字
;;; ---------------------------------------------------------------------------

(defun chat-task-bar-text-width (pane text)
  "TEXT 按任务条字号量出来多宽；量不出来给 NIL。"
  (and pane text
       (with-noted-errors ()
         (eikonal.clim:stream-string-width
          pane text :text-style (chat-task-bar-text-style)))))

(defun chat-task-bar-fit-text (pane text width)
  "把 TEXT 缩到 WIDTH 像素以内，超出补省略号；一个字都放不下就给 NIL。

二分找最长的前缀：目标正文可能很长，逐字试要量上百次，二分只量七次。"
  (let ((full (chat-task-bar-text-width pane text)))
    (cond
      ((null full) nil)
      ((<= full width) text)
      (t
       (let* ((ellipsis "…")
              (ellipsis-width (or (chat-task-bar-text-width pane ellipsis) 0))
              (limit (- width ellipsis-width)))
         (when (plusp limit)
           (let ((low 0)
                 (high (length text))
                 (best nil))
             (loop while (< low high)
                   do (let* ((middle (ceiling (+ low high) 2))
                             (candidate (concatenate 'string
                                                     (subseq text 0 middle)
                                                     ellipsis)))
                        (if (<= (or (chat-task-bar-text-width pane candidate) 0) width)
                            (progn (setf best candidate
                                          low middle))
                            (setf high (1- middle)))))
             (or best
                 (when (<= (or (chat-task-bar-text-width pane ellipsis) 0) width)
                   ellipsis)))))))))

;;; ---------------------------------------------------------------------------
;;; 画
;;; ---------------------------------------------------------------------------

(defun chat-task-bar-ink (face attribute fallback)
  (or (with-noted-errors ()
        (eikonal.theme:face-ink face attribute nil))
      fallback))

(defun chat-task-bar-line-thickness ()
  (with-noted-errors () (eikonal.editor.chat:chat-icon-line-thickness)))

(defun chat-task-bar-draw-glyph (pane kind x y size ink)
  "行首图标：目标=靶心，待办=清单，计划=旗子；都画在 (X, Y) 左上、边长 SIZE 的方框里。

16×16 网格，和 CHAT-ICONS / AI 顶栏那套线稿同一比例；线宽取 CHAT-ICONS 的
CHAT-ICON-LINE-THICKNESS，跟正文里的过程行图标一样粗。"
  (flet ((px (u) (+ x (* size (/ u 16))))
         (py (u) (+ y (* size (/ u 16))))
         (thickness () (or (chat-task-bar-line-thickness) 1)))
    (case kind
      ((:goal nil)
       ;; 靶心：外圈 + 内点（dsh web 的目标图标是旗子，这里用靶心更像「目标」）。
       (eikonal.clim:draw-circle* pane (px 8) (py 8) (* size (/ 5.6 16))
                                  :ink ink :line-thickness (thickness))
       (eikonal.clim:draw-circle* pane (px 8) (py 8) (* size (/ 2 16))
                                  :filled t :ink ink))
      (:todos
       ;; 清单：左边方框里一个勾，右边两条横线。
       (eikonal.clim:draw-polygon* pane
                                   (list (px 2.2) (py 2.6) (px 7) (py 2.6)
                                         (px 7) (py 13.4) (px 2.2) (py 13.4))
                                   :closed t :ink ink
                                   :line-thickness (thickness))
       (eikonal.clim:draw-line* pane (px 3.3) (py 8.2) (px 4.4) (py 9.8)
                                :ink ink :line-thickness (thickness))
       (eikonal.clim:draw-line* pane (px 4.4) (py 9.8) (px 6) (py 6.6)
                                :ink ink :line-thickness (thickness))
       (eikonal.clim:draw-line* pane (px 9) (py 5) (px 14) (py 5)
                                :ink ink :line-thickness (thickness))
       (eikonal.clim:draw-line* pane (px 9) (py 11) (px 14) (py 11)
                                :ink ink :line-thickness (thickness)))
      (:plan
       ;; 旗子：杆 + 一面三角旗。
       (eikonal.clim:draw-line* pane (px 4) (py 2) (px 4) (py 14)
                                :ink ink :line-thickness (thickness))
       (eikonal.clim:draw-polygon* pane
                                   (list (px 4) (py 2.4) (px 12.5) (py 4.6)
                                         (px 4) (py 6.8))
                                   :closed t :ink ink
                                   :line-thickness (thickness))))))

(defun chat-task-bar-draw-action-icon (pane action x y size ink)
  "动作按钮里的图标：暂停 / 恢复 / 编辑 / 清除。"
  (flet ((px (u) (+ x (* size (/ u 16))))
         (py (u) (+ y (* size (/ u 16))))
         (thickness () (or (chat-task-bar-line-thickness) 1)))
    (case action
      (:pause
       (eikonal.clim:draw-line* pane (px 5.5) (py 3.5) (px 5.5) (py 12.5)
                                :ink ink :line-thickness (* 2 (thickness)))
       (eikonal.clim:draw-line* pane (px 10.5) (py 3.5) (px 10.5) (py 12.5)
                                :ink ink :line-thickness (* 2 (thickness))))
      (:resume
       (eikonal.clim:draw-polygon* pane
                                   (list (px 5) (py 3) (px 13) (py 8) (px 5) (py 13))
                                   :closed t :filled t :ink ink))
      (:edit
       ;; 铅笔：一条斜杠 + 笔尖。
       (eikonal.clim:draw-polygon* pane
                                   (list (px 10.5) (py 2.5) (px 13.5) (py 5.5)
                                         (px 6) (py 13) (px 3) (py 13)
                                         (px 3) (py 10))
                                   :closed t :ink ink
                                   :line-thickness (thickness))
       (eikonal.clim:draw-line* pane (px 9.4) (py 3.6) (px 12.4) (py 6.6)
                                :ink ink :line-thickness (thickness)))
      (:clear
       ;; 垃圾桶：盖子 + 桶身 + 两条竖线。
       (eikonal.clim:draw-line* pane (px 2.5) (py 4.5) (px 13.5) (py 4.5)
                                :ink ink :line-thickness (thickness))
       (eikonal.clim:draw-polygon* pane
                                   (list (px 5.5) (py 2.5) (px 10.5) (py 2.5)
                                         (px 11.5) (py 4.5) (px 4.5) (py 4.5))
                                   :closed t :ink ink
                                   :line-thickness (thickness))
       (eikonal.clim:draw-polygon* pane
                                   (list (px 4) (py 4.5) (px 12) (py 4.5)
                                         (px 11) (py 14) (px 5) (py 14))
                                   :closed t :ink ink
                                   :line-thickness (thickness))
       (eikonal.clim:draw-line* pane (px 7) (py 7) (px 7) (py 11.5)
                                :ink ink :line-thickness (thickness))
       (eikonal.clim:draw-line* pane (px 9) (py 7) (px 9) (py 11.5)
                                :ink ink :line-thickness (thickness))))))

(defclass chat-task-action-button (eikonal.clim:icon-button-pane)
  ((action :initarg :action :reader chat-task-action-button-action))
  (:default-initargs :background eikonal.clim:+white+ :icon-size +chat-task-bar-icon-size+)
  (:documentation "任务条动作按钮：透明的 ICON-BUTTON-PANE，命中/激活走 gadget。"))

(defmethod eikonal.clim:handle-repaint ((button chat-task-action-button) region)
  (declare (ignore region))
  (eikonal.clim:with-bounding-rectangle* (x1 y1 x2 y2) (eikonal.clim:sheet-region button)
    (let* ((size +chat-task-bar-icon-size+)
           (offset (round (- (min (- x2 x1) (- y2 y1)) size) 2))
           (dim (chat-task-bar-ink :shadow :foreground
                                  (eikonal.clim:make-gray-color 0.45))))
      (eikonal.clim:draw-icon-button
       button x1 y1 x2 y2
       (lambda (stream x1 y1 x2 y2)
         (declare (ignore x2 y2))
         (chat-task-bar-draw-action-icon
          stream (chat-task-action-button-action button)
          (+ x1 offset) (+ y1 offset) size dim))))))

(defun chat-task-bar-actions (model)
  "条上那一组动作按钮（只属于目标）。返回 ((ACTION LABEL) …)。"
  (when (eq (getf model :kind) :goal)
    (let* ((goal (getf model :goal))
           (phase (getf goal :phase))
           (disarmed (eq (getf goal :activation) :disarmed)))
      (append
       (if (and (eq phase :active) (not disarmed))
           (list (list :pause "暂停目标"))
           (list (list :resume "恢复目标")))
       (list (list :edit "编辑目标")
             (list :clear "清除目标"))))))

(defun chat-task-bar-chips (model text-x label-width content-right pane)
  "挑出这一行放得下的状态小标签；返回 (values TODO-WIDTH PLAN-P LANE-P)。

放不下就按「先丢计划、再丢待办」让步：阶段标签和目标正文是这条的主角，小标签是补充。
每种组合都要给目标正文留下 `+CHAT-TASK-BAR-DETAIL-MIN-WIDTH+`。"
  (let* ((todo (getf model :todo-chip))
         (plan (getf model :plan))
         (todo-width (or (and todo (chat-task-bar-text-width pane todo)) 0))
         (plan-width (or (and plan (chat-task-bar-text-width pane plan)) 0))
         (gap +chat-task-bar-chip-gap+)
         (base (+ text-x label-width gap +chat-task-bar-detail-min-width+)))
    (cond
      ((and (plusp todo-width) (plusp plan-width)
            (<= (+ base todo-width gap plan-width) content-right))
       (values todo-width t t))
      ((and (plusp todo-width)
            (<= (+ base todo-width) content-right))
       (values todo-width t nil))
      ((and (plusp plan-width)
            (<= (+ base plan-width) content-right))
       (values 0 nil t))
      (t (values 0 nil nil)))))

(defun chat-task-bar-draw (pane frame x1 y1 x2 y2 &key measure)
  "把任务条画进 PANE 里那块矩形（X1 Y1 X2 Y2，窗格坐标）。

MEASURE 是**量文字用的流**：卡片自己（`CHAT-COMPOSER-PANE`）不是流，`STREAM-STRING-WIDTH`
在它上面没有方法；调用方传输入窗格进来（见 CHAT-DRAW-COMPOSER-TASK-BAR）。

返回动作命中区列表 ((X1 Y1 X2 Y2 . ACTION) …)；没有任务条时返回 NIL。
命中区是**窗格坐标**，和 POINTER-EVENT-X/Y 同一套。"
  (let ((model (chat-task-bar-model frame :peek t))
        (measure (or measure pane)))
    (when model
      (let* ((style (chat-task-bar-text-style))
             (primary (chat-task-bar-ink :default :foreground eikonal.clim:+gray20+))
             (dim (chat-task-bar-ink :shadow :foreground
                                     (eikonal.clim:make-gray-color 0.45)))
             (accent (chat-task-bar-ink :link :foreground eikonal.clim:+blue+))
             (middle (round (+ y1 y2) 2))
             (right (- x2 +chat-task-bar-pad-x+))
             (actions (chat-task-bar-actions model))
             (regions '()))
        (eikonal.clim:with-drawing-options (pane :ink primary :text-style style)
          ;; 动作按钮从右往左摆。
          (let ((actions-left right))
            (dolist (action (reverse actions))
              (decf actions-left +chat-task-bar-button-size+)
              (let ((bx actions-left)
                    (by (- middle (round +chat-task-bar-button-size+ 2))))
                (push (list bx by
                            (+ bx +chat-task-bar-button-size+)
                            (+ by +chat-task-bar-button-size+)
                            (first action))
                      regions)
                ;; CG1.6：动作图标走 icon-button 的公共 painter（无边框/底色，
                ;; 保持任务条现有观感；点击仍由任务条自己的命中区处理）。
                (eikonal.clim:draw-icon-button
                 pane bx by (+ bx +chat-task-bar-button-size+)
                 (+ by +chat-task-bar-button-size+)
                 (lambda (stream x1 y1 x2 y2)
                   (declare (ignore x2 y2))
                   (chat-task-bar-draw-action-icon
                    stream (first action)
                    (+ x1 (round (- +chat-task-bar-button-size+
                                    +chat-task-bar-icon-size+)
                                 2))
                    (+ y1 (round (- +chat-task-bar-button-size+
                                    +chat-task-bar-icon-size+)
                                 2))
                    +chat-task-bar-icon-size+
                    dim))))
              (decf actions-left +chat-task-bar-button-gap+))
            (let* ((left (+ x1 +chat-task-bar-pad-x+))
                   (glyph-y (- middle (round +chat-task-bar-glyph-size+ 2)))
                   (text-x (+ left +chat-task-bar-glyph-size+ +chat-task-bar-gap+))
                   ;; 右边到动作按钮为止；没有动作时就是卡片右沿。
                   (content-right (- (if actions actions-left right)
                                     +chat-task-bar-gap+))
                   (label-width (or (chat-task-bar-text-width
                                     measure (getf model :label))
                                    0)))
              (multiple-value-bind (todo-width show-todo show-plan)
                  (chat-task-bar-chips model text-x label-width content-right measure)
                (let* ((chip-gap (if (or show-todo show-plan)
                                     +chat-task-bar-chip-gap+
                                     0))
                       (chips-width (+ (if show-todo todo-width 0)
                                       (if (and show-todo show-plan)
                                           +chat-task-bar-chip-gap+
                                           0)
                                       (if show-plan
                                           (or (chat-task-bar-text-width
                                                measure (getf model :plan))
                                               0)
                                           0)))
                       (detail-x (+ text-x label-width chip-gap chips-width))
                       (detail-width (max 0 (- content-right detail-x))))
                  (chat-task-bar-draw-glyph
                   pane (getf model :kind) left glyph-y
                   +chat-task-bar-glyph-size+ primary)
                  (eikonal.clim:draw-text* pane (getf model :label) text-x middle
                                           :align-y :center :ink primary)
                  (let ((chip-x (+ text-x label-width chip-gap)))
                    (when show-todo
                      (eikonal.clim:draw-text* pane (getf model :todo-chip)
                                               chip-x middle
                                               :align-y :center :ink dim)
                      (incf chip-x (+ todo-width +chat-task-bar-chip-gap+)))
                    (when show-plan
                      (eikonal.clim:draw-text* pane (getf model :plan)
                                               chip-x middle
                                               :align-y :center :ink accent)))
                  (when (and (getf model :detail)
                             (>= detail-width +chat-task-bar-detail-min-width+))
                    (let ((text (chat-task-bar-fit-text
                                 measure (getf model :detail) detail-width)))
                      (when text
                        (eikonal.clim:draw-text* pane text detail-x middle
                                                 :align-y :center :ink dim)))))))
          ;; CG1.6：待办完成度用 progress-bar 的公共 painter 画在底部 3px。
          (when (plusp (or (getf model :todo-total) 0))
            (eikonal.clim:draw-progress-bar
             pane (+ x1 +chat-task-bar-pad-x+) (- y2 4)
             (- x2 +chat-task-bar-pad-x+) (- y2 1)
             (chat-task-bar-todo-fraction model)
             :track-ink (chat-task-bar-ink :shadow :foreground
                                           (eikonal.clim:make-gray-color 0.85))
             :bar-ink accent))))
        regions))))
