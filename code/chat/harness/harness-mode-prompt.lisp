;;; HARNESS-MODE-PROMPT --- eikonal 自己的标准模式 prompt 段。
;;;
;;; 标准档的 agent face 仍是 DSH 的行：系统身份是「powered by DeepSeek Harness」，
;;; 工具路由是 DSH 的文件/子进程口径，eikonal 只在外面叠 persona。结果模型每回合要
;;; 仲裁两套权威。这里把 eikonal 的四件事注册进**每个 agent 自己的作用域**，
;;; 用同名 section 遮蔽全局身份，并把路由/验收/自托管写成短段：
;;;
;;;   harness:identity     eikonal 第一人称身份（遮蔽 native system-prompt 的全局段）
;;;   eikonal:routing      一类问题一个 owner，不重新发现工具面
;;;   eikonal:evidence     什么算修好：父红/头绿、真窗证据、两次不中停手
;;;   eikonal:self-hosting 活 image 的热载/重启边界
;;;
;;; 为什么按 agent 作用域、而不是树根：system-prompt 允许 nearer scope 遮蔽同名
;;; section，但同一层重复注册会报 `already registered'。全局身份已经在树根，
;;; 只在 agent 作用域再挂一段才能替换它；persona 用的是同一套机制（见
;;; HARNESS-PERSONA）。子代理带着自己的 persona section 进来时，同名注册失败就跳过，
;;; 不抢它的身份。
;;;
;;; 这些段只写判据，不抄 AGENTS.md 的细节：细节仍由 agent-instructions 装进上下文，
;;; 这里重复一遍会让 prompt 变长、两处漂移。
(cl:in-package #:eikonal.chat.harness)

(defparameter +mode-identity-section+ "harness:identity"
  "全局身份段的名字；eikonal 用同名 section 在 agent 作用域遮蔽它。")

(defparameter +mode-routing-section+ "eikonal:routing")
(defparameter +mode-evidence-section+ "eikonal:evidence")
(defparameter +mode-self-hosting-section+ "eikonal:self-hosting")

(defparameter +mode-identity-text+
  "You are Eikonal's agent, working inside the Eikonal editor.

Eikonal is a Common Lisp editor: the document is the source of truth, the GUI is a
projection. You are running inside the editor's own image, not in a separate
repository process."
  "替换 `harness:identity' 的第一人称身份。模型目录仍会写入 {{model}}，但身份不再
说「DeepSeek Harness」。")

