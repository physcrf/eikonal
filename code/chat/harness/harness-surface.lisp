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
    "Keep temporary test/probe artifacts (screenshots, logs, temporary state) under /tmp (e.g. /tmp/eikonal/); never write them into ~/.eikonal.d/ (user state)."
    "After two hypotheses that cannot reproduce the reported state, stop patching and instrument the last writer, then keep going.")
  "Per-turn closing checklist (2026-12-11).

The input-box corner bug took eight commits because each round was green in an offscreen
state the user never saw. These three lines are the turn-level reminder; the full protocol
is in documentation/debugging.md §4.1. Keep them short: the model
reads this every turn, so no paragraphs and no restating the whole loop.")

;;; --- turn-prompt facts: no worktree script is ever executed ---------------
;;;
;;; 2026-12-11 (SD1): the prompt used to get the lock by running
;;; `bash dev/agent-lock.sh status' in the agent's worktree.  An agent with
;;; `lisp-eval' could rewrite that script and have it run at the *start* of the
;;; next turn, before any approval, with the output hidden from the model.
;;; The lock is a tiny lease file, so read it directly; the script's blob hash is
;;; pinned below only so a change shows up as a fact (`script changed (not run)').

(defparameter +agent-lock-script-blob+
  "ac1f431f852fb1c6541e795b93084c01429c9b73"
  "Git blob hash of `dev/agent-lock.sh' when this file was last reviewed.

The turn prompt never executes the script.  It compares this hash only to make a
worktree edit visible; a mismatch prints `Agent lock: script changed (not run)'.
Recompute with `git hash-object dev/agent-lock.sh' after a deliberate edit.")

(defparameter +agent-lock-default-ttl+ 1800
  "Default lease length in seconds; `AGENT_LOCK_TTL' overrides it like the script did.")

(defparameter +unix-to-universal-time-offset+ 2208988800
  "Seconds between the Unix epoch (what the lease writes) and 1900-01-01.

The lease stores `date +%s' so the arithmetic has to move it to the epoch
`get-universal-time' counts from; mixing the two once reported a lease as
2.2 billion seconds old.")

(defvar *last-turn-head* nil
  "Short HEAD seen when the previous turn prompt was assembled.

Comparing it with the current HEAD makes `another session moved the branch'
visible instead of reporting a suspiciously clean worktree.  It is prompt state,
not a source of truth: a cold start simply has no previous value.")

(defun %agent-lock-status (dir)
  "Read `.git/agent-worktree.lock/owner' under DIR.

Returns (VALUES TEXT STATE), STATE being :FREE, :HELD, :STALE or :UNREADABLE.
The lease is four lines -- session, pid, epoch, note -- written by the script,
but reading it does not run anything from the worktree."
  (let* ((lock-dir (merge-pathnames ".git/agent-worktree.lock/" dir))
         (owner (merge-pathnames "owner" lock-dir)))
    (cond
      ((not (probe-file lock-dir))
       (values "Agent lock: free." :free))
      ((not (probe-file owner))
       (values "Agent lock: unreadable (owner file missing)." :unreadable))
      (t
       (let ((lines (handler-case (uiop:read-file-lines owner)
                      (error () nil))))
         (if (null lines)
             (values "Agent lock: unreadable (owner file unreadable)." :unreadable)
             (let* ((session (or (first lines) "unknown"))
                    (pid (or (second lines) "?"))
                    (epoch (parse-integer (or (third lines) "") :junk-allowed t))
                    (note (or (fourth lines) ""))
                    (now (get-universal-time))
                    (age (and epoch (- now (+ epoch +unix-to-universal-time-offset+))))
                    (ttl (or (parse-integer (or (uiop:getenv "AGENT_LOCK_TTL") "")
                                            :junk-allowed t)
                             +agent-lock-default-ttl+))
                    (stale (and age (>= age ttl))))
               (if stale
                   (values (format nil "Agent lock: stale session=~a pid=~a age=~ds note=~a (past the ~ds lease)"
                                   session pid age note ttl)
                           :stale)
                   (values (format nil "Agent lock: held by ~a (pid ~a, ~ds old, ~d min left)~@[ note: ~a~]"
                                   session pid age
                                   (max 0 (ceiling (- ttl age) 60))
                                   (and (plusp (length note)) note))
                           :held)))))))))

(defun %agent-lock-script-status (root)
  "A one-line warning if `dev/agent-lock.sh' differs from the pinned blob, else NIL.

`git hash-object' is a single read-only git command; it never evaluates the
file.  A missing script or a non-repository cwd is not an error worth a line."
  (let ((hash (handler-case
                  (or (uiop:run-program
                       (list "git" "-C" (namestring root)
                             "hash-object" "dev/agent-lock.sh")
                       :output '(:string :stripped t) :ignore-error-status t)
                      "")
                (error () ""))))
    (cond ((zerop (length hash)) nil)
          ((string= hash +agent-lock-script-blob+) nil)
          (t "Agent lock: script changed (not run)"))))

(defun %pin-repo (root name)
  "The checkout (pathname) for pin NAME; siblings live next to ROOT."
  (if (string= name "eikonal")
      root
      (merge-pathnames (format nil "../~a/" name) root)))

(defun %pin-ahead (root name pin)
  "Commits between PIN and the checkout's HEAD, or NIL if it cannot be resolved."
  (when (and pin (plusp (length pin)))
    (handler-case
        (let ((out (uiop:run-program
                    (list "git" "-C" (namestring (%pin-repo root name))
                          "rev-list" "--count" (format nil "~a..HEAD" pin))
                    :output '(:string :stripped t) :ignore-error-status t)))
          (and out (plusp (length out)) (every #'digit-char-p out)
               (parse-integer out)))
      (error () nil))))

(defun %pins-status (root)
  "`Pins: eikonal +N, clim +N, harness +N' read from dev/deps.sexp, or NIL.

The file is a plain sexp, so it is read with the Lisp reader rather than parsed
by hand; each delta is one read-only `git rev-list --count' per checkout."
  (handler-case
      (let* ((sexp (uiop:read-file-form (merge-pathnames "dev/deps.sexp" root)))
             (checkouts (getf sexp :checkouts)))
        (when checkouts
          (format nil "Pins: ~{~a~^, ~}."
                  (loop for entry in checkouts
                        for name = (getf entry :name)
                        for pin = (getf entry :commit)
                        for ahead = (%pin-ahead root name pin)
                        collect (format nil "~a ~a"
                                        (if (string= name "eikonal")
                                            name
                                            (subseq name (min (length name) 8)))
                                        (if ahead (format nil "+~d" ahead) "unknown"))))))
    (error () nil)))

(defun %worktree-root (dir)
  "The git worktree to report on, given the process cwd DIR.

The editor normally starts in the workspace root (the parent of this checkout),
which is not itself a repository.  Prefer the enclosing worktree; when there is
none, fall back to a sibling `eikonal/' that carries dev/deps.sexp."
  (or (handler-case
          (let ((out (uiop:run-program
                      (list "git" "-C" (namestring dir) "rev-parse" "--show-toplevel")
                      :output '(:string :stripped t) :ignore-error-status t)))
            (and out (plusp (length out))
                 (pathname (concatenate 'string out "/"))))
        (error () nil))
      (let ((candidate (merge-pathnames "eikonal/" dir)))
        (and (probe-file (merge-pathnames "dev/deps.sexp" candidate)) candidate))
      dir))

(defun %eikonal-worktree-status-text ()
  "The worktree, HEAD, lock, pins and finishing-checklist lines for the turn prompt.

The agent's finishing step is where this session kept slipping: edits stayed
uncommitted while the window ran a hot-loaded image.  Put the dirty state and
the lock holder in front of the model every turn.

Nothing here runs a file from the worktree.  The lock is read, HEAD/pins come
from single `git' commands, and the checklist is static text; that is the SD1
boundary.  The prompt is assembled once per turn, so the full `git status' is
also paid once."
  (handler-case
      (let* ((dir (%worktree-root (uiop:getcwd)))
             (status (uiop:run-program
                      (list "git" "-C" (namestring dir) "status" "--porcelain" "-uno")
                      :output :lines :ignore-error-status t))
             (head-line (uiop:run-program
                         (list "git" "-C" (namestring dir) "log" "-1" "--format=%h %s")
                         :output '(:string :stripped t) :ignore-error-status t))
             (head (and head-line (plusp (length head-line))
                        (subseq head-line 0 (or (position #\Space head-line)
                                                (length head-line)))))
             (previous *last-turn-head*)
             (moved (and previous head (not (string= previous head)))))
        (setf *last-turn-head* head)
        (multiple-value-bind (lock-text lock-state) (%agent-lock-status dir)
          (with-output-to-string (out)
            (if status
                (format out "Worktree: ~d uncommitted (~{~a~^, ~}) at ~a.~@[ [dirty + lock free]~] Not done until committed or reverted.~%"
                        (length status)
                        (loop for line in status
                              for i from 0
                              while (< i 6)
                              collect (string-trim " " (subseq line (min 2 (length line)))))
                        (or head-line "unknown")
                        (and (plusp (length status)) (eq lock-state :free)))
                (format out "Worktree: clean at ~a.~%" (or head-line "unknown")))
            (when moved
              (format out "HEAD moved: ~a -> ~a (another session?)~%" previous head))
            (format out "~a~%" lock-text)
            (let ((script (%agent-lock-script-status dir))
                  (pins (%pins-status dir)))
              (when script (format out "~a~%" script))
              (when pins (format out "~a~%" pins)))
            (dolist (line +finishing-checklist+)
              (format out "~a~%" line)))))
    (error () nil)))

(defun eikonal-surface-text (context)
  "拼出这一回合的 eikonal 界面上下文。

CONTEXT 是 system prompt 的装配 plist（`:AGENT' / `:SCOPE' / …）。没有 agent 或没有
编辑器桥（headless 审计、只加载后端不开窗）时只给静态那段，不编造缓冲区。"
  (let* ((agent (getf context :agent))
         (session (and agent
                       ; swallow-ok: eikonal surface 上下文提供者失败时回落为缺省
                       (ignore-errors
                         (eikonal.harness.api.values:agent-session agent))))
         ;; 只取 EDITOR-BUFFERS 的描述（名字/路径/改没改/是不是当前），不取整段正文：
         ;; 当前缓冲区可能很大，PROMPT 装配在后台线程上跑，没必要为了一个名字把正文
         ;; 再算一遍（EDITOR-CURRENT-BUFFER 会做 BUFFER-AI-TEXT）。
         ; swallow-ok: eikonal surface 上下文提供者失败时回落为缺省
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
  "在树 CTX 上挂 `app:eikonal-surface' 与 `eikonal:runtime-snapshot'，返回合起来的 disposer。

位置用 harness 给 surface 留的那一格（`:WEB-SURFACE'，10000 之后、persona suffix 之前），
名字仍是 eikonal 自己的。EM3 S1 的运行时快照紧跟在界面段后面：两段都是每回合的运行时
事实，但界面段每步都装配，快照按 (agent, turn) 只取一次（见 HARNESS-RUNTIME-SNAPSHOT）。"
  (let ((prompts (eikonal.harness.api.values:context-get
                  ctx eikonal.harness.api.values:+system-prompt-service-name+)))
    (unless prompts
      (return-from register-eikonal-surface nil))
    (let ((surface
            (eikonal.harness.api.values:system-prompt-section
             prompts ctx
             (list :name "app:eikonal-surface"
                   :order (or (eikonal.harness.api.values:system-prompt-get-section-order
                               prompts :web-surface)
                              10100)
                   :text #'eikonal-surface-text)))
          (snapshot
            (eikonal.harness.api.values:system-prompt-section
             prompts ctx
             (list :name +runtime-snapshot-section+
                   :order 10150
                   :text #'runtime-snapshot-text
                   :interpolate nil)))
          (document
            (eikonal.harness.api.values:system-prompt-section
             prompts ctx
             (list :name +document-context-section+
                   :order 10160
                   :text #'document-context-text
                   :interpolate nil))))
      (lambda ()
        ; swallow-ok: eikonal surface 上下文提供者失败时回落为缺省
        (ignore-errors (funcall document))
        ; swallow-ok: eikonal surface 上下文提供者失败时回落为缺省
        (ignore-errors (funcall snapshot))
        ; swallow-ok: eikonal surface 上下文提供者失败时回落为缺省
        (ignore-errors (funcall surface))))))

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
只解析一个配置对象、读几个环境变量，不起任何服务，所以在画面板的时候问它也是安全的。第一次
问过之后记住：配置在同一个后端上不会变。"
  (or (harness.chat.backend.model-name backend)
      (setf (harness.chat.backend.model-name backend)
            (harness.model.display-name
             (eikonal.harness.api:configuration-option
              (harness.driver.config
               (harness.chat.backend.profile backend)
               (list :config-overrides (harness.chat.backend.config-overrides backend)
                     :action-space (harness.chat.backend.action-space backend)))
              :model)))))
