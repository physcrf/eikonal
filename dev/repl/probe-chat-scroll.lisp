;;; 滚动归属：读者翻在上面看历史时，新消息**不该把人拽回底部**；读者在底部时才跟底。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-chat-scroll.lisp
;;;
;;; 为什么要有它：面板原来每次整段重放都落到新底部 —— 实测 `scroll-extent` 到 5000 之后
;;; 追加一条再刷新，位置直接跳到新的 MAX-Y。dsh web 的「滚动归属」正好相反：读者在底部
;;; 时新内容跟着走；读者翻上去看历史时，新消息不改变阅读位置；提交输入会恢复跟随（见它
;;; README 的「滚动归属」）。这里把三条路都钉住：整段重放、跑着时的增量续画、追加你自己
;;; 那条（提交后跟底）。
;;;
;;; 造一条 80 段的合成会话把内容撑高，不碰真实状态目录。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-chat-scroll-probe/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defparameter *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "chat scroll probe")
(loop repeat 80
      until (and *eikonal* (eikonal.editor.base::frame-chat-transcript *eikonal*))
      do (sleep 0.5))
(sleep 3)

(defparameter *pane* (eikonal.editor.base::frame-chat-transcript *eikonal*))
(defparameter *session* (eikonal.editor.base::frame-chat-session *eikonal*))

;;; ---------------------------------------------------------------------------
;;; 一条能把内容撑高的会话（80 段，每段一条正文 + 一条思考）
;;; ---------------------------------------------------------------------------

(setf (eikonal.chat:chat-session-state *session*) :idle)
(setf (eikonal.chat::%chat-message-list *session*) nil)
(dotimes (i 80)
  (eikonal.chat:chat-append-message
   *session* :assistant
   (format nil "第 ~d 段：这是一句比较长的正文，用来把对话内容撑到需要滚动的高度。" i))
  (eikonal.chat:chat-append-message
   *session* :assistant (format nil "过程 ~d：想一下。" i) :kind :reasoning))
(eikonal.editor.base::refresh-chat-transcript *eikonal*)
(sleep 1.5)

(defun scroll-state ()
  "面板的 (VALUES Y MAX-Y AT-BOTTOM-P)，与 CHAT-TRANSCRIPT-SCROLL-STATE 同一套算法。"
  (let ((state (eikonal.editor.base::chat-transcript-scroll-state *pane*)))
    (values (first state) (second state) (third state))))

(defun scroll-to (y)
  (eikonal.clim:scroll-extent *pane* 0 y)
  (sleep 0.6))

(defun click-status (pane x y)
  "在状态行 PANE 的 (X, Y) 上合成一次左键按下（窗格坐标）。"
  (multiple-value-bind (nx ny)
      (eikonal.clim:transform-position
       (eikonal.clim:sheet-native-transformation pane) x y)
    (eikonal.clim:handle-event
     pane (make-instance 'eikonal.clim:pointer-button-press-event
                         :sheet pane :x (round nx) :y (round ny)
                         :modifier-state 0
                         :pointer (eikonal.clim:port-pointer (eikonal.clim:find-port))
                         :button eikonal.clim:+pointer-left-button+))))

(defun append-and (text &key live)
  (eikonal.chat:chat-append-message *session* :assistant text
                                    :kind (if live :reasoning :text))
  (if live
      (eikonal.editor.base::refresh-chat-transcript-live *eikonal*)
      (eikonal.editor.base::refresh-chat-transcript *eikonal*))
  (sleep 0.9)
  (scroll-state))

;;; ---------------------------------------------------------------------------
;;; 1) 整段重放：翻在上面守住；在底部跟底
;;; ---------------------------------------------------------------------------

(multiple-value-bind (y max-y at-bottom) (scroll-state)
  (check "刚画完时在底部（整段重放默认落到底）"
         at-bottom
         (format nil "y=~,1f / max=~,1f" y max-y)))

(scroll-to 5000)
(multiple-value-bind (y max-y at-bottom) (scroll-state)
  (declare (ignore max-y))
  (check "把读者挪到 5000（不在底部）"
         (and (not at-bottom) (< y 6000))
         (format nil "y=~,1f，at-bottom=~s" y at-bottom)))

(multiple-value-bind (old-y old-max) (scroll-state)
  (multiple-value-bind (new-y new-max at-bottom) (append-and "整段重放：读者翻在上面")
    (declare (ignore at-bottom))
    (check "整段重放追加新消息时，翻在上面的读者**原地不动**"
           (< (abs (- new-y old-y)) 1.5)
           (format nil "y ~,1f → ~,1f（max ~,1f → ~,1f）" old-y new-y old-max new-max))
    (check "同一趟确实把内容撑高了（不是「没刷新」才不动）"
           (> new-max old-max)
           (format nil "max ~,1f → ~,1f" old-max new-max))))

