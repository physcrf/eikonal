;;; 自 HARNESS.LISP 拆出：eikonal 界面上下文与模型显示名。
;;; 文件头、档位与装树入口见 HARNESS-BACKEND.LISP。
(cl:in-package #:eikonal.chat.harness)

;;; ---------------------------------------------------------------------------
;;; eikonal 的界面上下文（对应 dsh web 的 `app:web-surface'，但说编辑器）
;;; ---------------------------------------------------------------------------
;;;
;;; dsh web 在 system prompt 里挂一段 `app:web-surface'，告诉模型它在一个网页 GUI 里、
;;; 规范 URL 是什么、`this page' 指什么。eikonal 没有 web，也不该假装有；这里挂的是
;;; 同一位置的 `app:eikonal-surface'：说清楚它在 Eikonal 编辑器里、当前缓冲区/未保存
;;; 状态、以及 editor_* 工具能看见盘上看不到的东西。文本是**动态**的：每次装 prompt
;;; 时按该回合的 agent → session → 编辑器桥取当前缓冲区。

(defparameter +eikonal-surface-intro+
  "You are interacting with the user through the Eikonal editor, a CLIM desktop
text editor. When the user says \"this page\", \"this buffer\", or \"this file\"
without naming another target, they mean the editor's current buffer. There is no
browser, DOM, route, or screenshot context: you cannot see the screen unless the
user pasted it or you read it through a tool. Do not claim to have looked at
anything you have not actually read.

Eikonal is in its development stage: the user is actively developing the editor
itself in this checkout, so rough edges, missing features, and regressions are
expected. Treat the behavior the user reports as work in progress, not as a
finished product's contract."
  "eikonal 界面上下文的第一段（英文，与 persona 同一语言）。

第二段写「开发阶段」：这段文本**每一回合都随 system prompt 装配**（不是只挂在某个
模式上），所以模型每次都看得到，不会把开发中的毛边当成成品的行为约定。")

(defparameter +finishing-checklist+
  '("Finishing: commit or revert the WIP; run make test/test-fast; restart to load source."
    "Before you say fixed: reproduce the reported state (cold start if the user restarted), make the probe fail on the parent commit, and keep a live-window screenshot path. Call editor-finish with those fields; an offscreen probe alone is unverified - say so."
    "After two hypotheses that cannot reproduce the reported state, stop patching and instrument the last writer.")
  "Per-turn closing checklist (2026-12-11).

The input-box corner bug took eight commits because each round was green in an offscreen
state the user never saw. These three lines are the turn-level reminder; the full protocol
is in AGENTS.md (修复环路) and documentation/debugging.md §4.1. Keep them short: the model
reads this every turn, so no paragraphs and no restating the whole loop.")

(defun %eikonal-worktree-status-text ()
  "The worktree, HEAD, lock and finishing-checklist lines for the turn prompt.

The agent's finishing step is where this session kept slipping: edits stayed
uncommitted while the window ran a hot-loaded image.  Put the dirty state and
the lock holder in front of the model every turn."
  (handler-case
      (let* ((dir (uiop:getcwd))
             (status (uiop:run-program
                      (list "git" "-C" (namestring dir) "status" "--porcelain")
                      :output :lines :ignore-error-status t))
             (head (uiop:run-program
                    (list "git" "-C" (namestring dir) "log" "-1" "--format=%h %s")
                    :output '(:string :stripped t) :ignore-error-status t))
             (lock (uiop:run-program
                    (list "bash"
                          (namestring (merge-pathnames "dev/agent-lock.sh" dir))
                          "status")
                    :directory dir
                    :output '(:string :stripped t) :ignore-error-status t)))
        (with-output-to-string (out)
          (if status
              (format out "Worktree: ~d uncommitted (~{~a~^, ~}) at ~a. Not done until committed or reverted.~%"
                      (length status)
                      (loop for line in status
                            for i from 0
                            while (< i 6)
                            collect (string-trim " " (subseq line 2)))
                      head)
              (format out "Worktree: clean at ~a.~%" head))
          (when (and lock (plusp (length lock)))
            (format out "Agent lock: ~a~%"
                    (first (uiop:split-string lock :separator '(#\Newline)))))
          (dolist (line +finishing-checklist+)
            (format out "~a~%" line))))
    (error () nil)))

(defun eikonal-surface-text (context)
  "拼出这一回合的 eikonal 界面上下文。

CONTEXT 是 system prompt 的装配 plist（`:AGENT' / `:SCOPE' / …）。没有 agent 或没有
编辑器桥（headless 审计、只加载后端不开窗）时只给静态那段，不编造缓冲区。"
  (let* ((agent (getf context :agent))
         (session (and agent
                       (ignore-errors
                         (eikonal.harness.api.values:agent-session agent))))
         ;; 只取 EDITOR-BUFFERS 的描述（名字/路径/改没改/是不是当前），不取整段正文：
         ;; 当前缓冲区可能很大，PROMPT 装配在后台线程上跑，没必要为了一个名字把正文
         ;; 再算一遍（EDITOR-CURRENT-BUFFER 会做 BUFFER-AI-TEXT）。
         (buffers (ignore-errors (chat:editor-buffers session)))
         (page (handler-case (chat:editor-current-page session)
                   (error (condition)
                     (declare (ignore condition))
                     nil)))
         (current (find-if (lambda (buffer) (getf buffer :current)) buffers)))
    (with-output-to-string (out)
      (write-string +eikonal-surface-intro+ out)
      (write-char #\Newline out)
      (cond
        ;; tree 页面（`.md` / `.eikon`）不是缓冲区，EDITOR-BUFFERS 看不见它；
        ;; 只报缓冲区会让模型以为「没有当前页」，却又用 EDITOR-EDIT 改到它。
        ((and page (eq (getf page :kind) :document))
         (format out "The current page is ~a~@[ (~a)~]~:[~;, and it has unsaved edits~] — a ~
document page, not a buffer.~
~%The user's current page text is attached to their message when it differs from disk. ~
Use editor {op:\"document\"} to read it and editor-act {op:\"edit\"} (no buffer) to edit ~
it through the editor's undo; EDITOR-BUFFERS lists buffers only (~d open). The fs ~
tools read and write disk, so they do not see unsaved edits.~%"
                 (or (getf page :name) "(unnamed)")
                 (getf page :path)
                 (getf page :modified)
                 (length buffers)))
        (current
         (format out "The current buffer is ~a~@[ (~a)~]~:[~;, and it has unsaved edits~]. ~
There ~a ~d buffer~:p open in the editor.~
~%The user's current page text is attached to their message when it differs from disk; ~
use editor-buffers/editor-read for other open buffers (including unsaved edits), and ~
editor-edit to apply text edits through the editor's undo. The fs tools read and ~
write disk, so they do not see unsaved edits.~%"
                 (or (getf current :name) "(unnamed)")
                 (getf current :path)
                 (getf current :modified)
                 (if (= (length buffers) 1) "is" "are")
                 (length buffers)))
        (buffers
         (format out "There ~a ~d buffer~:p open in the editor, but none is current. ~
Use editor-buffers to list them and editor-read to read one, including unsaved edits. ~
The fs tools read and write disk, so they do not see unsaved edits.~%"
                 (if (= (length buffers) 1) "is" "are")
                 (length buffers)))
        (t
         (format out "~a"
                 (if (chat:editor-bridge-active-p)
                     (concatenate
                      'string
                      "An editor bridge is attached, but no editable buffers are open yet. ~
Use editor-buffers after opening one; the fs tools only see disk.~%")
                     (concatenate
                      'string
                      "No editor bridge is attached in this session, so no live buffer or ~
unsaved edit is visible; only the filesystem tools are available.~%")))))
      ;; 2026-12-11: the live UI facts the model needs before judging behavior.
      (when (chat:editor-bridge-active-p)
        (handler-case
            (let* ((package (find-package "EIKONAL.EDITOR.PLATFORM"))
                   (symbol (and package (find-symbol "PLATFORM-UI-SUMMARY-TEXT" package))))
              (when (and symbol (fboundp symbol))
                (write-string
                 (funcall symbol
                          (chat:editor-query :ui-state
                                             (list :records t :trace 3)
                                             session))
                 out)))
          (error () nil))
        (format out "To judge a UI/interaction problem, call editor {op:\"state\"} and {op:\"records\"} first; ~
reproduce input with editor-act {op:\"input\"} (real SDL keys) and quote its before/after. ~
A report that only appears after restart must be reproduced after a restart; a hot-loaded ~
image is not that state.~%")
        (let ((worktree (handler-case (%eikonal-worktree-status-text)
                          (error () nil))))
          (when worktree (write-string worktree out)))))))

(defun register-eikonal-surface (ctx)
  "在树 CTX 上挂 `app:eikonal-surface'，返回它的 disposer；没有 system-prompt 服务就给 NIL。

位置用 harness 给 surface 留的那一格（`:WEB-SURFACE'，10000 之后、persona suffix 之前），
名字仍是 eikonal 自己的。"
  (let ((prompts (eikonal.harness.api.values:context-get
                  ctx eikonal.harness.api.values:+system-prompt-service-name+)))
    (unless prompts
      (return-from register-eikonal-surface nil))
    (eikonal.harness.api.values:system-prompt-section
     prompts ctx
     (list :name "app:eikonal-surface"
           :order (or (eikonal.harness.api.values:system-prompt-get-section-order
                       prompts :web-surface)
                      10100)
           :text #'eikonal-surface-text))))

;;; ---------------------------------------------------------------------------
;;; 模型的可读名字（界面画在对话面板顶上）
;;; ---------------------------------------------------------------------------
;;;
;;; 驱动配置里的 `:MODEL` 是**目录里的 id**（默认 deepseek-flash），而给人看的是目录里
;;; 那个 `:NAME`（DeepSeek-V41-Flash）。目录就是 llm-deepseek 那份 `+DEFAULT-MODELS+`。

(defun harness.model.display-name (id)
  "模型目录里 ID 对应的可读名字（`:NAME`）；目录里没有这个 id 就原样给 ID。

部署可以换掉那份目录，所以查不到不算错 —— 名字退化成 id，界面照样显示得出来。
脚本化那条路（审计把 `:MODEL` 覆盖成 \"scripted\"）走的就是这一支。"
  (let ((entry (find id eikonal.harness.api.values:+default-models+
                     :key #'eikonal.harness.api.values:catalog-model-id
                     :test #'string=)))
    (or (and entry (eikonal.harness.api.values:catalog-model-name entry)) id)))

(defmethod chat:chat-backend-reasoning-effort ((backend harness.chat.backend))
  "这个后端用的思考强度。

eikonal 建 agent 时只传 provider/model（见 CREATE-AGENT），没显式传 effort，所以 harness 模型
目录的默认档是 `high`；配置覆盖里若写了 `:REASONING-EFFORT` 就按它。"
  (or (getf (harness.chat.backend.config-overrides backend) :reasoning-effort)
      "high"))

(defmethod chat:chat-backend-model ((backend harness.chat.backend))
  "这个后端用的模型的可读名字。

模型来自**解好的驱动配置**（见 DSH-DRIVER-CONFIG）：解一遍配置不装树 —— RESOLVE-CONFIG
只是拼一个 plist、读几个环境变量，不起任何服务，所以在画面板的时候问它也是安全的。第一次
问过之后记住：配置在同一个后端上不会变。"
  (or (harness.chat.backend.model-name backend)
      (setf (harness.chat.backend.model-name backend)
            (harness.model.display-name
             (getf (harness.driver.config
                    (harness.chat.backend.profile backend)
                    (list :config-overrides (harness.chat.backend.config-overrides backend)))
                   :model)))))

