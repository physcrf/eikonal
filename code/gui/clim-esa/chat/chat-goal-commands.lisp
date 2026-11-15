;;; dock 的命令半：迷你缓冲、点击、输入框里的 /goal /plan /todo，以及 M-x 入口。
;;;
;;; 从 CHAT-DOCK.LISP 拆出（文件大小 ratchet）：dock 的窗格与绘制只关心「这一帧画
;;; 什么」，命令这一半才碰后端、会话与迷你缓冲。两边同一个包，命令半按名用
;;; CHAT-DOCK-ROWS / CHAT-DOCK-STATUS / CHAT-DOCK-REGIONS 这些数据。
;;;
;;; 这里调用的 READ-MINIBUFFER-LINE / SEND-CHAT-MESSAGE / REFRESH-CHAT-TRANSCRIPT 都在
;;; 本文件之后才加载（CHAT-INPUT / CHAT-SURFACE-SUPPORT），先声明签名。
(cl:in-package #:eikonal.editor.base)

(declaim (ftype (function (t &key (:follow t) (:full t)) t) refresh-chat-transcript)
         (ftype (function (t t) t) send-chat-message)
         (ftype (function (t t &key (:default t) (:initial t) (:completions t) (:history t))
                          (values t t))
                 read-minibuffer-line*))

(defun chat-dock-report (frame command-text text error-p)
  "把一条命令的结果记成一条系统消息并重画；返回 TEXT。

命令输入本身也记进去（`> /goal …`），这样翻回去能看出这条系统消息是哪条命令的
结果 —— DSH Web 的 Command input 气泡做的是同一件事。"
  (let ((session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (when session
      (eikonal.chat:chat-append-message
       session :system
       (if command-text
           (format nil "> ~a~%~%~a" command-text text)
           text)
       :kind (if error-p :error :text)
       :error-p (and error-p t))
      (refresh-chat-transcript frame :follow t)))
  (refresh-chat-dock frame)
  text)

(defun chat-dock-context (frame)
  "返回 (VALUES BACKEND SESSION)；没有就 NIL。"
  (let* ((session (and (typep frame 'eikonal) (frame-chat-session frame)))
         (backend (and session (eikonal.chat:chat-session-backend session))))
    (and backend session (values backend session))))

(defun chat-dock-first-line (text)
  "TEXT 的第一行（迷你缓冲只有一行，长结果只报开头）。"
  (let ((newline (position #\Newline text)))
    (if newline (subseq text 0 newline) text)))

(defun chat-dock-execute-goal (frame command raw)
  "执行一项目标命令，结果写进对话区。"
  (multiple-value-bind (backend session) (chat-dock-context frame)
    (if (null backend)
        (progn (mini:display-message "没有可用的会话") nil)
        (progn
          (multiple-value-bind (text error-p)
              (eikonal.chat:chat-backend-goal-command backend session command)
            (chat-dock-report frame raw text error-p)
            (unless error-p
              (mini:display-message "~a" (chat-dock-first-line text)))
            t)))))

(defun chat-dock-edit-goal (frame)
  "在迷你缓冲里编辑当前目标；没有目标时新建。"
  (let* ((status (chat-dock-status frame))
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
         (chat-dock-execute-goal
          frame
          (list :action (if goal :edit :create)
                :objective (string-trim '(#\Space #\Tab #\Newline) text))
          (format nil "~a~a" (if goal "/goal edit " "/goal ") text)))))))

(defun chat-dock-edit-goal-from-dock (frame)
  "点目标条上的「编辑」：与 M-x 同一条路。"
  (chat-dock-edit-goal frame))

(defun chat-dock-goal-action (frame action)
  "执行目标条的暂停 / 恢复 / 清除按钮。"
  (let ((command (list :action action)))
    (chat-dock-execute-goal
     frame command
     (format nil "/goal ~(~a~)" action))))

(defun chat-dock-set-plan (frame active &optional message raw)
  "切计划模式；ACTIVE 为真进入。MESSAGE 非空时切成功后把它作为一条用户消息发出去。"
  (multiple-value-bind (backend session) (chat-dock-context frame)
    (if (null backend)
        (progn (mini:display-message "没有可用的会话") nil)
        (multiple-value-bind (text error-p)
            (eikonal.chat:chat-backend-set-plan-mode backend session active)
          (chat-dock-report frame (or raw (if active "/plan" "/plan off")) text error-p)
          (unless error-p
            (when (and active message (plusp (length message)))
              (send-chat-message frame message))
            (mini:display-message "~a" text))
          (not error-p)))))

(defun chat-dock-toggle-plan (frame)
  "计划徽章 / M-x 的开关：按当前状态反过来切。"
  (let* ((status (chat-dock-status frame))
         (plan (getf status :plan))
         (active (and plan (getf plan :active))))
    (chat-dock-set-plan frame (not active))))

(defun chat-dock-show-todos (frame)
  "把待办表写到迷你缓冲并记一条系统消息。"
  (let* ((status (chat-dock-status frame))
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
    (chat-dock-report frame "/todo" text nil)
    (mini:display-message "~a" (string-trim '(#\Newline) text))
    t))

;;; ---------------------------------------------------------------------------
;;; 输入框里的 /goal、/plan、/todo
;;; ---------------------------------------------------------------------------

(defun chat-dock-command-rest (text token)
  "TEXT 以 `/TOKEN' 开头（后面是空白或结尾）时返回其后的部分，否则 NIL。

两个值：第二个说明是不是这条命令 —— 空 rest 也是命令，所以不能拿 NIL 当判据。"
  (let ((length (length token)))
    (when (and (>= (length text) length)
               (string-equal token text :end2 length)
               (or (= (length text) length)
                   (member (char text length)
                           '(#\Space #\Tab #\Newline #\Return)
                           :test #'char=)))
      (values (string-trim '(#\Space #\Tab #\Newline #\Return)
                           (subseq text length))
              t))))

(defun chat-dock-parse-goal (rest)
  "解析 `/goal' 后面的部分，返回命令 plist（与 CHAT-BACKEND-GOAL-COMMAND 同形）。"
  (let ((input (string-trim '(#\Space #\Tab #\Newline #\Return) rest)))
    (cond
      ((zerop (length input))
       (list :action :show))
      ((string-equal input "clear") (list :action :clear))
      ((string-equal input "pause") (list :action :pause))
      ((string-equal input "resume") (list :action :resume))
      ((string-equal input "edit") (list :action :edit :objective nil))
      ((and (> (length input) 4)
            (string-equal "edit" input :end2 4)
            (member (char input 4) '(#\Space #\Tab) :test #'char=))
       (list :action :edit
             :objective (string-trim '(#\Space #\Tab)
                                     (subseq input 4))))
      (t (list :action :create :objective input)))))

(defun chat-dock-parse-input (text)
  "把输入框里的 TEXT 解析成 dock 命令；不是这三条命令就给 NIL。

返回 plist：`:KIND' 是 `:GOAL' / `:PLAN' / `:TODO'；`:GOAL' 带解析后的 `:COMMAND'，
`:PLAN' 带 `:ACTIVE'、可选的 `:MESSAGE'。"
  (let ((text (string-trim '(#\Space #\Tab #\Newline #\Return) text)))
    (multiple-value-bind (rest goal-p) (chat-dock-command-rest text "/goal")
      (when goal-p
        (return-from chat-dock-parse-input
          (list :kind :goal :command (chat-dock-parse-goal rest)))))
    (multiple-value-bind (rest plan-p) (chat-dock-command-rest text "/plan")
      (when plan-p
        (let ((rest (string-trim '(#\Space #\Tab) rest)))
          (return-from chat-dock-parse-input
            (cond
              ((zerop (length rest))
               (list :kind :plan :active t))
              ((string-equal rest "off")
               (list :kind :plan :active nil))
              ((string-equal rest "on")
               (list :kind :plan :active t))
              (t (list :kind :plan :active t :message rest)))))))
    (multiple-value-bind (rest todo-p) (chat-dock-command-rest text "/todo")
      (declare (ignore rest))
      (when todo-p
        (return-from chat-dock-parse-input (list :kind :todo))))
    nil))

(defun chat-dock-handle-input (frame text)
  "输入框按回车时先看是不是 dock 命令；是就执行并返回 T，不是就 NIL。

**命令不花模型回合**：`/goal pause` 这类只改会话日志里的协作状态，不该把一句话发给
模型。`/plan <message>` 是例外：切模式成功之后把 `<message>` 当普通用户消息发出去
（DSH 的 `/plan <message>` 也是这样）。
"
  (let ((parsed (chat-dock-parse-input text)))
    (when parsed
      (ecase (getf parsed :kind)
        (:goal
         (let ((command (getf parsed :command)))
           (if (and (eq (getf command :action) :edit)
                    (null (getf command :objective)))
               (chat-dock-edit-goal frame)
               (chat-dock-execute-goal frame command
                                       (string-trim '(#\Space #\Tab #\Newline)
                                                    text)))))
        (:plan
         (chat-dock-set-plan frame (getf parsed :active) (getf parsed :message)
                             (string-trim '(#\Space #\Tab #\Newline) text)))
        (:todo (chat-dock-show-todos frame)))
      t)))

;;; ---------------------------------------------------------------------------
;;; 点击
;;; ---------------------------------------------------------------------------

(defun chat-dock-region-at (pane x y)
  (find-if (lambda (region)
             (and (<= (getf region :x1) x (getf region :x2))
                  (<= (getf region :y1) y (getf region :y2))))
           (chat-dock-regions pane)))

(defmethod eikonal.clim:handle-event ((pane chat-dock-pane)
                                      (event eikonal.clim:pointer-button-press-event))
  "点 dock：计划按钮退出计划模式；目标按钮暂停/恢复/编辑/清除。"
  (let* ((frame (eikonal.clim:pane-frame pane))
         (x (eikonal.clim:pointer-event-x event))
         (y (eikonal.clim:pointer-event-y event))
         (region (chat-dock-region-at pane x y)))
    (when (and region (typep frame 'eikonal))
      (case (getf region :kind)
        (:plan (chat-dock-set-plan frame nil))
        (:goal
         (case (getf region :action)
           (:edit (chat-dock-edit-goal-from-dock frame))
           (t (chat-dock-goal-action frame (getf region :action)))))
        (:todo (chat-dock-show-todos frame))))))

;;; ---------------------------------------------------------------------------
;;; 目标 / 计划 / 待办的 M-x 入口
;;; ---------------------------------------------------------------------------
;;;
;;; 输入框里的 `/goal …`、`/plan …`、`/todo` 是主入口；M-x 这几条是给「手不想离开
;;; 编辑区」与点击目标条之外留的路。目标条上的按钮和这里调的是同一批函数。

(eikonal.editor.base:define-user-command
    (chat-goal :name "Edit the chat goal"
     :command-table eikonal.editor.base::global-table)
    ()
  "用户入口：新建或编辑当前会话的目标（goal）。"
  (chat-dock-edit-goal eikonal.clim:*application-frame*))

(eikonal.editor.base:define-user-command
    (chat-goal-pause :name "Pause the chat goal"
     :command-table eikonal.editor.base::global-table)
    ()
  "用户入口：暂停当前目标并停掉自动续跑。"
  (chat-dock-goal-action eikonal.clim:*application-frame* :pause))

(eikonal.editor.base:define-user-command
    (chat-goal-resume :name "Resume the chat goal"
     :command-table eikonal.editor.base::global-table)
    ()
  "用户入口：恢复当前目标并重新挂上自动续跑。"
  (chat-dock-goal-action eikonal.clim:*application-frame* :resume))

(eikonal.editor.base:define-user-command
    (chat-goal-clear :name "Clear the chat goal"
     :command-table eikonal.editor.base::global-table)
    ()
  "用户入口：清除当前目标（留下墓碑，不丢历史）。"
  (chat-dock-goal-action eikonal.clim:*application-frame* :clear))

(eikonal.editor.base:define-user-command
    (chat-plan-mode :name "Toggle plan mode"
     :command-table eikonal.editor.base::global-table)
    ()
  "用户入口：进入或退出计划模式（plan mode）。"
  (chat-dock-toggle-plan eikonal.clim:*application-frame*))

(eikonal.editor.base:define-user-command
    (chat-todos :name "Show chat todos"
     :command-table eikonal.editor.base::global-table)
    ()
  "用户入口：把当前会话的待办表写到迷你缓冲与对话区。"
  (chat-dock-show-todos eikonal.clim:*application-frame*))
