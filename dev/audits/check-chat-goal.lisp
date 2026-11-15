;;; 审计：目标 / 计划模式 / 待办的 Emacs 风格入口与顶栏指示。
;;;
;;;   sbcl --non-interactive --load check-chat-goal.lisp
;;;
;;; 不建窗口，验三件事：
;;;
;;;   1. M-x 命令按 Emacs 名字找得到（goal / goal-status / goal-pause / ...）；
;;;   2. `C-c a' 前缀键绑到七个命令，且不再有 `/goal' 这类输入解析入口；
;;;   3. AI 顶栏的 goal / plan / todos 指示项（完成的目标不画、计划用「计划…」表示
;;;      切换中、待办写完成数）。
;;;
;;; plus 两个后端命令泛函在「不支持的后端」上的缺省回答，以及迷你缓冲预填的取首行。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defun command-named (name)
  (eikonal.editor.base::find-command-by-name
   name 'eikonal.editor.base::global-table))

;;; ---------------------------------------------------------------------------
;;; 1. M-x 命令名
;;; ---------------------------------------------------------------------------

(check "M-x 能按 Emacs 名字找到 goal"
       (eq (command-named "goal") 'eikonal.editor.base::goal))
(check "M-x 能按 Emacs 名字找到 goal-status"
       (eq (command-named "goal-status") 'eikonal.editor.base::goal-status))
(check "M-x 能按 Emacs 名字找到 goal-pause"
       (eq (command-named "goal-pause") 'eikonal.editor.base::goal-pause))
(check "M-x 能按 Emacs 名字找到 goal-resume"
       (eq (command-named "goal-resume") 'eikonal.editor.base::goal-resume))
(check "M-x 能按 Emacs 名字找到 goal-clear"
       (eq (command-named "goal-clear") 'eikonal.editor.base::goal-clear))
(check "M-x 能按 Emacs 名字找到 plan-mode"
       (eq (command-named "plan-mode") 'eikonal.editor.base::plan-mode))
(check "M-x 能按 Emacs 名字找到 todos"
       (eq (command-named "todos") 'eikonal.editor.base::todos))

;;; ---------------------------------------------------------------------------
;;; 2. C-c a 前缀键与「没有斜杠命令」
;;; ---------------------------------------------------------------------------

(defun key-command (gestures)
  "从全局表按 GESTURES 逐段找命令；返回命令符号，找不到 NIL。

CLIM 的多键序列是嵌套命令表：C-c 是菜单项、值是子表；C-a 再是子表；最后一段是
:command 项。用 esclados 的 find-gesture-item（它按手势比较，不依赖事件匹配）。
"
  (let ((table (eikonal.clim:find-command-table 'eikonal.editor.base::global-table)))
    (loop for gesture in gestures
          for item = (eikonal.esclados.command-table-manipulation::find-gesture-item
                      table gesture)
          do (cond
               ((null item) (return nil))
               ((eq (eikonal.clim:command-menu-item-type item) :menu)
                (setf table (eikonal.clim:command-menu-item-value item)))
               ((eq (eikonal.clim:command-menu-item-type item) :command)
                (return (first (eikonal.clim:command-menu-item-value item))))
               (t (return nil))))))

(check "C-c a g 绑定 goal"
       (eq (key-command '((#\c :control) (#\a :control) (#\g)))
           'eikonal.editor.base::goal))
(check "C-c a s 绑定 goal-status"
       (eq (key-command '((#\c :control) (#\a :control) (#\s)))
           'eikonal.editor.base::goal-status))
(check "C-c a p 绑定 goal-pause"
       (eq (key-command '((#\c :control) (#\a :control) (#\p)))
           'eikonal.editor.base::goal-pause))
(check "C-c a r 绑定 goal-resume"
       (eq (key-command '((#\c :control) (#\a :control) (#\r)))
           'eikonal.editor.base::goal-resume))
(check "C-c a c 绑定 goal-clear"
       (eq (key-command '((#\c :control) (#\a :control) (#\c)))
           'eikonal.editor.base::goal-clear))
(check "C-c a m 绑定 plan-mode"
       (eq (key-command '((#\c :control) (#\a :control) (#\m)))
           'eikonal.editor.base::plan-mode))
(check "C-c a t 绑定 todos"
       (eq (key-command '((#\c :control) (#\a :control) (#\t)))
           'eikonal.editor.base::todos))

(check "斜杠命令解析入口已经删掉（输入框只发模型消息）"
       (and (null (find-symbol "CHAT-DOCK-HANDLE-INPUT" "EIKONAL.EDITOR.BASE"))
            (null (find-symbol "CHAT-DOCK-PARSE-INPUT" "EIKONAL.EDITOR.BASE"))))

;;; ---------------------------------------------------------------------------
;;; 3. AI 顶栏的目标 / 计划 / 待办指示
;;; ---------------------------------------------------------------------------

(defun pieces (data)
  (eikonal.editor.base::ai-status-goal-pieces data))

(defun piece-texts (data)
  (mapcar #'eikonal.editor.base::ai-status-piece-text (pieces data)))

(check "没有目标 / 计划 / 待办：顶栏不加项"
       (null (pieces '())))

(check "计划模式开启：顶栏写「计划」"
       (equal (piece-texts (list :plan (list :active t))) '("计划")))

(check "计划模式切换中：顶栏写「计划…」"
       (equal (piece-texts (list :plan (list :active nil :pending t))) '("计划…")))

(check "目标进行中：顶栏写「目标」"
       (equal (piece-texts (list :goal (list :phase :active :objective "ship")))
              '("目标")))
(check "目标暂停 / 受阻：顶栏带阶段"
       (and (equal (piece-texts (list :goal (list :phase :paused)))
                   '("目标·暂停"))
            (equal (piece-texts (list :goal (list :phase :blocked)))
                   '("目标·受阻"))))
(check "完成的目标不画（历史，不是常驻指示）"
       (null (pieces (list :goal (list :phase :complete :objective "done")))))

(check "待办指示写完成数 / 总数"
       (equal (piece-texts
               (list :todos (list (list :content "a" :status :completed)
                                  (list :content "b" :status :in-progress)
                                  (list :content "c" :status :pending))))
              '("待办 1/3")))

(check "顶栏顺序固定：计划、目标、待办"
       (equal (piece-texts
               (list :plan (list :active t)
                     :goal (list :phase :active :objective "x")
                     :todos (list (list :content "a" :status :pending))))
              '("计划" "目标" "待办 0/1")))

(check "目标正文不进顶栏（顶栏只放得下阶段）"
       (not (search "ship" (format nil "~{~a~}" (piece-texts
                                                  (list :goal (list :phase :active
                                                                    :objective "ship")))))))

;;; ---------------------------------------------------------------------------
;;; 4. 不支持的后端与迷你缓冲预填
;;; ---------------------------------------------------------------------------

(let* ((backend (make-instance 'eikonal.chat:echo-chat-backend))
       (session (eikonal.chat:make-chat-session :backend backend)))
  (multiple-value-bind (text error-p)
      (eikonal.chat:chat-backend-goal-command backend session (list :action :show))
    (check "假后端不支持目标：给说明并标错"
           (and (stringp text) error-p (search "不支持" text))
           text))
  (multiple-value-bind (text error-p)
      (eikonal.chat:chat-backend-set-plan-mode backend session t)
    (check "假后端不支持计划模式：给说明并标错"
           (and (stringp text) error-p (search "不支持" text))
           text)))

(check "迷你缓冲的 initial 内容支持：第一行取出来就是初始文字"
       (let ((text "目标：第一行
第二行"))
         (equal (eikonal.editor.base::chat-goal-first-line text) "目标：第一行")))

(check "公开的 READ-MINIBUFFER-LINE 签名没有为 :INITIAL 扩参"
       (not (member :initial
                    (sb-introspect:function-lambda-list
                     'eikonal.editor.base:read-minibuffer-line))))

(report-audit :label "聊天目标 / 计划 / 待办（M-x 与顶栏）")
(if (zerop *failures*)
    (progn (format t "~&@@@ CHAT-GOAL-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CHAT-GOAL-FAILED~%") (uiop:quit 1)))
