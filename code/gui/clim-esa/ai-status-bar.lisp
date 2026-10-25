;;;; ai-status-bar.lisp --- 窗口顶上那条 AI 状态栏
;;;;
;;;; 原来这里是 CLIM 的菜单栏（Buffers / New buffer / …，见 BUFFER-SWITCH.LISP）。用户
;;;; 2026-10-22 要把它换成 AI 状态栏：身份（prompt 里给 AI 的人设）、模式（标准 / 极简）、
;;;; 模型、正在跑的子代理、后台任务、回合状态。格局照 dsh web 顶上那条：左边是身份与
;;;; 模式，右边是运行状态与计数，中间留白。
;;;;
;;;; **编辑区展开时只画身份**（用户 2026-10-23）：顶栏收成一件事，模式和右边那些计数
;;;; 留给编辑区收着、面板铺满整幅的时候。
;;;;
;;;; 数据全部来自后端的 `CHAT-BACKEND-STATUS'（见 EIKONAL.CHAT.HARNESS）；后端给不出的
;;;; 项就不画，不猜。状态栏每秒重画一次（只在有会话 / 正在跑的时候内容才会变）。

(cl:in-package #:eikonal.editor.base)

(defparameter +ai-status-margin+ (round (* 10 *ui-scale*))
  "状态栏左右两边的留白。")

(defparameter +ai-status-separator+ "  ·  "
  "状态栏里两项之间的分隔。")

(defparameter +ai-status-text-style+
  (eikonal.clim:make-text-style :fix :roman (max 14 (round (* 22 *ui-scale*))))
  "状态栏字号：与聊天面板底下那行 token 统计同一档（22，正文 26 的 12/14）。")

(defclass ai-status-pane (info:info-pane)
  ()
  (:default-initargs
   :height +ai-status-bar-height+
   :max-height +ai-status-bar-height+
   :min-height +ai-status-bar-height+
   :text-style +ai-status-text-style+
   :display-function 'display-ai-status
   :incremental-redisplay t
   ;; 和聊天面板底下那行 token 统计一样：不要灰底、不要边框，就是白底上的一行字
   ;; （用户 2026-10-22）。
   :background eikonal.clim:+white+))

;;; ---------------------------------------------------------------------------
;;; 数据
;;; ---------------------------------------------------------------------------

(defun ai-status-mode-label (mode)
  (case mode
    (:minimal "极简模式")
    (t "标准模式")))

(defun ai-status-data (frame)
  "状态栏要显示的那份数据；没有会话就给 NIL。"
  (let ((session (frame-chat-session frame)))
    (when session
      (let* ((backend (chat:chat-session-backend session))
             (status (and backend
                          (ignore-errors
                            (chat:chat-backend-status backend session)))))
        (list :identity (or (getf status :identity) "助手")
              :mode (getf status :mode)
              :model (getf status :model)
              :subagents (getf status :subagents)
              :jobs (getf status :jobs))))))

;;; ---------------------------------------------------------------------------
;;; 画
;;; ---------------------------------------------------------------------------

(defun ai-status-text-width (pane text)
  (or (ignore-errors (eikonal.clim:stream-string-width pane text))
      (* (length text) (round (* 0.5 *font-size*)))))

(defun ai-status-pieces-width (pane pieces)
  (let ((separator-width (ai-status-text-width pane +ai-status-separator+)))
    (+ (loop for (text . ink) in pieces
             sum (ai-status-text-width pane text))
       (* (max 0 (1- (length pieces))) separator-width))))

(defun ai-status-draw-pieces (pane pieces x y)
  "从 X 起横着画 PIECES（(TEXT . INK)），项之间画灰色分隔。"
  (let ((separator-width (ai-status-text-width pane +ai-status-separator+)))
    (loop for (text . ink) in pieces
          for first = t then nil
          do (unless first
               (eikonal.clim:draw-text* pane +ai-status-separator+ x y
                                        :align-y :center
                                        :ink eikonal.clim:+gray75+)
               (incf x separator-width))
             (eikonal.clim:draw-text* pane text x y
                                      :align-y :center
                                      :ink ink)
             (incf x (ai-status-text-width pane text)))))

(defun display-ai-status (frame pane)
  "把状态栏画出来。左边身份 / 模式 / 模型，右边子代理 / 后台 / 回合状态。

**编辑区展开时只画 AI 身份**（用户 2026-10-23）：模式与右边那些计数收起来，顶栏只留
「谁在答」这一件事；编辑区收着、面板铺满整幅时仍是完整那一条。"
  (let* ((width (ignore-errors (round (eikonal.clim:bounding-rectangle-width pane))))
         (height (ignore-errors (round (eikonal.clim:bounding-rectangle-height pane))))
         (width (or width 800))
         ;; 窗格比实际窗口宽时（离屏抓图 / 窗口管理器给的实际尺寸比布局常量小），
         ;; 右边那一组按**实际窗口**的右缘对齐，别画到窗口外面去。
         (width (min width
                     (or (ignore-errors (nth-value 0 (frame-window-dimensions frame)))
                         width)))
         (height (or height +ai-status-bar-height+))
         (y (floor height 2))
         (data (ai-status-data frame))
         (editor-open (frame-editor-visible-p frame))
         ;; 模型名不在这里重复：窗口底下那条 info 行已经写了（用户 2026-10-22）。
         (left (when data
                 (if editor-open
                     (list (cons (getf data :identity) eikonal.clim:+gray20+))
                     (list (cons (getf data :identity) eikonal.clim:+gray20+)
                           (cons (ai-status-mode-label (getf data :mode))
                                 eikonal.clim:+gray40+)))))
         (right (when (and data (not editor-open))
                  (let ((pieces '()))
                    (let ((subagents (getf data :subagents)))
                      (when (and subagents (plusp subagents))
                        (push (cons (format nil "子代理 ~d" subagents)
                                    eikonal.clim:+gray40+)
                              pieces)))
                    (let ((jobs (getf data :jobs)))
                      (when (and jobs (plusp jobs))
                        (push (cons (format nil "后台 ~d" jobs)
                                    eikonal.clim:+gray40+)
                              pieces)))
                    (nreverse pieces)))))
    (cond
      ((null data)
       (eikonal.clim:draw-text* pane "没有会话" +ai-status-margin+ y
                                :align-y :center
                                :ink eikonal.clim:+gray60+))
      (t
       (let ((right-width (ai-status-pieces-width pane right)))
         (ai-status-draw-pieces pane left +ai-status-margin+ y)
         (when right
           (ai-status-draw-pieces
            pane right
            (max (+ +ai-status-margin+ 40)
                 (- width +ai-status-margin+ right-width))
            y)))))))

;;; ---------------------------------------------------------------------------
;;; 刷新
;;; ---------------------------------------------------------------------------

(defclass ai-status-tick-event (eikonal.clim:timer-event) ())

(defun schedule-ai-status-tick (frame)
  (ignore-errors
    (eikonal.clim.extensions:schedule-event
     (eikonal.clim:frame-top-level-sheet frame)
     (make-instance 'ai-status-tick-event
                    :sheet (eikonal.clim:frame-top-level-sheet frame))
     1.0)))

(defun refresh-ai-status-bar (frame)
  "立即重画状态栏（切换会话、回合状态变化时用）。"
  (let ((bar (and (typep frame 'eikonal) (frame-ai-status-bar frame))))
    (when (and bar (eikonal.clim:sheet-grafted-p bar))
      (ignore-errors (eikonal.clim:redisplay-frame-pane frame bar)))))

(defmethod eikonal.clim:handle-event ((sheet eikonal.clim:sheet)
                                      (event ai-status-tick-event))
  (declare (ignore event))
  (let ((frame (ignore-errors (eikonal.clim:pane-frame sheet))))
    (when (typep frame 'eikonal)
      (refresh-ai-status-bar frame)
      (schedule-ai-status-tick frame))))

(defmethod eikonal.clim:enable-frame :after ((frame eikonal))
  (schedule-ai-status-tick frame))
