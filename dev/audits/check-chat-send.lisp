;;; 审计：聊天输入框回车发送（走真实命令循环）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-chat-send.lisp
;;;
;;; 2026-11-01 用户报「输入测试之后无反应，minibuffer 说另有一个 document 事务
;;; 正在运行」：回车时命令级事务开在**输入框缓冲区**上，而发送后刷新聊天转录
;;; 投影要改**另一个** document，跨 document 的事务检查当场报错，输入框里的字
;;; 因此留着不动。这条审计按用户路径打字 + 回车，验输入框清空、用户那条进了
;;; 会话、转录投影里看得到它。后端可以不存在：回合线程会把「没有后端」记成一条
;;; 错误消息再收尾，不影响要验的同步链路。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-chat-send-audit/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.chat" :silent t))

(defparameter *frame* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *frame* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *frame*))
 :name "chat-send-audit")

(wait-until (lambda () (typep *frame* 'eikonal.clim:application-frame)) :seconds 30)
(sleep 2)

;; 2026-11-21：帧线程的 *STANDARD-OUTPUT* 不能是窗格。CLIM 把它指到布局里第一个
;; application-pane（AI 状态栏），命令循环照绑的话，帧线程上任何 FORMAT —— ASDF 的
;; `; compiling file` / `; wrote ... .fasl` 尤其多 —— 会铺满整幅窗口：用户报的
;; 「输入任务之后整个界面输出成 fasl 编译信息」。
(check "帧线程的 *STANDARD-OUTPUT* 不是窗格、写它不报错"
       (handler-case
           (eikonal.editor.base::editor-call-on-frame
            *frame*
            (lambda ()
              (format t "; compiling file /tmp/audit-probe.lisp~%")
              (finish-output)
              (not (typep *standard-output* 'eikonal.clim:sheet)))
            :seconds 5)
         (error () nil)))

(defun push-key (char &optional (modifier-state 0))
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                  :x 0 :y 0 :modifier-state modifier-state
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))

(defun push-string (string)
  (loop for char across string
        do (push-key char) (sleep 0.05)))

(let* ((session (eikonal.chat:make-chat-session))
       (buffer (eikonal.editor.base::frame-chat-input-buffer *frame*)))
  (eikonal.chat:chat-append-message session :user "old" :kind :text)
  (eikonal.chat:chat-append-message session :assistant "old answer" :kind :text)
  (eikonal.editor.base::show-chat-session *frame* session)
  (sleep 1)
  (eikonal.editor.base::chat-input-focus *frame*)
  (sleep 0.3)
  (push-string "hello")
  (sleep 0.3)
  (check "打字进了输入框"
         (string= (eikonal.base:buffer-text buffer) "hello")
         (eikonal.base:buffer-text buffer))
  (push-key #\Return)
  (check "回车之后输入框清空（发送真的开始了）"
         (wait-until (lambda () (zerop (length (eikonal.base:buffer-text buffer))))
                     :seconds 3)
         (eikonal.base:buffer-text buffer))
  (sleep 1)
  (let* ((messages (eikonal.chat:chat-session-messages session))
         (last-user (find :user messages
                          :key #'eikonal.chat:chat-message-role :from-end t))
         (transcript (eikonal.editor.base::chat-transcript-surface-document *frame*))
         (transcript-text (and transcript
                               (eikonal.document:document-plain-text transcript))))
    (check "用户那条进了会话"
           (and last-user
                (string= (eikonal.chat:chat-message-text last-user) "hello"))
           (format nil "~s" (mapcar #'eikonal.chat:chat-message-text messages)))
    (check "用户那条立刻进了聊天转录投影"
           (and transcript-text (search "hello" transcript-text))
           transcript-text))
  ;; 没有后端时回合线程会把错误记下来再收尾；等它回到 :IDLE，别在窗口拆掉后
  ;; 还有线程往 frame 上排队。
  (check "没有后端时回合也能收尾"
         (wait-until (lambda () (eq (eikonal.chat:chat-session-state session) :idle))
                     :seconds 5)
         (format nil "~s" (eikonal.chat:chat-session-state session)))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3))

(report-audit :label "聊天发送检查")
(if (zerop *failures*)
    (progn (format t "~&@@@ CHAT-SEND-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CHAT-SEND-FAILED~%") (uiop:quit 1)))
