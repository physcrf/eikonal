;;; 续聊（resume）的审计：同一条 dsh 会话在拆树/重装之后还能接上。
;;;
;;;   sbcl --non-interactive --load check-chat-resume.lisp
;;;
;;; 它证明的是**持久身份**这条线：第一次 open 拿到的 dsh session id 记在聊天会话上；
;;; 把树拆掉（模拟编辑器退出）再 open，后端按同一个 id 把模型会话读回来；下一次请求里
;;; 带着上一轮的对话，而面板只多出这一轮的记录。模型那一侧用 dsh 自己的脚本化接缝
;;; （LLM-REGISTER-ADAPTER）顶替，不碰网络、不要凭据。
;;;
;;; 会话持久化只有 standard 档的树才挂（minimal 档没有），所以这里显式用 :standard，
;;; 并把 :home 指到一个一次性的临时目录，不去动真的 ~/.dsh。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

;;; ---------------------------------------------------------------------------
;;; 一次性的工作目录与 dsh home
;;; ---------------------------------------------------------------------------

(defparameter *root* (format nil "/tmp/eikonal-chat-resume-~d/" (get-universal-time)))
(defparameter *workspace* (merge-pathnames "project/" *root*))
(defparameter *home* (merge-pathnames "home/" *root*))
(ensure-directories-exist *workspace*)
(ensure-directories-exist *home*)

;;; ---------------------------------------------------------------------------
;;; 脚本化 adapter：照剧本回答，并记下每次请求看到的对话
;;; ---------------------------------------------------------------------------

