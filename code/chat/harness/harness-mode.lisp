;;; 动作空间模式（AM1）：EIKONAL_CHAT_MODE 的解析、四档允许集、deny 计算，
;;; 以及装树时挂在树根 `agent/created` 上、逐个 agent 生效的限制。
;;;
;;; 口径（platform-contract.md §2，2026-11-02 已实现）：
;;;
;;;   :editor-read   11 个只读编辑器工具
;;;   :editor-act    15 = 上面 11 + edit / call-command / undo / redo（默认）
;;;   :runtime-read  37 = 上面 11 + 26 个只读工具（23 个 lisp-* + image-status
;;;                  + inspect + eval-log；**不含** editor-edit 与 lisp-compile-file）
;;;   :runtime-dev   54 = editor-act ∪ runtime-read ∪ 13 个写/审计工具（含 eval-batch
;;;                  与可能执行编译期 eval-when 的 lisp-compile-file）
;;;   :runtime-dev-lite 35 = 自开发常用集：11 个编辑器工具（7 读 + edit/call-command/
;;;                  undo/redo）+ 16 个只读 lisp/image + 8 个写工具。run.sh 2026-12-05
;;;                  起默认这一档
;;;                  （`--full` 回 54 档）。实测 257 步自开发会话里 598 次工具调用只有
;;;                  约 12 次落在余下的 22 个平台上，schema 却每请求都发。
;;;
;;; 裁剪用 `tool-runtime-restrict` 的 `:deny`，**不用 `:allow`**：allow 是白名单，
;;; 会把 harness 自带的 bash / read / write / web_fetch 一并藏掉。deny 的基数是
;;; `%install-editor-tools` **实际注册成功**的名字，不是硬编码的 38 个——桥没装时
;;; 名字本来就不在表里，硬编码的名单会让 restrict 报 restrict-unknown-global-tools。
;;;
;;; 限制挂在树根的 `agent/created` 监听上，而不是只限制主 agent：
;;;
;;;   * 主 agent、resume、子代理（subagent）创建都会经过 agent-registry-announce，
;;;     事件沿作用域链向上，根上的监听因此全收得到；
;;;   * `tool-runtime-restrict` 只过滤作用域**继承**到的层，子 agent 的作用域链里
;;;     没有父 agent 的 restriction（create-scope 不绑父链），所以必须逐个 agent 限制，
;;;     否则子代理就是逃逸口；
;;;   * 监听抛错会让创建回滚（agent/created 的失败语义），于是 restrict 失败 =
;;;     这个 agent 建不出来，不会出现「限制没装上但 agent 照跑」。
;;;
;;; 已知边界（fail-open）：限制装好之后才注册进全局层的工具不在 deny 里，因此仍然可见。
;;; 注册顺序（先注册平台工具、再建 agent）因此是契约的一部分，见 §3.2 与
;;; `%install-editor-tools` 的文档字符串；`check-action-space` 有一条审计钉住它。
(cl:in-package #:eikonal.chat.harness)

;;; ---------------------------------------------------------------------------
;;; 四档
;;; ---------------------------------------------------------------------------

(defparameter +action-spaces+ '(:editor-read :editor-act :runtime-read :runtime-dev
                                :runtime-dev-lite)
  "五档模式；顺序只用于报错时列出来。")

(defparameter +action-space-default+ :editor-act
  "默认档：EIKONAL_CHAT_MODE 没设或为空时用它。

默认档是产品决定（契约 §2 规则 1）：代码默认是 editor-act，不顺手改成 runtime-read。
run.sh 自 2026-11-21 起默认传 runtime-dev（自开发回路，--no-dev 回 editor-act）。")

(defparameter +action-space-editor-read-tools+
  '("editor-buffers" "editor-read" "editor-commands" "editor-command"
    "editor-where-is" "editor-modes" "editor-mode" "editor-selection"
    "editor-node-at-point" "editor-document" "editor-page")
  "`:editor-read` 的 11 个工具（名字与 harness-tool-registration.lisp 注册的一致）。")

