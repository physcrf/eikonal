;;;; chat-task-header.lisp --- 对话区上方那条「当前任务」卡片（思考/工作期间显示）。
;;;;
;;;; 用户 2026-12-16：「每次思考的时候，在对话区上方留一个区域显示当前任务，界面整现代化一点」。
;;;;
;;;; 位置：聊天列那根竖 rack 的**第一个孩子**（转录区上面，见 CHAT-COMPOSER 的
;;;; MAKE-CHAT-RACK / ALLOCATE-SPACE）。静止（没在跑回合）时高度为 0，不占位；回合
;;;; 跑着的时候占一行。
;;;;
;;;; 内容是任务的同一份投影（CHAT-TASK-BAR-MODEL：目标 > 待办 > 计划）；没有目标/
;;;; 待办时退回当前实时一行（CHAT-LIVE-TEXT），再没有就是状态行那句话。
;;;;
;;;; 画法（「现代一点」）：一张淡色圆角卡片 + 细边，左边一颗强调色圆点，小号粗体
;;;; 「当前任务」标签 + 一行正文（超出补省略号），右边一枚胶囊写状态/待办计数，
;;;; 有待办时卡片底边一条细进度条。颜色全走主题，不在代码里写死。
(cl:in-package #:eikonal.editor.chat)

(defparameter +chat-task-header-height+ (max 40 (round (* 50 *ui-scale*)))
  "任务卡整条的高度（含上下留白）。静止时为 0。")

(defparameter +chat-task-header-inset-x+ (max 10 (round (* 16 *ui-scale*)))
  "卡片离聊天列左右沿的留白：和输入卡片同一条竖边。")

(defparameter +chat-task-header-inset-y+ (max 4 (round (* 7 *ui-scale*)))
  "卡片离这一条上、下沿的留白。")

(defparameter +chat-task-header-radius+ (max 8 (round (* 12 *ui-scale*)))
  "卡片圆角半径。")

(defparameter +chat-task-header-dot+ (max 7 (round (* 8 *ui-scale*)))
  "左边那颗强调色圆点的直径。")

(defparameter +chat-task-header-chip-pad-x+ (max 6 (round (* 8 *ui-scale*)))
  "右边胶囊的左右内边距。")

(defun chat-task-header-label-style ()
  (eikonal.clim:make-text-style :sans-serif :bold (max 9 (round (* 0.7 *font-size*)))))

(defun chat-task-header-detail-style ()
  (eikonal.clim:make-text-style :sans-serif :roman (max 11 (round (* 0.95 *font-size*)))))

(defun chat-task-header-chip-style ()
  (eikonal.clim:make-text-style :sans-serif :roman (max 9 (round (* 0.7 *font-size*)))))

;;; ---------------------------------------------------------------------------
;;; 颜色
;;; ---------------------------------------------------------------------------

(defun chat-task-header-accent ()
  (or (with-noted-errors () (eikonal.theme:face-ink :link :foreground nil))
      (eikonal.rich-text:content-face-ink :link eikonal.clim:+blue+)))

(defun chat-task-header-border ()
  (or (with-noted-errors () (eikonal.theme:face-ink :chat-composer-border :foreground nil))
      (eikonal.clim:make-gray-color 0.86)))

(defun chat-task-header-surface ()
  "卡片底色：主题的淡色面（选区底色那一档），没有就退回浅灰。"
  (or (with-noted-errors () (eikonal.theme:face-ink :region :background nil))
      (eikonal.clim:make-gray-color 0.96)))

(defun chat-task-header-chip-surface ()
  "胶囊底色：比卡片底再深一点的同色系。"
  (eikonal.clim:make-gray-color 0.93))

;;; ---------------------------------------------------------------------------
;;; 数据
;;; ---------------------------------------------------------------------------

(defun chat-task-header-running-p (frame)
  "FRAME 当前会话是不是在思考/工作（回合在跑、且没请求打断）。"
  (let ((session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (and session
         (eq (eikonal.chat:chat-session-state session) :running)
         (not (eikonal.chat:chat-session-interrupt-requested-p session)))))

(defun chat-task-header-first-line (text)
  "TEXT 的第一行非空内容；没有给 NIL。"
  (when (stringp text)
    (let ((trimmed (string-trim '(#\Space #\Tab #\Newline #\Return) text)))
      (when (plusp (length trimmed))
        (let ((line (string-trim '(#\Space #\Tab #\Return)
                                 (subseq trimmed 0 (or (position #\Newline trimmed)
                                                       (length trimmed))))))
          (and (plusp (length line)) line))))))

(defun chat-task-header-user-line (session)
  "当前任务简本：最近一条用户消息的第一行非空内容；没有给 NIL。

任务卡显示用户交给这一回合的任务，不是模型正在流式输出的思考正文。"
  (when session
    (loop for message in (reverse (eikonal.chat:chat-session-messages session))
          when (eq (eikonal.chat:chat-message-role message) :user)
            return (chat-task-header-first-line
                    (eikonal.chat:chat-message-text message)))))

(defvar *chat-task-header-model-override* nil
  "探针用：非 NIL 时直接当任务卡内容，不看会话状态。
见 DEV/PROBES/CHECK-CHAT-TASK-HEADER.LISP —— 离屏 frame 里没法真跑一回合。")

(defun chat-task-header-model (frame &key (peek t) force)
  "任务卡显示什么；没在思考/工作时给 NIL。

    (:label   左上角的状态词（目标/待办/计划/思考中）
     :detail  正文一行
     :chip    右边胶囊上的字（待办 2/5 · 计划 之类）
     :todo-done :todo-total  底边进度条)

PEEK 传给后端状态缓存：布局（COMPOSE-SPACE）里传 T，只读缓存、不敲后端。"
  (when *chat-task-header-model-override*
    (return-from chat-task-header-model *chat-task-header-model-override*))
  (when (chat-task-header-running-p frame)
    (when force (chat-backend-status-cached frame :force t))
    (let* ((session (frame-chat-session frame))
           (task (chat-task-bar-model frame :peek peek))
           (user-line (chat-task-header-user-line session))
           (detail (or (and task (getf task :detail))
                       user-line
                       (chat-task-header-first-line
                        (and session (eikonal.editor.chat:chat-status-text session)))
                       "正在思考…"))
           (plan (and task (getf task :plan)))
           (todo-chip (and task (getf task :todo-chip))))
      (list :label (or (and task (getf task :label)) "思考中")
            :detail detail
            :chip (cond ((and todo-chip plan) (format nil "~a · ~a" todo-chip plan))
                        (todo-chip todo-chip)
                        (plan plan)
                        (t nil))
            :todo-done (and task (getf task :todo-done))
            :todo-total (and task (getf task :todo-total))))))

(defun chat-task-header-signature (model)
  (when model
    (list (getf model :label) (getf model :detail) (getf model :chip)
          (getf model :todo-done) (getf model :todo-total))))

;;; ---------------------------------------------------------------------------
;;; 窗格
;;; ---------------------------------------------------------------------------

(defvar *chat-task-header-panes* (make-hash-table :test #'eq)
  "FRAME -> 任务卡窗格。")
(defvar *chat-task-header-shown* (make-hash-table :test #'eq)
  "FRAME -> 上一次布局时这块是不是占着那一行（变化了要重排聊天列）。")
(defvar *chat-task-header-signatures* (make-hash-table :test #'eq)
  "FRAME -> 上一次画出来的内容指纹（变了才重画）。")

(defun chat-task-header-pane (frame)
  (gethash frame *chat-task-header-panes*))

(defclass chat-task-header-pane (eikonal.clim:application-pane)
  ()
  (:default-initargs
   :background eikonal.clim:+white+
   :display-function 'display-chat-task-header
   ;; 与实时小窗格/状态行一样只在显式刷新时画（见 CHAT.LISP 的 :DISPLAY-TIME 说明）。
   :display-time t
   :incremental-redisplay nil
   :end-of-line-action :allow
   :end-of-page-action :allow)
  (:documentation "对话区上方那条「当前任务」卡片。回合跑着时有高度，静止时 0。"))

(defmethod eikonal.clim:compose-space ((pane chat-task-header-pane) &key width height)
  (declare (ignore width height))
  (let* ((frame (with-noted-errors () (eikonal.clim:pane-frame pane)))
         (shown (and (typep frame 'eikonal)
                     (not (null (chat-task-header-model frame :peek t)))))
         (h (if shown +chat-task-header-height+ 0)))
    (eikonal.clim:make-space-requirement
     :width 0 :min-width 0 :max-width eikonal.clim:+fill+
     :height h :min-height h :max-height h)))

(defun install-chat-task-header-pane (frame)
  "造（或复用）任务卡窗格；它从第一帧就挂在聊天列最上面，没内容时高度为 0。"
  (or (chat-task-header-pane frame)
      (let ((pane (eikonal.clim:make-pane 'chat-task-header-pane
                                          :text-style *chat-text-style*)))
        (setf (gethash frame *chat-task-header-panes*) pane)
        pane)))

;;; ---------------------------------------------------------------------------
;;; 量文字 / 截断
;;; ---------------------------------------------------------------------------

(defun chat-task-header-text-width (pane text style)
  (and pane text
       (with-noted-errors ()
         (eikonal.clim:stream-string-width pane text :text-style style))))

(defun chat-task-header-fit (pane text style width)
  "把 TEXT 缩到 WIDTH 像素以内，超出补省略号；一个字都放不下给 NIL。"
  (let ((full (chat-task-header-text-width pane text style)))
    (cond
      ((null full) nil)
      ((<= full width) text)
      (t
       (let* ((ellipsis "…")
              (ellipsis-width (or (chat-task-header-text-width pane ellipsis style) 0))
              (limit (- width ellipsis-width)))
         (when (plusp limit)
           (let ((low 0) (high (length text)) (best nil))
             (loop while (< low high)
                   do (let* ((middle (ceiling (+ low high) 2))
                             (candidate (concatenate 'string (subseq text 0 middle) ellipsis))
                             (w (chat-task-header-text-width pane candidate style)))
                        (if (and w (<= w width))
                            (setf best candidate low middle)
                            (setf high (1- middle)))))
             (or best ellipsis))))))))

(defun chat-task-header-baseline (pane style y1 y2)
  "STYLE 的一行字在 [Y1, Y2] 里居中时的基线 y。

文字占 [baseline - ascent, baseline + descent]，要让它关于中点对称，基线落在
中点下方 (ascent - descent)/2 处；只加 ascent/2 会把字压得偏低。"
  (let* ((ascent (or (with-noted-errors () (eikonal.clim:text-style-ascent style pane)) 10))
         (descent (or (with-noted-errors () (eikonal.clim:text-style-descent style pane)) 0))
         (center (/ (+ y1 y2) 2.0)))
    (round (+ center (/ (- ascent descent) 2.0)))))

;;; ---------------------------------------------------------------------------
;;; 画
;;; ---------------------------------------------------------------------------

(defun display-chat-task-header (frame pane)
  "显示函数：画那张「当前任务」卡片（只在显式刷新时被调到，见 CHAT-TASK-HEADER-SYNC）。"
  (let* ((frame (or (with-noted-errors () (eikonal.clim:pane-frame pane)) frame))
         (model (and (typep frame 'eikonal) (chat-task-header-model frame))))
    (when model
      (let ((width (with-noted-errors ()
                     (round (eikonal.clim:bounding-rectangle-width pane))))
            (height (with-noted-errors ()
                      (round (eikonal.clim:bounding-rectangle-height pane)))))
        (when (and width height (plusp width) (plusp height)
                   (> width (* 8 +chat-task-header-inset-x+)))
          (let* ((x1 +chat-task-header-inset-x+)
                 (y1 +chat-task-header-inset-y+)
                 (x2 (- width +chat-task-header-inset-x+))
                 (y2 (- height +chat-task-header-inset-y+))
                 (accent (chat-task-header-accent))
                 (border (chat-task-header-border))
                 (surface (chat-task-header-surface))
                 (label-style (chat-task-header-label-style))
                 (detail-style (chat-task-header-detail-style))
                 (chip-style (chat-task-header-chip-style))
                 (pad (max 8 (round (* 12 *ui-scale*))))
                 (dot +chat-task-header-dot+)
                 (label "当前任务")
                 (label-width (or (chat-task-header-text-width pane label label-style) 40))
                 (chip (getf model :chip))
                 (chip-width (and chip
                                  (+ (or (chat-task-header-text-width pane chip chip-style) 0)
                                     (* 2 +chat-task-header-chip-pad-x+))))
                 (content-x (+ x1 pad dot (max 6 (round (* 8 *ui-scale*)))))
                 (chip-left (and chip-width (- x2 pad chip-width)))
                 (text-left (+ content-x label-width (max 8 (round (* 10 *ui-scale*)))))
                 (text-right (- (or chip-left (- x2 pad)) pad))
                 (detail (chat-task-header-fit pane (getf model :detail) detail-style
                                               (max 0 (- text-right text-left))))
                 (baseline (chat-task-header-baseline pane detail-style y1 y2))
                 (label-baseline (chat-task-header-baseline pane label-style y1 y2)))
            (eikonal.clim:with-drawing-options (pane :ink accent)
              ;; 卡片：淡色底 + 一像素细边 + 圆角
              (eikonal.clim.extensions:draw-rounded-rectangle*
               pane x1 y1 x2 y2 :radius +chat-task-header-radius+ :filled t :ink surface)
              (eikonal.clim.extensions:draw-rounded-rectangle*
               pane x1 y1 x2 y2 :radius +chat-task-header-radius+ :filled nil
               :line-thickness 1 :ink border)
              ;; 左边强调色圆点
              (eikonal.clim:draw-ellipse* pane
                                          (+ x1 pad (/ dot 2.0)) (/ (+ y1 y2) 2.0)
                                          (/ dot 2.0) 0 0 (/ dot 2.0)
                                          :filled t :ink accent)
              ;; 「当前任务」小标签
              (eikonal.clim:draw-text* pane label content-x label-baseline
                                       :text-style label-style :ink accent)
              ;; 一行正文
              (when detail
                (eikonal.clim:draw-text* pane detail text-left baseline
                                         :text-style detail-style
                                         :ink eikonal.clim:+black+))
              ;; 右边胶囊（待办计数 / 计划 / 状态词）
              (when (and chip chip-left)
                (let* ((chip-h (min (- y2 y1 6) (max 16 (round (* 20 *ui-scale*)))))
                       (chip-y1 (round (- (/ (+ y1 y2) 2) (/ chip-h 2))))
                       (chip-baseline (chat-task-header-baseline
                                       pane chip-style chip-y1 (+ chip-y1 chip-h))))
                  (eikonal.clim.extensions:draw-rounded-rectangle*
                   pane chip-left chip-y1 (+ chip-left chip-width) (+ chip-y1 chip-h)
                   :radius (round chip-h 2) :filled t
                   :ink (chat-task-header-chip-surface))
                  (eikonal.clim:draw-text* pane chip
                                           (round (+ chip-left +chat-task-header-chip-pad-x+))
                                           chip-baseline
                                           :text-style chip-style :ink accent)))
              ;; 有待办时底边一条细进度条
              (let ((total (getf model :todo-total))
                    (done (getf model :todo-done)))
                (when (and total (plusp total))
                  (let ((track-left content-x)
                        (track-right (- x2 pad))
                        (track-y (round (- y2 (max 5 (round (* 6 *ui-scale*)))))))
                    (when (> track-right (+ track-left 8))
                      (eikonal.clim.extensions:draw-rounded-rectangle*
                       pane track-left track-y track-right (+ track-y 2)
                       :radius 1 :filled t :ink (chat-task-header-chip-surface))
                      (let ((fill-right (round (+ track-left
                                                  (* (- track-right track-left)
                                                     (/ (min done total) total))))))
                        (when (> fill-right (+ track-left 1))
                          (eikonal.clim.extensions:draw-rounded-rectangle*
                           pane track-left track-y fill-right (+ track-y 2)
                           :radius 1 :filled t :ink accent))))))))))))))

;;; ---------------------------------------------------------------------------
;;; 同步（显隐 + 内容）
;;; ---------------------------------------------------------------------------

(defun chat-task-header-sync (frame)
  "按当前会话状态同步任务卡：显隐变了重排聊天列（把那一行让给转录区/收回来），
内容变了才重画。

流式分片（REFRESH-CHAT-LIVE-PANE）与状态刷新（REFRESH-CHAT-STATUS）都走这里。"
  (when (typep frame 'eikonal)
    (let* ((pane (chat-task-header-pane frame))
           (model (chat-task-header-model frame :peek nil))
           (shown (not (null model)))
           (was (gethash frame *chat-task-header-shown*))
           (signature (chat-task-header-signature model))
           (rack (frame-chat-rack frame)))
      (unless (eq shown was)
        (setf (gethash frame *chat-task-header-shown*) shown)
        (when (and pane (eikonal.clim:sheet-grafted-p pane) rack)
          (with-noted-errors ()
            (eikonal.clim:change-space-requirements pane :resize-frame nil))
          (multiple-value-bind (width height)
              (eikonal.clim:bounding-rectangle-size (eikonal.clim:sheet-region rack))
            (when (and (plusp width) (plusp height))
              (with-noted-errors ()
                (eikonal.clim:allocate-space rack width height))
              (with-noted-errors ()
                (eikonal.editor.chat:refresh-chat-transcript frame))))))
      (when (and shown pane (eikonal.clim:sheet-grafted-p pane)
                 (not (equal signature (gethash frame *chat-task-header-signatures*))))
        (setf (gethash frame *chat-task-header-signatures*) signature)
        (with-noted-errors ()
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))))
  nil)
