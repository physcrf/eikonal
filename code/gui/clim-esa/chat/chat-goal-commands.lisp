;;; 目标（goal）/ 计划模式（plan mode）/ 待办（todos）的 Emacs 风格入口。
;;;
;;; 没有 `/goal' 这类斜杠命令：输入框只发模型消息。操作走 M-x 命令与 `C-c a' 前缀键，
;;; 状态显示在窗口顶上那条 AI 状态栏（见 AI-STATUS-BAR.LISP），不占输入框上面的空间。
;;;
;;;   C-c a g   goal          新建或编辑目标（迷你缓冲预填当前正文）
;;;   C-c a s   goal-status   在迷你缓冲/对话区显示当前目标
;;;   C-c a p   goal-pause    暂停目标
;;;   C-c a r   goal-resume   恢复目标
;;;   C-c a c   goal-clear    清除目标
;;;   C-c a m   plan-mode     进入 / 退出计划模式
;;;   C-c a t   todos         显示当前待办表
;;;
;;; 命令本体直接调 CHAT-BACKEND-GOAL-COMMAND / CHAT-BACKEND-SET-PLAN-MODE；结果记成一条
;;; 系统消息，操作后的顶栏立刻重画（不必等 1 秒那口钟）。
;;;
;;; 这里调用的 READ-MINIBUFFER-LINE* / REFRESH-CHAT-TRANSCRIPT 在 CHAT-INPUT /
;;; CHAT-SURFACE-SUPPORT 之后才加载，先声明签名。
(cl:in-package #:eikonal.editor.base)

(declaim (ftype (function (t &key (:follow t) (:full t)) t) refresh-chat-transcript)
         (ftype (function (t t &key (:default t) (:initial t) (:completions t) (:history t))
                          (values t t))
                 read-minibuffer-line*))

;;; ---------------------------------------------------------------------------
;;; 读当前状态
;;; ---------------------------------------------------------------------------

(defun chat-goal-status (frame)
  "当前会话的后端状态；没有会话 / 后端时给 NIL。"
  (let* ((session (and (typep frame 'eikonal) (frame-chat-session frame)))
         (backend (and session (eikonal.chat:chat-session-backend session))))
    (when (and session backend)
      (handler-case (eikonal.chat:chat-backend-status backend session)
        (error () nil)))))

(defun chat-goal-context (frame)
  "返回 (VALUES BACKEND SESSION)；没有就 NIL。"
  (let* ((session (and (typep frame 'eikonal) (frame-chat-session frame)))
         (backend (and session (eikonal.chat:chat-session-backend session))))
    (and backend session (values backend session))))

(defun chat-goal-first-line (text)
  "TEXT 的第一行（迷你缓冲只有一行，长结果只报开头）。"
  (let ((newline (position #\Newline text)))
    (if newline (subseq text 0 newline) text)))

;;; ---------------------------------------------------------------------------
;;; 写：一条命令、一条系统消息、顶栏立刻重画
;;; ---------------------------------------------------------------------------

(defun chat-goal-report (frame text error-p)
  "把 TEXT 记成一条系统消息并重画对话区与 AI 顶栏；返回 TEXT。

**不写命令原文**：调用入口是 M-x / 键位，不是一行可回放的斜杠命令；系统消息只留结果。
"
  (let ((session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (when session
      (eikonal.chat:chat-append-message
       session :system text
       :kind (if error-p :error :text)
       :error-p (and error-p t))
      (refresh-chat-transcript frame :follow t)))
  (handler-case (refresh-ai-status-bar frame)
    (error () nil))
  text)

(defun chat-goal-execute (frame command)
  "在 FRAME 的会话上执行一条目标 COMMAND，结果写进对话区。"
  (multiple-value-bind (backend session) (chat-goal-context frame)
    (if (null backend)
        (progn (mini:display-message "没有可用的会话") nil)
        (multiple-value-bind (text error-p)
            (eikonal.chat:chat-backend-goal-command backend session command)
          (chat-goal-report frame text error-p)
          (mini:display-message "~a" (chat-goal-first-line text))
          (not error-p)))))

(defun chat-goal-edit (frame)
  "新建或编辑当前目标：迷你缓冲预填当前正文。"
  (let* ((status (chat-goal-status frame))
         (goal (getf status :goal))
         (objective (and goal (getf goal :objective))))
    (multiple-value-bind (text cancelled-p)
        (read-minibuffer-line*
         (eikonal.clim:frame-standard-input frame)
         (if goal "目标：" "新目标：")
         :initial (or objective ""))
      (cond
        (cancelled-p (mini:display-message "取消") nil)
        ((zerop (length (string-trim '(#\Space #\Tab #\Newline) text)))
         (mini:display-message "目标不能为空") nil)
        (t
         (chat-goal-execute
          frame
          (list :action (if goal :edit :create)
                :objective (string-trim '(#\Space #\Tab #\Newline) text))))))))

(defun chat-goal-show (frame)
  "显示当前目标（没有目标就说明没有）。"
  (chat-goal-execute frame (list :action :show)))

(defun chat-goal-action (frame action)
  "执行目标的暂停 / 恢复 / 清除。"
  (chat-goal-execute frame (list :action action)))

(defun chat-goal-set-plan (frame active)
  "把计划模式设成 ACTIVE（真/假），结果写进对话区。"
  (multiple-value-bind (backend session) (chat-goal-context frame)
    (if (null backend)
        (progn (mini:display-message "没有可用的会话") nil)
        (multiple-value-bind (text error-p)
            (eikonal.chat:chat-backend-set-plan-mode backend session active)
          (chat-goal-report frame text error-p)
          (mini:display-message "~a" text)
          (not error-p)))))

(defun chat-goal-toggle-plan (frame)
  "按当前状态进入或退出计划模式。"
  (let* ((status (chat-goal-status frame))
         (plan (getf status :plan))
         (active (and plan (getf plan :active))))
    (chat-goal-set-plan frame (not active))))

(defun chat-goal-show-todos (frame)
  "把当前待办表写到迷你缓冲并记一条系统消息。"
  (let* ((status (chat-goal-status frame))
         (todos (getf status :todos))
         (text (with-output-to-string (out)
                 (if todos
                     (loop for todo in todos
                           for index from 1
                           do (format out "~d. [~a] ~a~%"
                                      index
                                      (case (getf todo :status)
                                        (:completed "x")
                                        (:in-progress "~")
                                        (t " "))
                                      (getf todo :content)))
                     (format out "当前没有待办。~%")))))
    (chat-goal-report frame text nil)
    (mini:display-message "~a" (string-trim '(#\Newline) text))
    t))

;;; ---------------------------------------------------------------------------
;;; M-x 命令
;;; ---------------------------------------------------------------------------

(eikonal.editor.base:define-user-command
    (goal :name "Goal"
     :command-table eikonal.editor.base::global-table)
    ()
  "新建或编辑当前会话的目标（C-c a g）。"
  (chat-goal-edit eikonal.clim:*application-frame*))

(eikonal.editor.base:define-user-command
    (goal-status :name "Goal status"
     :command-table eikonal.editor.base::global-table)
    ()
  "显示当前目标（C-c a s）。"
  (chat-goal-show eikonal.clim:*application-frame*))

(eikonal.editor.base:define-user-command
    (goal-pause :name "Goal pause"
     :command-table eikonal.editor.base::global-table)
    ()
  "暂停当前目标并停掉自动续跑（C-c a p）。"
  (chat-goal-action eikonal.clim:*application-frame* :pause))

(eikonal.editor.base:define-user-command
    (goal-resume :name "Goal resume"
     :command-table eikonal.editor.base::global-table)
    ()
  "恢复当前目标并重新挂上自动续跑（C-c a r）。"
  (chat-goal-action eikonal.clim:*application-frame* :resume))

(eikonal.editor.base:define-user-command
    (goal-clear :name "Goal clear"
     :command-table eikonal.editor.base::global-table)
    ()
  "清除当前目标（留下墓碑，不丢历史；C-c a c）。"
  (chat-goal-action eikonal.clim:*application-frame* :clear))

(eikonal.editor.base:define-user-command
    (plan-mode :name "Plan mode"
     :command-table eikonal.editor.base::global-table)
    ()
  "进入或退出计划模式（C-c a m）。"
  (chat-goal-toggle-plan eikonal.clim:*application-frame*))

(eikonal.editor.base:define-user-command
    (todos :name "Todos"
     :command-table eikonal.editor.base::global-table)
    ()
  "显示当前会话的待办表（C-c a t）。"
  (chat-goal-show-todos eikonal.clim:*application-frame*))

;;; ---------------------------------------------------------------------------
;;; 键位：C-c a 前缀（a = agent）。`C-c g' 已被 lisp-repl-clear 占用，所以用 a。
;;; ---------------------------------------------------------------------------

(bind-key 'global-table '((#\c :control) (#\a :control) (#\g)) 'goal)
(bind-key 'global-table '((#\c :control) (#\a :control) (#\s)) 'goal-status)
(bind-key 'global-table '((#\c :control) (#\a :control) (#\p)) 'goal-pause)
(bind-key 'global-table '((#\c :control) (#\a :control) (#\r)) 'goal-resume)
(bind-key 'global-table '((#\c :control) (#\a :control) (#\c)) 'goal-clear)
(bind-key 'global-table '((#\c :control) (#\a :control) (#\m)) 'plan-mode)
(bind-key 'global-table '((#\c :control) (#\a :control) (#\t)) 'todos)