(defparameter +action-space-editor-act-extra-tools+
  '("editor-edit" "editor-call-command" "editor-undo" "editor-redo")
  "`:editor-act` 在只读集之外多出来的 4 个（ED1 把 editor-write 改名 editor-edit）。")

(defparameter +action-space-runtime-read-extra-tools+
  '("lisp-describe" "lisp-arglist" "lisp-callers" "lisp-macroexpand"
    "lisp-class" "lisp-slots" "lisp-methods"
    "lisp-who-references" "lisp-who-binds" "lisp-who-sets"
    "lisp-state" "lisp-system" "lisp-generation" "image-status" "inspect"
    "eval-log" "lisp-debug-report"
    "lisp-apropos" "lisp-find-definition" "lisp-disassemble" "lisp-project"
    "lisp-session" "lisp-transcript"
    ;; SF1: the source outline and one-form lookup are read-only.
    "lisp-source-outline" "lisp-source-form"
    ;; IM2: generation + rebuild recipe.
    "lisp-checkpoint")
  "`:runtime-read` 在只读集之外多出来的 26 个只读工具（23 个 lisp-* +
image-status + inspect + eval-log）。`lisp-compile-file` 可能执行编译期
`eval-when`，按写工具放在 `:runtime-dev`。")

(defparameter +action-space-lite-editor-tools+
  '("editor-buffers" "editor-read" "editor-document" "editor-selection"
    "editor-node-at-point" "editor-page" "editor-commands"
    "editor-edit" "editor-call-command" "editor-undo" "editor-redo")
  "`:runtime-dev-lite` 的编辑器工具（11 个）。

读侧保留「看页面/光标/节点」和命令发现，去掉 `editor-command` / `editor-where-is` /
`editor-modes` / `editor-mode`；写侧保留 edit/call-command/undo/redo。")

(defparameter +action-space-lite-runtime-read-tools+
  '("lisp-describe" "lisp-apropos" "lisp-find-definition"
    "lisp-methods" "lisp-slots" "lisp-who-references"
    "lisp-state" "lisp-system" "image-status" "inspect" "lisp-debug-report"
    "lisp-source-outline" "lisp-source-form"
    ;; 恢复与会话是自开发回路的必需面：checkpoint 给冷启动重建配方，
    ;; session/transcript 是 eval session 的只读状态。省这几百字节不值得。
    "lisp-session" "lisp-transcript" "lisp-checkpoint")
  "`:runtime-dev-lite` 的只读镜像工具（16 个）。

留下最常用于自开发的：查定义/方法/槽/引用/状态/系统、镜像状态、失败现场、源码
outline/form，以及恢复用的 checkpoint 和 eval session 只读状态。
`lisp-arglist` / `lisp-callers` / `lisp-macroexpand` / `lisp-class` /
`lisp-who-binds` / `lisp-who-sets` / `lisp-generation` / `lisp-disassemble` /
`lisp-project` / `eval-log` 留给 `--full`。")

(defparameter +action-space-lite-runtime-dev-tools+
  '("lisp-eval" "eval-batch" "lisp-compile" "lisp-compile-file"
    "lisp-load-file" "lisp-load-system" "lisp-source-replace-form"
    "lisp-session-reset")
  "`:runtime-dev-lite` 的写/审计工具（8 个）：评估、编译、装载、整块换 form、清会话。

`lisp-build` / `run-audit` / `run-test` / `eval` / `lisp-session-replay` 留给 `--full`。")

(defparameter +action-space-runtime-dev-extra-tools+
  '("lisp-compile" "lisp-eval" "eval-batch" "lisp-load-system" "lisp-load-file"
    "lisp-build" "run-audit" "run-test" "eval" "lisp-compile-file"
    "lisp-session-reset"
    ;; SF1: replaces a whole top-level form (one transaction, one undo group).
    "lisp-source-replace-form"
    ;; SP1: re-evaluates the conversation's successful transcript.
    "lisp-session-replay")
  "`:runtime-dev` 在 editor-act ∪ runtime-read 之外多出来的 13 个写/审计工具。

