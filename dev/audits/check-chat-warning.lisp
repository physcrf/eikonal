;;; 审计：聊天打断用主题 warning face，而不是折叠灰。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defun make-message (kind &optional (role :assistant))
  (eikonal.chat:make-chat-message role "x" :kind kind))

(let* ((reasoning (make-message :reasoning))
       (interrupt (make-message :interrupt))
       (warning (eikonal.editor.base::chat-warning-ink))
       (fold (eikonal.editor.base::chat-fold-ink)))
  (check "打断使用 warning face 的墨色"
         (eikonal.editor.base::chat-message-ink interrupt)
         warning)
  (check "打断不再用折叠灰"
         (not (eikonal.editor.base::theme-color-equal-p
               (eikonal.editor.base::chat-message-ink interrupt) fold))
         nil)
  (check "思考仍是折叠灰"
         (eikonal.editor.base::theme-color-equal-p
          (eikonal.editor.base::chat-message-ink reasoning) fold)
         nil)
  (let ((assistant (make-message :text :assistant))
        (user (make-message :text :user)))
    (check "助手正文用 chat-assistant face"
           (eikonal.editor.base::theme-color-equal-p
            (eikonal.editor.base::chat-message-ink assistant)
            (eikonal.editor.base::chat-assistant-ink))
           nil)
    (check "用户消息仍是正文黑"
           (not (eikonal.editor.base::theme-color-equal-p
                 (eikonal.editor.base::chat-message-ink user)
                 (eikonal.editor.base::chat-assistant-ink)))
           nil))
  (check "warning 墨色可取"
         (not (null warning))
         warning))

(report-audit :label "聊天 warning")
(unless (eq :ok (report-audit :label "聊天 warning"))
  (uiop:quit 1))
(format t "~&@@@ CHAT-WARNING-OK~%")
(finish-output)
