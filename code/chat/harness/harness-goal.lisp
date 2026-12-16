;;; 目标（goal）与计划模式（plan mode）的聊天后端接线。
;;;
;;; 这两样都是 DSH 标准档里的协作状态：目标是一条持久的完成目标，计划模式是一段
;;; 按会话记录的 plan:policy。开关与读状态都在 harness 的公开面上：
;;;
;;;   * `EIKONAL.HARNESS.NATIVE.GOAL' 的 `GOAL-SERVICE-GET' / `GOAL-SERVICE-CREATE' /
;;;     `GOAL-SERVICE-EDIT' / `GOAL-SERVICE-PAUSE' / `GOAL-SERVICE-RESUME' /
;;;     `GOAL-SERVICE-CLEAR'；
;;;   * `EIKONAL.HARNESS.PLAN.PLAN-MODE' 的 `PLAN-MODE-CONTROLLER-GET' /
;;;     `PLAN-MODE-CONTROLLER-SET'。
;;;
;;; 目标 / 计划 / 待办显示在窗口顶上的 AI 状态栏（GUI 的 AI-STATUS-BAR.LISP），数据经
;;; `CHAT-BACKEND-STATUS' 一起交出去：读的一半跟身份/权限/子代理同一拍，写的一半是
;;; 两条命令泛函（见 EIKONAL.CHAT 的 CHAT-BACKEND-GOAL-COMMAND /
;;; CHAT-BACKEND-SET-PLAN-MODE）。
;;;
;;; **命令只在空闲时写。** 回合线程正在往会话日志里追加事件；目标的变更也要
;;; `SESSION-APPEND' 一条 `goal/change'，计划模式要追加 `plan/mode'。这个移植没有
;;; 事件循环，`SESSION-APPEND' 也不是跨线程队列，所以命令入口在回合跑着时明确拒绝，
;;; 让用户等它答完 —— 而不是冒两条 append 交错的风险。
;;;
;;; 没有 agent 时命令会先 OPEN 一个（与发第一条消息同一条路）：目标与计划模式都挂在
;;; 模型会话的日志上，没有会话就没有可读写的状态。
(cl:in-package #:eikonal.chat.harness)

;;; ---------------------------------------------------------------------------
;;; 取服务
;;; ---------------------------------------------------------------------------

(defun %preset-context (agent)
  "AGENT 那份 preset 组合所在的上下文（standard 档的 goal / plan 服务都在那里）。

**不能直接问 AGENT-CTX。** 标准档把 agent face 挂在一个 preset 组合里，那个 scope 是
根上下文下的**兄弟**，不是 agent 上下文的祖先；agent 自己的上下文只负责本 agent 的
作用域。所以从 agent 上下文 `CONTEXT-GET` 目标服务会报 without-inject（同一条链上的
`agent-presets` 也一样）。正确的路是：从根上下文拿 `agent-presets` 服务，按 agent
上下文找到它绑定的 revision，再取那个 revision 的树上下文。

极简档没有 preset 注册表、或 agent 没绑到 revision 时给 NIL。"
  (let* ((ctx (eikonal.harness.api.values:agent-ctx agent))
         (tree (%preset-tree agent)))
    (when (and tree ctx)
      (if (eikonal.harness.api.values:host-tree-p tree)
          ;; The native host mounts the preset as its own host tree; its host is
          ;; the preset scope the composition lives under.
          (eikonal.harness.api.values:tree-host tree)
          nil))))

(defun %preset-tree (agent)
  "AGENT 那份 preset 组合的挂载树，没绑到 revision 时给 NIL。"
  (let* ((ctx (eikonal.harness.api.values:agent-ctx agent))
         (root (eikonal.harness.api.values:context-root ctx))
         (presets (eikonal.harness.api.values:context-get
                   root
                   eikonal.harness.api.values:+agent-presets-service-name+
                   :strict nil)))
    (when (and presets ctx)
      (let* ((generation
               (eikonal.harness.api.values:agent-preset-registry-generation-for
                presets ctx))
             (mount (and generation
                         (eikonal.harness.api.values:generation-mount
                          generation))))
        (and mount
             (eikonal.harness.api.values:preset-mount-tree
              mount))))))

(defun %root-context (agent)
  (eikonal.harness.api.values:context-root (eikonal.harness.api.values:agent-ctx agent)))

(defun %root-service (agent name)
  "根上下文上的服务 NAME；没有时给 NIL。

目标服务（goal）是**宿主行**，挂在根树上；计划模式在 preset 组合里（见
%PRESET-CONTEXT）。两个位置都试，是因为它们本来就不在同一层。"
  (let ((ctx (%root-context agent)))
    (and ctx
         (eikonal.harness.api.values:context-get ctx name :strict nil))))

(defun %fiber-within-p (fiber root)
  "FIBER 是不是 ROOT 本身或挂在它下面（按对象同一性走父链）。"
  (loop for current = fiber then (let ((parent (eikonal.harness.api.values:fiber-parent current)))
                                   (and parent (eikonal.harness.api.values:context-fiber parent)))
        while current
        do (when (eq current root) (return t))
           (let ((next (let ((parent (eikonal.harness.api.values:fiber-parent current)))
                         (and parent (eikonal.harness.api.values:context-fiber parent)))))
             (when (eq next current) (return nil)))
        finally (return nil)))

(defun %preset-reflect-service (agent name)
  "在 AGENT 那份 preset 组合的子树里按服务名找实现。

**为什么不能只靠 CONTEXT-GET。** 标准档的 plan-mode 挂在 `planning' 组的 isolate
realm 里，服务标签属于那个 realm 的上下文；agent 的 preset 树上下文与 agent 上下文都
不在那条标签链上，所以 `CONTEXT-GET` 会报 without-inject（目标服务在根上，所以那条能
直接读）。reflect 的 store 是公开面（CORDIS:REFLECT-STORE / IMPL-*），这里按「名字对
上、fiber 在这棵 preset 树里」挑，等价于 realm 解析，但不需要知道隔离标签。

