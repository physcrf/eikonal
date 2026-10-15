;;; 审计 21：你自己发的那条消息（发送时间 + 「靠右画」的判定）。
;;;
;;; 用户 2026-10-15 要的：我发的消息在面板上靠右显示，并且带上发送时间。这一份验的是
;;; **不开窗就能验的**那一半：
;;;
;;;   1. 时间戳：新消息缺省带「现在」，显式传的值原样保留，显式 NIL 就真的没有时间；
;;;   2. 时间写法：`HH:MM`（本机时区），没有时间戳就不写；
;;;   3. 哪些消息靠右画：只有 `:USER` 的正文 —— 助手正文、用户的非正文（过程/系统类）
;;;      都不该靠右；
;;;   4. 面板宽度量不到时退回 600（不是 NIL），靠右的排版不至于因为量不到宽度就崩。
;;;
;;; 「字真的画在右边、时间真的带上了」要真窗口，在 dev/repl/probe-chat-panel.lisp 里。
;;;
;;;   sbcl --non-interactive --load check-chat-user-message.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

;;; ---------------------------------------------------------------------------
;;; 1. 时间戳：缺省现在 / 显式保留 / 显式 NIL
;;; ---------------------------------------------------------------------------

(let ((before (get-universal-time)))
  (let ((stamp (eikonal.chat:chat-message-timestamp
                (eikonal.chat:make-chat-message :user "你好"))))
    (check "新造的消息带发送时间，缺省就是「现在」"
           (and (integerp stamp) (<= before stamp (+ before 2)))
           (format nil "~s" stamp))))

(check "显式传的时间戳原样保留"
       (let ((stamp (encode-universal-time 0 30 8 1 1 2024)))
         (eql stamp (eikonal.chat:chat-message-timestamp
                     (eikonal.chat:make-chat-message :user "旧事" :timestamp stamp))))
       (format nil "~s"
               (eikonal.chat:chat-message-timestamp
                (eikonal.chat:make-chat-message
                 :user "旧事" :timestamp (encode-universal-time 0 30 8 1 1 2024)))))

(check "显式 NIL 就是没有时间（不会被缺省顶掉）"
       (null (eikonal.chat:chat-message-timestamp
              (eikonal.chat:make-chat-message :user "无时间" :timestamp nil))))

;;; ---------------------------------------------------------------------------
;;; 2. 时间写法：HH:MM
;;; ---------------------------------------------------------------------------

(check "时间写成 HH:MM（本机时区的墙上时间）"
       (string= "09:45"
                (eikonal.clim.base::chat-format-message-time
                 (eikonal.chat:make-chat-message
                  :user "x" :timestamp (encode-universal-time 30 45 9 1 1 2024))))
       (eikonal.clim.base::chat-format-message-time
        (eikonal.chat:make-chat-message
         :user "x" :timestamp (encode-universal-time 30 45 9 1 1 2024))))

(check "个位小时 / 分钟补零（8:05 写成 08:05）"
       (string= "08:05"
                (eikonal.clim.base::chat-format-message-time
                 (eikonal.chat:make-chat-message
                  :user "x" :timestamp (encode-universal-time 0 5 8 1 1 2024)))))

(check "没有时间戳就不写时间（旧会话）"
       (null (eikonal.clim.base::chat-format-message-time
              (eikonal.chat:make-chat-message :user "x" :timestamp nil))))

;;; ---------------------------------------------------------------------------
;;; 3. 哪些消息靠右画
;;; ---------------------------------------------------------------------------

(check "你的正文是靠右画的那条"
       (eikonal.clim.base::chat-user-message-p
        (eikonal.chat:make-chat-message :user "我说的")))

(check "助手的正文不靠右（仍靠左）"
       (not (eikonal.clim.base::chat-user-message-p
             (eikonal.chat:make-chat-message :assistant "它说的"))))

(check "用户的非正文（过程 / 系统类）不靠右"
       (not (eikonal.clim.base::chat-user-message-p
             (eikonal.chat:make-chat-message :user "过程" :kind :reasoning))))

;;; ---------------------------------------------------------------------------
;;; 4. 宽度量不到时的兜底
;;; ---------------------------------------------------------------------------

(check "面板宽度量不到（不是扩展输出流）时退回 600，不是 NIL"
       (eql 600 (eikonal.clim.base::chat-page-width (make-string-output-stream))))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
