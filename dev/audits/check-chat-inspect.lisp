;;; 审计：聊天对象的 REPL 视图（code/chat/chat.lisp 末尾的 print-object / describe-object）
;;; —— 无窗、不连模型。
;;;
;;;   sbcl --non-interactive --load check-chat-inspect.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun session-description (session)
  (with-output-to-string (out) (describe session out)))

(defun message-description (message)
  (with-output-to-string (out) (describe message out)))

(let* ((session (eikonal.chat:make-chat-session))
       (user (eikonal.chat:make-chat-message :user "hi"))
       (tool (eikonal.chat:make-chat-message
              :assistant "bash"
              :kind :tool-call
              :tool-name "bash")))
  (eikonal.chat:chat-append session user)
  (eikonal.chat:chat-append session tool)

  (let ((printed (write-to-string session)))
    (check "会话打印带类型名" (search "CHAT-SESSION" printed))
    (check "会话打印带状态" (search "IDLE" printed))
    (check "会话打印带消息条数" (search "2 messages" printed)))

  (let ((description (session-description session)))
    (check "describe 带 anchor" (search "anchor:" description))
    (check "describe 带 messages 行" (search "messages:" description))
    (check "describe 带 backend 行" (search "backend:" description))
    (check "describe 带 turn 行" (search "turn:" description)))

  (let ((printed (write-to-string tool)))
    (check "消息打印带 role/kind" (search "assistant/tool-call" printed))
    (check "消息打印带字符数" (search "4 chars" printed))
    (check "消息打印带工具名" (search "tool=bash" printed)))

  (let ((description (message-description tool)))
    (check "消息 describe 带 role" (search "role: assistant" description))
    (check "消息 describe 带 kind" (search "kind: tool-call" description))
    (check "消息 describe 带 tool" (search "tool: bash" description))
    (check "消息 describe 带 chars" (search "chars: 4" description))))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