多个 preset revision 同时活着时，每棵树的 fiber 只匹配自己那份；同一棵树里同名服务
只应有一个。"
  (let ((tree (%preset-tree agent)))
    (cond
      ((null tree) nil)
      ((eikonal.harness.api.values:host-tree-p tree)
       ;; A native tree exposes each row's constructed service directly, so the
       ;; answer is the entry whose `:provide' names this key.
       (let ((entry (find-if (lambda (entry)
                               (%host-entry-provides-p entry name))
                             (eikonal.harness.api.values:tree-entries tree))))
         (and entry (eikonal.harness.api.values:entry-service entry))))
      (t nil))))
 
(defun %host-entry-provides-p (entry key)
  "ENTRY 的 `:PROVIDE' 是否把 KEY 作为消费者键发布。

A group row's `:config' is its child-entry list rather than a plugin config, so
it carries no `:provide' of its own and is skipped."
  (let ((options (eikonal.harness.api.values:entry-options entry)))
    (unless (getf options :group)
      (flet ((matches-p (spec)
               (cond
                 ((eq spec :all) t)
                 ((listp spec)
                  (some (lambda (item)
                          (if (consp item) (equal (cdr item) key) (equal item key)))
                        spec))
                 (t (equal spec key)))))
        ;; 两种发布写法都要认：旧 host 行的 `:CONFIG :PROVIDE'，以及标准档
        ;; preset 行用的顶层 `:PUBLISHES'（compaction/plan-mode/tool-result-pruner
        ;; 都是这种，只查前者会让它们在 preset 反射里找不到）。
        (or (matches-p (getf options :publishes))
            (matches-p (getf (getf options :config) :provide)))))))

(defun %goal-service (agent)
  "AGENT 那棵树上的目标服务；极简档 / 没挂 goal 行时给 NIL。"
  (%root-service agent eikonal.harness.api.values:+goal-service-name+))

(defun %plan-controller (agent)
  "AGENT 那棵树上的计划模式控制器；没挂 plan-mode 行时给 NIL。"
  (or (%root-service agent eikonal.harness.api.values:+plan-mode-service-name+)
      (%preset-reflect-service agent eikonal.harness.api.values:+plan-mode-service-name+)))

(defun %agent-session (agent)
  (eikonal.harness.api.values:agent-session agent))

(defun %agent-ctx (agent)
  (eikonal.harness.api.values:agent-ctx agent))

;;; ---------------------------------------------------------------------------
;;; 读的一半：给 CHAT-BACKEND-STATUS 的三个字段
;;; ---------------------------------------------------------------------------

(defun goal-status-view (agent)
  "AGENT 的当前目标（plist），没有目标 / 没有服务时给 NIL。

形状来自 GOAL-SERVICE-GET：`:ID' `:REVISION' `:OBJECTIVE' `:PHASE'
`:MAX-GOAL-ROUNDS' `:ROUNDS-STARTED' `:ACTIVATION'（`:ARMED' / `:DISARMED'）。"
  (let ((service (%goal-service agent)))
    (when service
      (eikonal.harness.api.values:goal-service-get service agent))))

(defun plan-status-view (agent)
  "AGENT 的计划模式状态：`(:ACTIVE bool [:PENDING bool])'，没有服务时 NIL。"
  (let ((controller (%plan-controller agent)))
    (when controller
      (eikonal.harness.api.values:plan-mode-controller-get controller agent))))

(defun %todo-status-keyword (status)
  "把待办投影里的 wire 状态字符串化成关键字：`in_progress' → `:IN-PROGRESS'。"
  (when status
    (intern (string-upcase (substitute #\- #\_ (string status))) :keyword)))

(defun todos-status-view (agent)
  "AGENT 的待办列表：`((:CONTENT text :STATUS :PENDING|:IN-PROGRESS|:COMPLETED) …)'。

待办是 `todos' 投影的整张表（最后一次 `todo/write' 覆盖），初始 / 清空后是 JSON null。
没有投影注册表（极简档）时给 NIL。"
  (let* ((ctx (%agent-ctx agent))
         (session (%agent-session agent))
         (registry (and ctx
                        (eikonal.harness.api.values:context-get
                         ctx
                         eikonal.harness.api.values:+session-projections-service-name+))))
    (when (and registry session)
      (multiple-value-bind (state present)
          (eikonal.harness.api.values:session-projection-registry-state-of
           registry session "todos")
        (when (and present
                   (not (eikonal.harness.util.json:json-null-p state)))
          (loop for item across state
                collect (list :content
                              (eikonal.harness.util.json:json-object-field
                               item "content")
                              :status
                              (%todo-status-keyword
                               (eikonal.harness.util.json:json-object-field
                                item "status")))))))))

;;; ---------------------------------------------------------------------------
;;; 写的一半：给人看的渲染与命令
;;; ---------------------------------------------------------------------------

(defun %name-text (value)
  "关键字 / 字符串的短名字（`:IN-PROGRESS' → `in-progress'）。"
  (if (stringp value)
      value
      (string-downcase (symbol-name value))))

(defun %goal-phase-label (phase)
  (case phase
    (:active "进行中")
    (:paused "已暂停")
    (:blocked "受阻")
    (:complete "已完成")
    (t (%name-text phase))))

(defun %goal-activation-label (activation)
  (case activation
    (:armed "会自动续跑")
    (:disarmed "不会自动续跑")
    (t (%name-text activation))))

(defun render-goal-status (goal)
  "把 GOAL 的视图写成一段给人看的多行文本；没有目标时写「没有目标」。"
  (if (null goal)
      "当前没有目标。"
      (format nil "目标：~a~%状态：~a（~a）~%轮次：~d/~d"
              (getf goal :objective)
              (%goal-phase-label (getf goal :phase))
              (%goal-activation-label (getf goal :activation))
              (or (getf goal :rounds-started) 0)
              (or (getf goal :max-goal-rounds) 0))))

(defun render-todos-status (todos)
  "把待办表写成多行文本；没有待办时写「没有待办」。"
  (if (null todos)
      "当前没有待办。"
      (with-output-to-string (out)
        (loop for todo in todos
              for index from 1
              do (format out "~d. [~a] ~a~%"
                         index
                         (case (getf todo :status)
                           (:completed "x")
                           (:in-progress "~")
                           (t " "))
                         (getf todo :content))))))

(defun %command-agent (backend session)
  "命令要用的 agent：有就用现成的，没有就按 CHAT-BACKEND-OPEN 建一个。

回合跑着时返回 NIL 的第二个值 `:running' —— 命令入口据此拒绝，不让两条
`SESSION-APPEND' 在同一份日志上交错。"
  ;; **先看回合状态，再取现成 agent**：回合跑着时 backend-agent 一定非 NIL，放在
  ;; `or` 第一支会把 `:running` 的拒绝整个短路掉。另外 `or` 对最后一支只传回主值，
  ;; 就算走到 (VALUES NIL :RUNNING)，第二值也会被丢掉。用 COND 逐支给多值。
  (cond
    ((eq (chat:chat-session-state session) :running)
     (values nil :running))
    ((backend-agent backend session))
    (t
     (chat:chat-backend-open backend session)
     (values (backend-agent backend session) nil))))

(defun %goal-ref (goal)
  (list :id (getf goal :id) :revision (getf goal :revision)))

(defun %goal-command-1 (backend session agent command)
  "在 AGENT 上执行一条已经解析好的目标 COMMAND，返回 (VALUES TEXT ERROR-P)。"
  (let ((service (%goal-service agent))
        (action (getf command :action))
        (objective (getf command :objective)))
    (unless service
      (return-from %goal-command-1
        (values "这个部署没有挂目标服务（goal）；极简档没有目标。" t)))
    (handler-case
        (ecase action
          (:show
           (values (render-goal-status
                    (eikonal.harness.api.values:goal-service-get service agent))
                   nil))
          (:create
           (let ((goal (eikonal.harness.api.values:goal-service-create
                        service agent (list :objective objective))))
             (values (format nil "已创建目标：~a~%~a"
                             (getf goal :objective)
                             (render-goal-status goal))
                     nil)))
          (:edit
           (let* ((current (eikonal.harness.api.values:goal-service-get service agent))
                  (goal (eikonal.harness.api.values:goal-service-edit
                         service agent (%goal-ref current)
                         (list :objective objective))))
             (values (format nil "已更新目标：~a" (getf goal :objective)) nil)))
          (:pause
           (let* ((current (eikonal.harness.api.values:goal-service-get service agent))
                  (goal (eikonal.harness.api.values:goal-service-pause
                         service agent (%goal-ref current))))
             (values (format nil "已暂停目标（~a）。" (%goal-phase-label
                                                      (getf goal :phase)))
                     nil)))
          (:resume
           (let* ((current (eikonal.harness.api.values:goal-service-get service agent))
                  (goal (eikonal.harness.api.values:goal-service-resume
                         service agent (%goal-ref current))))
             (values (format nil "已恢复目标（~a）。" (%goal-phase-label
                                                      (getf goal :phase)))
                     nil)))
          (:clear
           (let ((current (eikonal.harness.api.values:goal-service-get service agent)))
             (eikonal.harness.api.values:goal-service-clear
              service agent (%goal-ref current))
             (values "已清除目标。" nil))))
      (eikonal.harness.api.values:goal-error (condition)
        (values (princ-to-string condition) t))
      (error (condition)
        (values (format nil "目标操作失败：~a" condition) t)))))

(defmethod chat:chat-backend-goal-command ((backend harness.chat.backend)
                                           session command)
  "执行一条目标命令；见 EIKONAL.CHAT 的同名泛函。

COMMAND 的 `:ACTION' 是 `:SHOW' / `:CREATE' / `:EDIT' / `:PAUSE' / `:RESUME' /
`:CLEAR'；`:CREATE' 与 `:EDIT' 带 `:OBJECTIVE'。没有 agent 时先 OPEN 一个，所以第一
条目标命令也能用。回合跑着时拒绝：目标变更会写会话日志，不能和回合线程交错。"
  (handler-case
      (multiple-value-bind (agent state)
          (%command-agent backend session)
        (cond
          ((eq state :running)
           (values "回合还在跑，等它答完再改目标。" t))
          ((null agent)
           (values "目标命令没有可用的 agent。" t))
          (t (%goal-command-1 backend session agent command))))
    (error (condition)
      (values (format nil "目标命令失败：~a" condition) t))))

(defmethod chat:chat-backend-set-plan-mode ((backend harness.chat.backend)
                                            session active)
  "进入 / 退出计划模式；见 EIKONAL.CHAT 的同名泛函。"
  (handler-case
      (multiple-value-bind (agent state)
          (%command-agent backend session)
        (cond
          ((eq state :running)
           (values "回合还在跑，等它答完再切计划模式。" t))
          ((null agent)
           (values "计划模式没有可用的 agent。" t))
          (t
           (let ((controller (%plan-controller agent)))
             (unless controller
               (return-from chat:chat-backend-set-plan-mode
                 (values "这个部署没有挂计划模式（plan mode）；极简档没有计划。" t)))
             (handler-case
                 (let ((result
                         (eikonal.harness.api.values:plan-mode-controller-set
                          controller agent active)))
                   (values
                    (ecase result
                      (:committed
                       (if active "已进入计划模式。" "已退出计划模式。"))
                      (:queued
                       (if active
                           "已排队进入计划模式，下一步生效。"
                           "已排队退出计划模式，下一步生效。"))
                      (:cancelled
                       (if active "计划模式本来就要开着。" "计划模式本来就要关着。"))
                      (:noop
                       (if active "计划模式已经开着。" "计划模式已经关着。")))
                    nil))
               (eikonal.harness.api.values:plan-mode-error (condition)
                 (values (princ-to-string condition) t))
               (error (condition)
                 (values (format nil "计划模式切换失败：~a" condition) t)))))))
    (error (condition)
      (values (format nil "计划模式切换失败：~a" condition) t))))
