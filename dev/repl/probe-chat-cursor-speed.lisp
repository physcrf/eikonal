;;; 输出面板光标的**速度**：一条长会话里按方向键，走一步要多久。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-chat-cursor-speed.lisp
;;;
;;; 用户 2026-10-19 报「面板上光标……卡顿」：光标在对话区里每走一步都走
;;; `CHAT-TRANSCRIPT-MOVE`，那条路原先每次都 `REFRESH-CHAT-TRANSCRIPT`
;;; （整段重放：清空输出历史、把整条会话从头画一遍）。会话一长，一下方向键就是几百
;;; 毫秒，按住不动就像卡住。
;;;
;;; 这条探针不验像素，只量时间，并且**先量再改**：先记下「走一步」与「整段重放一次」
;;; 各要多少毫秒，才好在改完之后拿同一把尺子对比。
;;;
;;; 造 160 条正式回答（每条三行）——正式回答不折叠，于是每一步都跨一项，最坏情况。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-cursor-speed-probe/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.render" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 20)) until (funcall predicate) do (sleep 0.05))
  (funcall predicate))

(defun millis (ticks)
  (/ (* 1000.0 ticks) internal-time-units-per-second))

(defparameter *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "cursor speed probe")
(check "编辑器窗口起来了"
       (wait-until (lambda ()
                     (and (typep *eikonal* 'eikonal.clim:application-frame)
                          (eikonal.editor.base::frame-chat-transcript *eikonal*)))
                   :seconds 30))
(sleep 3)

(defparameter *transcript* (eikonal.editor.base::frame-chat-transcript *eikonal*))

;;; ---------------------------------------------------------------------------
;;; 种子：160 条正式回答，每条三行
;;; ---------------------------------------------------------------------------

(let ((session (eikonal.editor.base::frame-chat-session *eikonal*)))
  (setf (eikonal.chat:chat-session-state session) :idle)
  (setf (eikonal.chat::%chat-message-list session) nil)
  (dotimes (i 160)
    (eikonal.chat:chat-append-message
     session :assistant
     (format nil "第 ~d 条回答：第一行是这一条的开头，写一点东西。~%第二行接着说，长度也差不多，方便折行。~%第三行收尾。"
             i)
     :kind :text :final-p t)))
(eikonal.editor.base::refresh-chat-transcript *eikonal*)
(sleep 1)
(let ((regions (eikonal.editor.base::chat-transcript-regions *transcript*)))
  (check "种子会话画出来了（至少 100 项）"
         (and regions (>= (length regions) 100))
         (format nil "~d 项" (if regions (length regions) 0))))

;; 把光标放到第一项第一行，上下都还有得走。
(let* ((regions (eikonal.editor.base::chat-transcript-regions *transcript*))
       (first-region (and regions (aref regions 0))))
  (when first-region
    (setf (eikonal.editor.base::frame-chat-transcript-active *eikonal*) t
          (eikonal.editor.base::frame-chat-transcript-cursor-key *eikonal*) (first first-region)
          (eikonal.editor.base::frame-chat-transcript-cursor-line *eikonal*) 0
          (eikonal.editor.base::frame-chat-transcript-cursor-column *eikonal*) 0
          (eikonal.editor.base::frame-chat-transcript-cursor-goal-column *eikonal*) 0)
    (eikonal.editor.base::refresh-chat-transcript *eikonal*)
    (sleep 0.5)))

;;; ---------------------------------------------------------------------------
;;; 量：整段重放一次、走一步
;;; ---------------------------------------------------------------------------

(let ((start (get-internal-real-time))
      (move-steps 20))
  (eikonal.editor.base::refresh-chat-transcript *eikonal*)
  (let ((full (millis (- (get-internal-real-time) start))))
    (format t "~&@@@ 量 整段重放一次：~,1f ms~%" full)

    ;; 20 步「下一行」：每步都跨一项（三行走完就跨）。
    (setf start (get-internal-real-time))
    (dotimes (i move-steps)
      (eikonal.editor.base::chat-transcript-move *eikonal* :next))
    (let ((total (millis (- (get-internal-real-time) start))))
      (format t "~&@@@ 量 ~d 步「下一行」：~,1f ms（平均 ~,1f ms/步）~%"
              move-steps total (/ total move-steps))
      (check "走一步不整段重放（平均 < 30ms）"
             (< (/ total move-steps) 30)
             (format nil "平均 ~,1f ms/步，整段重放 ~,1f ms" (/ total move-steps) full)))

    ;; 20 步「上一行」回去，方向相反。
    (setf start (get-internal-real-time))
    (dotimes (i move-steps)
      (eikonal.editor.base::chat-transcript-move *eikonal* :previous))
    (let ((total (millis (- (get-internal-real-time) start))))
      (format t "~&@@@ 量 ~d 步「上一行」：~,1f ms（平均 ~,1f ms/步）~%"
              move-steps total (/ total move-steps))
      (check "回去也一样（平均 < 30ms）"
             (< (/ total move-steps) 30)
             (format nil "平均 ~,1f ms/步" (/ total move-steps))))))

;; 命令循环每轮都问 PANE-NEEDS-REDISPLAY：它要是 T，走一步之后还会整段重放一次，
;; 局部重画就白做了。面板是 :DISPLAY-TIME T，但 CLIM 在每次重画之后把这个读数清成
;; NIL（见 FRAMES.LISP 的 REDISPLAY-FRAME-PANE :AROUND），这里把假设量出来。
(let ((needs (climi::pane-needs-redisplay *transcript*)))
  (check "命令循环不会再自动整段重放（PANE-NEEDS-REDISPLAY 已清）"
         (null needs)
         (format nil "~s" needs)))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
