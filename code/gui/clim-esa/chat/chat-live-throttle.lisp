;;;; chat-live-throttle.lisp --- 流式刷新该不该让路（输入优先）。
;;;;
;;;; 一次整段重排 10~30ms，占的是**同一个 frame 线程**：连按方向键时它挤在按键中间，
;;;; 每个键都排在一次重排后面，手停下之后队列里还压着一串键，看上去光标自己往下「滑行」
;;;; 很久（用户 2026-11-16 报「思考的时候光标上下移动仍然卡顿，停下之后还会滑动很久」）。
;;;; 这里只放判定与补拍：人在动、队列里还有输入 → 这一帧不画，按键先走。
(cl:in-package #:eikonal.editor.base)

(defun chat-live-refresh-yield-p (busy-p pending-input-p)
  "这一帧流式刷新要不要**让路**：刚有人编辑/移光标（BUSY-P），或者事件队列里还有
输入（PENDING-INPUT-P）等着。

以前是 `(and busy-p pending-input-p)`；但队列在两键之间会短暂为空，那一瞬间的定时
刷新会插进一次整段重排，下一次按键又排在后面。只要还在忙碌窗口内就让路，安静下来
再补最后一帧。**纯函数**，审计直接验。"
  (or busy-p pending-input-p))

(defun chat-pending-input-p (frame)
  "FRAME 的事件队列里还有没处理的输入（键/指针）吗。"
  (let ((queue (with-noted-errors ("chat-pending-input-p:queue")
                  (eikonal.clim:sheet-event-queue
                   (eikonal.clim:frame-top-level-sheet frame)))))
    (and queue
         (not (null (with-noted-errors ("chat-pending-input-p:head")
                       (eikonal.clim.internals::queue-head queue)))))))

(defun %chat-live-refresh-defer (frame seconds state)
  "把补拍排上（只排一次），返回 NIL —— 这一帧不画。"
  (unless (and state (cdr state))
    (when state (setf (cdr state) t))
    (with-noted-errors ("chat-live-refresh-due-p:183")
      (eikonal.clim.extensions:schedule-event
       (eikonal.clim:frame-top-level-sheet frame)
       (make-instance 'chat-live-refresh-tick-event
                      :sheet (eikonal.clim:frame-top-level-sheet frame))
       seconds)))
  nil)
