;;; 审计：窗口关掉时聊天缓存要跟着清（不开窗）。
;;;
;;;   sbcl --non-interactive --load check-chat-frame-cleanup.lisp
;;;
;;; 面板的缓存现在大多挂在窗格槽里（CHAT-TRANSCRIPT-PANE / CHAT-STATUS-PANE），窗格死
;;; 缓存自然跟着死；这里仍验 CHAT-FORGET-PANE 会把它们复位。剩下的按 frame / session
;;; 索引的全局表由 CHAT-FORGET-FRAME 摘，真正的钩子在 DISOWN-FRAME / DISABLE-FRAME 上
;;; （见 code/gui/clim-esa/chat-lifecycle.lisp）。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (label ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok label detail))

;;; ---------------------------------------------------------------------------
;;; pane 级：窗格槽复位
;;; ---------------------------------------------------------------------------

(let ((transcript (make-instance 'eikonal.editor.base::chat-transcript-pane))
      (status (make-instance 'eikonal.editor.base::chat-status-pane)))
  (setf (eikonal.editor.base::chat-transcript-folded-regions transcript)
        (list (list :stale 0 10))
        (eikonal.editor.base::chat-transcript-item-regions transcript)
        (let ((vector (make-array 1 :adjustable t :fill-pointer 1)))
          (setf (aref vector 0) :stale)
          vector)
        (eikonal.editor.base::chat-transcript-live-reasoning-record transcript) :record
        (eikonal.editor.base::chat-transcript-rendered-count transcript) 42
        (eikonal.editor.base::chat-transcript-rendered-running-p transcript) t
        (eikonal.editor.base::chat-status-send-region status) '(1 2)
        (eikonal.editor.base::chat-status-button-region status) '(3 4))
  (eikonal.editor.base::chat-forget-pane transcript)
  (eikonal.editor.base::chat-forget-pane status)
  (check "TRANSCRIPT 窗格：折叠区间复位"
         (null (eikonal.editor.base::chat-transcript-folded-regions transcript)))
  (check "TRANSCRIPT 窗格：项区间复位"
         (zerop (length (eikonal.editor.base::chat-transcript-item-regions transcript))))
  (check "TRANSCRIPT 窗格：实时行记录复位"
         (null (eikonal.editor.base::chat-transcript-live-reasoning-record transcript)))
  (check "TRANSCRIPT 窗格：已画条数/在跑标记复位"
         (and (null (eikonal.editor.base::chat-transcript-rendered-count transcript))
              (null (eikonal.editor.base::chat-transcript-rendered-running-p transcript))))
  (check "STATUS 窗格：两个按钮区间复位"
         (and (null (eikonal.editor.base::chat-status-send-region status))
              (null (eikonal.editor.base::chat-status-button-region status))))
  ;; 幂等：再调一次不报错。
  (check "重复清理不报错"
         (progn (eikonal.editor.base::chat-forget-pane transcript)
                (eikonal.editor.base::chat-forget-pane status)
                t)))

;;; ---------------------------------------------------------------------------
;;; frame 级：窗口关掉时连 frame 名下的表一起摘
;;; ---------------------------------------------------------------------------

(let* ((frame (make-instance 'eikonal.editor.base::eikonal))
       (transcript (make-instance 'eikonal.editor.base::chat-transcript-pane))
       (status (make-instance 'eikonal.editor.base::chat-status-pane))
       (session (list :fake-session)))
  (setf (eikonal.editor.base::frame-chat-transcript frame) transcript
        (eikonal.editor.base::frame-chat-status frame) status
        (eikonal.editor.base::frame-chat-input frame) nil)
  (setf (eikonal.editor.base::chat-transcript-folded-regions transcript)
        (list (list :stale 0 10))
        (eikonal.editor.base::frame-chat-refresh-queued frame) t
        (eikonal.editor.base::frame-chat-live-reasoning-seen frame) :seen
        (gethash session eikonal.editor.base::*chat-session-frames*) frame
        eikonal.editor.base::*last-chat-frame* frame)
  (eikonal.editor.base::chat-forget-frame frame)
  (check "FRAME 清理：窗格槽也复位"
         (null (eikonal.editor.base::chat-transcript-folded-regions transcript)))
  (check "FRAME 清理：重画排队标记"
         (null (eikonal.editor.base::frame-chat-refresh-queued frame)))
  (check "FRAME 清理：面板锁仍在（frame 自己持有，不随聊天缓存丢）"
         (not (null (eikonal.editor.base::frame-chat-pane-lock frame))))
  (check "FRAME 清理：实时行上一拍"
         (null (eikonal.editor.base::frame-chat-live-reasoning-seen frame)))
  (check "FRAME 清理：会话→窗口表里不再指向死窗口"
         (null (gethash session eikonal.editor.base::*chat-session-frames*)))
  (check "FRAME 清理：LAST-CHAT-FRAME 不再指向死窗口"
         (null eikonal.editor.base::*last-chat-frame*)))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
