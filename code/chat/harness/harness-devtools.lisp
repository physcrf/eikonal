;;; HARNESS-DEVTOOLS --- in-image compile/introspection tools for the agent.
;;;
;;; DL1 follow-up: the same core that the socket exposes (EVAL-AGENT) is reachable
;;; from PLATFORM-QUERY as :LISP-COMPILE-FILE / :LISP-APROPOS /
;;; :LISP-FIND-DEFINITION / :LISP-DISASSEMBLE.  These are the in-process tools
;;; over that core; the main AI loop does not need the socket for them.
;;;
;;; Registered from %INSTALL-EDITOR-TOOLS after the platform tools so they are in
;;; the action-space deny set like every other platform tool.
(cl:in-package #:eikonal.chat.harness)

(defun %compile-file-text (row)
  "Human/model-readable summary of EVAL-COMPILE-FILE's plist."
  (with-output-to-string (out)
    (format out "~a ~a (~ams) warnings=~a failure=~a~%"
            (getf row :status) (getf row :path) (getf row :duration-ms)
            (length (getf row :warnings)) (getf row :failure-p))
    (when (getf row :error)
      (format out "error: ~a~%" (getf row :error)))
    (dolist (warning (getf row :warnings))
      (format out "warning [~a] ~a~%"
              (getf warning :class) (getf warning :message)))
    (dolist (definition (getf row :definitions))
      (format out "definition ~a ~a line ~a~%"
              (getf definition :type) (getf definition :name)
              (getf definition :line)))))

(defun %documentation-first-line (documentation)
  "The first line of DOCUMENTATION (a string), or NIL when absent.
The platform :documentation field is the raw docstring, not a list of lines;
(FIRST string) is a type error.  Keep this in one place for apropos/describe paths."
  (when (stringp documentation)
    (let ((newline (position #\Newline documentation)))
      (string-right-trim '(#\Return)
                         (subseq documentation 0 newline)))))

(defun %lisp-apropos-text (row)
  "Render one APROPOS-SYMBOLS row as model-facing text."
  (with-output-to-string (out)
    (dolist (symbol (getf row :symbols))
      (format out "~a ~a:~a~@[  ~a~]~%"
              (getf symbol :kind)
              (getf symbol :package)
              (getf symbol :name)
              (%documentation-first-line (getf symbol :documentation))))))

(defun register-devtools (ctx)
  "Register the in-image compile/introspection tools on CTX.

COMPILE-FILE never loads; loading stays behind the gated LISP-LOAD-FILE /
LISP-LOAD-SYSTEM tools.  LISP-COMPILE-LOAD is the explicit exception: it
compiles first and only loads the fasl when compilation succeeds."
  (let ((registry (eikonal.harness.api.values:context-get
                   ctx eikonal.harness.api.values:+tool-runtime-service-name+
                   :strict nil)))
    (when registry
      (list
         (%editor-tool
          "lisp-compile-file"
          "Compile one eikonal .lisp file in this image and return compiler ~
warnings and top-level definitions (type/name/line).  Does not load it.  Gated ~
by EIKONAL_AGENT_RUNTIME_WRITE because compile-time EVAL-WHEN can run code; use ~
lisp-load-file for definition-only files, or restart for structural changes."
          (list "file"
                (list "type" "string" "required" t
                      "description" "Path to a .lisp file.")
                "package"
                (list "type" "string"
                      "description" "Package for reading (default live package)."))
          (lambda (args exec)
            (list "text"
                  (%compile-file-text
                   (%platform-query :lisp-compile-file
                                    (list :file (%editor-arg args "file")
                                          :package (%editor-arg args "package"))
                                    exec)))))
         (%editor-tool
          "lisp-compile-load"
          "Compile one eikonal .lisp file in this image and, only when the ~
compile succeeds, load the fasl.  Returns compiler warnings and top-level ~
definitions.  The top-level operator whitelist is checked before compile-time ~
EVAL-WHEN runs, so a class/structure/eval-when file is refused instead of ~
half-loaded; use lisp-load-file for definition-only loading if you do not want ~
the fasl step."
          (list "file"
                (list "type" "string" "required" t
                      "description" "Path to a .lisp file.")
                "package"
                (list "type" "string"
                      "description" "Package for reading (default live package)."))
          (lambda (args exec)
            (list "text"
                  (%compile-file-text
                   (%platform-query :lisp-compile-load
                                    (list :file (%editor-arg args "file")
                                          :package (%editor-arg args "package"))
                                    exec)))))
         (%editor-tool
          "lisp-apropos"
          "List symbols whose name matches PATTERN, with package, kind and the ~
first documentation line."
          (list "pattern"
                (list "type" "string" "required" t
                      "description" "Name pattern, e.g. frame-chat.")
                "package"
                (list "type" "string"
                      "description" "Package (default live package).")
                "limit"
                (list "type" "integer"
                      "description" "Maximum rows (default 50)."))
          (lambda (args exec)
            (multiple-value-bind (limit present) (%platform-arg-value args "limit")
              (let ((row (%platform-query :lisp-apropos
                                          (list :pattern (%editor-arg args "pattern")
                                                :package (%editor-arg args "package")
                                                :limit (and present limit))
                                          exec)))
                (list "text" (%lisp-apropos-text row))))))
         (%editor-tool
          "lisp-find-definition"
          "Show the source file, form path and character offset of a function ~
or variable."
          (list "name"
                (list "type" "string" "required" t
                      "description" "Symbol name, possibly package-qualified.")
                "package"
                (list "type" "string"
                      "description" "Package (default live package)."))
          (lambda (args exec)
            (list "text"
                  (let ((row (%platform-query :lisp-find-definition
                                              (list :name (%editor-arg args "name")
                                                    :package (%editor-arg args "package"))
                                              exec)))
                    (if (eq (getf row :status) :ok)
                        (format nil "~a ~a offset=~a form-path=~a"
                                (getf row :name) (getf row :path)
                                (getf row :character-offset) (getf row :form-path))
                        (format nil "failed: ~a" (getf row :error)))))))
         (%editor-tool
          "lisp-disassemble"
          "Disassemble the named function and return its machine code (bounded)."
          (list "name"
                (list "type" "string" "required" t
                      "description" "Function name.")
                "package"
                (list "type" "string"
                      "description" "Package (default live package)."))
          (lambda (args exec)
            (list "text"
                  (let ((row (%platform-query :lisp-disassemble
                                              (list :name (%editor-arg args "name")
                                                    :package (%editor-arg args "package"))
                                              exec)))
                    (if (eq (getf row :status) :ok)
                        (getf row :text)
                        (format nil "failed: ~a" (getf row :error)))))))))))

;;; ---------------------------------------------------------------------------
;;; lisp-inspect：只读镜像工具合成一个（2026-12-05 工具面收口试点）
;;; ---------------------------------------------------------------------------
;;;
;;; 开窗后平台工具里有相当一部分是只读镜像查询，每个请求都带一份 schema；实测
;;; 257 步自开发会话里它们只被调用十来次。这里把它们合成一个 `lisp-inspect'，
;;; `op' 选具体查询，参数原样透传给被合并工具自己的 execute —— 于是渲染、失败信息、
;;; 参数校验都不重写，只是入口从 16 个名字变成一个。
;;;
;;; 合并的是**只读**工具；`lisp-eval' / `lisp-compile' / `lisp-source-replace-form'
;;; 这些写工具仍有各自的审批面，不并进来。

(defparameter +lisp-inspect-ops+
  '(("describe" . "lisp-describe")
    ("apropos" . "lisp-apropos")
    ("find-definition" . "lisp-find-definition")
    ("methods" . "lisp-methods")
    ("slots" . "lisp-slots")
    ("who-references" . "lisp-who-references")
    ("state" . "lisp-state")
    ("tool-surface" . "lisp-tool-surface")
    ("system" . "lisp-system")
    ("image-status" . "image-status")
    ("inspect" . "inspect")
    ("debug-report" . "lisp-debug-report")
    ("session" . "lisp-session")
    ("transcript" . "lisp-transcript")
    ("checkpoint" . "lisp-checkpoint")
    ("stale" . "lisp-stale")
    ("source-outline" . "lisp-source-outline")
    ("source-form" . "lisp-source-form")
    ("git" . "lisp-git")
    ;; SE1.3: self-model and capability discovery.
    ("capabilities" . "lisp-capabilities")
    ("extension-points" . "lisp-extension-points")
    ("self" . "lisp-self"))
  "lisp-inspect 的 op → 被合并工具名。顺序即 schema 里的 enum 顺序。")

(defparameter +lisp-inspect-merged-tools+
  (mapcar #'cdr +lisp-inspect-ops+)
  "被 lisp-inspect 取代、不再单独注册的工具名。")

(defparameter +lisp-inspect-parameter-spec+
  (list "op"
        (list "type" "string" "required" t
              "description" "Which query to run."
              "enum" (coerce (mapcar #'car +lisp-inspect-ops+) 'vector))
        "name" (list "type" "string"
                     "description" "Symbol / function name (describe, find-definition, methods, slots, who-references, source-form).")
        "class" (list "type" "string"
                      "description" "Single class name for methods: class-compatible candidates for a one-argument generic.")
        "specializers" (list "type" "array"
                             "description" "Class names in required-argument order for methods: class-compatible candidates, not exact dispatch."
                             "items" (list "type" "string"))
        "package" (list "type" "string"
                        "description" "Package for symbol resolution (default live package).")
        "pattern" (list "type" "string"
                        "description" "Name pattern (apropos).")
        "limit" (list "type" "integer"
                      "description" "Maximum rows (apropos).")
        "path" (list "type" "string"
                     "description" "File whose top-level forms to read (source-outline, source-form).")
        "index" (list "type" "integer"
                      "description" "0-based top-level form index (source-form).")
        "filter" (list "type" "string"
                       "description" "Optional name filter (system, state).")
        "system" (list "type" "string"
                       "description" "System name (system).")
        "target" (list "type" "string"
                       "description" "Object to inspect (inspect): buffer, decoration, message, or node.")
        "kind" (list "type" "string"
                     "description" "Object kind for inspect.")
        "session" (list "type" "string"
                        "description" "Eval session key (session, transcript).")
        "query" (list "type" "string"
                      "description" "Git subcommand for op git (show/log/diff/rev-parse/status/ls-tree).")
        "rev" (list "type" "string"
                    "description" "Revision for git (show/log/diff/rev-parse/ls-tree).")
        "file" (list "type" "string"
                     "description" "Path for git (after a literal --)."))
  "lisp-inspect 的联合参数：只要求 op，其余由被合并工具自己校验。")

(defparameter +editor-read-ops+
  '(("buffers" . "editor-buffers")
    ("read" . "editor-read")
    ("read-file" . "editor-read-file")
    ("commands" . "editor-commands")
    ("command" . "editor-command")
    ("where-is" . "editor-where-is")
    ("modes" . "editor-modes")
    ("mode" . "editor-mode")
    ("selection" . "editor-selection")
    ("node-at-point" . "editor-node-at-point")
    ("document" . "editor-document")
    ("records" . "editor-records")
    ("state" . "editor-state")
    ("scene" . "editor-scene")
    ("paint-trace" . "editor-paint-trace")
    ("paint-report" . "editor-paint-report")
    ("finish" . "editor-finish")
    ("verify" . "editor-verify")
    ("page" . "editor-page"))
  "editor（只读）的 op → 原工具名。SNAPSHOT 写文件，归 editor-act。")

(defparameter +editor-act-ops+
  '(("edit" . "editor-edit")
    ("call-command" . "editor-call-command")
    ("undo" . "editor-undo")
    ("redo" . "editor-redo")
    ;; A PNG on disk is a write; it does not belong in :editor-read.  The path
    ;; is still bounded to the temp dir or the conversation workspace (not the user state dir).
    ("snapshot" . "editor-snapshot")
    ("input" . "editor-input")
    ("verify-run" . "editor-verify-run"))
  "editor-act 的 op → 原工具名。写工具单独一个入口；编辑器族免逐次审批（2026-12-11）。")

(defparameter +editor-read-parameter-spec+
  (list "op"
        (list "type" "string" "required" t
              "description" "Which editor query to run."
              "enum" (coerce (mapcar #'car +editor-read-ops+) 'vector))
        "filter" (list "type" "string" "description" "Name/path substring (buffers, commands).")
        "buffer" (list "type" "string" "description" "Buffer name or file path (read).")
        "name" (list "type" "string" "description" "Command name (command).")
        "sequence" (list "type" "string" "description" "Key sequence, space separated (where-is).")
        "full" (list "type" "boolean" "description" "List nodes too (document).")
        "limit" (list "type" "integer" "description" "Max nodes when full (document); max paint events (paint-trace).")
        "pdf" (list "type" "string" "description" "PDF path (page).")
        "page" (list "type" "integer" "description" "PDF page number, 1-based (page).")
        "dpi" (list "type" "integer" "description" "Render DPI (page).")
        "path" (list "type" "string" "description" "File/buffer path (read-file).")
        "offset" (list "type" "integer" "description" "1-based first line (read-file).")
        "pane" (list "type" "string"
                     "description" "Pane to inspect (records/state): current, transcript, input, editor, all.")
        "trace" (list "type" "integer"
                      "description" "Input-trace entries (state; default 20).")
        ;; editor {op:"finish"} 的证据字段。只有 op=finish 时才有意义；联合 schema
        ;; 不能按 op 分支，所以它们和查询字段放在一起。
        "bug" (list "type" "string" "description" "Bug/symptom name (finish).")
        "kind" (list "type" "string"
                     "description" "ui, startup, repaint or pure (finish)."
                     "enum" (vector "ui" "startup" "repaint" "pure"))
        "level" (list "type" "string"
                      "description" "L1 offscreen, L2 hot-loaded, L3 cold-start live (finish)."
                      "enum" (vector "L1" "L2" "L3"))
        "reproduced" (list "type" "string"
                          "description" "Exact reported state you reproduced (finish).")
        "restarted" (list "type" "boolean"
                          "description" "Restarted after the change? Required for L3 (finish).")
        "before" (list "type" "string" "description" "What failed before (finish).")
        "after" (list "type" "string" "description" "What passed after (finish).")
        "probe_name" (list "type" "string" "description" "Committed probe file (finish).")
        "probe_parent" (list "type" "string" "description" "Probe result on the parent commit (finish; failure).")
        "probe_head" (list "type" "string" "description" "Probe result on HEAD (finish; pass).")
        "screenshot" (list "type" "string" "description" "Real-window screenshot path (finish; required for ui/startup/repaint).")
        "commit" (list "type" "string" "description" "Optional commit/HEAD id (finish)."))
  "editor 的联合参数；只要求 op。")

(defun %optional-schema-fields (parameters)
  "PARAMETERS with every \"required\" marker removed.

A merged dispatcher exposes one op's schema beside every other op's fields.
Fields the wrapped tool requires for its own op must stay visible in the union,
but they cannot be required for every sibling op; the wrapped tool's EXECUTE
still enforces them when that op is selected.
"
  (loop for (name value) on parameters by #'cddr
        collect name
        collect (loop for (key item) on value by #'cddr
                      unless (and (stringp key) (string-equal key "required"))
                        append (list key item))))

(defparameter +editor-act-parameter-spec+
  (append
   (list "op"
        (list "type" "string" "required" t
              "description" "Which editor action to run."
              "enum" (coerce (mapcar #'car +editor-act-ops+) 'vector))
        "buffer" (list "type" "string" "description" "Buffer/page (edit); omit for current page.")
        "expect_revision" (list "type" "integer" "description" "Revision the edit is based on (edit).")
        "ops" (list "type" "array"
                    "description" "Edit ops, applied back to front (edit)."
                    "items" (list "type" "object" "additionalProperties" t))
        "name" (list "type" "string" "description" "Command name (call-command).")
        "argument" (list "type" "string" "description" "Optional single argument (call-command).")
        "recovery" (list "type" "string" "description" "Restart name (call-command).")
        "path" (list "type" "string"
                     "description" "PNG output path (snapshot); temp dir or workspace, default <tmp>/eikonal/screenshots/.")
        "keys" (list "type" "string"
                     "description" "Space-separated key tokens (input), e.g. \"up up C-a\".")
        "text" (list "type" "string" "description" "Text to type (input).")
        "click" (list "type" "object" "additionalProperties" t
                      "description" "Pointer click {x,y,button} (input).")
        "wheel" (list "type" "object" "additionalProperties" t
                      "description" "Wheel deltas {dx,dy} (input).")
        "pane" (list "type" "string"
                     "description" "Pane to focus first (input): transcript, input, editor.")
        "settle_ms" (list "type" "integer" "description" "Settle window in ms (input; default 40).")
        "timeout_ms" (list "type" "integer" "description" "Settle timeout in ms (input; default 2000).")
        "dry_run" (list "type" "boolean" "description" "Parse only, do not touch the window (input).")
        "restore" (list "type" "boolean" "description" "Restore the target caret/scroll/focus (input).")
        "steps" (list "type" "boolean" "description" "Per-key screen trajectory (input): push one key, settle, record caret screen/scroll; use it to prove the screen moves."))
   ;; verify-run dispatches to editor-verify-run, whose original schema is
   ;; +EDITOR-FINISH-PARAMETERS+.  Keep those fields in the merged schema so the
   ;; model can supply the evidence the verifier requires, but strip REQUIRED:
   ;; edit/snapshot/input must not be refused for lacking finish-only fields.
   (%optional-schema-fields +editor-finish-parameters+))
  "editor-act 的联合参数；只要求 op。")

(defun %merged-tool-definition (name description parameters ops definitions
                                &key (default-op (caar ops)) precheck)
  "Build a dispatcher tool NAME over OPS (op . tool-name) from DEFINITIONS.

DEFAULT-OP fills in an absent (or blank) OP.  lisp-eval uses it so the common
one-form call works without spelling `op:\"eval\"` (2026-12-05: a window turn
lost a call to \"missing required property op\").  The target tool's own EXECUTE runs
with the same JSON arguments (extra keys such as OP are ignored by its reader),
so rendering, required-argument checks and failure text stay exactly those of
the merged tool.  PRECHECK, when given, runs on the resolved op and arguments
before EXECUTE; a merged schema cannot mark op-specific fields required, so it
is the place to turn a terse inner \"missing required property\" into the next
step.  It must return normally to allow the call."
  (let ((table (make-hash-table :test #'equal)))
    (dolist (definition definitions)
      (let ((tool-name (nth-value
                        0 (eikonal.harness.util.json:json-object-field
                           definition "name"))))
        (when (member tool-name (mapcar #'cdr ops) :test #'equal)
          (setf (gethash tool-name table) definition))))
    (%editor-tool
     name description parameters
     (lambda (args exec)
       (let* ((op (%editor-arg args "op"))
              (op (if (plusp (length op)) op default-op))
              (tool-name (cdr (assoc op ops :test #'string-equal)))
              (definition (and tool-name (gethash tool-name table))))
         (unless definition
           (error "~a: unknown op ~s (one of ~{~a~^, ~})"
                  name op (mapcar #'car ops)))
         (when precheck
           (funcall precheck op args))
         (funcall (nth-value 0 (eikonal.harness.util.json:json-object-field
                                definition "execute"))
                  args exec))))))

(defparameter +lisp-eval-ops+
  '(("eval" . "lisp-eval")
    ("batch" . "eval-batch"))
  "lisp-eval 的 op → 原工具名。")

(defparameter +lisp-load-ops+
  '(("compile" . "lisp-compile")
    ("compile-file" . "lisp-compile-file")
    ("compile-load" . "lisp-compile-load")
    ("load-file" . "lisp-load-file")
    ("load-system" . "lisp-load-system"))
  "lisp-load 的 op → 原工具名。")

(defparameter +lisp-source-ops+
  '(("replace-form" . "lisp-source-replace-form")
    ("patch-form" . "lisp-source-patch-form")
    ("repair-attempt" . "lisp-source-repair-attempt")
    ("write-file" . "lisp-source-write-file")
    ("session-reset" . "lisp-session-reset")
    ("session-replay" . "lisp-session-replay"))
  "lisp-source 的 op → 原工具名。")

(defparameter +lisp-eval-parameter-spec+
  (list "op"
        (list "type" "string"
              "description" "eval (default, one form) or batch (1-20 forms)."
              "enum" (coerce (mapcar #'car +lisp-eval-ops+) 'vector))
        "form" (list "type" "string" "description" "Form to evaluate (eval).")
        "forms" (list "type" "array" "description" "Forms to evaluate, in order (batch)."
                      "items" (list "type" "string"))
        "package" (list "type" "string" "description" "Package (default CL-USER).")
        "restart" (list "type" "string" "description" "Restart name on first error (eval).")
        "thread" (list "type" "string"
                       "description" "worker (default, pure Lisp) or frame (buffers/CLIM; capped at 10s and interrupted)."
                       "enum" (vector "worker" "frame"))
        "timeout" (list "type" "integer"
                        "description" "Seconds before the eval is interrupted (default 15)."))
  "lisp-eval 的联合参数；op 省略（或空串）时按 eval。")

(defparameter +lisp-load-parameter-spec+
  (list "op"
        (list "type" "string" "required" t
              "description" "compile (one definition), compile-file, load-file, or load-system."
              "enum" (coerce (mapcar #'car +lisp-load-ops+) 'vector))
        "form" (list "type" "string" "description" "Definition form (compile).")
        "file" (list "type" "string" "description" "Path to a .lisp file (compile-file, load-file).")
        "system" (list "type" "string" "description" "ASDF system name (load-system).")
        "package" (list "type" "string" "description" "Package for reading (compile, compile-file).")
        "thread" (list "type" "string"
                       "description" "worker (default) or frame (load-file with CLIM/UI definitions)."
                       "enum" (vector "worker" "frame")))
  "lisp-load 的联合参数；只要求 op。")

(defparameter +lisp-source-parameter-spec+
  (list "op"
        (list "type" "string" "required" t
              "description" "replace-form (one form), patch-form (delta in one form), repair-attempt (patch + probe + rollback), write-file (whole file), session-reset, or session-replay."
              "enum" (coerce (mapcar #'car +lisp-source-ops+) 'vector))
        "path" (list "type" "string" "description" "Source file or buffer (replace-form, patch-form, repair-attempt).")
        "new-text" (list "type" "string" "description" "Replacement form text (replace-form; required for that op).")
        "text" (list "type" "string" "description" "Full replacement text (write-file; required for that op).")
        "old" (list "type" "string"
                    "description" "Text inside the form to replace (patch-form, repair-attempt; required for those ops; must be unique).")
        "new" (list "type" "string"
                    "description" "Replacement for old; empty deletes it (patch-form, repair-attempt).")
        "probe" (list "type" "string"
                      "description" "Probe file under dev/probes to run after the edit (repair-attempt; required for that op).")
        "env" (list "type" "string"
                    "description" "Space-separated KEY=VALUE for the probe (repair-attempt).")
        "live" (list "type" "boolean"
                     "description" "Run the probe in this image (GUI-free probes with a LIVE-PROBE marker only); default false = cold child.")
        "rollback" (list "type" "boolean"
                         "description" "Restore the old form when the probe fails (repair-attempt; default true).")
        "timeout_ms" (list "type" "integer"
                           "description" "Probe wall timeout in ms (repair-attempt; live default 5000, cold default 300000).")
        "index" (list "type" "integer" "description" "0-based top-level form index (replace-form, patch-form, repair-attempt).")
        "name" (list "type" "string" "description" "Top-level form name (replace-form, patch-form, repair-attempt).")
        "revision" (list "type" "integer" "description" "Outline revision, mandatory for every write op (replace-form, patch-form, repair-attempt, write-file); get it from lisp-inspect {op:\"source-outline\", path:...}.")
        "dry-run" (list "type" "boolean" "description" "Preview only (replace-form, patch-form, session-replay).")
        "limit" (list "type" "integer" "description" "Entries to replay, max 20 (session-replay).")
        "since" (list "type" "integer" "description" "Only entries at/after this universal time (session-replay).")
        "continue-on-error" (list "type" "boolean" "description" "Keep going after a failure (session-replay).")
        "save" (list "type" "boolean"
                     "description" "Save the edited buffer to disk (replace-form, patch-form).")
        "load" (list "type" "boolean"
                     "description" "Load the saved file into this image; implies save (replace-form, patch-form)."))
  "lisp-source 的联合参数；只要求 op。")

(defun %lisp-eval-definition (definitions)
  (%merged-tool-definition
   "lisp-eval"
   "Evaluate one form or a batch of 1-20 forms in this image (auto-approved;
deployment gate EIKONAL_AGENT_RUNTIME_WRITE). op: eval(form,restart,package,
thread,timeout) or batch(forms,package,timeout); op may be omitted for a single
form. thread=frame is for second-level buffer/CLIM probes; worker (default) is
pure Lisp.  frame is capped at 10s and the form is interrupted at the cap.
Every form must be delimiter-balanced; an unbalanced form is rejected before
evaluation. Keep eval forms short; write large code to a source file and load it.
Do not guess internal/unexported symbols: use lisp-inspect {op:\"apropos\"} or
{op:\"describe\"} first; read errors list nearest exported alternatives."
   +lisp-eval-parameter-spec+ +lisp-eval-ops+ definitions :default-op "eval"))

(defun %lisp-load-definition (definitions)
  (%merged-tool-definition
   "lisp-load"
   "Compile or load Lisp into this image. op: compile(form);
compile-file(file,package) compiles without loading; compile-load(file,package)
compiles and only loads the fasl when compilation succeeds; load-file(file) and
load-system(system) load definitions only. compile takes one balanced definition
form; an unbalanced form is rejected before reading. Structural changes still
need a restart. For a large new definition write it with lisp-source (balanced
skeleton first, then patches) and load the file."
   +lisp-load-parameter-spec+ +lisp-load-ops+ definitions))

(defparameter +lisp-source-required-args+
  '(("replace-form" "new-text" "revision")
    ("patch-form" "old" "revision")
    ("repair-attempt" "old" "probe" "revision")
    ("write-file" "text" "revision"))
  "Required fields per write op, mirrored from the wrapped tool schemas.
They stay optional in the merged schema because the two session ops do not need
them, so the dispatcher checks them per op and names the prerequisite.")

(defun %lisp-source-check-required-args (op args)
  "Signal one actionable error when OP's wrapped schema would reject missing fields."
  (let* ((required (cdr (assoc op +lisp-source-required-args+ :test #'string-equal)))
         (missing (loop for field in required
                        unless (nth-value 1 (%platform-arg-value args field))
                          collect field)))
    (when missing
      (error "lisp-source: op ~a 缺少必填参数 ~{~a~^, ~}~@[；revision 来自 lisp-inspect {op:\"source-outline\", path:...}~]"
             op missing
             (member "revision" missing :test #'string=)))))

(defun %lisp-source-definition (definitions)
  (%merged-tool-definition
   "lisp-source"
   "Edit or replay source in this conversation. op: replace-form(path,new-text,index|name,
revision,dry-run,save,load) replaces one top-level form; prefer replace-form/patch-form
over write-file for Lisp source, one top-level form at a time, and build a large
definition as a balanced skeleton followed by small patches; patch-form(path,old,new,index|name,
revision,dry-run,save,load) replaces just OLD→NEW inside the form (OLD must be unique),
which is the cheap edit path; repair-attempt(path,old,new,index|name,revision,probe,
env,live,rollback,timeout_ms) patches, loads, runs the acceptance probe once, and restores
the old form when the probe is still red (live:true runs a GUI-free LIVE-PROBE-marked
probe in this image and is a candidate, not cold evidence); write-file(path,text,revision,
dry-run,save,load) replaces the whole buffer/file. All source ops go through the editor's
transaction and can save+load into the image. revision is mandatory for all four
write ops (replace-form, patch-form, repair-attempt, write-file); read it from
lisp-inspect {op:\"source-outline\", path:...}. On a Lisp buffer the final text must be
delimiter-balanced (strings/comments/|symbols|/character literals excluded); otherwise
PAREDIT_UNBALANCED rolls the whole batch back and leaves the revision unchanged.
session-reset() clears package/history;
session-replay(limit,since,dry-run,continue-on-error) re-runs successful transcript entries."
   +lisp-source-parameter-spec+ +lisp-source-ops+ definitions
   :precheck #'%lisp-source-check-required-args))

(defun %editor-read-definition (definitions)
  (%merged-tool-definition
   "editor" "Read-only editor state in one call. op selects the query: buffers(filter),
read(buffer), read-file(path,offset,limit), commands(filter), command(name),
where-is(sequence), modes(), mode(), selection(), node-at-point(),
document(full,limit), records(pane), state(pane,trace), scene(), paint-trace(limit),
page(pdf,page,dpi),
finish(bug,kind,level,reproduced,restarted,before,after,probe_name,probe_parent,
probe_head,screenshot,commit), verify(same fields).
records lists a pane's retained output records (count/depth/highlights). state is
the live UI snapshot (focus, per-pane caret/scroll, composer, overlays, input
trace). scene is the target identity: image boot mode/drift/unverified, window,
frame sheet/overflow, layout, focus, pane rects, composer card/input geometry
and task-bar state; call it first on any UI/repaint claim. paint-trace answers
who painted which rectangle last, on which thread and through which entry point
(refresh/partial repaint/expose), so an erased corner is a fact, not a guess. finish validates the evidence gate before you
say fixed; it refuses an incomplete or wrong-level claim. verify returns a
fresh-context verifier prompt (read-only, reproduce + probe + screenshot) to pass
to subagent. read-file reads the open buffer
(including unsaved edits) when possible, otherwise the disk file (only inside
the checkout or the conversation workspace)."
   +editor-read-parameter-spec+ +editor-read-ops+ definitions))

(defun %editor-act-definition (definitions)
  (%merged-tool-definition
   "editor-act" "Edit the current page/buffer, run an agent-callable command, or
capture the window. op: edit(buffer,expect_revision,ops), call-command(name,argument,
recovery), undo(), redo(), snapshot(path), input(keys,text,click,wheel,pane,
settle_ms,timeout_ms,dry_run,restore), verify-run(same fields as editor-finish).
input pushes real SDL events and returns the before/after UI state; steps:true gives the per-key caret screen trajectory. verify-run spawns a fresh verifier child with a read-only-ish tool filter and returns its VERDICT. Each edit call is one document
transaction/undo group; the editor tool family (including call-command) runs
without per-call approval. snapshot writes a PNG under the temp dir (default
<tmp>/eikonal/screenshots/) or the conversation workspace, never the user state dir."
   +editor-act-parameter-spec+ +editor-act-ops+ definitions))

(defun %lisp-inspect-definition (definitions)
  "Build LISP-INSPECT over the definitions it replaces."
  (%merged-tool-definition
   "lisp-inspect"
   "Read-only live-image introspection in one call. op selects the query:
describe(name,package), apropos(pattern,package,limit), find-definition(name,package),
methods(name,package,class|specializers), slots(name,package), who-references(name,package), state(filter),
system(system), tool-surface(), image-status(), inspect(target,kind),
debug-report(), session(session), transcript(session), checkpoint(), stale(),
source-outline(path), source-form(path,index|name), git(query,rev,file,path,limit),
capabilities(), extension-points(), self().
Use this instead of reading source when the answer is live image state; it is
read-only and needs no approval. Discover public names with apropos/describe
instead of guessing package-internal symbols. methods with class/specializers
returns class-compatible method candidates (never exact dispatch; eql
specializers are unknown) and the generic's lambda list/documentation/method
combination."
   +lisp-inspect-parameter-spec+ +lisp-inspect-ops+ definitions))

;;; ---------------------------------------------------------------------------
;;; SE1.3: self model, capabilities and extension points
;;; ---------------------------------------------------------------------------

(defun %capabilities-text ()
  (let ((capabilities (eikonal.selfmod:selfmod-list-capabilities)))
    (with-output-to-string (out)
      (format out "capabilities ~d~%" (length capabilities))
      (dolist (capability (if (> (length capabilities) 80)
                              (subseq capabilities 0 80)
                              capabilities))
        (let ((id (getf capability :id))
              (type (getf capability :type))
              (provider (getf capability :provider))
              (version (getf capability :version))
              (status (getf capability :status))
              (tools (getf capability :agent-tools))
              (permissions (getf capability :permissions))
              (description (getf capability :description)))
          (format out "  ~a [~a] provider=~a~@[ version=~a~] status=~a~@[ tools=~{~a~^,~}~]~@[ permissions=~{~a~^,~}~]~@[ — ~a~]~%"
                  id type provider version status tools permissions
                  (and description
                       (subseq (princ-to-string description) 0
                               (min (length (princ-to-string description)) 100))))))
      (when (> (length capabilities) 80)
        (format out "  ... ~d more; use the package manager/page for the rest~%"
                (- (length capabilities) 80)))
      (let ((tools (eikonal.selfmod:selfmod-agent-tool-names)))
        (when tools
          (format out "agent-tools ~{~a~^, ~}~%" tools))))))

(defun %extension-points-text ()
  (let ((points (eikonal.selfmod:selfmod-extension-points)))
    (with-output-to-string (out)
      (format out "api-version ~a; modes ~d; hooks ~d; file-types ~d; commands ~d; object-kinds ~d; inline-resolvers ~d; providers ~d~%"
              (getf points :api-version)
              (length (getf points :modes))
              (length (getf points :hooks))
              (length (getf points :file-types))
              (length (getf points :commands))
              (length (getf points :object-kinds))
              (length (getf points :inline-resolvers))
              (length (getf points :platform-providers)))
      (format out "protocols ~d~%" (length (getf points :protocols)))
      (dolist (protocol (getf points :protocols))
        (format out "  ~a [~a~@[ (~a)~]] — ~a~%"
                (getf protocol :name)
                (getf protocol :status)
                (getf protocol :reason)
                (getf protocol :purpose)))
      (format out "state-providers ~d~%"
              (length (getf points :state-providers)))
      (dolist (provider (getf points :state-providers))
        (format out "  ~a [~a] snapshot=~a restore=~a~%"
                (string-downcase (string (getf provider :id)))
                (getf provider :owner)
                (getf provider :snapshot)
                (getf provider :restore)))
      (let ((modes (getf points :modes)))
        (when modes
          (format out "modes: ~{~a~^, ~}~%"
                  (mapcar (lambda (mode) (getf mode :name)) modes))))
      (let ((hooks (getf points :hooks)))
        (when hooks
          (format out "hooks: ~{~a~^, ~}~%" hooks)))
      (let ((object-kinds (getf points :object-kinds)))
        (when object-kinds
          (format out "object-kinds: ~{~a~^, ~}~%" object-kinds)))
      (let ((providers (getf points :platform-providers)))
        (when providers
          (format out "platform-providers: ~{~a~^, ~}~%" providers)))
      (let ((file-types (getf points :file-types)))
        (when file-types
          (format out "file-types: ~{~a~^, ~}~%" (subseq file-types 0 (min 60 (length file-types)))))))))

(defun %self-text ()
  (let* ((snapshot (eikonal.selfmod:selfmod-self-snapshot))
         (image (getf snapshot :image))
         (manifest (getf snapshot :manifest))
         (capabilities (getf snapshot :capabilities))
         (extension-points (getf snapshot :extension-points)))
    (with-output-to-string (out)
      (when (and (listp image) (getf image :image-id))
        (format out "image ~a boot ~a profile ~a load ~a mutation ~a code ~a verified ~a~%"
                (getf image :image-id)
                (getf image :boot-mode)
                (getf image :profile)
                (getf image :load-generation)
                (getf image :mutation-generation)
                (getf image :code-generation)
                (getf image :verified-generation)))
      (format out "pending-restart ~a~%"
              (if (getf snapshot :pending-restart) "YES" "no"))
      (when (getf snapshot :pending-restart)
        ; swallow-ok: self 文本输出探测回落
        (write-string (or (ignore-errors
                            (eikonal.selfmod:selfmod-pending-restart-summary))
                          "")
                      out))
      (when (getf snapshot :last-restart)
        (format out "~a"
                (or (getf snapshot :last-restart-summary)
                    (format nil "last-restart ~a~%"
                            (getf (getf snapshot :last-restart) :file)))))
      (when (getf snapshot :loop-summary)
        (format out "~a" (getf snapshot :loop-summary)))
      (format out "manifest owner=~a boundary=~a tcb=~a~%"
              (getf manifest :owner)
              (getf manifest :boundary-count)
              (getf manifest :tcb-count))
      (format out "capabilities ~a (~{~a~^,~}) agent-tools ~{~a~^,~}~%"
              (getf capabilities :count)
              (mapcar (lambda (pair) (format nil "~a=~a" (car pair) (cdr pair)))
                      (getf capabilities :by-status))
              (getf capabilities :agent-tools))
      (format out "extension-points modes=~a hooks=~a file-types=~a commands=~a object-kinds=~a providers=~a protocols=~a state-providers=~a~%"
              (getf extension-points :modes)
              (getf extension-points :hooks)
              (getf extension-points :file-types)
              (getf extension-points :commands)
              (getf extension-points :object-kinds)
              (getf extension-points :platform-providers)
              (getf extension-points :protocols)
              (getf extension-points :state-providers))
      (write-string (eikonal.selfmod:selfmod-provenance-text) out))))

(defun %selfmod-tool-definitions ()
  "Synthetic read-only tools behind lisp-inspect's SE1 ops."
  (list
   (%editor-tool
    "lisp-capabilities"
    "List the current capability registry: id, type, provider, version, status, permissions and agent-tools. Read-only."
    eikonal.harness.util.json:+empty-object+
    (lambda (args exec)
      (declare (ignore args exec))
      (list "text" (%capabilities-text))))
   (%editor-tool
    "lisp-extension-points"
    "List the extension points present in this live image: API version, modes, hooks, file types, commands, object kinds, inline resolvers and platform providers. Read-only."
    eikonal.harness.util.json:+empty-object+
    (lambda (args exec)
      (declare (ignore args exec))
      (list "text" (%extension-points-text))))
   (%editor-tool
    "lisp-self"
    "Compact live-image self model: image identity, pending restart, boundary manifest summary, capability counts, extension-point counts and provenance. Read-only."
    eikonal.harness.util.json:+empty-object+
    (lambda (args exec)
      (declare (ignore args exec))
      (list "text" (%self-text))))))

(defun %tool-surface-text (exec)
  "Report the calling agent's tool surface: mode, allow-list, registered
platform tools, visible tools and denied names.

This is the one-shot answer to “what tools do I actually have?” — the
2026-12-06 image A/B spent sixteen `lisp-eval` calls walking packages and
symbols to rediscover exactly these five lists.  Read-only; no approval."
  (let* ((agent (and exec (eikonal.harness.api.values:execution-agent exec)))
         (chat-session (and agent (chat-session-of-agent agent)))
         (backend (and chat-session (eikonal.chat:chat-session-backend chat-session)))
         (workspace (and chat-session (chat-workspace chat-session)))
         (deployment (and backend workspace
                          (gethash workspace
                                   (harness.chat.backend.deployments backend))))
         (mode (getf deployment :action-space))
         (registered (getf deployment :tool-names))
         (allowed (and mode (action-space-allowed-tools mode)))
         (deny (and mode registered (action-space-deny mode registered)))
         (visible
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
                            set))))))))
    (with-output-to-string (out)
      ;; Keep the answer inside one tool-result budget: the registered names are
      ;; the union of ALLOWED and DENIED, so only the counts belong here.
      (format out ":MODE ~s~%:ALLOWED(~d) ~s~%:DENIED(~d) ~s~%:VISIBLE(~d) ~s~%"
              mode (length allowed) allowed
              (length deny) deny
              (length visible) visible))))

(defun %tool-surface-definition ()
  "The synthetic definition behind `lisp-inspect {op:\"tool-surface\"}'."
  (%editor-tool
   "lisp-tool-surface"
   "Report this agent's tool surface in one call: action-space mode, allowed names, registered platform tools, visible tools and denied names. Read-only; use this instead of lisp-eval do-symbols to rediscover the tool registry."
   eikonal.harness.util.json:+empty-object+
   (lambda (args exec)
     (declare (ignore args))
     (list "text" (%tool-surface-text exec)))))

(defun %install-editor-tools (ctx)
  "Register the editor tools, containing a failure so it cannot take the tree down.

Answers the names that **actually** registered, in registration order. That list is
the base of the action-space deny set (see ACTION-SPACE-DENY): a name that failed
to register must not enter it, because TOOL-RUNTIME-RESTRICT refuses a deny naming
a tool it cannot see and would then fail every agent creation.

**Register the platform tools before any agent is created.** The mode restriction
is installed on the tree's `agent/created` listener and only subtracts from this
list, so a platform tool registered later is not denied — a known fail-open edge,
pinned by `check-action-space`."
  (let ((registered '()))
    (handler-case
        (let ((registry
                (eikonal.harness.api.values:context-get
                 ctx eikonal.harness.api.values:+tool-runtime-service-name+)))
          (let* ((definitions (append (register-editor-tools ctx)
                                      (if (fboundp 'register-devtools)
                                          (funcall 'register-devtools ctx)
                                          '())))
                 ;; 合并只在有编辑器桥时成立：headless 下 register-editor-tools 本来
                 ;; 就返回空表，不能凭空注册一个没有 op 的 lisp-inspect。
                 (merged (append (mapcar #'cdr +editor-read-ops+)
                                 (mapcar #'cdr +editor-act-ops+)
                                 (mapcar #'cdr +lisp-eval-ops+)
                                 (mapcar #'cdr +lisp-load-ops+)
                                 (mapcar #'cdr +lisp-source-ops+)
                                 +lisp-inspect-merged-tools+))
                 (definitions
                   (append
                    ;; Buffer/editor tools need the bridge; image tools do not.
                    (when (chat:editor-bridge-active-p)
                      (list (%editor-read-definition definitions)
                            (%editor-act-definition definitions)))
                    (list (%lisp-inspect-definition
                            (append (list (%tool-surface-definition)
                                          (%lisp-git-definition))
                                    (%selfmod-tool-definitions)
                                    definitions))
                          (%lisp-eval-definition definitions)
                          (%lisp-load-definition definitions)
                          (%lisp-source-definition definitions))
                    (remove-if
                     (lambda (definition)
                       (member (nth-value
                                0 (eikonal.harness.util.json:json-object-field
                                   definition "name"))
                               merged
                               :test #'equal))
                     definitions))))
            (dolist (definition definitions)
              ;; 定义是按线格式的字符串键存的；GETF 用 EQ 比较字符串，拿不到名字，
              ;; 所以走 wire-object 读取器（与工具注册表自己读名字用的是同一个）。
              (let ((name (nth-value
                           0 (eikonal.harness.util.json:json-object-field
                              definition "name"))))
                (handler-case
                    (progn
                      (eikonal.harness.api:register-tool
                       registry ctx definition)
                      (push name registered))
                  (error (condition)
                    (warn "编辑器工具 ~a 没注册上（模式表里不会 deny 这个名字）：~a"
                          name condition))))))
          ;; 注册符号而不是函数对象：钩子存的是回调本身，重新 --load 只换符号的
          ;; 函数定义；传 #'%EDITOR-COMMAND-GATE 会让活树一直调用旧对象。
          ;; Headless image writes still need the same pre-execute gate.
          (eikonal.harness.api:on-event ctx 'tools/pre-execute '%editor-command-gate :prepend t)
          ;; SE1: the boundary/capability gate runs before approval prompts.
          (eikonal.harness.api:on-event ctx 'tools/pre-execute
                                        '%selfmod-boundary-gate :prepend t)
          ;; CF1.9: delegation tools need the live agent services; refuse before
          ;; dispatch with a capability message if this composition lacks them.
          (eikonal.harness.api:on-event ctx 'tools/pre-execute
                                        '%delegation-capability-gate :prepend t)
          ;; 能力闸排在后面（默认追加）：上面那些显式拒绝/提问先说话，到这里还没被
          ;; 拦下的沙箱内调用直接放行（见 HARNESS-CAPABILITY.LISP）。
          (eikonal.harness.api:on-event ctx 'tools/pre-execute '%capability-gate)
          ;; 通用工具的会话授权排在能力闸之后：边界、动作空间、live 写门都先判，
          ;; 到这儿还没被拦下的调用若已被「本会话内允许」，不再落到安全表的 :ask。
          (eikonal.harness.api:on-event ctx 'tools/pre-execute '%session-tool-grant-gate)
          ;; EM3 S3: :repair 的 bash 巡检门。默认关（实测它把 calls 从 103 降到 60，
          ;; 但 tokens 从 131k 升到 314k，仍未修好）；EIKONAL_REPAIR_BASH_GATE=1 打开。
          (when (repair-bash-gate-enabled-p)
            (eikonal.harness.api:on-event ctx 'tools/pre-execute '%repair-bash-gate
                                          :prepend t))
          ;; EM3 S8: :repair 的源码读取窗口门。默认关，先做实验。
          (when (repair-read-gate-enabled-p)
            (eikonal.harness.api:on-event ctx 'tools/pre-execute '%repair-read-gate
                                          :prepend t))
          ;; SE1.4: bridge capability-declared agent tools (owner approval and
          ;; action-space visibility are checked by the registration predicate).
          (if (fboundp '%selfmod-install-tool-bridge)
              (funcall '%selfmod-install-tool-bridge ctx registry)))
      (error (condition)
        (warn "编辑器工具没注册上（聊天照常）：~a" condition)))
    (nreverse registered)))
