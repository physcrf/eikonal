;;; 动作空间模式（AM1）：EIKONAL_CHAT_MODE 的解析、七档允许集、deny 计算，
;;; 以及装树时挂在树根 `agent/created` 上、逐个 agent 生效的限制。
;;;
;;; 口径（platform-contract.md §2，2026-11-02 已实现）：
;;;
;;;   :editor-read   2 个只读编辑器工具（`editor` 的 op 面 + `editor-present`；
;;;                  2026-12-05 由 11 个合并）
;;;   :editor-act    3 = 上面 2 + `editor-act`（edit/call-command/undo/redo）（默认）
;;;   :runtime-read  13 = 上面 2 + 11 个只读工具（lisp-inspect 合并 18 个只读
;;;                  lisp/image 工具；另留 arglist/callers/macroexpand/class/
;;;                  who-binds/who-sets/generation/eval-log/disassemble/project；
;;;                  **不含** editor-act 与 lisp-load）
;;;   :runtime-dev   24 = editor-act ∪ runtime-read ∪ 10 个写/审计工具（含 eval-batch、
;;;                  repair-verify 与执行编译期 eval-when 的 lisp-load {op:"compile-file"}）
;;;   :runtime-dev-lite 7 = 自开发常用集：editor + editor-present + editor-act +
;;;                  lisp-inspect + 3 个写工具。run.sh 2026-12-05 起默认 runtime-dev
;;;                  （`--lite` 回这一档）。实测 257 步自开发会话里 598 次工具调用只有
;;;                  约 12 次落在平台工具上，schema 却每请求都发；2026-12-05 再把
;;;                  18 个只读镜像工具并成 lisp-inspect。
;;;   :standard      7 = 日常工作档：与 runtime-dev-lite 同一组平台工具
;;;                  （editor/editor-present/editor-act + lisp-inspect/lisp-eval/
;;;                  lisp-load/lisp-source），但 prompt 按日常任务而不是自开发
;;;                  验收来定；不含 run-test/run-probe/repair-verify/bug 等。
;;;   :document      3 = EM2 的产品文档档：editor + editor-present + editor-act；
;;;                  同时藏掉 bash/write/edit/apply_patch/pty（harness 面），
;;;                  模式 prompt 换成文档事务/revision/undo/save。
;;;   :repair        11 = 修一个已报告 bug 的窄面：editor + editor-present +
;;;                  editor-act + lisp-inspect + lisp-eval + lisp-load + lisp-source +
;;;                  run-test + run-probe + repair-verify + bug。EM1 S2；不挂
;;;                  lisp-build/run-audit/eval。repair-verify 是 EM3 S2 的一键验收
;;;                  （HEAD/父提交/回归），不是第二个 run-probe。
;;;
;;; 裁剪用 `tool-runtime-restrict` 的 `:deny`，**不用 `:allow`**：allow 是白名单，
;;; 会把 harness 自带的 bash / read / write / web_fetch 一并藏掉。deny 的基数是
;;; `%install-editor-tools` **实际注册成功**的名字，不是硬编码的注册名单——桥没装时
;;; 名字本来就不在表里，硬编码的名单会让 restrict 报 restrict-unknown-global-tools。
;;;
;;; 限制的主路径是 CHAT-BACKEND-OPEN 在创建/续聊返回后直接调用
;;; `restrict-agent-action-space`。`agent/created` 发在 agent 自己的 carrier 上，
;;; 树根监听在实测中看不到 chat agent；该监听保留为 best-effort。每个 agent 建出来后
;;; 还会记下 allow set；执行前 `tools/pre-execute` 用 per-agent allow set，缺失时回落
;;; 部署 allow set，所以漏装 restrict 也不会退化成无限制。
;;;
;;; 已知边界（fail-open）：限制装好之后才注册进全局层的工具不在 deny 里，因此仍然可见。
;;; 注册顺序（先注册平台工具、再建 agent）因此是契约的一部分，见 §3.2 与
;;; `%install-editor-tools` 的文档字符串；`check-action-space` 有一条审计钉住它。
(cl:in-package #:eikonal.chat.harness)

;;; ---------------------------------------------------------------------------
;;; 八档
;;; ---------------------------------------------------------------------------

(defparameter +action-spaces+ '(:editor-read :editor-act :runtime-read :standard
                                :runtime-dev :runtime-dev-lite :repair :document)
  "八档模式；顺序只用于报错时列出来。:standard 是含 Lisp 工具的日常工作档。")