(defun text-response (text)
  "一条只含正文的脚本回复：块开始、逐字增量、块结束、收尾。"
  (let ((chunks (list (list :type :block-start :index 0 :block-type :text))))
    (loop for character across text
          do (setf chunks
                   (append chunks
                           (list (list :type :text-delta :index 0
                                       :text (string character))))))
    (coerce (append chunks
                    (list (list :type :block-end :index 0
                                :block (list :type :text :text text))
                          (list :type :finish :reason (list :kind :stop))))
            'vector)))

(defun message-text (message)
  "MESSAGE 里所有 text 块的正文拼起来。"
  (with-output-to-string (out)
    (loop for block across (eikonal.harness.llm.llm:message-content message)
          when (eq (eikonal.harness.llm.llm:content-block-type block) :text)
            do (write-string (eikonal.harness.llm.llm:content-block-text block) out))))

(defclass recording-adapter (eikonal.harness.llm.llm:llm-adapter)
  ((script :initarg :script :accessor recording-adapter-script)
   (requests :initform '() :accessor recording-adapter-requests)))

(defmethod eikonal.harness.llm.llm:adapter-stream ((adapter recording-adapter) options &key on-chunk)
  (declare (ignore on-chunk))
  (push (map 'list #'message-text (getf options :messages))
        (recording-adapter-requests adapter))
  (or (pop (recording-adapter-script adapter))
      (error "脚本化 adapter 的剧本用完了")))

;;; ---------------------------------------------------------------------------
;;; 后端：standard 档 + 一次性 home
;;; ---------------------------------------------------------------------------

(defparameter *backend*
  (make-instance 'eikonal.chat.harness:harness.chat.backend
                 :profile :standard
                 :config-overrides (list :provider "scripted" :model "scripted"
                                         :home (namestring *home*))))

(defparameter *session*
  (eikonal.chat:make-chat-session :anchor *workspace* :backend *backend*))

(eikonal.chat:chat-backend-open *backend* *session*)

(defparameter *first-id* (eikonal.chat:chat-session-backend-session *session*))

(check "第一次 open 记下了 dsh 的会话 id" (and *first-id* (plusp (length *first-id*)))
       (format nil "id=~s" *first-id*))

;;; ---------------------------------------------------------------------------
;;; 第一轮
;;; ---------------------------------------------------------------------------

(let* ((ctx (eikonal.chat.harness:harness.chat.backend.context *backend* *session*))
       (adapter (make-instance 'recording-adapter
                               :script (list (text-response "第一答")))))
  (eikonal.harness.llm.llm:llm-register-adapter ctx (list "scripted") adapter)
  (eikonal.chat:chat-send *session* "续聊前的问题")
  (check "第一轮回得来，面板两条消息"
         (= 2 (length (eikonal.chat:chat-session-messages *session*)))
         (format nil "~s" (mapcar #'eikonal.chat:chat-message-text
                                  (eikonal.chat:chat-session-messages *session*))))
  (check "第一轮请求里只有这一问"
         (let ((request (first (recording-adapter-requests adapter))))
           (and request (member "续聊前的问题" request :test #'string=)))))

;;; ---------------------------------------------------------------------------
;;; 拆树 = 编辑器退出；再把同一条会话 open 回来
;;; ---------------------------------------------------------------------------

(eikonal.chat.harness:harness.chat.backend.stop *backend*)

(check "拆树后 deployment 表空了（模拟进程退出）"
       (zerop (hash-table-count
               (eikonal.chat.harness:harness.chat.backend.deployments *backend*))))
(check "拆树后 agent 表空了"
       (zerop (hash-table-count
               (eikonal.chat.harness:harness.chat.backend.agents *backend*))))
(check "会话上的持久身份没有被拆树抹掉"
       (string= *first-id* (eikonal.chat:chat-session-backend-session *session*)))

(eikonal.chat:chat-backend-open *backend* *session*)

(check "重开之后还是同一条 dsh 会话（id 没变）"
       (string= *first-id* (eikonal.chat:chat-session-backend-session *session*))
       (format nil "id=~s" (eikonal.chat:chat-session-backend-session *session*)))
(check "重开只装回一棵树"
       (= 1 (hash-table-count
             (eikonal.chat.harness:harness.chat.backend.deployments *backend*))))

;;; ---------------------------------------------------------------------------
;;; 第二轮：模型请求里要看得见上一轮
;;; ---------------------------------------------------------------------------

(let* ((ctx (eikonal.chat.harness:harness.chat.backend.context *backend* *session*))
       (adapter (make-instance 'recording-adapter
                               :script (list (text-response "第二答")))))
  (eikonal.harness.llm.llm:llm-register-adapter ctx (list "scripted") adapter)
  (eikonal.chat:chat-send *session* "续聊后的问题")
  (let ((request (first (recording-adapter-requests adapter))))
    (check "续聊的请求带着上一轮的用户消息"
           (and request (member "续聊前的问题" request :test #'string=))
           (format nil "~s" request))
    (check "续聊的请求带着上一轮的助手回答"
           (and request (member "第一答" request :test #'string=))))
  (check "面板只多出这一轮的两条（没有把上一轮重记一遍）"
         (= 4 (length (eikonal.chat:chat-session-messages *session*)))
         (format nil "~s" (mapcar #'eikonal.chat:chat-message-text
                                  (eikonal.chat:chat-session-messages *session*)))))

;;; ---------------------------------------------------------------------------
;;; 读不回来的那条路：错的 id 要落到新会话，并留一条说明
;;; ---------------------------------------------------------------------------

(let* ((other-workspace (merge-pathnames "other/" *root*))
       (other (eikonal.chat:make-chat-session
               :anchor (progn (ensure-directories-exist other-workspace) other-workspace)
               :backend *backend*)))
  ;; 手工放一个不存在的 id：open 应该读不回来、换成新 id，并在面板上说明。
  (setf (eikonal.chat:chat-session-backend-session other) "session-does-not-exist")
  (eikonal.chat:chat-backend-open *backend* other)
  (check "读不回来的 id 会换成新 id"
         (and (eikonal.chat:chat-session-backend-session other)
              (not (string= "session-does-not-exist"
                            (eikonal.chat:chat-session-backend-session other)))))
  (check "读不回来时面板上有一条 :error 说明"
         (let ((messages (eikonal.chat:chat-session-messages other)))
           (and (= 1 (length messages))
                (eq :error (eikonal.chat:chat-message-kind (first messages)))
                (search "读不回来" (eikonal.chat:chat-message-text (first messages)))))))

;;; ---------------------------------------------------------------------------
;;; 空闲回收：没有 agent 的树按空闲时长拆掉，再开时重新装树并续上
;;; ---------------------------------------------------------------------------

(eikonal.chat:chat-backend-close *backend* *session*)
(check "close 之后持久身份还在" (string= *first-id*
                                     (eikonal.chat:chat-session-backend-session *session*))
       (format nil "id=~s" (eikonal.chat:chat-session-backend-session *session*)))

;; 同一个进程里关掉 agent 再开：拆解函数必须把写句柄关掉，否则续聊会被「正被写」挡住。
(eikonal.chat:chat-backend-open *backend* *session*)
(check "关掉 agent 后在同一棵树上续回来（写句柄真的关了）"
       (string= *first-id* (eikonal.chat:chat-session-backend-session *session*))
       (format nil "id=~s" (eikonal.chat:chat-session-backend-session *session*)))
(eikonal.chat:chat-backend-close *backend* *session*)

(let ((reclaimed (eikonal.chat.harness:harness.chat.backend.reclaim-idle *backend* 0)))
  (check "空闲回收拆掉了没有 agent 的树" (plusp reclaimed)
         (format nil "拆了 ~d 棵" reclaimed))
  (check "回收后主线那棵树不在表里了"
         (null (gethash (namestring *workspace*)
                        (eikonal.chat.harness:harness.chat.backend.deployments *backend*)))))

(eikonal.chat:chat-backend-open *backend* *session*)
(check "回收后再开：装回一棵树，并按原 id 续上"
       (and (gethash (namestring *workspace*)
                     (eikonal.chat.harness:harness.chat.backend.deployments *backend*))
            (string= *first-id* (eikonal.chat:chat-session-backend-session *session*)))
       (format nil "deployments=~d id=~s msgs=~s"
               (hash-table-count
                (eikonal.chat.harness:harness.chat.backend.deployments *backend*))
               (eikonal.chat:chat-session-backend-session *session*)
               (mapcar #'eikonal.chat:chat-message-text
                       (eikonal.chat:chat-session-messages *session*))))

(eikonal.chat.harness:harness.chat.backend.stop *backend*)

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%"
        (- *checks* *failures*) *failures*)
(finish-output)
