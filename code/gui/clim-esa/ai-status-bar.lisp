;;;; ai-status-bar.lisp --- 窗口顶上那条 AI 状态栏
;;;;
;;;; 原来这里是 CLIM 的菜单栏（Buffers / New buffer / …，见 BUFFER-SWITCH.LISP）。用户
;;;; 2026-10-22 要把它换成 AI 状态栏：身份（prompt 里给 AI 的人设）、模式（标准 / 极简）、
;;;; 权限模式（仅可查看 / 工作区内修改 / 完全权限）、回合状态、正在跑的子代理、后台任务。
;;;; 模型名与思考强度不在这里画，留在窗口底部那条 info 行（用户 2026-10-25）。格局照
;;;; dsh web 顶上那条：左边身份与模式，右边运行状态与计数，中间留白。
;;;;
;;;; **编辑区展开时只画身份 + 权限**（用户 2026-10-23 / 2026-10-25）：顶栏收成一件事，
;;;; 模式和右边那些计数留给编辑区收着、面板铺满整幅的时候；权限在两种布局里都画。
;;;;
;;;; 数据全部来自后端的 `CHAT-BACKEND-STATUS'（见 EIKONAL.CHAT.HARNESS）；后端给不出的
;;;; 项就不画，不猜。状态栏每秒重画一次（只在有会话 / 正在跑的时候内容才会变）。

(cl:in-package #:eikonal.editor.base)

(defparameter +ai-status-margin+ (round (* 10 *ui-scale*))
  "状态栏左右两边的留白。")

(defparameter +ai-status-separator+ "  ·  "
  "状态栏里两项之间的分隔。")

(defparameter +ai-status-piece-gap+ (round (* 12 *ui-scale*))
  "左右两组之间至少留多少像素。

编辑区展开时顶栏只有聊天列那么宽（560）；左边身份 + 权限占去大半之后，右边再画
「子代理 / 后台」就会压到左边的字上。留一道缝，装不下就让右边那组少画几项
（见 AI-STATUS-FIT-RIGHT-PIECES）。")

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

(defun ai-status-permission-label (mode)
  "权限模式的中文标签；没有这一项（极简档 / 后端不报）或不认识的值给 NIL。

三个名字照 dsh web 权限选择器里的中文：仅可查看 / 工作区内修改 / 完全权限。后端不报就
不画 —— 不猜一个当前并不成立的权限。"
  (case mode
    (:read-only "仅可查看")
    (:workspace-write "工作区内修改")
    (:danger-full-access "完全权限")
    (t nil)))

(defun ai-status-permission-piece (data)
  "顶栏里那一段权限文字（`权限 工作区内修改'），没有权限模式时给 NIL。"
  (let ((label (ai-status-permission-label (getf data :permission))))
    (and label (format nil "权限 ~a" label))))

(defun ai-status-data (frame)
  "状态栏要显示的那份数据；没有会话时给一份默认身份/运行状态，别让顶栏空着。"
  (let ((session (frame-chat-session frame)))
    (if session
        (let* ((backend (chat:chat-session-backend session))
               (status (and backend
                            (ignore-errors
                              (chat:chat-backend-status backend session)))))
          (list :identity (or (getf status :identity) "助手")
                :mode (getf status :mode)
                :permission (getf status :permission)
                :state (getf status :state)
                :subagents (getf status :subagents)
                :jobs (getf status :jobs)))
        ;; 新 frame / 布局早期还没有会话：先给默认身份，别让顶栏空着。
        (list :identity "助手" :mode :standard :state :idle))))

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

(defun ai-status-fit-right-pieces (pane left right width)
  "把右组 RIGHT 右对齐到 WIDTH，必要时从**末尾**丢项，给左组 LEFT 让位。

返回 (VALUES 缩过的 RIGHT 起点)。编辑区展开时顶栏只有 560 宽，左边「身份 · 权限」已经
占去大半，右边再画「运行中 / 子代理 / 后台」就会压在左边的字上。取舍是刻意的：权限是
用户 2026-10-25 要随时看到的那一项，计数是锦上添花，所以先丢「后台」，再丢「子代理」，
最后丢「运行中」——丢到能装下为止；一项都装不下就干脆不画右组，左组照旧。"
  (let ((left-width (ai-status-pieces-width pane left))
        (pieces right)
        (start nil))
    (loop
      (setf start (max (+ +ai-status-margin+ 40)
                       (- width +ai-status-margin+
                          (ai-status-pieces-width pane pieces))))
      (when (or (null pieces)
                (>= start (+ +ai-status-margin+ left-width
                             +ai-status-piece-gap+)))
        (return (values pieces start)))
      (setf pieces (butlast pieces)))))

(defun display-ai-status (frame pane)
  "把状态栏画出来。左边身份 / 模式 / 权限，右边运行状态 / 子代理 / 后台。

**编辑区展开时只画身份 + 权限 + 子代理 + 后台任务**：模式、运行状态收起来，顶栏不重复
底部 info 的模型/思考强度；编辑区收着、面板铺满整幅时仍是完整那一条。权限那一段在两种
布局里都画（用户 2026-10-25 要在顶上看到它），模式和运行状态才随编辑区开合收起。"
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
         ;; 顶栏只写身份/模式/权限/运行状态；模型名与思考强度留在窗口底部那条 info 行。
         (left (when data
                 (let ((pieces (list (cons (getf data :identity)
                                           eikonal.clim:+gray20+))))
                   (unless editor-open
                     (push (cons (ai-status-mode-label (getf data :mode))
                                 eikonal.clim:+gray40+)
                           pieces))
                   (let ((permission (ai-status-permission-piece data)))
                     (when permission
                       (push (cons permission eikonal.clim:+gray40+) pieces)))
                   (nreverse pieces))))
         (right (when data
                  (let ((pieces '()))
                    ;; 编辑区展开时顶栏只留身份 + 权限 + 子代理 + 后台，不写模式/运行状态；
                    ;; 面板铺满整幅时才把运行状态也带上。
                    (when (and (not editor-open)
                               (eq (getf data :state) :running))
                      (push (cons "运行中" eikonal.clim:+blue+) pieces))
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
       (multiple-value-bind (right right-start)
           (ai-status-fit-right-pieces pane left right width)
         (ai-status-draw-pieces pane left +ai-status-margin+ y)
         (when right
           (ai-status-draw-pieces pane right right-start y)))))))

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
