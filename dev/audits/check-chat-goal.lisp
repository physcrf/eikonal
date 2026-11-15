;;; 审计：聊天面板上方的 dock（目标条 / 计划徽章 / 待办卡片）与三条输入命令。
;;;
;;;   sbcl --non-interactive --load check-chat-goal.lisp
;;;
;;; 不建窗口，验的是数据层：`/goal`、`/plan`、`/todo` 的解析与边界；dock 行怎么由
;;; `CHAT-BACKEND-STATUS` 的三个字段生成（完成的目标不画、暂停/恢复按钮跟着激活状态走、
;;; 没有内容高度为 0）；以及两个新增命令泛函在「不支持的后端」上的缺省回答。
;;; 真正把 dock 画进窗口、点击区域与高度变化在 check-chat-input / 人工验收里。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defun parse (text)
  (eikonal.editor.base::chat-dock-parse-input text))

;;; ---------------------------------------------------------------------------
;;; 1. 输入命令：/goal
;;; ---------------------------------------------------------------------------

(check "/goal 空参是查看"
       (equal (getf (getf (parse "/goal") :command) :action) :show))
(check "/goal 一段话是新建"
       (let ((command (getf (parse "/goal ship the dock") :command)))
         (and (eq (getf command :action) :create)
              (equal (getf command :objective) "ship the dock"))))
(check "/goal pause / resume / clear 是控制词"
       (and (eq (getf (getf (parse "/goal pause") :command) :action) :pause)
            (eq (getf (getf (parse "/goal resume") :command) :action) :resume)
            (eq (getf (getf (parse "/goal clear") :command) :action) :clear)))
(check "/goal edit（空）走迷你缓冲编辑"
       (let ((command (getf (parse "/goal edit") :command)))
         (and (eq (getf command :action) :edit)
              (null (getf command :objective)))))
(check "/goal edit <text> 直接改目标"
       (let ((command (getf (parse "/goal edit 更短") :command)))
         (and (eq (getf command :action) :edit)
              (equal (getf command :objective) "更短"))))
(check "/goal 前缀必须成词：/goalkeeper 不是命令"
       (null (parse "/goalkeeper")))
(check "/goal 前后空白不影响解析"
       (eq (getf (getf (parse "  /goal pause  ") :command) :action) :pause))

;;; ---------------------------------------------------------------------------
;;; 2. 输入命令：/plan 与 /todo
;;; ---------------------------------------------------------------------------

(check "/plan 是进入计划模式"
       (let ((parsed (parse "/plan")))
         (and (eq (getf parsed :kind) :plan)
              (eq (getf parsed :active) t)
              (null (getf parsed :message)))))
(check "/plan off 是退出计划模式"
       (let ((parsed (parse "/plan off")))
         (and (eq (getf parsed :kind) :plan)
              (null (getf parsed :active)))))
(check "/plan <message> 进入计划模式并带上这条消息"
       (let ((parsed (parse "/plan 先看仓库")))
         (and (eq (getf parsed :kind) :plan)
              (eq (getf parsed :active) t)
              (equal (getf parsed :message) "先看仓库"))))
(check "/todo 是待办查看"
       (eq (getf (parse "/todo") :kind) :todo))
(check "普通消息不是命令"
       (and (null (parse "hello"))
            (null (parse "请 /goal 一下"))))

;;; ---------------------------------------------------------------------------
;;; 3. dock 行：从 CHAT-BACKEND-STATUS 的三个字段生成
;;; ---------------------------------------------------------------------------

(defun rows-for (status)
  (eikonal.editor.base::chat-dock-rows-for status))

(check "没有目标/计划/待办：不出行（那一行改成用法提示，见绘制层）"
       (null (rows-for '())))

(check "进行中的目标出一行，带暂停/编辑/清除"
       (let* ((rows (rows-for
                     (list :goal (list :id "g" :revision 1 :objective "ship"
                                       :phase :active :activation :armed
                                       :rounds-started 1 :max-goal-rounds 10))))
              (row (first rows))
              (buttons (getf row :buttons)))
         (and (= (length rows) 1)
              (search "目标" (getf row :text))
              (search "进行中" (getf row :text))
              (search "ship" (getf row :text))
              (equal (mapcar (lambda (b) (getf b :action)) buttons)
                     '(:pause :edit :clear)))))

(check "激活已断开的目标给恢复按钮"
       (let* ((rows (rows-for
                     (list :goal (list :id "g" :revision 1 :objective "ship"
                                       :phase :active :activation :disarmed))))
              (actions (mapcar (lambda (b) (getf b :action))
                               (getf (first rows) :buttons))))
         (and (member :resume actions)
              (not (member :pause actions)))))

(check "暂停/受阻的目标也给恢复按钮"
       (every (lambda (phase)
                (let* ((rows (rows-for (list :goal (list :phase phase :objective "x"))))
                       (actions (mapcar (lambda (b) (getf b :action))
                                        (getf (first rows) :buttons))))
                  (and (member :resume actions)
                       (not (member :pause actions)))))
              '(:paused :blocked)))

(check "完成的目标不画（历史，不是常驻界面）"
       (null (rows-for (list :goal (list :phase :complete :objective "done")))))

(check "计划模式开启出一行，带退出按钮"
       (let* ((rows (rows-for (list :plan (list :active t))))
              (row (first rows))
              (buttons (getf row :buttons)))
         (and (= (length rows) 1)
              (search "计划模式" (getf row :text))
              (find :plan buttons :key (lambda (b) (getf b :kind)))
              (find :off buttons :key (lambda (b) (getf b :action))))))

(check "计划模式关闭不出行"
       (null (rows-for (list :plan (list :active nil)))))

(check "等待下一步生效的计划模式也出一行"
       (let* ((rows (rows-for (list :plan (list :active nil :pending t))))
              (row (first rows)))
         (and row
              (search "切换中" (getf row :text))
              (search "计划…" (format nil "~{~a~}"
                                      (mapcar (lambda (b) (getf b :label))
                                              (getf row :buttons)))))))

(check "待办卡片写完成数与当前项"
       (let* ((rows (rows-for
                     (list :todos (list (list :content "a" :status :completed)
                                        (list :content "b" :status :in-progress)
                                        (list :content "c" :status :pending)))))
              (row (first rows)))
         (and row
              (search "待办 1/3" (getf row :text))
              (search "b" (getf row :text)))))

(check "目标 / 计划 / 待办并成一行"
       (let* ((rows (rows-for
                     (list :plan (list :active t)
                           :goal (list :phase :active :objective "x")
                           :todos (list (list :content "a" :status :pending)))))
              (text (getf (first rows) :text)))
         (and (= (length rows) 1)
              (search "计划模式已开启" text)
              (search "目标" text)
              (search "待办 0/1" text))))

(check "dock 高度固定一行（不随内容伸缩）"
       (and (plusp eikonal.editor.base::+chat-dock-height+)
            (= eikonal.editor.base::+chat-dock-height+
               (+ (* 2 eikonal.editor.base::+chat-dock-padding+)
                  eikonal.editor.base::+chat-dock-row-height+))))

;;; ---------------------------------------------------------------------------
;;; 4. 不支持的后端：两个命令泛函给一句明确的拒绝，不静默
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
         (equal (eikonal.editor.base::chat-dock-first-line text) "目标：第一行")))

(report-audit :label "聊天 dock（目标 / 计划 / 待办）")
(if (zerop *failures*)
    (progn (format t "~&@@@ CHAT-GOAL-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CHAT-GOAL-FAILED~%") (uiop:quit 1)))
