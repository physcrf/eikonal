;;;; harness-live-grant.lisp --- 会话级 live 写授权（LV1 V0）
;;;;
;;;; 一次批准覆盖一个 agent（一条对话）的 live 写工具，直到会话关闭、显式撤销
;;;; 或进程重启。授权表只在这里；审批面板与 gate 都调这里的函数，harness 的
;;;; approval 词表（:allowed-once / :rejected / :cancelled）一个字不改。
;;;;
;;;; 为什么按 agent 而不是工作区或会话 id：一个工作目录一棵树，多个对话共享树，授权
;;;; 必须止于对话；gate 从 exec 里能直接拿到 agent，而反查 chat session 要走 backend。
;;;; 续聊会建新 agent，授权因此不会跨重启或续聊泄漏，重连后第一次写会再问。

(in-package #:eikonal.chat.harness)

(defparameter +live-write-tools+
  '("lisp-eval" "eval-batch" "lisp-compile" "lisp-load-system" "lisp-load-file"
    ;; SF1: a whole-form replacement is a runtime write.  It asks per call (it is
    ;; not in AUTO-ALLOWED-LIVE-EVAL-TOOL-P): editing source should stay explicit.
    "lisp-source-replace-form"
    ;; SP1: replay executes transcript forms; it is an action, not a preview.
    "lisp-session-replay")
  "会话授权覆盖的工具名。

`editor-call-command`（尤其 `revert-buffer`）不在其中：它会丢未保存改动，保持逐次问。")

(defparameter +live-grant-label+ "本会话内允许"
  "审批面板的第三个选项；只有 live 写工具的请求才出现。")

(defparameter *auto-allow-live-eval-p* t
  "When true, LISP-EVAL / EVAL-BATCH / LISP-LOAD-SYSTEM / LISP-LOAD-FILE need no
approval prompt.

The user asked for eval to run without repeated prompts (2026-11-24), for
`lisp-load-system` to be allowed in every workspace (2026-11-26), and for
`lisp-load-file` to be allowed in every workspace without approval (2026-11-26).
`lisp-compile` still asks: it is usually the deliberate next step and can compile
arbitrary files.  `lisp-load-file` is narrower: definition-only `.lisp` inside the
eikonal checkout.  Bind this to NIL to restore the old per-session approval panel
for all of them.")

(defun auto-allowed-live-eval-tool-p (name)
  "NAME 是自动放行的 live 工具吗？"
  (and *auto-allow-live-eval-p*
       (stringp name)
       (member name '("lisp-eval" "eval-batch" "lisp-load-system" "lisp-load-file")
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
  (let* ((package (find-package "EIKONAL.EDITOR.BASE"))
         (symbol (and package (find-symbol "PLATFORM-LISP-WRITE-ENABLED-P" package))))
    (if (and symbol (fboundp symbol))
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
  (if (live-write-granted-p (eikonal.harness.native.tools:execution-agent exec))
      :session
      :ask))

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
