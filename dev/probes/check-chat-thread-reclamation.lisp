;;; check-chat-thread-reclamation.lisp --- background chat threads exit at shutdown.
;;;
;;;   sbcl --non-interactive --disable-debugger --load dev/probes/check-chat-thread-reclamation.lisp
;;;
;;; No model, no network: the summary worker is started directly, then shutdown-chat
;;; (the same path the editor exit command calls) must join it.  Starting it again
;;; after shutdown proves the stop flag is cleared rather than leaving a dead
;;; singleton behind.
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(let* ((worker (eikonal.chat::start-chat-summary-worker)))
  (check "摘要线程启动并活着" (and worker (bt:thread-alive-p worker)))
  (eikonal.chat:shutdown-chat)
  (check "shutdown-chat 收回摘要线程" (not (bt:thread-alive-p worker)))
  (let ((again (eikonal.chat::start-chat-summary-worker)))
    (check "收尾后可以重新启动" (and again (bt:thread-alive-p again)))
    (eikonal.chat::chat-summary-shutdown)
    (check "直接收尾也回收线程" (not (bt:thread-alive-p again)))))

(format t "~&@@@ CHAT-THREAD-RECLAMATION checks=~d failures=~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