(scroll-to 100000)
(multiple-value-bind (old-y old-max) (scroll-state)
  (multiple-value-bind (new-y new-max at-bottom) (append-and "整段重放：读者在底部")
    (check "读者在底部时，整段重放追加新消息**跟到新底部**"
           (and at-bottom
                (< (abs (- new-y new-max)) 1.5)
                (> new-max old-max))
           (format nil "y ~,1f → ~,1f（max ~,1f → ~,1f）" old-y new-y old-max new-max))))

;;; ---------------------------------------------------------------------------
;;; 2) 跑着时的增量续画：两条路（整段重放先摆出 running 态）
;;; ---------------------------------------------------------------------------

(setf (eikonal.chat:chat-session-state *session*) :running)
(eikonal.editor.base::refresh-chat-transcript *eikonal*)
(sleep 0.9)
(scroll-to 5000)
(multiple-value-bind (old-y old-max) (scroll-state)
  (multiple-value-bind (new-y new-max at-bottom) (append-and "增量：读者翻在上面" :live t)
    (declare (ignore at-bottom))
    (check "增量续画追加过程行时，翻在上面的读者**原地不动**"
           (< (abs (- new-y old-y)) 1.5)
           (format nil "y ~,1f → ~,1f（max ~,1f → ~,1f）" old-y new-y old-max new-max))
    (check "增量那趟也确实把内容撑高了"
           (> new-max old-max)
           (format nil "max ~,1f → ~,1f" old-max new-max))))

(scroll-to 100000)
(multiple-value-bind (old-y old-max) (scroll-state)
  (multiple-value-bind (new-y new-max at-bottom) (append-and "增量：读者在底部" :live t)
    (check "读者在底部时，增量续画**跟到新底部**"
           (and at-bottom
                (< (abs (- new-y new-max)) 1.5)
                (> new-max old-max))
           (format nil "y ~,1f → ~,1f（max ~,1f → ~,1f）" old-y new-y old-max new-max))))

;;; ---------------------------------------------------------------------------
;;; 3) 自己发一条：提交输入恢复跟随（即使之前翻在上面）
;;; ---------------------------------------------------------------------------

(setf (eikonal.chat:chat-session-state *session*) :idle)
(eikonal.editor.base::refresh-chat-transcript *eikonal*)
(sleep 0.9)
(scroll-to 5000)
(let ((old-y (scroll-state))
      (message (eikonal.chat:make-chat-message :user "提交一条：应该跟到底部")))
  (eikonal.chat:chat-append *session* message)
  (eikonal.editor.base::append-chat-transcript-message *eikonal* message)
  (sleep 0.9)
  (multiple-value-bind (new-y new-max at-bottom) (scroll-state)
    (check "提交自己那条（之前翻在上面）之后跟到新底部"
           (and at-bottom (< (abs (- new-y new-max)) 1.5))
           (format nil "y ~,1f → ~,1f（max ~,1f）" old-y new-y new-max))))

;;; ---------------------------------------------------------------------------
;;; 4) 状态行右端的「回到底部」箭头（dsh web 那个浮动按钮的等价物）
;;; ---------------------------------------------------------------------------

(scroll-to 5000)
(eikonal.editor.base::refresh-chat-status *eikonal*)
(sleep 0.6)
(let* ((status (eikonal.editor.base::frame-chat-status *eikonal*))
       (region (eikonal.editor.base::chat-status-button-region status)))
  (check "读者翻在上面时，状态行右端出现 `↓` 回到底部按钮"
         (and region (< (first region) (second region)))
         (format nil "区间 ~s" region))
  (when region
    (let ((x (/ (+ (first region) (second region)) 2))
          (y (/ (eikonal.clim:bounding-rectangle-height status) 2)))
      (click-status status x y)
      (sleep 0.9)
      (multiple-value-bind (new-y new-max at-bottom) (scroll-state)
        (check "点一下 `↓`：对话回到新底部"
               (and at-bottom (< (abs (- new-y new-max)) 1.5))
               (format nil "y=~,1f / max=~,1f" new-y new-max)))
      (check "回到 底部之后箭头收掉（状态行重画过）"
             (null (eikonal.editor.base::chat-status-button-region status))
             (format nil "~s"
                     (eikonal.editor.base::chat-status-button-region status))))))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