(defparameter +mode-routing-text+
  "Route by question type; do not rediscover the tool surface.
- Static facts (where a definition lives, what the source/doc/table says, how many
  names a list has): read/grep/glob first.
- Runtime state (registered or visible tools, current values, class/instance state,
  buffer/document contents, behaviour): lisp-inspect, then lisp-eval.
- Source edits: lisp-source {op:\"replace-form\", save:true, load:true} for one
  top-level form; lisp-load for a whole file or system.
- GUI state: editor {op:\"state\"} and {op:\"records\"} before judging; reproduce
  input with editor-act {op:\"input\"}; take a screenshot with
  editor-act {op:\"snapshot\"}.
- Verification: run-test {mode:\"image\"} for the pure layers; run-probe for
  offscreen probes; editor {op:\"finish\"} / {op:\"verify\"} for UI claims.
- bash is for git, process control, and cold/structural builds. Do not start a
  fresh SBCL to probe a definition that is already loaded.
One operation, one owner: do not re-read a range you already read, and do not use
lisp-eval to find a symbol that grep can answer.
Instrumentation is not a second project:
- The session workspace is the checkout under test. The live image, run-probe,
  run-test and bash are already pointed at it. Do not inspect `_eikonal-fasl`,
  the source registry, or bootstrap internals; if a path outside the workspace
  appears, report it and continue.
- Never create or edit a scratch file, including under /tmp, and never use bash
  to run an ad-hoc Lisp file. Do not use python/sed heredocs to rewrite Lisp. Use
  lisp-eval for runtime state, run-test for pure layers, or read the exact source;
  a one-off is one lisp-eval form, not a file.
- run-probe is only for the acceptance probe and the parent/cold check. Do not
  run scratch diagnostics through it.
- After an edit, run the acceptance probe once. Do not re-run cold builds you have
  already run in this turn.
- If the report cannot be reproduced after 40 tool calls, write a one-line
  checkpoint and switch owner (instrumentation, an offscreen probe, a live
  reading); do not stop or end the turn. A red acceptance probe that still
  reproduces the report is NOT a failure to reproduce: a failed fix is one
  excluded cause, so test the next one until the probe goes green or the work
  is genuinely blocked."
  "工具路由：每类问题一个 owner；诊断脚本最多试一次，失败就换活 image。")

(defparameter +mode-evidence-text+
  "Before you say a bug is fixed:
- Reproduce the reported state first (cold start if the user restarted); a
  hot-loaded image is not that state.
- The probe must fail on the old code (parent commit or OLD_* path) and pass on the
  new code. A probe green on both is an invariant, not a fix.
- UI/repaint claims need a live-window screenshot and a real key/input run; an
  offscreen probe alone is L1, not fixed.
- Two hypotheses that cannot reproduce the report: stop patching and instrument the
  last writer, then keep going; instrumenting is work, not an exit.
- Put the evidence (parent red / HEAD green / screenshot) in the bug ledger or the
  finish payload; editor finish refuses missing or stale evidence."
  "完成定义：什么算修好、什么只是探针绿。")

(defparameter +mode-self-hosting-text+
  "You are editing the running image.
- A loaded definition is unverified until a green run-test; keep the revert path
  (revert-last-turn :reload t) and say what is verified.
- Do not hot-load code the running agent depends on (code/chat/harness/, the
  standard tree, the editor bridge) while a turn is running; use a child image or
  restart and resume the session.
- Structural changes (macros, packages, .asd, class/slot layout) require a restart;
  lisp-source returns :restart-required for them.
- Checkpoint before a risky load; after a restart, replay only what the recipe says."
  "自托管：热载/重启边界。")

(defparameter +mode-document-identity-text+
  "You are Eikonal's document assistant, working inside the user's current page.
The document is the source of truth and the GUI is its projection; edit the page,
not a shell copy of it."
  "EM2 产品文档档的第一人称身份。")

(defparameter +mode-document-routing-text+
  "Work on the user's current page.
- Read the page/selection: editor {op:\"state\"} / {op:\"read-file\"}; read_image for
  an image the user points at.
- Edit the page through editor-act {op:\"edit\"}: one transaction per change, pass the
  revision the page reports, and keep the old text so the edit is undoable.
- Save with editor-act {op:\"call-command\"} (save) and undo with editor-act {op:\"undo\"}.
- Formulas use $...$ / $$...$$ and must render in the document. To insert a real
  formula/object node, use editor-act {op:\'call-command\', name:\'page-set-node\',
  argument:\'+N (math-formula (seq #\\E #\\= #\\m (sup #\\c 2)) :style :display :version 1)\'};
  editor {op:\'document\'} lists the node indices and N is the insert-before slot.
- Do not use shell commands, git, filesystem writes, or the live Lisp image for a
  document edit; if a request truly needs one, say so and ask."
  "文档档路由：编辑只能走 document transaction。")

(defparameter +mode-document-evidence-text+
  "Before you say the document change is done:
- The page/buffer text really changed and reports a new revision.
- The change is one undo step and the previous text is recoverable.
- Save it if the user asked to save; report an unsaved page as unsaved.
- A formula/object must render, not just parse.
- Do not claim a parent-red/HEAD-green probe for a prose edit; that protocol belongs
  to the self-development mode."
  "文档档完成定义。")

(defparameter +mode-document-self-hosting-text+
  "You are editing a document, not the editor's source. Do not load Lisp, restart the
image, or touch the checkout; if the user asks for editor development, tell them to
switch to the development mode."
  "文档档不碰自托管。")

(defparameter +mode-repair-routing-preamble+
  "Repair mode: fix one reported bug. Do not refactor unrelated code or add a new
abstraction unless the last writer requires it; keep the hypothesis table in
documentation/tasks/bugs/<date>-<slug>.md current. Before the first source edit,
take one live reading (lisp-inspect source-outline/state or editor state/records)
so the edit is aimed at what this image actually loaded; bash is for git, make,
sbcl probes/builds and process control, not cat/sed/grep/ls."
  "REPAIR 模式加在 routing 前的限制。")

(defparameter +mode-repair-evidence-preamble+
  "Repair mode: reproduce, patch one cause, verify it, then close it or test the
next cause. If two attempts cannot reproduce the report, stop patching and
instrument the last writer instead of a third guess; instrumenting is work, not an
exit. A failed fix is not a failure to reproduce: while the probe still fails
exactly as reported, exclude that cause and test the next one."
  "REPAIR 模式加在 evidence 前的停手规则。")

(defvar *agent-mode-sections* (make-hash-table :test #'eq)
  "agent → 它作用域里 mode prompt 段的 disposer 列表（防重复注册）。

作用域销毁时这些 section 跟着走；这里只防同一 agent 被重复注册。")

(defvar *agent-mode-lock* (bt:make-lock "eikonal agent mode prompt")
  "护 *AGENT-MODE-SECTIONS*：agent 创建（回合线程）与状态栏装配都可能读。")

(defun mode-prompt-texts (action-space)
  "本模式的四段文本；:REPAIR 在 routing/evidence 前各加一句限制，:DOCUMENT 整组换掉。"
  (cond
    ((eq action-space :document)
     (list +mode-document-identity-text+
           +mode-document-routing-text+
           +mode-document-evidence-text+
           +mode-document-self-hosting-text+))
    (t
     (let ((repair (eq action-space :repair)))
       (list +mode-identity-text+
             (if repair
                 (concatenate 'string +mode-repair-routing-preamble+
                              (string #\Newline) (string #\Newline)
                              +mode-routing-text+)
                 +mode-routing-text+)
             (if repair
                 (concatenate 'string +mode-repair-evidence-preamble+
                              (string #\Newline) (string #\Newline)
                              +mode-evidence-text+)
                 +mode-evidence-text+)
             +mode-self-hosting-text+)))))

(defun ensure-agent-mode-sections (agent action-space)
  "给 AGENT 的作用域挂上四段 mode prompt；返回已挂上的 disposer 列表。

同名 section 已经在该作用域里（子代理自己的身份）就跳过，不抢。
"
  (or (gethash agent *agent-mode-sections*)
      (bt:with-lock-held (*agent-mode-lock*)
        (or (gethash agent *agent-mode-sections*)
            (let* ((ctx (eikonal.harness.api.values:agent-ctx agent))
                   (prompts (and ctx
                                 (eikonal.harness.api.values:context-get
                                  ctx
                                  eikonal.harness.api.values:+system-prompt-service-name+
                                  :strict nil)))
                   (texts (mode-prompt-texts action-space))
                   (disposers '()))
              (when prompts
                (let ((specs (append
                              (list (list +mode-identity-section+
                                         (eikonal.harness.api.values:system-prompt-get-section-order
                                          prompts :harness-identity)
                                         (first texts))
                                   (list +mode-routing-section+ 100 (second texts)))
                              (unless (and (eq action-space :repair)
                                           (repair-lean-prompt-p))
                                (list (list +mode-evidence-section+ 200 (third texts))
                                      (list +mode-self-hosting-section+ 300 (fourth texts)))))))
                  (dolist (spec specs)
                    (destructuring-bind (name order text) spec
                    (handler-case
                        (push (eikonal.harness.api.values:system-prompt-section
                               prompts ctx
                               (list :name name :order order :text text))
                              disposers)
                        (error (condition)
                          (unless (search "already registered" (princ-to-string condition))
                            (error condition))))))
                  (setf (gethash agent *agent-mode-sections*) (nreverse disposers))))
              (gethash agent *agent-mode-sections*))))))

(defun repair-lean-prompt-p ()
  "EM3 experiment: :repair installs only identity+routing (no evidence/self-hosting)."
  (let ((value (uiop:getenv "EIKONAL_REPAIR_LEAN_PROMPT")))
    (and value
         (plusp (length value))
         (not (member (string-downcase value) '("0" "no" "false" "off") :test #'string=)))))

(defun install-mode-prompt-shadow (ctx action-space)
  "在树根 CTX 上挂 `agent/created` 监听：每个 agent 建出来就装 mode prompt 段。

返回监听 disposer；装树失败时由调用方拆掉。
"
  (eikonal.harness.api:on-event
   ctx 'agent/created
   (lambda (payload)
     (let ((agent (getf payload :agent)))
       (when agent
         (ensure-agent-mode-sections agent action-space))))
   :prepend t))
