;;; dsh 后端的审计（同进程接 dsh 的 minimal driver，不开窗、不连网）。
;;;
;;;   sbcl --non-interactive --load check-chat-dsh.lisp
;;;
;;; 它证明的是**接线**：一个工作目录只装一棵树、一次对话一个 agent、一次回合的记录被
;;; 翻成聊天消息、多轮不会把前面的答复重复记一遍。模型那一侧用 dsh 自己的脚本化接缝
;;; （LLM-REGISTER-ADAPTER）顶替，所以不碰网络、不要凭据。真跑模型需要 DEEPSEEK_API_KEY。
;;;
;;; 这一份要拉进 dsh 的整棵依赖（50 来个系统），所以它与 check-chat.lisp 分开。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.dsh" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

;;; ---------------------------------------------------------------------------
;;; dsh 那一侧：一个照剧本回答的 adapter
;;; ---------------------------------------------------------------------------
;;;
;;; 剧本的一项是一条流式回复的完整分片序列（与 dsh 自己的测试夹具同形）。adapter 每被
;;; 调用一次就取走一条，取空了就报错。

(defun text-response (text)
  "一条只含正文的脚本回复：块开始、逐字增量、块结束、用量、收尾。"
  (let ((chunks (list (list :type :block-start :index 0 :block-type :text))))
    (loop for character across text
          do (setf chunks
                   (append chunks
                           (list (list :type :text-delta :index 0 :text (string character))))))
    (coerce (append chunks
                    (list (list :type :block-end :index 0
                                :block (list :type :text :text text))
                          (list :type :usage :usage (list :input-tokens 10
                                                          :output-tokens (length text)))
                          (list :type :finish :reason (list :kind :stop))))
            'vector)))

(defclass scripted-adapter (dsh.llm.llm:llm-adapter)
  ((script :initarg :script :accessor scripted-adapter-script)))

(defmethod dsh.llm.llm:adapter-stream ((adapter scripted-adapter) options)
  (declare (ignore options))
  (or (pop (scripted-adapter-script adapter))
      (error "脚本化 adapter 的剧本用完了")))

;;; ---------------------------------------------------------------------------
;;; 工作目录与后端
;;; ---------------------------------------------------------------------------

(defparameter *workspace* #p"/tmp/eikonal-chat-audit/dsh-project/")
(ensure-directories-exist *workspace*)

(defparameter *backend*
  (make-instance 'eikonal.chat.dsh:dsh-chat-backend
                 :config-overrides (list :provider "scripted" :model "scripted")))

(defparameter *session*
  (eikonal.chat:make-chat-session :anchor *workspace* :backend *backend*))

(eikonal.chat:chat-backend-open *backend* *session*)

(let ((ctx (eikonal.chat.dsh:dsh-chat-backend-context *backend* *session*)))
  (check "为工作目录装好了一棵树，拿到了根上下文" (not (null ctx)))
  (check "默认后端换成了 dsh"
         (string= (eikonal.chat:chat-backend-name (eikonal.chat:default-chat-backend)) "dsh"))
  (check "一个工作目录只装一棵树（deployment 表只有一项）"
         (= (hash-table-count (eikonal.chat.dsh:dsh-chat-backend-deployments *backend*)) 1)
         (format nil "~a 项"
                 (hash-table-count (eikonal.chat.dsh:dsh-chat-backend-deployments *backend*))))
  (check "一次对话一个 agent"
         (= (hash-table-count (eikonal.chat.dsh:dsh-chat-backend-agents *backend*)) 1))
  ;; 同一个工作目录的第二次对话复用同一棵树、另起一个 agent。
  (let ((second (eikonal.chat:make-chat-session :anchor *workspace* :backend *backend*)))
    (eikonal.chat:chat-backend-open *backend* second)
    (check "第二个会话复用同一棵树（还是一棵）"
           (= (hash-table-count (eikonal.chat.dsh:dsh-chat-backend-deployments *backend*)) 1))
    (check "第二个会话有自己的 agent"
           (= (hash-table-count (eikonal.chat.dsh:dsh-chat-backend-agents *backend*)) 2))
    (check "同一个项目的两个会话拿到的是同一个上下文"
           (eq ctx (eikonal.chat.dsh:dsh-chat-backend-context *backend* second))))
  ;; 把脚本化 adapter 注册进那棵树 —— dsh 自己的测试接缝。
  (dsh.llm.llm:llm-register-adapter
   ctx (list "scripted")
   (make-instance 'scripted-adapter
                  :script (list (text-response "第一答")
                                (text-response "第二答")
                                (text-response "第三答")))))

;;; ---------------------------------------------------------------------------
;;; 一个回合
;;; ---------------------------------------------------------------------------

(eikonal.chat:chat-send *session* "你好")

(check "一个回合记下用户那条 + 模型那条"
       (let ((messages (eikonal.chat:chat-session-messages *session*)))
         (and (= (length messages) 2)
              (eq (eikonal.chat:chat-message-role (first messages)) :user)
              (string= (eikonal.chat:chat-message-text (second messages)) "第一答")))
       (format nil "~a 条: ~a"
               (length (eikonal.chat:chat-session-messages *session*))
               (mapcar #'eikonal.chat:chat-message-text
                       (eikonal.chat:chat-session-messages *session*))))

(check "模型那条是助手身份、正文类、不是错误"
       (let ((answer (second (eikonal.chat:chat-session-messages *session*))))
         (and (eq (eikonal.chat:chat-message-role answer) :assistant)
              (eq (eikonal.chat:chat-message-kind answer) :text)
              (null (eikonal.chat:chat-message-error-p answer)))))

;;; 第二轮：`since` 从上一轮之后算起，所以旧的答复不会被重复记一遍。
(eikonal.chat:chat-send *session* "再问一句")

(check "第二轮之后是四条（不是把第一答又记了一遍）"
       (let ((messages (eikonal.chat:chat-session-messages *session*)))
         (and (= (length messages) 4)
              (string= (eikonal.chat:chat-message-text (third messages)) "再问一句")
              (string= (eikonal.chat:chat-message-text (fourth messages)) "第二答")))
       (format nil "~a 条: ~a"
               (length (eikonal.chat:chat-session-messages *session*))
               (mapcar #'eikonal.chat:chat-message-text
                       (eikonal.chat:chat-session-messages *session*))))

;;; ---------------------------------------------------------------------------
;;; 拆树
;;; ---------------------------------------------------------------------------

(eikonal.chat.dsh:dsh-chat-backend-stop *backend*)

(check "拆过之后 deployment 表空了（临时文件随之删掉）"
       (zerop (hash-table-count (eikonal.chat.dsh:dsh-chat-backend-deployments *backend*))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
