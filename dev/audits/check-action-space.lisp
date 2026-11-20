;;; 动作空间模式审计（AM1）：四档 × 可见集、隐藏即 UNKNOWN_TOOL、逐 agent 限制、
;;; restrict 失败回滚创建、空 deny 不调用 restrict、会话事件 last-wins、晚注册 fail-open。
;;;
;;;   sbcl --non-interactive --load check-action-space.lisp
;;;
;;; 用**真实**注册与**真实** restrict（不 mock）：每档起一棵 minimal 树，装假桥 →
;;; %INSTALL-EDITOR-TOOLS 注册 31 个平台工具 → 装 agent/created 监听 → 用
;;; EIKONAL.HARNESS.BOOT.TURN:CREATE-AGENT 建真 agent，再读该 agent 作用域的可见工具表。
;;; 断言的是「模型能看见什么」这一层（tool-runtime 的 view），不是调用时拒绝。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.api" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))

;;; ---------------------------------------------------------------------------
;;; 口径（platform-contract.md §2 / action-space-modes-plan.md §3.1）
;;; ---------------------------------------------------------------------------

(defparameter *all-tools*
  '("editor-buffers" "editor-read" "editor-commands" "editor-command"
    "editor-where-is" "editor-modes" "editor-mode" "editor-selection"
    "editor-node-at-point" "editor-document" "editor-page"
    "editor-edit" "editor-call-command" "editor-undo" "editor-redo"
    "lisp-describe" "lisp-arglist" "lisp-callers" "lisp-macroexpand"
    "lisp-class" "lisp-system" "lisp-generation" "image-status" "inspect"
    "eval-log"
    "lisp-compile" "lisp-eval" "eval-batch" "lisp-load-system" "lisp-load-file"
    "lisp-build" "run-audit" "run-test" "eval"
    "lisp-compile-file" "lisp-apropos" "lisp-find-definition" "lisp-disassemble")
  "当前注册的 38 个平台工具（editor-write 已由 editor-edit 取代）。")

(defparameter *mode-tools*
  '((:editor-read . ("editor-buffers" "editor-read" "editor-commands" "editor-command"
                     "editor-where-is" "editor-modes" "editor-mode"
                     "editor-selection" "editor-node-at-point" "editor-document"
                     "editor-page"))
    (:editor-act . ("editor-buffers" "editor-read" "editor-commands" "editor-command"
                    "editor-where-is" "editor-modes" "editor-mode"
                    "editor-selection" "editor-node-at-point" "editor-document"
                    "editor-page"
                    "editor-edit" "editor-call-command" "editor-undo" "editor-redo"))
    (:runtime-read . ("editor-buffers" "editor-read" "editor-commands" "editor-command"
                      "editor-where-is" "editor-modes" "editor-mode"
                      "editor-selection" "editor-node-at-point" "editor-document"
                      "editor-page"
                      "lisp-describe" "lisp-arglist" "lisp-callers"
                      "lisp-macroexpand" "lisp-class" "lisp-system"
                      "lisp-generation" "image-status" "inspect" "eval-log"
                      "lisp-apropos" "lisp-find-definition" "lisp-disassemble"))
    (:runtime-dev . ("editor-buffers" "editor-read" "editor-commands" "editor-command"
                     "editor-where-is" "editor-modes" "editor-mode"
                     "editor-selection" "editor-node-at-point" "editor-document"
                     "editor-page"
                     "editor-edit" "editor-call-command" "editor-undo" "editor-redo"
                     "lisp-describe" "lisp-arglist" "lisp-callers" "lisp-macroexpand"
                     "lisp-class" "lisp-system" "lisp-generation" "image-status"
                     "inspect" "eval-log"
                     "lisp-compile" "lisp-eval" "eval-batch" "lisp-load-system"
                     "lisp-load-file" "lisp-build" "run-audit" "run-test" "eval"
                     "lisp-compile-file" "lisp-apropos" "lisp-find-definition"
                     "lisp-disassemble")))
  "§3.1 的表；:runtime-dev 是 :editor-act ∪ :runtime-read 再加 9 个写/审计工具。")

(defparameter *approval-gated-tools*
  '("lisp-compile" "lisp-eval" "eval-batch" "lisp-load-system" "lisp-load-file"
    "editor-call-command")
  "平台工具里逐次审批的那几个：隐藏之后直接调用会先撞上审批门（harness 对