(defparameter +action-space-default+ :editor-act
  "默认档：EIKONAL_CHAT_MODE 没设或为空时用它。

默认档是产品决定（契约 §2 规则 1）：代码默认是 editor-act，不顺手改成 runtime-read。
run.sh 自 2026-11-21 起开自开发回路；2026-12-05 起默认 runtime-dev，--lite 回 runtime-dev-lite。")

(defparameter +action-space-editor-read-tools+
  '("editor" "editor-present")
  "`:editor-read` 的只读编辑器工具：`editor` + `editor-present`。

`editor {op: …}` 覆盖 buffers/read/commands/command/where-is/modes/mode/selection/
node-at-point/document/page（2026-12-05 合并，见 HARNESS-DEVTOOLS 的
+EDITOR-READ-OPS+）；`editor-present` 只往对话里呈现一个区块，不改文档，所以在
只读档也开（2026-12-05 之前它从未进过任何 allow-list，被 deny 成死工具）。")

(defparameter +action-space-editor-act-extra-tools+
  '("editor-act")
  "`:editor-act` 在只读集之外多出来的写入口：一个 `editor-act`。

`editor-act {op: …}` 覆盖 edit/call-command/undo/redo；call-command 仍按命令元数据
逐次审批（见 %EDITOR-COMMAND-GATE 对 editor-act 的处理）。")

(defparameter +action-space-runtime-read-extra-tools+
  '("lisp-inspect"
    "lisp-arglist" "lisp-callers" "lisp-macroexpand" "lisp-class"
    "lisp-who-binds" "lisp-who-sets" "lisp-generation" "eval-log"
    "lisp-disassemble" "lisp-project")
  "`:runtime-read` 在只读集之外多出来的 11 个只读工具。

`lisp-inspect` 一个 op 工具取代了 22 个只读镜像工具（describe/apropos/
find-definition/methods/slots/who-references/state/tool-surface/system/
image-status/inspect/debug-report/session/transcript/checkpoint/stale/
source-outline/source-form/capabilities/extension-points/self，见
HARNESS-DEVTOOLS 的 +LISP-INSPECT-OPS+）。余下 10 个是保留的窄工具；
可能执行编译期 `eval-when` 的 `compile-file` 是 `lisp-load` 的 op，随它留在
`:runtime-dev`。")

(defparameter +action-space-lite-editor-tools+
  '("editor" "editor-present" "editor-act")
  "`:runtime-dev-lite` 的编辑器工具：只读 `editor` + `editor-present` + 写 `editor-act`。

各自用 op 覆盖原来的 11 个只读工具与 4 个写工具（2026-12-05 合并）。")

(defparameter +action-space-lite-runtime-read-tools+
  '("lisp-inspect")
  "`:runtime-dev-lite` 的只读镜像工具：一个 `lisp-inspect`。

它按 op 覆盖 describe/apropos/find-definition/methods/slots/who-references/state/
system/image-status/inspect/debug-report/session/transcript/checkpoint/
source-outline/source-form/capabilities/extension-points/self —— 自开发常用的镜像查询一个不少，schema 只占一份。")

(defparameter +action-space-lite-runtime-dev-tools+
  '("lisp-eval" "lisp-load" "lisp-source")
  "`:runtime-dev-lite` 的写/审计工具（3 个）：评估、编译/装载、改源码/会话。

`lisp-build` / `run-audit` / `run-test` / `eval` 留给 `--full`。")

(defparameter +action-space-standard-tools+
  (append +action-space-lite-editor-tools+
          +action-space-lite-runtime-read-tools+
          +action-space-lite-runtime-dev-tools+)
  "`:standard` 的平台工具面：日常工作用的编辑入口加 Lisp 工具。

刻意沿用 runtime-dev-lite 的 7 个工具（2026-12-16 用户要求「标准模式里仍然包含
lisp 工具，但重心在日常工作」）：编辑、检查活 image、一次求值、装文件、改一个顶层
form 都在；`run-test` / `run-probe` / `repair-verify` / `bug` / `lisp-build` /
`run-audit` 属于自开发验收闭环，不放进日常档。")

(defparameter +action-space-runtime-dev-extra-tools+
  '("lisp-eval" "lisp-load" "lisp-source"
    "lisp-build" "run-audit" "run-test" "run-probe" "eval" "bug"
    "repair-verify")
  "`:runtime-dev` 在 editor-act ∪ runtime-read 之外多出来的 10 个写/审计工具。

`lisp-eval` 合并 eval/eval-batch；`lisp-load` 合并 compile/compile-file/load-file/
load-system；`lisp-source` 合并 source-replace-form/session-reset/session-replay。
`bug` 是自开发闭环的工单（BL1.2）：open/capture/list/update/note/close 读写
`<状态目录>/bugs/<id>.sexp`，capture 在 frame 线程抓现场。`repair-verify` 也放进
这一档（2026-12-13）：证据门 + 收口（`close:true`）是闭环的主干，默认自开发档
够不到它的话，收口就又退回「模型自觉分行调用」；它已在
+NO-APPROVAL-AGENT-TOOLS+ 里，不逐次审批。
审批仍按 op 走（`compile` 逐次问；`eval` 与 load-*（含 `compile-file`）免审，
2026-12-05 用户决定 compile-file 不弹审批，部署闸仍要求 EIKONAL_AGENT_RUNTIME_WRITE），
见 %EDITOR-COMMAND-GATE 的 %EFFECTIVE-LIVE-TOOL。")

(defparameter +action-space-repair-tools+
  '("editor" "editor-present" "editor-act"
    "lisp-inspect" "lisp-eval" "lisp-load" "lisp-source"
    "run-test" "run-probe" "repair-verify" "bug")
  "`:repair` 的工具面：修一个已报告的 bug 所需的读取、编辑、验证。

不挂 `lisp-build` / `run-audit` / `eval`：冷构建走 bash 的 make，隔离实验走
`lisp-eval`；repair 模式要的是窄面，不是第二个 runtime-dev。web/goal/todo/子代理
仍由 harness 树提供，不在这个平台工具集里。`bug` 是这条环路的账本：修到哪一步、
现场是什么，要跨回合活着（BL1.2）。")

(defparameter +action-space-document-tools+
  '("editor" "editor-present" "editor-act")
  "`:document` 的平台工具面：只给文档编辑，不给 lisp-*/run-*。")

(defparameter +action-space-labels+
  '((:document . "doc")
    (:editor-read . "read")
    (:editor-act . "act")
    (:runtime-read . "rread")
    (:standard . "std")
    (:runtime-dev . "rdev")
    (:runtime-dev-lite . "rdev-l")
    (:repair . "repair"))
  "状态栏短标签（§3.7）；从 deployment 读，不读会话事件。")

(defun action-space-from-name (name)
  "把档名（字符串或关键字）规整成 +ACTION-SPACES+ 里的关键字；不认识给 NIL。"
  (find name +action-spaces+ :test #'string-equal))

(defun action-space-from-environment ()
  "环境变量 EIKONAL_CHAT_MODE 指定的档。

空（或没设）是 `:editor-act`；档名大小写不敏感；**别的值报错**，不回退默认——
写错档位却静默按默认跑，会让用户以为 runtime-dev 开着。

和 EIKONAL_CHAT_PROFILE 一样只在后端造出来时读一次：模式是部署级属性，改环境变量
对已经装好的树不生效，要重建部署；运行中的切换走顶栏模式标签或
`CHAT-BACKEND-SET-ACTION-SPACE`（见 documentation/chat.md §5）。"
  (let ((value (uiop:getenv "EIKONAL_CHAT_MODE")))
    (if (or (null value) (zerop (length value)))
        +action-space-default+
        (or (action-space-from-name value)
            (error "EIKONAL_CHAT_MODE=~s 不是 ~s 里的一档。"
                   value +action-spaces+)))))

(defun action-space-name (mode)
  "MODE 的规范名字（进会话事件 / 指纹的那个字符串）。"
  (string-downcase (symbol-name mode)))

(defun action-space-label (mode)
  "状态栏短标签；不认识 MODE 时给 NIL。"
  (cdr (assoc mode +action-space-labels+)))

(defun action-space-allowed-tools (mode)
  "MODE 允许的平台工具名（字符串列表），按契约 §2 的表。

不认识 MODE 时 ECASE 直接报错：模式集合是闭集，静默给空表会退化成「全 deny」。"
  (ecase mode
    (:editor-read
     (copy-list +action-space-editor-read-tools+))
    (:editor-act
     (append +action-space-editor-read-tools+
             +action-space-editor-act-extra-tools+))
    (:runtime-read
     (append +action-space-editor-read-tools+
             +action-space-runtime-read-extra-tools+))
    (:runtime-dev
     (append +action-space-editor-read-tools+
             +action-space-editor-act-extra-tools+
             +action-space-runtime-read-extra-tools+
             +action-space-runtime-dev-extra-tools+))
    (:standard
     (copy-list +action-space-standard-tools+))
    (:repair
     (copy-list +action-space-repair-tools+))
    (:document
     (copy-list +action-space-document-tools+))
    (:runtime-dev-lite
     (append +action-space-lite-editor-tools+
             +action-space-lite-runtime-read-tools+
             +action-space-lite-runtime-dev-tools+))))

(defparameter +document-denied-harness-tools+
  '("bash" "write" "edit" "apply_patch" "pty")
  "`:document` 下连同 harness 工具一起藏掉的写/执行面。

产品用户改文档走 editor-act 的 document transaction，不走 shell/文件写；read/grep/glob
仍留着（读文件、搜文本无害）。名字取实际可见集与这张表的交集，避免对未注册的工具
调用 restrict 报 unknown。")

(defun %document-harness-deny (agent)
  (when agent
    (let ((visible (agent-visible-tool-names agent)))
      (when visible
        (remove-if-not (lambda (name)
                         (member name +document-denied-harness-tools+ :test #'string=))
                       visible)))))

(defun action-space-deny (mode registered)
  "本档要 deny 的名字 = 实际注册成功的平台工具名 − MODE 允许集。

REGISTERED 是 `%install-editor-tools` 收集的字符串名。返回 NIL 表示不用调用
restrict：空过滤器会被 `tool-runtime-restrict` 以 restrict-empty-filter-error 拒绝，
`:runtime-dev` 正是这种情况。"
  (let ((allowed (action-space-allowed-tools mode)))
    (remove-if (lambda (name) (member name allowed :test #'equal)) registered)))

;;; ---------------------------------------------------------------------------
;;; 装树：树根上的 agent/created 监听
;;; ---------------------------------------------------------------------------

;;; ---------------------------------------------------------------------------
;;; U4: per-agent allow sets, checked BEFORE execution
;;; ---------------------------------------------------------------------------
;;;
;;; Deny-after-creation is not enough: a tool registered after the restrict call
;;; is not in its deny list, so it stays visible.  Record the allow set and check
;;; it in the pre-execute gate too; the registered list is also kept globally so
;;; an agent whose creation event was missed still gets the platform tools
;;; filtered by the mode's allow set (fail-closed), instead of running unfiltered.

(defvar *agent-action-spaces* (make-hash-table :test #'eq)
  "agent object -> (:mode MODE :allowed (names...) :registered (names...)).")

(defvar *agent-action-spaces-lock* (bt:make-lock "eikonal action spaces")
  "Guard the per-agent allow sets; agents are created on different threads.")

(defvar *action-space-global* nil
  "(:mode MODE :allowed (...) :registered (...)) for the deployment's tree.

Set by INSTALL-ACTION-SPACE-RESTRICTION and RESTRICT-AGENT-ACTION-SPACE.  The
gate uses it when an agent has no per-agent record, so a missed creation event
cannot mean no restriction.")

(defparameter +platform-tool-name-prefixes+ '("lisp-" "editor" "eval" "run-")
  "Names that are platform tools even when not in the captured registered list.

The list is intentionally syntactic: it is the fail-closed side of late
registration, not a second source of truth.  Non-platform harness tools
(bash/read/write/web_fetch/...) do not match these prefixes.")

(defun %platform-tool-name-p (name)
  "True when NAME is (or looks like) a platform tool covered by action spaces."
  (let ((global *action-space-global*))
    (and (stringp name)
         (or (member name (getf global :registered) :test #'equal)
             (member name '("editor" "editor-present" "editor-act")
                     :test #'equal)
             (some (lambda (prefix)
                     (and (>= (length name) (length prefix))
                          (string= prefix name :end2 (length prefix))))
                   +platform-tool-name-prefixes+)))))

(defun agent-visible-tool-names (agent)
  "Names AGENT can currently resolve, or NIL when there is no registry."
  (when agent
    (let* ((ctx (eikonal.harness.api.values:agent-ctx agent))
           (registry
             (and ctx
                  (eikonal.harness.api.values:context-get
                   ctx
                   eikonal.harness.api.values:+tool-runtime-service-name+
                   :strict nil))))
      (when registry
        (let ((set (eikonal.harness.api.values:tool-runtime-resolve
                    registry
                    (list :agent agent :model-selection nil :signal nil))))
          (mapcar #'car
                  (eikonal.harness.api.values:tool-set-definitions
                   set)))))))

(defun agent-action-space-mode (agent)
  "AGENT 的动作空间档，没记录时 NIL。"
  (let ((record (and agent
                     (bt:with-lock-held (*agent-action-spaces-lock*)
                       (gethash agent *agent-action-spaces*)))))
    (getf record :mode)))

(defun action-space-tool-allowed-p (agent name)
  "Is platform tool NAME in AGENT's allow set?

Non-platform tools answer T (the action space only speaks about platform
tools).  A platform tool with no per-agent record is checked against the
deployment's allow set, so the answer fails closed rather than open."
  (if (not (%platform-tool-name-p name))
      t
      (let ((record (and agent
                         (bt:with-lock-held (*agent-action-spaces-lock*)
                           (gethash agent *agent-action-spaces*)))))
        (if record
            (member name (getf record :allowed) :test #'equal)
            (let ((global *action-space-global*))
              (if global
                  (member name (getf global :allowed) :test #'equal)
                  nil))))))

(defun %assert-action-space-closed (agent mode allowed)
  "Assert every visible platform tool is in ALLOWED; signal ACTION_SPACE_NOT_CLOSED.

This is the subset assertion at creation time: if the registry still resolves a
platform tool outside the mode's allow set, the agent must not be created.  NIL
(no registry) skips the check for harness-only images."
  (let* ((visible (agent-visible-tool-names agent))
         (leaked (and visible
                      (remove-if (lambda (name)
                                   (member name allowed :test #'equal))
                                 (remove-if-not #'%platform-tool-name-p visible)))))
    (when leaked
      (error "ACTION_SPACE_NOT_CLOSED: 模式 ~s 下仍有可见平台工具 ~{~a~^, ~}；拒绝创建 agent"
             mode leaked))
    t))

(defun restrict-agent-action-space (agent mode registered)
  "按 MODE 把 REGISTERED 里不在允许集的平台工具从 AGENT 自己的作用域裁掉。

这是**可靠的那条路**：`agent/created` 是在 agent 自己的 carrier 上 `context-serial`
发的，树根上的 `context-on` 监听看不到它（2026-12-06 实测：`editor-act` 的 deny 算对了
18 个，chat agent 仍列出 44 个工具、还能 14 次 `lisp-eval`）。所以 `CHAT-BACKEND-OPEN`
在 CREATE-AGENT / RESUME-AGENT 返回后直接调这里，不依赖事件。

DENY 为空（`:runtime-dev`）时不动注册表，但仍记录允许集并做子集断言；
返回 DENY（可能为 NIL）。"
  (let* ((allowed (action-space-allowed-tools mode))
         (deny (append (action-space-deny mode registered)
                       (when (eq mode :document)
                         (%document-harness-deny agent))))
         ;; Keep the exact lifting disposer from the previous mode so a mode
         ;; switch can re-allow tools the old filter hid (runtime-dev-lite ->
         ;; standard or runtime-dev, etc.).  Without it restrictions only stack.
         (previous
           (bt:with-lock-held (*agent-action-spaces-lock*)
             (getf (gethash agent *agent-action-spaces*)
                   :restriction-disposer))))
    (when previous
      (ignore-errors (funcall previous)))
    (setf *action-space-global*
          (list :mode mode
                :allowed (copy-list allowed)
                :registered (copy-list registered)))
    (let ((restriction nil))
      (when deny
        (let* ((agent-ctx (eikonal.harness.api.values:agent-ctx agent))
               (registry
                 (and agent-ctx
                      (eikonal.harness.api.values:context-get
                       agent-ctx
                       eikonal.harness.api.values:+tool-runtime-service-name+
                       :strict nil))))
          (unless registry
            (error "动作空间模式装不上：agent 上下文里没有工具注册表（模式 ~s）。" mode))
          (setf restriction
                (eikonal.harness.api.values:tool-runtime-restrict
                 registry agent-ctx (list :deny deny)))))
      (bt:with-lock-held (*agent-action-spaces-lock*)
        (setf (gethash agent *agent-action-spaces*)
              (list :mode mode
                    :allowed (copy-list allowed)
                    :registered (copy-list registered)
                    :restriction-disposer restriction))))
    ;; U4: fail-closed at creation time, not just deny-after-the-fact.
    (%assert-action-space-closed agent mode allowed)
    deny))

(defun install-action-space-restriction (ctx mode registered)
  "在树根 CTX 上挂 `agent/created` 监听，按 MODE 裁每个 agent 的平台工具面。

REGISTERED 是装树时实际注册成功的平台工具名（deny 的基数）。返回 disposer。

这是给「carrier 恰好是树根、事件会被树根监听看到」的 agent 的尽力而为路径；chat 主
agent 由 `RESTRICT-AGENT-ACTION-SPACE` 在创建后直接裁（见那个函数的注释）。监听失败
向上抛，创建随之回滚。DENY 为空（`:runtime-dev`）时不动注册表。"
  (setf *action-space-global*
        (list :mode mode
              :allowed (copy-list (action-space-allowed-tools mode))
              :registered (copy-list registered)))
  (eikonal.harness.api:on-event
   ctx 'agent/created
   (lambda (payload)
     (restrict-agent-action-space (getf payload :agent) mode registered))
   :prepend t))

(defun record-action-space-selection (agent mode source)
  "往 AGENT 的会话日志里追加一条 log-only 的 `:action-space/selected`。

SOURCE 是 `:open` / `:resume`（建树与续聊）或 `:status-bar`（顶栏模式标签点选切换）。
读取端取最后一条：重复 open 只代表重新选择，不累积语义。会话 header 不加 key——那是
上游 SessionHeader 的形状。minimal 档没有持久化，事件只留在内存会话里，不影响本进程
的行为。"
  (eikonal.harness.api.values:session-append
   (eikonal.harness.api.values:agent-session agent)
   :action-space/selected
   (list :action-space (action-space-name mode) :source source)))

;;; ---------------------------------------------------------------------------
;;; REPAIR 的硬预算
;;; ---------------------------------------------------------------------------
;;;
;;; 2026-12-11 的四次真 bug 运行：没有 guardrails 406k tokens，之后 160k / 178k /
;;; 358k——prompt 规则能降 token，但降不下调用数，模型方差还把最坏一次推到 137 次
;;; 调用。软预算不够，`:repair` 走 `run-turn` 的 `:max-steps` / `:max-tokens`：
;;; 到顶时 harness 以 `:budget` 收尾，不再开下一步。0 是「不设上限」。
;;;
;;; 默认 40 steps / 5 分钟一段、token cap 关闭（0），最长由自动续段补到约 120 steps。2026-12-11 的 S5/S6 隔离 clone 对照里，
;;; 100 steps 的 cap 在「probe 已绿、还没提交」时把回合截断；放宽到 150 后同一个
;;; 任务在 122 steps 完成并提交（127 calls / 206k）。150 是上限不是目标，简单 bug
;;; 仍只跑 10–20 步。200k token 的实测会在第 9 步就触发：
;;; harness 的 :max-tokens 记的是**累计 prompt+completion（含 cache read）**，一次
;;; 9 步运行 used 215,312，而 driver 汇总的 input+output 只有 26,896。两者不是同一
;;; 口径；默认 token cap 因此关掉，step cap 才是可比较的预算。要硬压 token 就显式
;;; 设 EIKONAL_REPAIR_MAX_TOKENS，并接受可能没修完就收尾。

(defparameter +repair-max-steps-default+ 40)
(defparameter +repair-max-tokens-default+ 0)
(defparameter +repair-max-wall-ms-default+ 300000)

(defun %repair-budget-value (name default)
  "读 NAME 的正整数；没设/空用 DEFAULT，0 表示不设上限（NIL），写坏报错。"
  (let* ((text (uiop:getenv name))
         (value
           (cond
             ((or (null text) (zerop (length text))) default)
             (t
              (multiple-value-bind (parsed end)
                  (parse-integer text :junk-allowed t)
                (unless (and parsed (= end (length text)) (>= parsed 0))
                  (error "~a=~s 不是非负整数。" name text))
                parsed)))))
    (if (zerop value) nil value)))

(defun repair-turn-budgets (mode)
  "MODE 为 :REPAIR 时返回 (:max-steps N :max-tokens M :max-wall-ms W)，其它模式 NIL。

每个维度可以为 NIL（不设上限）；每次发回合时读环境变量，改值不用重建树。
默认 40 步 / 5 分钟是一段的预算，不是任务目标：小 bug 在一段内收口；更长的任务
由 `:budget-continue-limit'（默认 2）自动续段，最多约 120 步 / 15 分钟。要把
第一段放宽或收紧，设 `EIKONAL_REPAIR_MAX_STEPS'；0 关闭该维度的上限。
"
  (when (eq mode :repair)
    (list :max-steps (%repair-budget-value
                      "EIKONAL_REPAIR_MAX_STEPS" +repair-max-steps-default+)
          :max-tokens (%repair-budget-value
                       "EIKONAL_REPAIR_MAX_TOKENS" +repair-max-tokens-default+)
          :max-wall-ms (%repair-budget-value
                        "EIKONAL_REPAIR_MAX_WALL_MS" +repair-max-wall-ms-default+))))
