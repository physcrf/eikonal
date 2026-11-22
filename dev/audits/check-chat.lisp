;;; 对象与聊天模型的审计（不开窗，不连模型）。
;;;
;;;   sbcl --non-interactive --load check-chat.lisp
;;;
;;; 前半是「对象」这个概念：一条路径（目录或文件）、按路径去重、按名字找、取所在目录、
;;; 列祖先目录。后半是聊天模型：会话的锚点、会话登记表、锚点继承规则、后端协议、登记表、
;;; 以及自带的假后端。dsh 后端不在这一份里 —— 它要拉进整棵 dsh 的依赖，单独一份
;;; check-chat-harness.lisp。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

;; 这一份会真的登记会话（CHAT-SESSION-FOR-ANCHOR 等）—— 把落盘指到临时目录，绝不往用户
;; 真实的 ~/.eikonal.d/（本机是个坚果云同步目录）里写进审计造出来的假会话。
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-chat-audit/state/")

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))
(defun same-path (a b)
  "两个 pathname/namestring 是不是同一条路径（都按 namestring 比）。"
  (equal (namestring a) (namestring b)))

;;; ---------------------------------------------------------------------------
;;; 1. 对象
;;; ---------------------------------------------------------------------------

(defparameter *root* #p"/tmp/eikonal-chat-audit/demo-project/")

(let ((object (eikonal.base:make-object *root* :kind :directory)))
  (check "目录对象的路径就是那个目录（正规化成带尾斜杠的目录 pathname）"
         (same-path (eikonal.base:object-path object)
                    (uiop:ensure-directory-pathname *root*)))
  (check "目录对象的种类是 :directory" (eq (eikonal.base:object-kind object) :directory))
  (check "名字默认取目录名" (string= (eikonal.base:object-name object) "demo-project")
         (princ-to-string (eikonal.base:object-name object)))
  (check "同一条路径反复打开是同一个对象"
         (eq object (eikonal.base:make-object *root* :kind :directory)))
  (check "按对象找得到" (eq object (eikonal.base:find-object object)))
  (check "按路径 pathname 找得到" (eq object (eikonal.base:find-object *root*)))
  (check "按名字找得到（不分大小写）"
         (eq object (eikonal.base:find-object "DEMO-project")))
  (check "按符号找得到" (eq object (eikonal.base:find-object :demo-project)))
  (check "找不到的指称给 NIL"
         (and (null (eikonal.base:find-object "没有这个对象"))
              (null (eikonal.base:find-object #p"/tmp/eikonal-chat-audit/nope/")))))

(let* ((explicit (eikonal.base:make-object #p"/tmp/eikonal-chat-audit/other-dir/"
                                           :kind :directory :name "显式名字"))
       (all (eikonal.base:all-objects)))
  (check "显式名字优先于目录名" (string= (eikonal.base:object-name explicit) "显式名字"))
  (check "两个对象都在登记表里" (and (member explicit all) (>= (length all) 2))))

;;; 目录对象 / 文件对象各自「所在」的目录。
(let* ((directory (eikonal.base:make-object #p"/tmp/eikonal-chat-audit/demo-project/"
                                            :kind :directory))
       (file (eikonal.base:make-object #p"/tmp/eikonal-chat-audit/demo-project/note.txt"
                                       :kind :file)))
  (check "文件对象的名字取文件名" (string= (eikonal.base:object-name file) "note.txt"))
  (check "文件对象所在的目录是它上一层"
         (same-path (eikonal.base:object-directory file)
                    (eikonal.base:object-path directory)))
  (check "目录对象所在的目录就是它自己"
         (same-path (eikonal.base:object-directory directory)
                    (eikonal.base:object-path directory))))

;;; 祖先目录：从自己排到根。
(let ((ancestors (eikonal.base:directory-ancestors
                  #p"/tmp/eikonal-chat-audit/demo-project/sub/")))
  (check "祖先目录从自己排到根（第一个是自己）"
         (same-path (first ancestors) #p"/tmp/eikonal-chat-audit/demo-project/sub/"))
  (check "祖先目录的第二项是上一级"
         (same-path (second ancestors) #p"/tmp/eikonal-chat-audit/demo-project/"))
  (check "祖先目录最后一项是根目录"
         (same-path (car (last ancestors)) #p"/"))
  (check "目录 pathname 的判别只看 pathname 自己（不碰磁盘）"
         (and (eikonal.base:directory-pathname-p #p"/tmp/demo-project/")
              (not (eikonal.base:directory-pathname-p #p"/tmp/demo-project/note.txt")))))

;;; ---------------------------------------------------------------------------
;;; 2. 一条消息
;;; ---------------------------------------------------------------------------

(let ((message (eikonal.chat:make-chat-message :user "你好")))
  (check "消息的四个字段"
         (and (eq (eikonal.chat:chat-message-role message) :user)
              (string= (eikonal.chat:chat-message-text message) "你好")
              (eq (eikonal.chat:chat-message-kind message) :text)
              (null (eikonal.chat:chat-message-error-p message)))))

;;; ---------------------------------------------------------------------------
;;; 3. 一次回合：用户那条 + 后端那几条，按顺序记下
;;; ---------------------------------------------------------------------------

(defparameter *anchor* #p"/tmp/eikonal-chat-audit/session-dir/")

(let* ((session (eikonal.chat:make-chat-session :anchor *anchor*))
       (backend (eikonal.chat:chat-session-backend session))
       (replies (eikonal.chat:chat-send session "  你好  ")))
  (check "没加载 dsh 时默认后端是 echo"
         (and backend (string= (eikonal.chat:chat-backend-name backend) "echo")))
  (check "回合返回后端给的那条" (= (length replies) 1))
  (check "空白被裁掉" (string= (eikonal.chat:chat-message-text (first replies)) "echo: 你好")
         (princ-to-string (eikonal.chat:chat-message-text (first replies))))
  (check "消息按时间顺序：用户在前，助手在后"
         (let ((messages (eikonal.chat:chat-session-messages session)))
           (and (= (length messages) 2)
                (eq (eikonal.chat:chat-message-role (first messages)) :user)
                (eq (eikonal.chat:chat-message-role (second messages)) :assistant))))
  (check "回合结束后状态回到空闲" (eq (eikonal.chat:chat-session-state session) :idle))
  (check "O(1) 的消息条数与消息表一致"
         (= (eikonal.chat:chat-session-message-count session)
            (length (eikonal.chat:chat-session-messages session)))
         (format nil "count=~a list=~a"
                 (eikonal.chat:chat-session-message-count session)
                 (length (eikonal.chat:chat-session-messages session))))
  (check "会话记着它挂在哪个目录（锚点，正规化成目录 pathname）"
         (same-path (eikonal.chat:chat-session-anchor session) *anchor*))
  (check "没有锚点的会话锚点是 NIL"
         (null (eikonal.chat:chat-session-anchor
                (eikonal.chat:make-chat-session)))))

(let ((session (eikonal.chat:make-chat-session :anchor *anchor*)))
  (check "只有空白的输入不产生回合"
         (and (null (eikonal.chat:chat-send session "   "))
              (null (eikonal.chat:chat-session-messages session)))))

;;; 多轮：第二轮的 since 从第一轮之后算起，所以消息只会多，不会重。
(let ((session (eikonal.chat:make-chat-session :anchor *anchor*)))
  (eikonal.chat:chat-send session "one")
  (eikonal.chat:chat-send session "two")
  (check "两轮之后是四条消息，顺序 用户/助手 用户/助手"
         (let ((messages (eikonal.chat:chat-session-messages session)))
           (and (= (length messages) 4)
                (equal (mapcar #'eikonal.chat:chat-message-role messages)
                       '(:user :assistant :user :assistant))
                (string= (eikonal.chat:chat-message-text (third messages)) "two")))))

;;; ---------------------------------------------------------------------------
;;; 4. 假后端的脚本
;;; ---------------------------------------------------------------------------

(let* ((backend (make-instance 'eikonal.chat:echo-chat-backend
                               :script (list "第一答" "第二答")))
       (session (eikonal.chat:make-chat-session :anchor *anchor* :backend backend)))
  (eikonal.chat:chat-send session "问一")
  (eikonal.chat:chat-send session "问二")
  (eikonal.chat:chat-send session "问三")
  (check "脚本按顺序一条条答，脚本空了回到 echo"
         (equal (mapcar #'eikonal.chat:chat-message-text
                        (remove-if (lambda (m)
                                     (eq (eikonal.chat:chat-message-role m) :user))
                                   (eikonal.chat:chat-session-messages session)))
                '("第一答" "第二答" "echo: 问三"))))

;;; ---------------------------------------------------------------------------
;;; 5. 后端报错只是一个失败的回合，不是聊天框的结束
;;; ---------------------------------------------------------------------------

(defclass failing-backend (eikonal.chat:chat-backend) ())

(defmethod eikonal.chat:chat-backend-name ((backend failing-backend))
  (declare (ignore backend))
  "failing")

;;; 方法要让出 `&key on-message`：实时投影给 CHAT-BACKEND-SEND 加了这个关键字参数之后，
;;; 不带 &key 的方法与泛函数**不再同余**，SBCL 加方法时会当场报错（这一条以前漏跑了，
;;; 加载这份审计就会在下面这行炸掉）。
(defmethod eikonal.chat:chat-backend-send ((backend failing-backend) session prompt
                                           &key on-message)
  (declare (ignore backend session prompt on-message))
  (error "后端炸了"))

(let* ((session (eikonal.chat:make-chat-session
                 :anchor *anchor* :backend (make-instance 'failing-backend)))
       (replies (eikonal.chat:chat-send session "问"))
       (last (car (last (eikonal.chat:chat-session-messages session)))))
  (check "后端报错记成一条 :error 消息，而且返回它"
         (and (= (length replies) 1)
              (eq (eikonal.chat:chat-message-kind last) :error)
              (eikonal.chat:chat-message-error-p last)
              (search "后端炸了" (eikonal.chat:chat-message-text last))))
  (check "报错之后状态仍是空闲（还能接着问）"
         (eq (eikonal.chat:chat-session-state session) :idle)))

;;; ---------------------------------------------------------------------------
;;; 6. 会话登记表与锚点继承（这次改动的核心）
;;; ---------------------------------------------------------------------------
;;;
;;; 规则：目录对象挂它自己；文件对象先看它所在的目录以及各级祖先里有没有已经开了会话的，
;;; 有就继承**最靠根**的那一个，没有就挂它自己的目录。

;; 先在一个没有上级会话的深处放一个文件：它该挂自己的目录。
(check "没有祖先会话时，文件挂它自己的目录"
       (same-path (eikonal.chat:chat-anchor-for-path
                   #p"/tmp/eikonal-chat-audit/lonely/note.txt" :file)
                  #p"/tmp/eikonal-chat-audit/lonely/"))

;; 目录对象不继承：就是它自己。
(check "目录对象不继承，锚点就是它自己"
       (same-path (eikonal.chat:chat-anchor-for-path
                   #p"/tmp/eikonal-chat-audit/proj/sub/" :directory)
                  #p"/tmp/eikonal-chat-audit/proj/sub/"))

;; 开一个项目目录的 AI，再开它下面（以及子目录下面）的文件：继承那个目录。
(defparameter *proj-session*
  (eikonal.chat:chat-session-for-anchor #p"/tmp/eikonal-chat-audit/proj/"))

(check "同一个目录反复取到同一条会话"
       (eq *proj-session*
           (eikonal.chat:chat-session-for-anchor #p"/tmp/eikonal-chat-audit/proj/")))
(check "打开某目录的 AI 之后，它下面的文件继承那个目录"
       (same-path (eikonal.chat:chat-anchor-for-path
                   #p"/tmp/eikonal-chat-audit/proj/note.txt" :file)
                  #p"/tmp/eikonal-chat-audit/proj/"))
(check "子目录下面的文件也继承那个（最上级的）目录"
       (same-path (eikonal.chat:chat-anchor-for-path
                   #p"/tmp/eikonal-chat-audit/proj/sub/deep/deep.txt" :file)
                  #p"/tmp/eikonal-chat-audit/proj/"))
(check "文件用的会话就是它继承到的那个目录的那条"
       (eq (eikonal.chat:chat-session-for-path
            #p"/tmp/eikonal-chat-audit/proj/sub/deep/deep.txt" :file)
           *proj-session*))

;; 再开子目录的 AI：这时中间的目录也有会话了（它自己开的），
;; 但最靠根的仍然是 proj/ —— 继承规则取最靠根的那个。
(defparameter *sub-session*
  (eikonal.chat:chat-session-for-anchor #p"/tmp/eikonal-chat-audit/proj/sub/"))

(check "两条不同的锚点各有会话" (not (eq *proj-session* *sub-session*)))
(check "有多个祖先会话时取最靠根的那一个"
       (same-path (eikonal.chat:chat-anchor-for-path
                   #p"/tmp/eikonal-chat-audit/proj/sub/deep.txt" :file)
                  #p"/tmp/eikonal-chat-audit/proj/"))

;; 挂在同一个锚点下的标签页共享同一条对话：往目录会话里发一条，文件会话也看得见。
(eikonal.chat:chat-send *proj-session* "项目的问题")
(check "文件与它的祖先目录共享同一条对话（消息看得见）"
       (let ((file-session (eikonal.chat:chat-session-for-path
                            #p"/tmp/eikonal-chat-audit/proj/sub/deep.txt" :file)))
         (and (eq file-session *proj-session*)
              (= (length (eikonal.chat:chat-session-messages file-session)) 2))))

;;; ---------------------------------------------------------------------------
;;; 7. 后端登记表
;;; ---------------------------------------------------------------------------

(check "自带的后端里有 echo"
       (eq (eikonal.chat:find-chat-backend "echo")
           (eikonal.chat:find-chat-backend :echo)))
(check "没登记过的名字给 NIL" (null (eikonal.chat:find-chat-backend "没有这个后端")))
(check "默认后端有东西可用" (not (null (eikonal.chat:default-chat-backend))))
(let ((failing (make-instance 'failing-backend)))
  (eikonal.chat:register-chat-backend failing)
  (check "登记之后找得到，按符号也行"
         (eq failing (eikonal.chat:find-chat-backend 'failing)))
  (check "all-chat-backends 按名字排序"
         (equal (mapcar #'eikonal.chat:chat-backend-name (eikonal.chat:all-chat-backends))
                (sort (mapcar #'eikonal.chat:chat-backend-name (eikonal.chat:all-chat-backends))
                      #'string-lessp))))

;;; ---------------------------------------------------------------------------
;;; 8. 随回合带给后端的「当前页面正文」
;;; ---------------------------------------------------------------------------
;;;
;;; 拼与去重都在 CHAT-ATTACH-CONTEXT 里；**谁该附**由界面决定（只有当前页面、且只有还没
;;; 落盘的缓冲区，见 GUI 的 CURRENT-PAGE-CONTEXT）。这里验的是这一层的四条：附上去、
;;; 同一段不重复附、改了才再附、用户那条消息始终是原话。

(defun last-reply-text (session)
  "这条会话最后一条消息的正文（这个审计里后端是 echo，回的正是它收到的提示）。"
  (eikonal.chat:chat-message-text
   (car (last (eikonal.chat:chat-session-messages session)))))

(let ((session (eikonal.chat:make-chat-session :anchor *anchor*)))
  (eikonal.chat:chat-send session "问甲" :context "正文甲" :label "草稿")
  (check "正文随回合带了进去，连它的名字一起"
         (let ((reply (last-reply-text session)))
           (and (search "正文甲" reply) (search "草稿" reply) (search "问甲" reply))))
  (check "用户那条消息仍是原话（正文只并进发给后端的那份）"
         (string= "问甲" (eikonal.chat:chat-message-text
                          (first (eikonal.chat:chat-session-messages session)))))
  (eikonal.chat:chat-send session "问乙" :context "正文甲" :label "草稿")
  (check "正文没变就不重复带（这一回合只发用户那句）"
         (string= "echo: 问乙" (last-reply-text session)))
  (eikonal.chat:chat-send session "问丙" :context "正文乙" :label "草稿")
  (check "正文改了才再带一次"
         (let ((reply (last-reply-text session)))
           (and (search "正文乙" reply) (search "问丙" reply))))
  (check "会话记着最近附过的那一段"
         (string= "正文乙" (eikonal.chat:chat-session-last-context session))))

(let ((session (eikonal.chat:make-chat-session :anchor *anchor*)))
  (eikonal.chat:chat-send session "问" :context "")
  (check "空串正文不附" (string= "echo: 问" (last-reply-text session)))
  (eikonal.chat:chat-send session "问二" :context "   ")
  (check "只有空白的正文也不附" (string= "echo: 问二" (last-reply-text session)))
  (eikonal.chat:chat-send session "问三")
  (check "不给正文就照旧" (string= "echo: 问三" (last-reply-text session)))
  (check "没附过就不会有「最近附过的」" (null (eikonal.chat:chat-session-last-context session))))

;;; ---------------------------------------------------------------------------
;;; 9. 重入与状态复位
;;; ---------------------------------------------------------------------------
;;;
;;; 一个会话同时跑两个回合，两个 worker 会操作同一个后端 agent 与同一份消息表，答案重复、
;;; 丢失或乱序，而 :IDLE 还会被先回来的那个提前置回。CHAT-BEGIN-TURN 因此在 :RUNNING 时
;;; 拒绝新回合。拼正文那一步也挪进了 CHAT-FINISH-TURN 的 handler-case：它原来在
;;; unwind-protect 之外，一旦出错，状态复位不执行，会话会永远卡在 :RUNNING。

(let ((session (eikonal.chat:make-chat-session :anchor *anchor*)))
  (check "BEGIN-TURN 起了回合，状态是 :running"
         (let ((prompt (eikonal.chat:chat-begin-turn session "第一问")))
           (and prompt (eq (eikonal.chat:chat-session-state session) :running))))
  (check "回合进行中再 BEGIN 被拒绝，且不追加用户消息"
         (and (null (eikonal.chat:chat-begin-turn session "第二问"))
              (= (length (eikonal.chat:chat-session-messages session)) 1)))
  (eikonal.chat:chat-finish-turn session "第一问")
  (check "回合跑完复位到 :idle"
         (eq (eikonal.chat:chat-session-state session) :idle))
  (check "复位后能再起一个回合"
         (and (eikonal.chat:chat-begin-turn session "第二问")
              (eq (eikonal.chat:chat-session-state session) :running)))
  (eikonal.chat:chat-finish-turn session "第二问"))

;;; 拼正文出错（context 不是能动 string-trim 的东西）也只记一条 :error，并复位。
(let ((session (eikonal.chat:make-chat-session :anchor *anchor*)))
  (let ((prompt (eikonal.chat:chat-begin-turn session "问")))
    (let ((replies (eikonal.chat:chat-finish-turn session prompt :context 42 :label "x")))
      (check "拼正文出错也记成 :error 消息"
             (and (= (length replies) 1)
                  (eq (eikonal.chat:chat-message-kind (first replies)) :error)))
      (check "拼正文出错后状态仍复位到 :idle"
             (eq (eikonal.chat:chat-session-state session) :idle)))))

;;; ---------------------------------------------------------------------------
;;; 10. 失败的回合不记正文；退出收尾
;;; ---------------------------------------------------------------------------

;; 附过的正文要等后端答了才算数：失败的回合把记号退回，下一次同一段没变过的未保存正文
;; 还会再带上（不然模型只能照盘上那份旧内容答）。
(let ((session (eikonal.chat:make-chat-session
                :anchor *anchor* :backend (make-instance 'failing-backend))))
  (eikonal.chat:chat-send session "问" :context "正文" :label "草稿")
  (check "失败的回合不记「最近附过的正文」"
         (null (eikonal.chat:chat-session-last-context session))
         (format nil "~s" (eikonal.chat:chat-session-last-context session))))

;; SHUTDOWN-CHAT：每个会话关一次 + 每个后端整体收尾一次。
(defclass shutdown-recording-backend (eikonal.chat:chat-backend)
  ((%close-count :initform 0 :accessor close-count)
   (%shutdown-count :initform 0 :accessor shutdown-count)))

(defmethod eikonal.chat:chat-backend-name ((backend shutdown-recording-backend))
  (declare (ignore backend))
  "shutdown-recording")

(defmethod eikonal.chat:chat-backend-close ((backend shutdown-recording-backend) session)
  (declare (ignore session))
  (incf (close-count backend)))

(defmethod eikonal.chat:chat-backend-shutdown ((backend shutdown-recording-backend))
  (incf (shutdown-count backend)))

(let* ((backend (make-instance 'shutdown-recording-backend))
       (session (eikonal.chat:make-chat-session :anchor *anchor* :backend backend)))
  (eikonal.chat:register-chat-backend backend)
  (eikonal.chat:register-chat-session session)
  (eikonal.chat:shutdown-chat)
  (check "SHUTDOWN-CHAT 关每个会话、收每个后端"
         (and (plusp (close-count backend)) (plusp (shutdown-count backend)))
         (format nil "close=~a shutdown=~a"
                 (close-count backend) (shutdown-count backend))))

;;; ---------------------------------------------------------------------------
;;; 11. 开新对话：同一个锚点换一条新的当前会话，旧的留着
;;; ---------------------------------------------------------------------------

(let* ((anchor #p"/tmp/eikonal-chat-audit/new-chat/")
       (old (eikonal.chat:chat-session-for-anchor anchor)))
  (eikonal.chat:chat-send old "旧对话的问题")
  (let ((new (eikonal.chat:new-chat-session anchor)))
    (check "开新对话给的是另一条会话" (and new (not (eq new old))))
    (check "新对话成为这个锚点的当前会话"
           (eq new (eikonal.chat:chat-session-for-anchor anchor)))
    (check "新对话是干净的（没有消息、状态 :idle）"
           (and (null (eikonal.chat:chat-session-messages new))
                (eq (eikonal.chat:chat-session-state new) :idle)))
    (check "新对话沿用旧会话的锚点"
           (same-path (eikonal.chat:chat-session-anchor new) anchor))
    (check "旧对话没有被删：还在 ALL-CHAT-SESSIONS 里、消息也在"
           (let ((all (eikonal.chat:all-chat-sessions)))
             (and (member old all :test #'eq)
                  (find "旧对话的问题" (eikonal.chat:chat-session-messages old)
                        :key #'eikonal.chat:chat-message-text :test #'string=))))
    (eikonal.chat:chat-send (eikonal.chat:chat-session-for-anchor anchor) "新对话的问题")
    (check "新对话可以接着聊：用户那条与回复都进了新会话"
           (let* ((current (eikonal.chat:chat-session-for-anchor anchor))
                  (messages (eikonal.chat:chat-session-messages current)))
             (and (eq current new)
                  (= (length messages) 2)
                  (string= "新对话的问题"
                           (eikonal.chat:chat-message-text (first messages))))))))

;; 上一回合还在跑时不换：返回 NIL，当前会话不变。
(let* ((anchor #p"/tmp/eikonal-chat-audit/new-chat-busy/")
       (busy (eikonal.chat:chat-session-for-anchor anchor)))
  (eikonal.chat:chat-begin-turn busy "先挂着")
  (check "上一回合还在跑时开新对话被拒（返回 NIL、当前会话不变）"
         (and (null (eikonal.chat:new-chat-session anchor))
              (eq busy (eikonal.chat:chat-session-for-anchor anchor))))
  (eikonal.chat:chat-finish-turn busy "先挂着"))

;; 开新对话会释放旧会话的后端（CHAT-BACKEND-CLOSE）。
(let* ((backend (make-instance 'shutdown-recording-backend))
       (anchor #p"/tmp/eikonal-chat-audit/new-chat-close/")
       (old (eikonal.chat:make-chat-session :anchor anchor :backend backend)))
  (eikonal.chat:register-chat-session old)
  (setf (close-count backend) 0)
  (eikonal.chat:new-chat-session anchor :backend backend)
  (check "开新对话会关掉旧会话的后端"
         (plusp (close-count backend))
         (format nil "close=~a" (close-count backend))))

(check "MAKE-CHAT-MESSAGE 校验 role 与 text"
       (and (handler-case (progn (eikonal.chat:make-chat-message :user nil) nil)
              (error () t))
            (handler-case (progn (eikonal.chat:make-chat-message "user" "x") nil)
              (error () t)))
       "role/text 给错的值都要报错")

;;; ---------------------------------------------------------------------------
;;; 身份（persona）闭集与按页面推默认
;;; ---------------------------------------------------------------------------

(check "persona 候选是 auto + 七档"
       (equal (eikonal.chat:chat-persona-names)
              '("auto" "lisp-master" "writing" "math" "mathematician"
                "theoretical-physicist" "research" "general"))
       (format nil "~s" (eikonal.chat:chat-persona-names)))

(check "persona 名字/前缀/短标签一致"
       (and (string= "You are a Lisp master."
                     (eikonal.chat:chat-persona-prefix :lisp-master))
            (string= "Lisp master" (eikonal.chat:chat-persona-label :lisp-master))
            (string= "Lisp master"
                     (eikonal.chat:chat-persona-label-for-prefix
                      "You are a Lisp master."))
            (not (eikonal.chat:chat-persona-p :nope))))

(check "新增数学家/理论物理学家：名字、前缀、中文别名"
       (and (string= "You are a mathematician."
                     (eikonal.chat:chat-persona-prefix :mathematician))
            (string= "mathematician"
                     (eikonal.chat:chat-persona-label :mathematician))
            (string= "You are a theoretical physicist."
                     (eikonal.chat:chat-persona-prefix :theoretical-physicist))
            (eq :mathematician (eikonal.chat:chat-persona-from-name "数学家"))
            (eq :theoretical-physicist
                (eikonal.chat:chat-persona-from-name "理论物理学家"))))

(check "persona 名字解析：auto/已知/未知"
       (and (null (eikonal.chat:chat-persona-from-name "auto"))
            (null (eikonal.chat:chat-persona-from-name "   "))
            (eq :writing (eikonal.chat:chat-persona-from-name "Writing"))
            (eq :unknown (eikonal.chat:chat-persona-from-name "pirate"))))

(check "按路径推身份：lisp / 文档 / 数学 / 未知 / 无页面"
       (and (eq :lisp-master
                (eikonal.chat:chat-persona-for-path "/x/eikonal/code/foo.lisp"))
            (eq :writing
                (eikonal.chat:chat-persona-for-path "/x/notes/plan.md"))
            (eq :math
                (eikonal.chat:chat-persona-for-path "/x/paper/main.tex"))
            (eq :math
                (eikonal.chat:chat-persona-for-path
                 "/x/eikonal.latex/style.css"))
            (null (eikonal.chat:chat-persona-for-path "/x/data.bin"))
            (null (eikonal.chat:chat-persona-for-path nil))))

(let ((session (eikonal.chat:make-chat-session :anchor #p"/tmp/eikonal-chat-audit/persona/")))
  (check "新会话身份默认 auto（NIL）"
         (null (eikonal.chat:chat-session-persona session)))
  (setf (eikonal.chat:chat-session-persona session) :writing)
  (let* ((plist (eikonal.chat::chat-session-plist session))
         (back (eikonal.chat::chat-session-from-plist plist)))
    (check "显式身份落盘后读回还是它"
           (eq :writing (eikonal.chat:chat-session-persona back))
           (format nil "~s" (getf plist :persona))))
  (setf (eikonal.chat:chat-session-persona session) nil)
  (check "auto 不写进落盘记录（旧文件不会被改成另一个人）"
         (null (getf (eikonal.chat::chat-session-plist session) :persona))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
;; 有失败就非零退出：CHECK-ALL 只看退出码。
(uiop:quit (if (zerop *failures*) 0 1))
