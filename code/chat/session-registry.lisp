;;; 会话登记表与锚点继承。
;;; 会话本身见 SESSION.LISP。
(cl:in-package #:eikonal.chat)

;; SWITCH-CHAT-SESSION 在运行时才用到它；STORE.LISP 在本文件之后加载。
(declaim (ftype (function (t) t) chat-store-save-workspace-record))

;;; ---------------------------------------------------------------------------
;;; 会话登记表与锚点继承
;;; ---------------------------------------------------------------------------

(defvar *chat-sessions* '()
  "已在用的会话，最近登记/取用的在前。

**同一个锚点目录可以有多条**：开新对话（NEW-CHAT-SESSION）会为同一个目录再登记一条新的、
并把它顶到最前，旧的那条**留在表里**（照常落盘，不删 —— 登录时也不用去重）。所以这个表
不是「一个锚点一条」，而是「一个锚点一组，最近的那条是当前会话」（见 FIND-CHAT-SESSION）。")

(defvar *chat-sessions-lock* (bt:make-lock "eikonal chat sessions")
  "保护 *CHAT-SESSIONS* 列表；frame 线程登记、回合线程/后台遍历同时发生。")

(defun all-chat-sessions ()
  "所有已登记的会话，按登记顺序（最早的在前）。"
  (bt:with-lock-held (*chat-sessions-lock*)
    (reverse *chat-sessions*)))

(defun %register-chat-session (session)
  (setf *chat-sessions*
        (cons session (remove session *chat-sessions* :test #'eq)))
  session)

(defun register-chat-session (session)
  "把 SESSION 登记进 *CHAT-SESSIONS* 的**最前**（于是成为它锚点的当前会话），返回它。

只去重**同一个对象**（同一个 SESSION 反复登记不会在表里出现两次）；**同一个锚点上的另一条
会话一个字不动** —— 开新对话后旧会话要留着，见 *CHAT-SESSIONS*。"
  (bt:with-lock-held (*chat-sessions-lock*)
    (%register-chat-session session)))

(defun chat-session-hidden-p (session)
  "这条对话是不是**不在**正常清单里（归档 / 软删除）。"
  (not (eq (chat-session-folder session) :inbox)))

(defun %find-chat-session (anchor)
  "锚点 ANCHOR 的当前会话：最近登记、且**没被归档/软删除**的那条。"
  (find-if (lambda (session)
             (and (equal (chat-session-key session) (chat-session-anchor-key anchor))
                  (not (chat-session-hidden-p session))))
           *chat-sessions*))

(defun find-chat-session (anchor)
  "锚点在 ANCHOR 目录的**当前**会话（该锚点最近登记的那条），没有就 NIL。

ANCHOR 为 NIL 时找那条没有锚点的当前会话。同一个目录开过新对话时，这里给的是新的那条；
旧的仍能在 ALL-CHAT-SESSIONS 里看到。"
  (bt:with-lock-held (*chat-sessions-lock*)
    (%find-chat-session anchor)))

(defun chat-session-for-anchor (anchor &key backend)
  "锚点在 ANCHOR 目录的**当前**会话，没有就建一条（并登记）。同一个目录反复问拿到同一条；
开过新对话之后，给的是新的那条（见 NEW-CHAT-SESSION）。"
  (bt:with-lock-held (*chat-sessions-lock*)
    (or (%find-chat-session anchor)
        (%register-chat-session
         (make-chat-session :anchor anchor :backend backend)))))

(defun new-chat-session (anchor &key backend)
  "为 ANCHOR 目录开一条**新对话**：登记一条新会话、把它顶成这个锚点的当前会话，返回它。

旧会话**不删**，仍留在登记表里（照常落盘，见 *CHAT-SESSIONS*），只是不再是当前会话；它的
后端在这里释放（CHAT-BACKEND-CLOSE，dsh 据此丢掉那条 agent；工作目录那棵树是共享的，
不拆）。BACKEND 不给就沿用旧会话的后端 —— 换一条新对话不该顺带换后端；一条旧会话都没有时
才落到默认后端。

**上一回合还在跑时不换**：返回 NIL（新会话与旧会话的落盘、计时、后端状态会互相打架，用户
也看不到旧回合的答案）。新会话是干净的：没有消息、没有上一回合的计时与用量，模型侧的上下文
由后端在第一次发送时按需重建（见 DSH 的 RUN-TURN：agent 不在就 CHAT-BACKEND-OPEN）。"
  (let ((current (find-chat-session anchor)))
    (when (and current (eq (chat-session-state current) :running))
      (return-from new-chat-session nil))
    (let ((session (register-chat-session
                    (make-chat-session
                     :anchor anchor
                     :backend (or backend
                                  (and current (chat-session-backend current)))))))
      ;; 登记顺序就是「谁是当前会话」，落盘的自然后果要跟上：新的在前、旧的在后，
      ;; 下次读回来当前会话还是这条新的（见 STORE.LISP 的 CHAT-STORE-NOTE-CHANGE）。
      (chat-store-note-change session)
      (when current
        ;; 关旧后端失败不阻止新会话，但要让人看得见（否则 agent 会悄悄漏一条）。
        (handler-case
            (chat-backend-close (chat-session-backend current) current)
          (error (condition)
            (format *error-output* "~&关闭旧聊天后端失败：~a~%" condition))))
      session)))

(defun chat-session-list (&key anchor folders)
  "对话清单：按「最后活动」从新到旧（同一时刻按 id 排，保证稳定）。

ANCHOR 给定就只要这个工作区的；FOLDERS 是要看的文件夹集合，缺省只要 `:INBOX`
（正常对话）。`*Chats*` 列表用它（见 CHAT-LIST.LISP）。
"
  (let ((folders (or folders '(:inbox))))
    (bt:with-lock-held (*chat-sessions-lock*)
      (sort (remove-if-not
             (lambda (session)
               (and (member (chat-session-folder session) folders)
                    (or (null anchor)
                        (equal (chat-session-key session)
                               (chat-session-anchor-key anchor)))))
             (copy-list *chat-sessions*))
            (lambda (a b)
              (let ((ta (chat-session-last-active a))
                    (tb (chat-session-last-active b)))
                (if (= ta tb)
                    (string> (chat-session-id a) (chat-session-id b))
                    (> ta tb))))))))

(defun chat-session-set-folder (session folder)
  "把 SESSION 放进 FOLDER（`:INBOX` / `:ARCHIVED` / `:TRASH`），落盘并返回 SESSION。

**只改这个键，不动磁盘文件**：恢复就是再改回来，不用 rename、也不会读漏（落盘布局见
STORE 的 CHAT-SESSION-PLIST）。离开正常文件夹时**释放后端**（dsh 那边把 agent 丢掉，
不再占着一条模型会话）；恢复回来之后后端按需重开（第一次发送时 CHAT-BACKEND-OPEN）。
"
  (unless (member folder '(:inbox :archived :trash))
    (error "未知的对话文件夹：~s" folder))
  ;; 归档/删除会关掉后端；正在跑的回合还拿着那个 agent，不能在这时把它抽走。
  ;; 与 NEW-CHAT-SESSION / SWITCH-CHAT-SESSION 的「跑着就切不动」保持同一条规矩。
  (when (and (not (eq folder :inbox))
             (eq (chat-session-state session) :running))
    (error "这条对话正在跑一个回合，等它收尾再归档/删除：~a"
           (chat-session-display-title session)))
  (unless (eq (chat-session-folder session) folder)
    (setf (chat-session-folder session) folder)
    (chat-session-touch session)
    (when (not (eq folder :inbox))
      (handler-case
          (chat-backend-close (chat-session-backend session) session)
        (error (condition)
          (format *error-output* "~&关闭聊天后端失败：~a~%" condition))))
    (chat-store-note-change session))
  session)

(defun chat-workspace-sessions (anchor)
  "锚点 ANCHOR（一个工作区）下的**全部**会话，按创建时间从新到旧。

工作区就是锚点目录：同一个目录开过多少条对话就有多少条（NEW-CHAT-SESSION 不删旧的）。
界面拿这份清单让人切回旧对话；FIND-CHAT-SESSION 给的仍是其中当前的那条。
"
  (bt:with-lock-held (*chat-sessions-lock*)
    (sort (remove-if-not
           (lambda (session)
             (equal (chat-session-key session) (chat-session-anchor-key anchor)))
           (copy-list *chat-sessions*))
          #'string> :key #'chat-session-id)))

(defun switch-chat-session (session)
  "把 SESSION 换回它工作区的**当前**会话，返回 SESSION；换不了返回 NIL。

只换登记表里「当前」的那一格，以及落盘的挂载记录（`workspace.sexp` 的 `:CURRENT`），
消息一条不动：旧对话本来就一直在登记表里、照常落盘，这里只是让它重新成为该锚点
FIND-CHAT-SESSION 给的那条。

当前那条**还在跑回合**时不换（返回 NIL）—— 与 NEW-CHAT-SESSION 同一个理由：面板换走之后
用户就看不到这一回合的答案了。目标已经是当前会话时什么都不做（返回它）。

目标在归档/废纸篓里时先把 `:FOLDER` 改回 `:INBOX`：`FIND-CHAT-SESSION` 只认正常文件夹，
不这么做就会出现「面板显示归档会话、登记表当前会话却是另一条」的分裂状态。
"
  (let* ((anchor (chat-session-anchor session))
         (current (find-chat-session anchor)))
    (cond
      ((eq current session) session)
      ((and current (eq (chat-session-state current) :running)) nil)
      (t
       ;; 取消归档要等确定能切之后再发生：当前回合在跑时上面已经返回 NIL，
       ;; 不能只因为用户按了一下 RET 就把归档条目改回 :INBOX（面板还没换）。
       (when (chat-session-hidden-p session)
         ;; 跑着的隐藏会话由 SET-FOLDER 自己拒绝；这里不吞那个错误。
         (chat-session-set-folder session :inbox))
       (register-chat-session session)
       ;; 只写这个工作区的挂载记录：切一条对话不该顺手把几 MB 的会话正文重写一遍。
       (chat-store-save-workspace-record anchor)
       session))))

(defun inherit-chat-anchor (directory)
  "文件对象该挂哪个锚点：DIRECTORY 以及它的各级祖先里**最靠根**那个已有会话的目录；
一个都没有就返回 DIRECTORY 自己。"
  (let ((found nil))
    (dolist (dir (base:directory-ancestors directory)
                 (or found (uiop:ensure-directory-pathname directory)))
      (when (find-chat-session dir) (setf found dir)))))

(defun chat-anchor-for-path (path kind)
  "PATH（KIND 是 :DIRECTORY 或 :FILE）这个对象该接哪条会话的锚点目录。

目录对象管它自己，所以锚点就是它。文件对象管它所在的目录，但**先看有没有上级已经开了
会话** —— 有就继承最靠根的那一条（「打开某目录的 AI 之后，再打开它下面（或子目录下面）
的文件，聊天框继承最上级那个 AI」），没有就挂在它自己的目录下。"
  (ecase kind
    (:directory (uiop:ensure-directory-pathname path))
    (:file (inherit-chat-anchor (uiop:pathname-directory-pathname path)))))

(defun chat-session-for-path (path kind &key backend)
  "PATH（KIND 是 :DIRECTORY 或 :FILE）这个对象该用的会话：按 CHAT-ANCHOR-FOR-PATH 定出
锚点，再取（没有就建）那条锚点的会话。"
  (chat-session-for-anchor (chat-anchor-for-path path kind) :backend backend))

