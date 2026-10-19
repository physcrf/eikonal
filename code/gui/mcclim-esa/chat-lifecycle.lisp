;;; 聊天面板的窗口销毁清理。
;;;
;;; 从 chat.lisp 末尾拆出来：它要引用状态行 / 命令文件里定义的表与函数，所以排在最后。
(cl:in-package #:eikonal.clim.base)

;;; ---------------------------------------------------------------------------
;;; 窗口销毁时的清理
;;; ---------------------------------------------------------------------------
;;;
;;; 面板的缓存现在大部分挂在窗格自己身上（CHAT-TRANSCRIPT-PANE / CHAT-STATUS-PANE 的槽），
;;; 窗格随 frame 一起死，本来就不会留；这里仍把它们复位，是为了「同一对象被复用」和
;;; 探针重复调用时也干净。剩下几张按 frame / 会话索引的全局表在下面摘。
;;;
;;; **不碰按消息 / 会话索引的表**（*CHAT-EXPANDED-MESSAGES*、*CHAT-INPUT-HISTORY* 等）：
;;; 那些属于会话，换个窗口显示同一条会话还要用，不能跟着窗口一起丢。

(defun chat-forget-pane (pane)
  "把 PANE 名下的窗格缓存复位，返回 PANE。幂等；不是聊天窗格就原样返回。"
  (when (typep pane 'chat-transcript-pane)
    (setf (chat-transcript-folded-regions pane) '()
          (chat-transcript-item-regions pane)
          (make-array 0 :adjustable t :fill-pointer 0)
          (chat-transcript-live-reasoning-record pane) nil
          (chat-transcript-cursor-output-record pane) nil
          (chat-transcript-rendered-count pane) nil
          (chat-transcript-rendered-running-p pane) nil))
  (when (typep pane 'chat-status-pane)
    (setf (chat-status-send-region pane) nil
          (chat-status-button-region pane) nil))
  pane)

(defun chat-forget-frame (frame)
  "FRAME 关掉时清掉它名下的聊天缓存，返回 FRAME。幂等。"
  (chat-forget-pane (frame-chat-transcript frame))
  (chat-forget-pane (frame-chat-status frame))
  (chat-forget-pane (frame-chat-input frame))
  (setf (frame-chat-refresh-queued frame) nil
        (frame-chat-live-reasoning-seen frame) nil)
  ;; 回合正跑着时这张表把会话指向窗口；窗口先没了就别再指过去。回合线程收尾时还会再
  ;; REMHASH 一次（见 SEND-CHAT-MESSAGE），这里只是不让死窗口继续被找到。
  (maphash (lambda (session frame-for-session)
             (when (eq frame-for-session frame)
               (remhash session *chat-session-frames*)))
           *chat-session-frames*)
  (when (eq *last-chat-frame* frame)
    (setf *last-chat-frame* nil))
  frame)

(defmethod eikonal.clim:disown-frame :after
    ((manager eikonal.clim:frame-manager) (frame climacs))
  "窗口销毁：把聊天面板那几张按窗口索引的缓存摘掉（见 CHAT-FORGET-FRAME）。"
  (declare (ignore manager))
  (chat-forget-frame frame))

(defmethod eikonal.clim:disable-frame :after ((frame climacs))
  "窗口退出时先走 DISABLE-FRAME（DISOWN-FRAME 不一定到）：缓存同样要摘。
幂等，DISOWN-FRAME 再来一次也无害。"
  (chat-forget-frame frame))
