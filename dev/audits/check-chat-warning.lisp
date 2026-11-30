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

;;; 2026-11-30：上下文告急（>=80%，与自动压缩默认阈值一致）时状态行的
;;; 「上下文N%」单独画成错误红；这里验判定与字符串切段。
(check "上下文 80% 判为告急"
       (eikonal.editor.base::chat-context-urgent-p '(:used 800 :window 1000))
       nil)
(check "上下文 79% 不告急"
       (not (eikonal.editor.base::chat-context-urgent-p '(:used 79 :window 100)))
       nil)
(check "窗口为 0 / 缺项不告急"
       (and (not (eikonal.editor.base::chat-context-urgent-p '(:used 1 :window 0)))
            (not (eikonal.editor.base::chat-context-urgent-p nil)))
       nil)
(multiple-value-bind (start end)
    (eikonal.editor.base::chat-status-context-span
     "3步 · 用时 1.0 秒 · 上下文80% · 12:00")
  (check "状态行能切出「上下文N%」红色段"
         (and start end
              (string= (subseq "3步 · 用时 1.0 秒 · 上下文80% · 12:00" start end)
                       "上下文80%"))
         (and start end)))

(let ((result (report-audit :label "聊天 warning")))
  (unless result (uiop:quit 1)))
(format t "~&@@@ CHAT-WARNING-OK~%")
(finish-output)
