;;;; harness-live-grant.lisp --- 会话级授权（LV1 V0 + 通用工具审批）
;;;;
;;;; 一次批准覆盖一个 agent（一条对话）的 live 写工具，直到会话关闭、显式撤销
;;;; 或进程重启。授权表只在这里；审批面板与 gate 都调这里的函数，harness 的
;;;; approval 词表（:allowed-once / :rejected / :cancelled）一个字不改。
;;;;
;;;; 为什么按 agent 而不是工作区或会话 id：一个工作目录一棵树，多个对话共享树，授权
;;;; 必须止于对话；gate 从 exec 里能直接拿到 agent，而反查 chat session 要走 backend。
;;;; 续聊会建新 agent，授权因此不会跨重启或续聊泄漏，重连后第一次写会再问。
;;;;
;;;; 通用工具（web_fetch / web_search / MCP 等）的会话授权也在这张表旁边：按
;;;; (agent, 工具名) 记，选中审批面板的「本会话内允许」后，本对话里同名工具的
;;;; safety 审批不再弹面板。它不覆盖部署闸、自修改边界、动作空间与 guarded
;;;; 下的 live 写逐次审批——那条路仍由 %EDITOR-COMMAND-GATE 先判。

(in-package #:eikonal.chat.harness)

(defparameter +live-write-tools+
  '("lisp-eval" "eval-batch" "lisp-compile" "lisp-load-system" "lisp-load-file"
    "lisp-compile-load"
    ;; SF1: a whole-form replacement is a runtime write.  2026-12-10 用户选择把
    ;; 整个 lisp-source 族加进 AUTO-ALLOWED-LIVE-EVAL-TOOL-P（源码写在 workspace
    ;; 边界内，和 write/edit 同一道边界）；这里留着是因为它仍然算 live 写
    ;; （部署闸关着时要直接拒绝，不走审批）。
    "lisp-source-replace-form"
    "lisp-source-write-file"
    "lisp-source-patch-form"
    "lisp-source-repair-attempt"
    ;; SP1: replay executes transcript forms; it is an action, not a preview.
    "lisp-session-replay")
  "会话授权覆盖的 live 写工具名（合并前原名）。

`editor-call-command` / `revert-buffer` 不在其中：编辑器工具族现整体免审批
（见 %EDITOR-COMMAND-GATE 的编辑器分支）。
`lisp-load` 整族（含 compile-file）与 `lisp-source` 写 op 在 trusted 部署由
*auto-allow-live-eval-p* 直接放行；部署闸关闭时仍被 gate 拒绝，不进入本授权表。")

(defparameter +live-grant-label+ "本会话内允许"
  "审批面板的第三个选项；所有需要审批的工具都出现。

live 写工具选它覆盖整个 live 写工具族（见 +LIVE-WRITE-TOOLS+）；其他工具选它
只覆盖当前工具名（见 GRANT-SESSION-TOOL）。")

(defparameter *auto-allow-live-eval-p* t
  "When true, LISP-EVAL / EVAL-BATCH, the whole LISP-LOAD family, the child
image EVAL and the whole LISP-SOURCE family need no approval prompt.

History: eval without repeated prompts (2026-11-24); `lisp-load-system` /
`lisp-load-file` in every workspace (2026-11-26); `lisp-load` as a whole
(2026-12-10); then `eval` + `lisp-source` (2026-12-10, user's choice): the child
image has no host side effects, and source writes sit on the same boundary as
`write` / `edit` (the workspace), while replay is the same class as `lisp-load`.
`lisp-build` / `run-test` / `run-audit` are NOT here: they spawn processes
outside the sandbox.  Bind this to NIL to restore the old per-session approval
panel for all of them.")

(defun %editor-platform-symbol (name)
  "Find the editor platform function NAME, or NIL when no editor is loaded.

GP1.1 moved the platform functions from EIKONAL.EDITOR.BASE into
EIKONAL.EDITOR.PLATFORM; BASE stays as a fallback for an old image.  The harness
also loads in a bare image without the editor, where no platform answers NIL."
  (dolist (package-name '("EIKONAL.EDITOR.PLATFORM" "EIKONAL.EDITOR.BASE"))
    (let* ((package (find-package package-name))
           (symbol (and package (find-symbol name package))))
      (when (and symbol (fboundp symbol))
        (return symbol)))))

(defun guarded-agent-trust-p ()
  "True when the deployment runs EIKONAL_AGENT_TRUST=guarded.

Read through the editor's platform package on purpose: the harness also loads
in a bare image with no editor.  A missing platform answers NIL (trusted),
because there is no live image to guard in that image."
  (let ((symbol (%editor-platform-symbol "PLATFORM-AGENT-GUARDED-P")))
    (and symbol (funcall symbol))))

(defun auto-allowed-live-eval-tool-p (name)
  "NAME 是自动放行的 live 工具吗？

GUARDED deployments answer NIL: live load asks every time, and LISP-EVAL is
routed to a child by the platform layer (so the gate lets it through before
this check)."
  (and *auto-allow-live-eval-p*
       (not (guarded-agent-trust-p))
       (stringp name)
       (member name '("lisp-eval" "eval-batch"
                      ;; 2026-12-10：lisp-load 整族放行（用户「lisp-load 仍然在审批」）。
                      ;; 合并名兜底 op 省略/不认识的情况；其余是它映射出的原名。
                      ;; lisp-eval 本来就是这个名单里最强的那个，compile 留在提示
                      ;; 后面只是自相矛盾。
                      "lisp-load" "lisp-load-system" "lisp-load-file"
                      "lisp-compile" "lisp-compile-file" "lisp-compile-load"
                      ;; 2026-12-10 用户选「免 eval + 整个 lisp-source 族」：
                      ;; child 镜像是零宿主副作用；源码写和 write/edit 是同
                      ;; 一道边界（工作区），replay 和 lisp-load 同级。
                      ;; lisp-build / run-test / run-audit 不在其中。
                      "eval"
                      "lisp-source" "lisp-source-replace-form" "lisp-source-write-file"
                      "lisp-source-patch-form" "lisp-source-repair-attempt"
                      "lisp-session-reset" "lisp-session-replay")
               :test #'string=)
       t))

(defvar *live-write-grants* (make-hash-table :test #'eq)
  "agent 对象 → T。按对象而不是会话 id：授权止于一条对话。")

(defvar *live-write-grants-lock* (bt:make-lock "eikonal live write grants")
  "审批 answerer 与工具 gate 在不同线程上读写这张表，用一把自己的锁。")

(defun live-write-tool-p (name)
  "NAME 是否属于会话授权覆盖的 live 写工具。"
  (and (stringp name)
       (member name +live-write-tools+ :test #'string=)
       t))

(defun live-write-gate-open-p ()
  "部署闸是否开着。

编辑器没加载时（headless audit、没有桥）按开着算：这道判断只用于少弹一次无用的审批，
真正的闸在工具自己身上（`platform-lisp-write-enabled-p`），不在这里替它拒绝。"
  (let ((symbol (%editor-platform-symbol "PLATFORM-LISP-WRITE-ENABLED-P")))
    (if symbol
        (funcall symbol)
        t)))

(defun live-write-granted-p (agent)
  "AGENT 是否在本会话内已获 live 写授权。"
  (and agent
       (bt:with-lock-held (*live-write-grants-lock*)
         (gethash agent *live-write-grants*))))

(defun live-write-approval-kind (exec)
  "The eval-log approval kind for one live write call from EXEC.

:SESSION when a session grant let it through, :ASK when the human approved this
call.  The log must not claim a per-call approval that never happened."
  (if (live-write-granted-p (eikonal.harness.api.values:execution-agent exec))
      :session
      :ask))

;;; ---------------------------------------------------------------------------
;;; 合并工具的审批视图（2026-12-05，工具面收口）
;;; ---------------------------------------------------------------------------
;;;
;;; 合并后的工具（`lisp-eval' / `lisp-load' / `lisp-source'）在审批请求里只剩执行名，
;;; op 在 execution 的 ARGUMENTS 里，而 harness 的 approval 请求只带名字（见
;;; native/tools/execution-pipeline.lisp 的 service-ask）。所以 gate 在回答 :ask 之前
;;; 把「这个 call-id 实际是哪个原工具」记在这里，回答者（它只有 request）再读回来：
;;; 免审名单、grant 选项和面板上的名字都必须认原工具，不能认合并名。

(defun %tool-op-argument (arguments)
  "The `op' string of a merged tool call; \"\" when it is absent."
  ; swallow-ok: 合并工具 op 解析失败时回落空 op，按工具名走正常审批
  (let ((op (ignore-errors
              (nth-value 0
                         (eikonal.harness.util.json:json-object-field arguments "op")))))
    (if (stringp op) op "")))

(defun %effective-live-tool (tool arguments)
  "The original live-write tool name a merged tool+op stands for.

Merged entries (`lisp-eval', `lisp-load', `lisp-source') carry the policy of the
tool they replace; anything else answers TOOL unchanged.  The second value is
the op string (\"\" when absent), for the approval panel.

Both the pre-execute gate (HARNESS-PLATFORM-QUERY) and the approval answerer
(HARNESS-INTERACTION) need this mapping; it lives here, before both, so neither
has to know the merged op tables."
  (let ((op (%tool-op-argument arguments)))
    (values
     (cond
       ((not (stringp tool)) tool)
       ((string= tool "lisp-eval")
        (if (string= op "batch") "eval-batch" "lisp-eval"))
       ((string= tool "lisp-load")
        (cond ((string= op "compile") "lisp-compile")
              ((string= op "compile-file") "lisp-compile-file")
              ((string= op "compile-load") "lisp-compile-load")
              ((string= op "load-file") "lisp-load-file")
              ((string= op "load-system") "lisp-load-system")
              (t tool)))
       ((string= tool "lisp-source")
        (cond ((string= op "replace-form") "lisp-source-replace-form")
              ((string= op "patch-form") "lisp-source-patch-form")
              ((string= op "repair-attempt") "lisp-source-repair-attempt")
              ((string= op "write-file") "lisp-source-write-file")
              ((string= op "session-reset") "lisp-session-reset")
              ((string= op "session-replay") "lisp-session-replay")
              (t tool)))
       (t tool))
     op)))

(defvar *merged-live-tool-policies* (make-hash-table :test #'equal)
  "call-id → (:tool NAME :effective NAME :op OP) for one approval in flight.

Keyed by call-id so concurrent approvals cannot see each other's op.  Only
merged calls that actually reach the panel are stored; a session grant or a
closed deployment gate never asks, so it never records.")

(defvar *merged-live-tool-policies-lock*
  (bt:make-lock "eikonal merged live tool policies"))

(defparameter *merged-live-tool-policies-limit* 256
  "Entries kept before the table is cleared; only a retried approval re-reads one.")

(defun %note-merged-live-tool-policy (call-id tool effective op)
  "Record that CALL-ID asks about TOOL's EFFECTIVE tool (OP).

No-op when the name did not change: an unmerged tool keeps its own name and the
answerer falls back to it.  Answers EFFECTIVE for convenience at the call site."
  (when (and call-id (not (equal tool effective)))
    (bt:with-lock-held (*merged-live-tool-policies-lock*)
      (when (>= (hash-table-count *merged-live-tool-policies*)
                *merged-live-tool-policies-limit*)
        (clrhash *merged-live-tool-policies*))
      (setf (gethash call-id *merged-live-tool-policies*)
            (list :tool tool :effective effective :op op))))
  effective)

(defun %merged-live-tool-policy (call-id)
  "The plist %NOTE-MERGED-LIVE-TOOL-POLICY stored for CALL-ID, or NIL."
  (and call-id
       (bt:with-lock-held (*merged-live-tool-policies-lock*)
         (gethash call-id *merged-live-tool-policies*))))

(defun grant-live-write (agent)
  "给 AGENT 记一个会话授权；AGENT 为 NIL 时什么都不做（没有可绑定的会话）。"
  (when agent
    (bt:with-lock-held (*live-write-grants-lock*)
      (setf (gethash agent *live-write-grants*) t)))
  agent)

(defun revoke-live-write (agent)
  "撤销 AGENT 的会话授权，返回它之前是否有授权。"
  (and agent
       (bt:with-lock-held (*live-write-grants-lock*)
         (prog1 (gethash agent *live-write-grants*)
           (remhash agent *live-write-grants*)))))

(defun revoke-all-live-writes ()
  "撤销所有会话授权（关闭窗口/显式全局撤销用）。"
  (bt:with-lock-held (*live-write-grants-lock*)
    (clrhash *live-write-grants*))
  t)

;;; ---------------------------------------------------------------------------
;;; 通用工具（安全表里 :ask 的工具）的会话授权
;;; ---------------------------------------------------------------------------
;;;
;;; `web_fetch' / `web_search' 这类工具不归 live 写族，但每次调用都从 harness
;;; 的 safety 表问一次。选中「本会话内允许」时按 (agent, 工具名) 记在这里；
;;; 下次同一对话调用同名工具，%SESSION-TOOL-GRANT-GATE 直接给 :allow，安全表
;;; 不再把它升级成 :ask。工具自身内部再发起的 escalation 审批由回答者那条
;;; 兜底检查放行（见 HARNESS-INTERACTION 的 ANSWER-APPROVAL-REQUEST）。
;;;
;;; 表仍按 agent 对象而不是会话 id：授权止于一条对话，续聊会建新 agent。

(defvar *session-tool-grants* (make-hash-table :test #'eq)
  "agent 对象 → 工具名 → T。通用工具的会话授权。")

(defvar *session-tool-grants-lock*
  (bt:make-lock "eikonal session tool grants")
  "审批 answerer 与工具 gate 在不同线程上读写这张表，用一把自己的锁。")

(defun session-tool-granted-p (agent tool)
  "AGENT 在本会话内是否已被允许使用 TOOL（按工具名）。"
  (and agent
       (stringp tool)
       (plusp (length tool))
       (bt:with-lock-held (*session-tool-grants-lock*)
         (let ((tools (gethash agent *session-tool-grants*)))
           (and tools (gethash tool tools))))))

(defun grant-session-tool (agent tool)
  "给 AGENT 记一个 TOOL 的会话授权；AGENT 或 TOOL 缺失时什么都不做。"
  (when (and agent (stringp tool) (plusp (length tool)))
    (bt:with-lock-held (*session-tool-grants-lock*)
      (let ((tools (or (gethash agent *session-tool-grants*)
                       (setf (gethash agent *session-tool-grants*)
                             (make-hash-table :test #'equal)))))
        (setf (gethash tool tools) t))))
  agent)

(defun revoke-session-tool-grants (agent)
  "撤销 AGENT 的全部通用工具会话授权，返回它之前是否有授权。"
  (and agent
       (bt:with-lock-held (*session-tool-grants-lock*)
         (prog1 (gethash agent *session-tool-grants*)
           (remhash agent *session-tool-grants*)))))

(defun revoke-all-session-tool-grants ()
  "撤销所有通用工具会话授权（关闭窗口/显式全局撤销用）。"
  (bt:with-lock-held (*session-tool-grants-lock*)
    (clrhash *session-tool-grants*))
  t)

(defun revoke-all-session-approvals ()
  "撤销所有会话级审批授权（live 写族 + 通用工具）。"
  (revoke-all-live-writes)
  (revoke-all-session-tool-grants)
  t)

(defun %session-tool-grant-gate (exec next)
  "tools/pre-execute listener: allow a tool the human already granted this session.

排在 capability-gate 之后：部署闸、自修改边界、动作空间与编辑器/live 写门先
说话；到这里还没被拦下的调用，如果本对话已选过「本会话内允许」，直接放行，
harness 的安全表就不会再把它升级成 :ask。返回 :allow 的来源显式写成
:session-grant，%SAFETY-DECISION 只重读 :source :default 的回退答案。"
  (let ((tool (eikonal.harness.api.values:execution-name exec))
        (agent (eikonal.harness.api.values:execution-agent exec)))
    (if (session-tool-granted-p agent tool)
        (list :kind :allow :source :session-grant)
        (funcall next))))