`lisp-session-reset` 只重置会话状态（package/history），不回滚 image 定义；
它和写工具同档，因为它是会话里的破坏性操作，不该出现在只读档。")

(defparameter +action-space-labels+
  '((:editor-read . "read")
    (:editor-act . "act")
    (:runtime-read . "rread")
    (:runtime-dev . "rdev")
    (:runtime-dev-lite . "rdev-l"))
  "状态栏短标签（§3.7）；从 deployment 读，不读会话事件。")

(defun action-space-from-environment ()
  "环境变量 EIKONAL_CHAT_MODE 指定的档。

空（或没设）是 `:editor-act`；四个名字大小写不敏感；**别的值报错**，不回退默认——
写错档位却静默按默认跑，会让用户以为 runtime-dev 开着。

和 EIKONAL_CHAT_PROFILE 一样只在后端造出来时读一次：模式是部署级属性，改环境变量
对已经装好的树不生效，要重建部署（见 documentation/chat.md §5）。"
  (let ((value (uiop:getenv "EIKONAL_CHAT_MODE")))
    (cond ((or (null value) (zerop (length value))) +action-space-default+)
          ((string-equal value "editor-read") :editor-read)
          ((string-equal value "editor-act") :editor-act)
          ((string-equal value "runtime-read") :runtime-read)
          ((string-equal value "runtime-dev") :runtime-dev)
          ((string-equal value "runtime-dev-lite") :runtime-dev-lite)
          (t (error "EIKONAL_CHAT_MODE=~s 不是 ~s 里的一档。"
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
    (:runtime-dev-lite
     (append +action-space-lite-editor-tools+
             +action-space-lite-runtime-read-tools+
             +action-space-lite-runtime-dev-tools+))))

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

(defun install-action-space-restriction (ctx mode registered)
  "在树根 CTX 上挂 `agent/created` 监听，按 MODE 裁每个 agent 的平台工具面。

REGISTERED 是装树时实际注册成功的平台工具名（deny 的基数）。每个 agent 创建/续聊
都过一遍，包括子代理；监听失败向上抛，创建随之回滚。返回 disposer。

DENY 为空（`:runtime-dev`）时不调用 restrict —— 空过滤器本身会被拒。"
  (eikonal.harness.native.host:context-on
   ctx 'agent/created
   (lambda (payload)
     (let* ((agent (getf payload :agent))
            (agent-ctx (eikonal.harness.native.agent:agent-ctx agent))
            (deny (action-space-deny mode registered)))
       (when deny
         (let ((registry
                 (and agent-ctx
                      (eikonal.harness.native.host:context-get
                       agent-ctx
                       eikonal.harness.native.tools:+tool-runtime-service-name+
                       :strict nil))))
           (unless registry
             (error "动作空间模式装不上：agent 上下文里没有工具注册表（模式 ~s）。" mode))
           (eikonal.harness.native.tools:tool-runtime-restrict
            registry agent-ctx (list :deny deny))))))
   :prepend t))

(defun record-action-space-selection (agent mode source)
  "往 AGENT 的会话日志里追加一条 log-only 的 `:action-space/selected`。

SOURCE 是 `:open` / `:resume`（v1 只区分新建与续聊）。读取端取最后一条：重复 open
只代表重新选择，不累积语义。会话 header 不加 key——那是上游 SessionHeader 的形状。
minimal 档没有持久化，事件只留在内存会话里，不影响本进程的行为。"
  (eikonal.harness.native.session:session-append
   (eikonal.harness.native.agent:agent-session agent)
   :action-space/selected
   (list :action-space (action-space-name mode) :source source)))
