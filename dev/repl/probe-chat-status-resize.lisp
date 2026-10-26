;;; 探针：状态行高度变了（跑着 44 -> 跑完 38）那一趟，对话区有没有跟着重画。
;;;
;;;   cd eikonal
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/repl/probe-chat-status-resize.lisp
;;;
;;; 为什么要有这一条：用户 2026-10-26 报「回答完成之后，最后一行下面出现一条很细的花线，
;;; 动两下消失」。状态行的高度是跟着**内容**走的（CLIM.STREAM-PANE 的 COMPOSE-SPACE 按
;;; 输出历史算），跑完时它矮 6 像素、对话区跟着长 6 像素；那 6 像素的窄带原来归状态行，
;;; 现在归对话区，而对话区这一趟没有重画 —— 窄带里留着上一次状态行顶上一两像素的字，
;;; 看着就是一条花线。REFRESH-CHAT-STATUS 现在在高度变化时补一次对话区重画。
;;;
;;; 期望输出（修好后）：
;;;   跑着：status 高 44，对话区高 989
;;;   跑完那一趟：status 高 38，对话区高 995，对话区重画 1 次
;;; 「对话区重画 0 次」就是回归了。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-artifact-probe12/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.render" :silent t))
(defparameter *transcript-draws* 0)
(let ((old (symbol-function 'eikonal.editor.base::display-chat-transcript-document)))
  (setf (symbol-function 'eikonal.editor.base::display-chat-transcript-document)
        (lambda (frame pane)
          (incf *transcript-draws*)
          (funcall old frame pane))))
(defparameter *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "probe 12")
(loop repeat 80 until (and *eikonal* (eikonal.editor.base::frame-chat-status *eikonal*))
      do (sleep 0.5))
(sleep 2)
(let* ((frame *eikonal*)
       (session (eikonal.editor.base::frame-chat-session frame))
       (status (eikonal.editor.base::frame-chat-status frame))
       (transcript (eikonal.editor.base::frame-chat-buffer-pane frame)))
  (eikonal.chat:chat-append-message session :user "问一句。" :kind :text)
  (eikonal.editor.base::show-chat-session frame session)
  (sleep 0.4)
  (setf (eikonal.chat:chat-session-state session) :running
        (eikonal.chat::chat-session-turn-started-at session) (get-internal-real-time))
  (eikonal.editor.base::refresh-chat-status frame)
  (format t "~&@@@ 跑着：status 高 ~a，对话区高 ~a~%"
          (eikonal.editor.base::chat-status-pane-height status)
          (round (eikonal.clim:bounding-rectangle-height transcript)))
  (setf (eikonal.chat:chat-session-state session) :idle
        (eikonal.chat::chat-session-turn-duration session) 3.2d0
        (eikonal.chat::chat-session-turn-ended-at session) (get-universal-time))
  (let ((before *transcript-draws*))
    (eikonal.editor.base::refresh-chat-status frame)
    (format t "~&@@@ 跑完那一趟：status 高 ~a，对话区高 ~a，对话区重画 ~d 次~%"
            (eikonal.editor.base::chat-status-pane-height status)
            (round (eikonal.clim:bounding-rectangle-height transcript))
            (- *transcript-draws* before))))
(finish-output)
(uiop:quit 0)
