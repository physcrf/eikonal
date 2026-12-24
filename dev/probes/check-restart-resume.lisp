;;; check-restart-resume.lisp --- post-restart continuation selection/message.
;;;
;;;   sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-restart-resume.lisp
;;;
;;; No window/backend is needed: the resume path has SHOW/SENDER seams.  Covers
;;; the chat:<id> -> chat-session lookup, the verification message, one-shot
;;; consumption of the continuation entry, and a resumed send clearing it.
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(let* ((session (eikonal.chat:make-chat-session :id "restart-resume-probe"))
       (key (format nil "chat:~a" (eikonal.chat:chat-session-id session)))
       (request (list :reasons '("structural probe")
                      :targets '("dev/probes/check-restart-resume.lisp")
                      :session-ids (list key)
                      :pending-verification '("re-run probe A" "editor finish"))))
  (eikonal.chat:register-chat-session session)
  (check "chat:<id> 找到会话"
         (eq session (eikonal.editor.base::%chat-session-for-key key)))
  (let ((message (eikonal.editor.base::%restart-verification-message request)))
    (check "续验消息含目标/待验项/只做验证"
           (and (search "dev/probes/check-restart-resume.lisp" message)
                (search "re-run probe A" message)
                (search "editor finish" message)
                (search "不要先改新代码" message))
           message))
  (let* ((sent-texts '())
         (sender (lambda (frame text)
                  (declare (ignore frame))
                  (push text sent-texts)
                  t)))
    (let ((eikonal.editor.base::*restart-continuation-entry*
            (list :format 1 :request request)))
      (check "resume 选中会话、发送并清 one-shot"
             (let ((result
                     (eikonal.editor.base::%resume-restart-verification
                      nil
                      :show (lambda (frame selected)
                              (declare (ignore frame))
                              (check "show 选中正确会话" (eq selected session)))
                      :sender sender)))
               (and result
                    (null eikonal.editor.base::*restart-continuation-entry*)
                    (= 1 (length sent-texts))
                    (search "re-run probe A" (first sent-texts)))))
      (check "第二次没有 continuation 就不发送"
             (let ((eikonal.editor.base::*restart-continuation-entry* nil))
               (null (eikonal.editor.base::%resume-restart-verification
                      nil
                      :show (lambda (&rest ignore) (declare (ignore ignore)))
                      :sender sender)))))))

(format t "~&@@@ 重启续验选择：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