「工具不存在」仍让 tools/pre-execute 看到名字），所以它们证明的是「不能执行」，
不是字面上的 UNKNOWN_TOOL；不审批的隐藏工具才断言 UNKNOWN_TOOL。")

(defparameter *mode-labels*
  '((:editor-read . "read") (:editor-act . "act")
    (:runtime-read . "rread") (:runtime-dev . "rdev")))

;;; ---------------------------------------------------------------------------
;;; 假桥：让 register-editor-tools 认为有编辑器可接（不执行查询）
;;; ---------------------------------------------------------------------------

(setf eikonal.chat:*editor-bridge*
      (eikonal.chat:make-editor-bridge
       :list-buffers (lambda () '())
       :read-buffer (lambda (name) (declare (ignore name)) nil)
       :current-buffer (lambda () nil)
       :query (lambda (op args)
                (declare (ignore op args))
                nil)))

;;; ---------------------------------------------------------------------------
;;; 起树 / 建 agent / 读可见表
;;; ---------------------------------------------------------------------------

(defun boot-tree-with-mode (mode &key (registered nil registered-p))
  "起一棵 minimal 树、注册平台工具、按 MODE 装监听。
返回 (VALUES CTX CONFIG REGISTERED DISPOSER PATH)；REGISTERED 显式给出时用它代替实际
注册名（只有「restrict 失败」那条要喂假名字）。"
  (let* ((config (eikonal.harness.boot.minimal:resolve-config (list :workspace "/tmp")))
         (path nil)
         (ctx nil))
    (multiple-value-setq (ctx path)
      (eikonal.harness.boot.minimal:boot-tree config))
    (let* ((names (or (and registered-p registered)
                      (eikonal.chat.harness::%install-editor-tools ctx)))
           (dispose (eikonal.chat.harness::install-action-space-restriction
                     ctx mode names)))
      (values ctx config names dispose path))))

(defun spawn-agent (ctx config)
  "在这棵树上建一个真 agent，返回 (VALUES AGENT REGISTRY DISPOSE)。"
  (multiple-value-bind (agent id dispose)
      (eikonal.harness.boot.turn:create-agent ctx config "/tmp")
    (declare (ignore id))
    (values agent
            (cordis:context-get
             ctx eikonal.harness.core.tools:+tool-runtime-service-name+)
            dispose)))

(defun visible-tools (registry agent)
  "AGENT 作用域此刻解析出来的工具名（排序后）。"
  (sort (mapcar #'car
                (eikonal.harness.core.tools::tool-view-visible
                 (eikonal.harness.core.tools::view registry agent)))
        #'string-lessp))

(defun call-tool (registry agent name)
  "以 AGENT 的身份调用 NAME，返回结果的可读文本（UNKNOWN_TOOL 会在里面）。"
  (princ-to-string
   (eikonal.harness.core.tools:tool-runtime-execute
    registry
    (list :call-id (format nil "action-space-probe-~a" name)
          :name name
          :arguments eikonal.harness.util.json:+empty-object+
          :agent agent
          :signal (eikonal.harness.util.timeout:make-abort-signal)))))

(defun same-set-p (a b)
  (and (= (length a) (length b))
       (every (lambda (name) (member name b :test #'equal)) a)))

;;; ---------------------------------------------------------------------------
;;; 1. EIKONAL_CHAT_MODE 解析
;;; ---------------------------------------------------------------------------

(defun call-with-mode-env (value thunk)
  "把 EIKONAL_CHAT_MODE 临时设成 VALUE 调 THUNK，完了还原。
没设过时还原成空串（对这个解析器与「没设」等价；SETENV 不收 NIL）。"
  (let ((old (uiop:getenv "EIKONAL_CHAT_MODE")))
    (unwind-protect
         (progn (setf (uiop:getenv "EIKONAL_CHAT_MODE") value)
                (funcall thunk))
      (setf (uiop:getenv "EIKONAL_CHAT_MODE") (or old "")))))

(check "环境变量为空 → 默认 :editor-act"
       (eq :editor-act
           (call-with-mode-env
            ""
            (lambda () (eikonal.chat.harness::action-space-from-environment)))))

(dolist (case '(("editor-read" . :editor-read) ("editor-act" . :editor-act)
                ("runtime-read" . :runtime-read) ("runtime-dev" . :runtime-dev)
                ("RUNTIME-DEV" . :runtime-dev)))
  (check (format nil "EIKONAL_CHAT_MODE=~a → ~a" (car case) (cdr case))
         (eq (cdr case)
             (call-with-mode-env
              (car case)
              (lambda () (eikonal.chat.harness::action-space-from-environment))))))

(check "非法值报错而不是回退默认"
       (call-with-mode-env
        "runtime-devv"
        (lambda ()
          (handler-case
              (progn (eikonal.chat.harness::action-space-from-environment) nil)
            (error (condition)
              (search "EIKONAL_CHAT_MODE" (princ-to-string condition)))))))

(dolist (mode '(:editor-read :editor-act :runtime-read :runtime-dev))
  (check (format nil "状态栏短标签 ~a = ~a" mode (cdr (assoc mode *mode-labels*)))
         (equal (cdr (assoc mode *mode-labels*))
                (eikonal.chat.harness::action-space-label mode))))

(dolist (mode '(:editor-read :editor-act :runtime-read :runtime-dev))
  (check (format nil "后端按部署级模式造出来（~a）" mode)
         (eq mode
             (eikonal.chat.harness::harness.chat.backend.action-space
              (make-instance 'eikonal.chat.harness::harness.chat.backend
                             :action-space mode)))))

;;; ---------------------------------------------------------------------------
;;; 2. 四档 × 可见集（真实注册 + 真实 restrict）
;;; ---------------------------------------------------------------------------

(dolist (mode '(:editor-read :editor-act :runtime-read :runtime-dev))
  (multiple-value-bind (ctx config registered dispose path)
      (boot-tree-with-mode mode)
    (check (format nil "~a：平台工具实际注册 38 个" mode)
           (= 38 (length registered))
           (format nil "~d" (length registered)))
    (multiple-value-bind (agent registry) (spawn-agent ctx config)
      (let* ((all-visible (visible-tools registry agent))
             ;; 平台工具面 = 可见集里的平台名字；harness 自带的 bash/read/write 不在
             ;; 四档的裁剪范围里（模式只裁平台工具，见契约 §2 规则 5）。
             (visible (remove-if-not (lambda (name) (member name *all-tools* :test #'equal))
                                     all-visible))
             (expected (cdr (assoc mode *mode-tools*))))
        (check (format nil "~a：可见工具数 = ~d" mode (length expected))
               (= (length expected) (length visible))
               (format nil "可见 ~d" (length visible)))
        (check (format nil "~a：可见集逐项等于 §3.1" mode)
               (same-set-p visible expected)
               (format nil "多=~s 少=~s"
                       (set-difference visible expected :test #'equal)
                       (set-difference expected visible :test #'equal)))
        ;; 每个名字单独断言：可见 ⇔ 在允许集里。38 × 4 条，失败时一眼看出是哪个名字。
        (dolist (name *all-tools*)
          (check (format nil "~a：~a ~:[隐藏~;可见~]" mode name
                         (member name expected :test #'equal))
                 (eq (not (null (member name expected :test #'equal)))
                     (not (null (member name visible :test #'equal))))))
        ;; harness 自带工具仍在：deny 只裁平台工具面，不是沙箱（契约 §2 规则 5）。
        (check (format nil "~a：harness 自带的 bash 仍然可见（模式不藏自带工具）" mode)
               (member "bash" all-visible :test #'equal))
        ;; 隐藏的工具「调用」得 UNKNOWN_TOOL，而不是调用时拒绝。
        (dolist (name (set-difference *all-tools* expected :test #'equal))
          (let ((text (call-tool registry agent name)))
            (if (member name *approval-gated-tools* :test #'equal)
                ;; 审批门先于 UNKNOWN_TOOL：断言它被挡住、根本没执行。LV1 之后部署闸
                ;; 关着时 gate 直接拒绝，不再弹「继续吗」，两种拒绝都算挡住。
                (check (format nil "~a：隐藏的 ~a 被审批门挡住（不执行）" mode name)
                       (or (search "继续吗" text)
                           (search "确认执行吗" text)
                           (search "EIKONAL_AGENT_RUNTIME_WRITE" text))
                       text)
                (check (format nil "~a：隐藏的 ~a 调用得 UNKNOWN_TOOL" mode name)
                       (search "UNKNOWN_TOOL" text)
                       text))))
        ;; 同树再建一个 agent：监听对每个 agent 都生效（子代理走同一条 announce）。
        (multiple-value-bind (child child-registry child-dispose)
            (spawn-agent ctx config)
          (check (format nil "~a：同树第二个 agent 的可见集一样（逐 agent 限制）" mode)
                 (same-set-p
                  (remove-if-not (lambda (name) (member name *all-tools* :test #'equal))
                                 (visible-tools child-registry child))
                  expected))
          (funcall child-dispose))))
    (funcall dispose)
    (eikonal.harness.boot.minimal:dispose-tree ctx path)))

;;; ---------------------------------------------------------------------------
;;; 3. 子代理不逃逸：:editor-act 树里起的子 agent 看不到 lisp-*
;;; ---------------------------------------------------------------------------
;;; 子代理在 harness 里就是「同一棵树里由 agent 工厂再造一个 agent」：announce 走同一条
;;; 路径，而作用域链不继承父 agent 的 restriction —— 所以必须逐个限制。这里用工厂
;;; 直接再建一个 agent（与 subagent 的创建同一条 announce），断言它也看不见 lisp-*。

(multiple-value-bind (ctx config registered dispose path)
    (boot-tree-with-mode :editor-act)
  (declare (ignore registered))
  (multiple-value-bind (parent registry parent-dispose) (spawn-agent ctx config)
    (multiple-value-bind (child child-registry child-dispose) (spawn-agent ctx config)
      (let ((child-visible (visible-tools child-registry child)))
        (check "子代理逃逸：:editor-act 树里第二个 agent 也看不到 lisp-describe"
               (not (member "lisp-describe" child-visible :test #'equal)))
        (check "子代理逃逸：:editor-act 树里第二个 agent 也看不到 lisp-eval"
               (not (member "lisp-eval" child-visible :test #'equal)))
        (check "子代理逃逸：第二个 agent 的 lisp-describe 调用得 UNKNOWN_TOOL"
               (search "UNKNOWN_TOOL"
                       (call-tool child-registry child "lisp-describe")))
        (check "父 agent 仍只看得到 editor-act 的 15 个"
               (= 15 (length
                      (remove-if-not
                       (lambda (name) (member name *all-tools* :test #'equal))
                       (visible-tools registry parent)))))
        (funcall parent-dispose)
        (funcall child-dispose))))
  (funcall dispose)
  (eikonal.harness.boot.minimal:dispose-tree ctx path))

;;; ---------------------------------------------------------------------------
;;; 4. 空 deny（:runtime-dev）不调用 restrict；非空 deny 恰好每个 agent 一次
;;; ---------------------------------------------------------------------------

(defun count-restrict-calls (thunk)
  "数 THUNK 期间 TOOL-RUNTIME-RESTRICT 被调用了几次（不改它的行为）。"
  (let* ((symbol 'eikonal.harness.core.tools:tool-runtime-restrict)
         (original (symbol-function symbol))
         (calls 0))
    (unwind-protect
         (progn
           (setf (symbol-function symbol)
                 (lambda (&rest arguments)
                   (incf calls)
                   (apply original arguments)))
           (funcall thunk)
           calls)
      (setf (symbol-function symbol) original))))

(multiple-value-bind (ctx config registered dispose path)
    (boot-tree-with-mode :runtime-dev)
  (declare (ignore registered))
  (check ":runtime-dev 的 deny 为空"
         (null (eikonal.chat.harness::action-space-deny
                :runtime-dev *all-tools*)))
  (check ":runtime-dev 建 agent 时一次 restrict 都不调用（空过滤器会被拒）"
         (zerop (count-restrict-calls (lambda () (spawn-agent ctx config)))))
  (funcall dispose)
  (eikonal.harness.boot.minimal:dispose-tree ctx path))

(multiple-value-bind (ctx config registered dispose path)
    (boot-tree-with-mode :editor-read)
  (declare (ignore registered))
  (check ":editor-read 建 agent 时调用一次 restrict"
         (= 1 (count-restrict-calls (lambda () (spawn-agent ctx config)))))
  (funcall dispose)
  (eikonal.harness.boot.minimal:dispose-tree ctx path))

;;; ---------------------------------------------------------------------------
;;; 5. restrict 抛错 → agent 创建失败（fail-closed，没有半成品）
;;; ---------------------------------------------------------------------------

(multiple-value-bind (ctx config registered dispose path)
    (boot-tree-with-mode :editor-read
                         :registered (append (cdr (assoc :editor-read *mode-tools*))
                                             (list "editor-not-a-registered-tool")))
  (declare (ignore registered))
  (let* ((agents (cordis:context-get ctx eikonal.harness.core.agent:+agents-service-name+))
         (message
           (handler-case
               (progn (spawn-agent ctx config) "创建居然成功了（没有抛错）")
             (error (condition) (princ-to-string condition)))))
    (check "deny 里有没注册的名字时 restrict 抛错 → agent 创建失败"
           (search "unknown global tool" message)
           message)
    (check "创建失败后树上没有活着的 agent（没有半成品）"
           (null (eikonal.harness.core.agent:agent-registry-list agents))))
  (funcall dispose)
  (eikonal.harness.boot.minimal:dispose-tree ctx path))

;;; ---------------------------------------------------------------------------
;;; 6. 会话事件 :action-space/selected：log-only、读最后一条
;;; ---------------------------------------------------------------------------

(multiple-value-bind (ctx config registered dispose path)
    (boot-tree-with-mode :editor-act)
  (declare (ignore registered))
  (multiple-value-bind (agent registry agent-dispose) (spawn-agent ctx config)
    (declare (ignore registry))
    (let* ((session (eikonal.harness.core.agent:agent-session agent))
           (first (eikonal.chat.harness::record-action-space-selection
                   agent :editor-act :open))
           (second (eikonal.chat.harness::record-action-space-selection
                    agent :runtime-read :reopen))
           ;; 读 wire 视图：SECOND 是 SESSION-APPEND 返回的 logged plist，测试认的是
           ;; last-wins 的那一条本身；默认 reader decode 成对象后 EQ 不再成立。
           (selected (remove-if-not (lambda (event)
                                      (eq :action-space/selected
                                          (eikonal.harness.core.session:event-type event)))
                                    (eikonal.harness.core.session:session-events
                                     session 0 nil :decode nil))))
      (check "事件写进会话日志且类型正确"
             (eq :action-space/selected
                 (eikonal.harness.core.session:event-type first)))
      (check "事件 data 带模式名与来源"
             (equal '(:action-space "editor-act" :source :open)
                    (eikonal.harness.core.session:event-data first)))
      (check "事件是 log-only（不派生消息）"
             (equalp (vector)
                     (eikonal.harness.core.session:session-derive-messages session)))
      (check "重复选择后读取端取最后一条"
             (and (= 2 (length selected))
                  (eq second (aref selected 1))
                  (equal "runtime-read"
                         (getf (eikonal.harness.core.session:event-data
                                (aref selected 1))
                               :action-space)))
             (format nil "~s" (getf (eikonal.harness.core.session:event-data
                                     (aref selected 1)) :action-space)))
      (check "第二条的来源是 :reopen"
             (eq :reopen
                 (getf (eikonal.harness.core.session:event-data (aref selected 1))
                       :source))))
    (funcall agent-dispose))
  (funcall dispose)
  (eikonal.harness.boot.minimal:dispose-tree ctx path))

;;; ---------------------------------------------------------------------------
;;; 7. 晚注册的工具 fail-open（已知边界，不是默默漏掉）
;;; ---------------------------------------------------------------------------

(multiple-value-bind (ctx config registered dispose path)
    (boot-tree-with-mode :editor-read)
  (declare (ignore registered))
  ;; 限制装好之后，再往树根注册一个平台工具：它不在 deny 名单里，所以仍然可见。
  (eikonal.harness.core.tools:tool-runtime-register
   (cordis:context-get ctx eikonal.harness.core.tools:+tool-runtime-service-name+)
   ctx
   (eikonal.harness.core.tools:define-tool
    (list :name "late-platform-tool"
          :description "A platform tool registered after the mode restriction."
          :parameters eikonal.harness.util.json:+empty-object+
          :output (list :schema (list "type" "string")
                        :render (lambda (args value)
                                  (declare (ignore args))
                                  (vector (list :type :text :text value))))
          :execute (lambda (args exec)
                     (declare (ignore args exec))
                     "late"))))
  (multiple-value-bind (agent registry agent-dispose) (spawn-agent ctx config)
    (check "晚注册的平台工具不被 deny（记录为已知 fail-open 边界）"
           (member "late-platform-tool" (visible-tools registry agent)
                   :test #'equal))
    (funcall agent-dispose))
  (funcall dispose)
  (eikonal.harness.boot.minimal:dispose-tree ctx path))

;;; ---------------------------------------------------------------------------

(unless (report-audit :label "动作空间模式")
  (uiop:quit 1))
(format t "~&@@@ ACTION-SPACE-OK~%")
(finish-output)
(uiop:quit 0)
