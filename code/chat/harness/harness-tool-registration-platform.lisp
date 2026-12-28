;;; register-editor-tools 的工具定义（GB1：按族拆开，见 harness-tool-registration.lisp）。
(cl:in-package #:eikonal.chat.harness)

;;; --- AS1: per-conversation eval session -------------------------------------
;;;
;;; The three tools below read/reset the session the eval tools already write.
;;; The session key travels as :session-id from %PLATFORM-QUERY (see
;;; HARNESS-PLATFORM-QUERY); the model never supplies it.

(defun %lisp-session-text (row)
  (format nil "session ~a~%package ~a~%history ~a~%transcript ~a~%~
restored from disk: ~a~%last snapshot write: ~a~%store: ~a~%~
reset: lisp-session-reset (clears package/history; image definitions stay)~%~
replay: lisp-session-replay (re-runs successful forms; dry-run available)"
          (getf row :name)
          (or (getf row :package) "CL-USER")
          (getf row :history-count)
          (getf row :transcript-count)
          (and (getf row :restored) t)
          (and (getf row :persisted) t)
          (or (getf row :store-path) "?")))

(defun %lisp-transcript-text (row)
  "Render the newest-first transcript entries as bounded plain text."
  (with-output-to-string (out)
    (format out "session ~a  package ~a  (total ~a, showing ~a from offset ~a)~%"
            (getf row :name)
            (or (getf row :package) "CL-USER")
            (getf row :total)
            (length (getf row :entries))
            (getf row :offset))
    (dolist (entry (getf row :entries))
      (format out "~a  ~a  ~a  ~ams~@[  (~a)~]~%"
              (or (getf entry :time) "?")
              (getf entry :status)
              (or (getf entry :package) "?")
              (getf entry :duration-ms)
              (getf entry :approval))
      (format out "  form: ~a~%" (or (getf entry :form) ""))
      (when (getf entry :printed)
        (format out "  => ~a~%" (getf entry :printed)))
      (when (getf entry :condition)
        (format out "  !! ~a~%" (getf entry :condition)))
      (when (and (getf entry :output)
                 (plusp (length (getf entry :output))))
        (format out "  out: ~a~%" (getf entry :output))))))

;;; --- SF1: source outline / form lookup / whole-form replacement -------------

(defun %lisp-source-outline-text (row)
  (with-output-to-string (out)
    (format out "~a  revision ~a  package ~a~%"
            (or (getf row :path) "（当前页）")
            (getf row :revision)
            (or (getf row :package) "CL-USER"))
    (when (getf row :unreadable-at)
      (format out "!! 字符 ~a 之后读不下去；后面的 form 没有索引~%"
              (getf row :unreadable-at)))
    (dolist (form (getf row :forms))
      (format out "[~a] ~a~@[ ~a~]  L~a-~a  ~a-~a~%"
              (getf form :index)
              (getf form :kind)
              (getf form :name)
              (getf form :start-line) (getf form :end-line)
              (getf form :start) (getf form :end)))
    (unless (getf row :forms)
      (format out "（没有顶层 form）~%"))))

(defun %lisp-source-form-text (row)
  (if (null row)
      "没有找到这个 form。"
      (with-output-to-string (out)
        (format out "[~a] ~a~@[ ~a~]  ~a-~a~%~a"
                (getf row :index)
                (getf row :kind)
                (getf row :name)
                (getf row :start) (getf row :end)
                (or (getf row :text) "")))))

(defun %restart-required-condition-p (condition)
  "Is CONDITION the platform's LOAD-RESTART-REQUIRED class? (dynamic, no read-time dep)"
  (let* ((package (find-package "EIKONAL.EDITOR.PLATFORM"))
         (symbol (and package (find-symbol "LOAD-RESTART-REQUIRED" package)))
         (class (and symbol (find-class symbol nil))))
    (and class (typep condition class))))

(defun %restart-required-condition-slot (condition name)
  (let* ((package (find-package "EIKONAL.EDITOR.PLATFORM"))
         (symbol (and package (find-symbol name package))))
    (and symbol (fboundp symbol) (funcall symbol condition))))

(defun %restart-required-text (&key condition path operator reason pending)
  "Render a structural refusal as a pending, structured turn state.

The historical condition report (and socket callers) still say
RUNTIME_COMPILE_REFUSED; the agent-facing tool result must say what actually
happened: source is on disk, the image did not load it, restart is required,
and here are the affected files plus the verification still owed."
  (let* ((path (or path
                   (and condition
                        (%restart-required-condition-slot
                         condition "LOAD-RESTART-REQUIRED-PATH"))))
         (operator (or operator
                       (and condition
                            (%restart-required-condition-slot
                             condition "LOAD-RESTART-REQUIRED-OPERATOR"))))
         (reason (or reason
                     (and condition
                          (%restart-required-condition-slot
                           condition "LOAD-RESTART-REQUIRED-REASON"))))
         (pending (or pending
                      (eikonal.selfmod:selfmod-pending-restart-state)))
         (targets (getf pending :targets))
         (pending-verification (getf pending :pending-verification)))
    (with-output-to-string (out)
      (format out "RESTART_REQUIRED: ~@[~a ~]顶层有 (~a ...)~@[：~a~]。~%"
              path operator reason)
      (format out "status: :restart-required — 文件改动在盘上/已保存，当前 image 未装载这些结构定义；这不是普通装载失败。~%")
      (when path
        (format out "affected file: ~a~%" path))
      (when targets
        (format out "pending files: ~{~a~^, ~}~%" targets))
      (when pending-verification
        (format out "pending verification: ~{~a~^; ~}~%" pending-verification))
      (format out "next: 不要在这个 image 里继续验证该结构定义；完成本回合并等用户重启，~%~
                  重启后执行上面的待验证项。查看完整清单：lisp-inspect {op:\"self\"} 或 ~
                  {op:\"state\"} 的 pending-restart 段。~%"))))

(defun %lisp-source-replace-text (row)
  (if (getf row :dry-run)
      (with-output-to-string (out)
        (format out "dry-run：会替换 [~a] ~a（字符 ~a-~a），没有写任何东西。~%"
                (getf row :index) (getf row :name)
                (getf row :start) (getf row :end))
        (format out "~a" (or (getf row :diff) "")))
      (with-output-to-string (out)
        (format out "~a~%" (%image-identity-line row))
        (format out "已替换 [~a] ~a（revision ~a → ~a，撤销条目 ~a）。~%"
                (getf row :index) (getf row :name)
                (getf row :revision-before) (getf row :revision-after)
                (getf row :undo-count))
        (cond
          ((getf row :save-error)
           (format out "保存失败：~a~%" (getf row :save-error)))
          ((getf row :saved)
           (format out "已保存：~a~%" (getf row :save-path))))
        (case (getf row :load-status)
          (:ok (format out "已装载：第 ~a 代~@[，定义 ~{~a~^, ~}~]~%"
                       (getf (getf row :load) :generation)
                       (getf (getf row :load) :definitions)))
          (:restart-required
           (format out "~a"
                   (%restart-required-text
                    :condition (getf row :restart-condition)
                    :path (or (getf row :save-path) (getf row :path))
                    :pending (getf row :restart-required))))
          (:failed
           (format out "装载失败：~a~%" (getf row :load-error)))
          (t nil)))))

(defun %source-path-argument (args)
  "PATH argument; NIL/empty means the current editor page."
  (let ((path (%editor-arg args "path")))
    (and (plusp (length path)) path)))

(defun %lisp-session-replay-text (row)
  (if (getf row :dry-run)
      (with-output-to-string (out)
        (format out "dry-run：会重放 ~a 条成功 form~@[（另 ~a 条被截断）~]，没有执行。~%"
                (getf row :count) (getf row :truncated))
        (dolist (entry (getf row :entries))
          (format out "[~a] ~@[~a  ~]~a~%"
                  (getf entry :index) (getf entry :package) (getf entry :form))))
      (with-output-to-string (out)
        (format out "~a：重放 ~a 条，失败 ~a，跳过 ~a~@[（遇错继续）~]~@[，被截断 ~a 条~]。~%"
                (getf row :status) (getf row :count) (getf row :failed)
                (getf row :skipped) (getf row :continue-on-error)
                (getf row :truncated))
        (dolist (entry (getf row :results))
          (format out "~a  ~@[~a  ~]~a~@[  => ~a~]~@[  !! ~a~]~%"
                  (getf entry :status)
                  (getf entry :package)
                  (getf entry :form)
                  (getf entry :printed)
                  (let ((condition (getf entry :condition)))
                    (and condition (getf condition :message)))))
        (dolist (entry (getf row :diverged))
          (format out "分歧  ~@[~a  ~]~a — ~a~%"
                  (getf entry :package) (getf entry :form)
                  (getf entry :reason))))))

(defun %lisp-checkpoint-text (row)
  (with-output-to-string (out)
    (format out "~a~%" (%image-identity-line row))
    (format out "第 ~a 代（load）~:[（装过东西）~;（冷启动）~]~@[，配方不完整（早期装载已丢）~]；~
live mutation ~a 次（不在配方里）~%"
            (getf row :generation) (getf row :cold-p) (getf row :truncated)
            (or (getf row :mutation-generation) 0))
    (format out "这是 load recipe，不是快照：restores definitions=~a globals=~a buffers=~a~%"
            (getf (getf row :restores) :definitions)
            (getf (getf row :restores) :globals)
            (getf (getf row :restores) :buffers))
    (format out "重建配方（从冷 image 按序 load）：~%")
    (dolist (step (getf row :recipe))
      (format out "  ~a ~a~%" (getf step :kind) (getf step :name)))
    (unless (getf row :recipe)
      (format out "  （空：当前就是冷 image）~%"))
    (format out "重启：~a~%（配方只恢复加载顺序，不恢复全局变量/缓冲区/结果）~%"
            (or (getf row :restart) "EIKONAL_RUN=0 ./run.sh"))))

(defun %output-records-text (row)
  "Render PLATFORM-OUTPUT-RECORDS as one readable report.

The duplicate-highlight line is the one that names the 2026-12-11 ghost: two
`:CARET` records replay as two blocks."
  (with-output-to-string (out)
    (dolist (pane (getf row :panes))
      (format out "~a  ~ax~a  scroll ~a~%"
              (string-upcase (string (or (getf pane :pane) :other)))
              (or (first (getf pane :region)) "?")
              (or (second (getf pane :region)) "?")
              (or (getf pane :scroll) "?"))
      (format out "  caret ~s  caret-rect ~s~%"
              (getf pane :caret) (getf pane :caret-rect))
      (format out "  records ~d  max-depth ~d  content-wrapper ~:[no~;yes~]~%"
              (getf pane :records) (getf pane :max-depth)
              (getf pane :content-wrapper-p))
      (dolist (kind (sort (copy-list (getf pane :kinds))
                          (lambda (left right) (> (cdr left) (cdr right)))))
        (format out "    ~a ~d~%" (car kind) (cdr kind)))
      (format out "  highlights ~d~%" (length (getf pane :highlights)))
      (dolist (highlight (getf pane :highlights))
        (format out "    ~a (~d,~d) ~dx~d  depth ~d  parent ~a~%"
                (getf highlight :role)
                (getf highlight :x) (getf highlight :y)
                (getf highlight :width) (getf highlight :height)
                (getf highlight :depth)
                (or (getf highlight :parent) "history")))
      (when (getf pane :duplicate-highlight-roles)
        (format out "!! duplicate highlights: ~{~a~^, ~} — replay draws every one (ghost)~%"
                (getf pane :duplicate-highlight-roles))))))

(defun %editor-tool-group-4 ()
  "Editor tool definitions, group 4."
  (list
(%editor-tool
          "lisp-eval"
          "Evaluate one form in this image (auto-approved; deployment gate ~
EIKONAL_AGENT_RUNTIME_WRITE)."
          (list "form"
                (list "type" "string" "required" t
                      "description" "Form to evaluate.")
                "restart"
                (list "type" "string"
                      "description" "Restart name to invoke on the first error (e.g. retry).")
                "package" (list "type" "string" "description" "Package (default CL-USER).")
                "thread"
                (list "type" "string"
                      "description" "worker (default, pure Lisp) or frame (buffers/CLIM; capped at 10s and interrupted)."
                      "enum" (vector "worker" "frame"))
                "timeout"
                (list "type" "integer"
                      "description" "Seconds before the eval is interrupted (default 15)."))
          (lambda (args exec)
            (let* ((restart (%editor-arg args "restart"))
                   (thread-name (%editor-arg args "thread"))
                   (thread (if (plusp (length thread-name))
                               (intern (string-upcase thread-name) :keyword)
                               :worker))
                   (row (%platform-query :lisp-eval
                                         (list :form (%editor-arg args "form")
                                               :restart (and (plusp (length restart)) restart)
                                               :package (%editor-arg args "package")
                                               :thread thread
                                               :timeout (let ((timeout (%platform-arg-value args "timeout")))
                                                          (and timeout (plusp timeout) timeout))
                                               :approval (live-write-approval-kind exec))
                                         exec)))
              ;; EP1 A0: the result is a stable plist, not a prose line.  Keep
              ;; one short status line for a human skimming the transcript, then
              ;; the sexp block the model can read without re-parsing prose.
              (list "text"
                    (with-output-to-string (out)
                      (let ((*print-circle* t)
                            (*print-length* 50)
                            (*print-level* 10))
                        (format out "~a~%" (%image-identity-line row))
                        (prin1 row out)))))))
(eval-batch-tool)
;;; AS1 session tools: the helpers live before %EDITOR-TOOL-GROUP-4, because a
;;; DEFUN inside this LIST would contribute its return value as an element.
(%editor-tool
 "lisp-session"
 (format nil "Show this conversation's eval session: key, package, history ~
and transcript counts.  (in-package ...) in one lisp-eval persists to the next ~
call in the same conversation; other conversations keep their own session.")
 eikonal.harness.util.json:+empty-object+
 (lambda (args exec)
   (declare (ignore args))
   (list "text" (%lisp-session-text (%platform-query :lisp-session '() exec)))))

(%editor-tool
 "lisp-transcript"
 (format nil "Read the most recent evals in this conversation, newest first: ~
form, status, package, duration, condition, output.  Reads the per-conversation ~
transcript, not the global eval-log.  Use offset/limit to page.")
 (list "limit"
       (list "type" "integer"
             "description" "Entries to return (default 20).")
       "offset"
       (list "type" "integer"
             "description" "Skip the newest N entries (default 0)."))
 (lambda (args exec)
   (multiple-value-bind (limit limit-p) (%platform-arg-value args "limit")
     (multiple-value-bind (offset offset-p) (%platform-arg-value args "offset")
       (let ((row (%platform-query
                   :lisp-transcript
                   (list :limit (and limit-p limit)
                         :offset (and offset-p offset))
                   exec)))
         (list "text" (%lisp-transcript-text row)))))))

(%editor-tool
 "lisp-session-reset"
 (format nil "Reset this conversation's eval session: package back to ~
CL-USER and history cleared.  The transcript is kept with a reset marker.  This ~
is NOT an image rollback: definitions, loaded systems and global variables ~
stay; restart the image for a clean world.")
 eikonal.harness.util.json:+empty-object+
 (lambda (args exec)
   (declare (ignore args))
   (let ((row (%platform-query :lisp-session-reset '() exec)))
     (list "text"
           (format nil "已重置会话 ~a：package 回到 CL-USER、history 清空；~
transcript 保留（~a 条，含 reset 标记）。定义 / 已加载系统 / 全局变量都没有回滚。"
                   (getf row :name)
                   (getf row :transcript-count))))))


(%editor-tool
          "lisp-session-replay"
          (format nil "Re-run this conversation's successful transcript entries, ~
oldest first (default last 20), each in the package recorded with that entry ~
(an entry whose package no longer exists is skipped as :missing-package).  This ~
is a rehearsal, not a snapshot: it evaluates the forms again through the runtime ~
write gate, records a normal transcript entry per form with source replay, and ~
answers :ok/:partial with :diverged and :truncated.  Failed/reset entries are ~
skipped.  Use dry-run to see what would run.")
          (list "limit" (list "type" "integer"
                              "description" "Entries to replay (default 20, max 20).")
                "since" (list "type" "integer"
                              "description" "Only entries at/after this universal time.")
                "dry-run" (list "type" "boolean"
                                "description" "Preview the selection, execute nothing.")
                "continue-on-error" (list "type" "boolean"
                                          "description" "Keep going after a failure (default false)."))
          (lambda (args exec)
            (multiple-value-bind (limit limit-p) (%platform-arg-value args "limit")
              (multiple-value-bind (since since-p) (%platform-arg-value args "since")
                (multiple-value-bind (dry-run dry-run-p) (%platform-arg-value args "dry-run")
                  (multiple-value-bind (continue continue-p)
                      (%platform-arg-value args "continue-on-error")
                    (let ((row (%platform-query
                                :lisp-session-replay
                                (list :limit (and limit-p limit)
                                      :since (and since-p since)
                                      :dry-run (and dry-run-p (not (null dry-run)))
                                      :continue-on-error (and continue-p (not (null continue)))
                                      :approval (live-write-approval-kind exec))
                                exec)))
                      (list "text" (%lisp-session-replay-text row)))))))))
(%editor-tool
          "lisp-load-system"
          "Load an ASDF system into this image (auto-approved; deployment gate). ~
Only eikonal* systems are accepted. The load is recorded in the image change ~
history (code-generation +1) and clears verified-generation."
          (list "system"
                (list "type" "string" "required" t
                      "description" "ASDF system name."))
          (lambda (args exec)
            (let ((row (%platform-query :lisp-load-system
                                        (list :system (%editor-arg args "system"))
                                        exec)))
              (list "text" (format nil "~a~%已加载 ~a~@[ (~a)~]，现在第 ~a 代"
                                   (%image-identity-line row)
                                   (getf row :system) (getf row :version)
                                   (getf row :generation))))))
(%editor-tool
          "lisp-load-file"
          (format nil "Load one source file into this image (auto-approved; ~
deployment gate). Only .lisp files inside the eikonal checkout, the workspace ~
(sibling checkouts), or EIKONAL_DEV_ROOTS. The file is read once with ~
IN-PACKAGE tracked per top-level form, so doc: local nicknames resolve ~
correctly. Every top-level form must be a definition (defun/defmethod/defmacro/~
defgeneric/defparameter/defvar/defconstant/in-package/declaim). Files that ~
touch classes, command tables or eval-when are refused: those need a restart. ~
DEFGENERIC lambda-list changes, bound DEFCONSTANT value changes and ~
non-whitelisted DECLAIMs also refuse with :restart-required. The result carries ~
:change and the image becomes unverified until a green run-test. A structural ~
refusal returns a structured RESTART_REQUIRED result (not a failed tool call): ~
the file stays on disk, the image does not load it, and pending files plus ~
verification remain in lisp-inspect self/state.")
          (list "file"
                (list "type" "string" "required" t
                      "description" "Path to the .lisp file.")
                "thread"
                (list "type" "string"
                      "description" "worker (default) or frame (CLIM/UI definitions)."
                      "enum" (vector "worker" "frame")))
          (lambda (args exec)
            (handler-case
                (let* ((thread-name (%editor-arg args "thread"))
                       (thread (if (plusp (length thread-name))
                                   (intern (string-upcase thread-name) :keyword)
                                   :worker))
                       (row (%platform-query :lisp-load-file
                                             (list :file (%editor-arg args "file")
                                                   :thread thread)
                                             exec)))
                  (list "text"
                        (format nil "~a~%已装载 ~a：~a 条顶层形式~@[，定义 ~{~a~^, ~}~]，现在第 ~a 代"
                                (%image-identity-line row)
                                (getf row :file) (getf row :forms)
                                (getf row :definitions) (getf row :generation))))
              (error (condition)
                (if (%restart-required-condition-p condition)
                    (list "text" (%restart-required-text :condition condition))
                    (error condition))))))
(%editor-tool
          "lisp-generation"
          "Show this image's identity: load generation, mutation generation, code ~
generation, verified generation and drift. LOAD counts load operations (load-file / ~
load-system); MUTATION counts live definition changes (lisp-compile / definition ~
evals / replay); CODE is the single behaviour generation (loads + mutations + ~
reverts); VERIFIED is the code generation last covered by a green run-test ~
{mode:\"image\"} and is cleared by any later change. DRIFT is why the image is no ~
longer the cold source image (:none :loads :evals :tests :replay :reverted). ~
0/0/none is the cold source image; anything else needs a restart to return to it ~
(there is no in-image rollback)."
          eikonal.harness.util.json:+empty-object+
          (lambda (args exec)
            (declare (ignore args))
            (let ((row (%platform-query :lisp-generation '() exec)))
              (list "text"
                    (format nil "~a~%load 第 ~a 代~:[（装过东西；重启回到源码那一代）~;（冷启动）~]，~
mutation ~a 次，drift ~a~@[，suspect：~a（建议重启）~]~%，code 第 ~a 代，verified ~a~@[~%~{  ~a ~a~}~]"
                            (%image-identity-line row)
                            (getf row :generation)
                            (getf row :cold-p)
                            (or (getf row :mutation-generation) 0)
                            (or (getf row :drift) :none)
                            (getf (getf row :suspect) :reason)
                            (or (getf row :code-generation) 0)
                            (or (getf row :verified-generation) "未验证")
                            (loop for load in (getf row :loads)
                                  append (list (getf load :kind) (getf load :name))))))))

(%editor-tool
          "lisp-checkpoint"
          "Show the current image generation, the full (bounded) load history, ~
and an ordered recipe that rebuilds this generation from a cold image.  A ~
truncated recipe starts too late: restart and rebuild instead of trusting it.  ~
The recipe restores load order only, not global state."
          eikonal.harness.util.json:+empty-object+
          (lambda (args exec)
            (declare (ignore args))
            (let ((row (%platform-query :lisp-checkpoint '() exec)))
              (list "text" (%lisp-checkpoint-text row)))))
(%editor-tool
          "editor-call-command"
          (format nil "Run one agent-callable editor command by name (same path as ~
M-x). Pass the single required argument as a string when the command needs ~
one. Only commands whose definition declares :agent-callable :yes/ ~
:conditional can run; everything else is refused (fail-closed).")
          (list "name"
                (list "type" "string" "required" t
                      "description" "User command name as used by M-x.")
                "argument"
                (list "type" "string"
                      "description" "Optional single required argument.")
                "recovery"
                (list "type" "string"
                      "description" (format nil "Optional restart name from a previous ~
failed call (e.g. overwrite, save-as, allow-once): the same command is re-run ~
and that restart is invoked at the failure point.")))
          (lambda (args exec)
            (let ((argument (%editor-arg args "argument"))
                  (recovery (%editor-arg args "recovery")))
              (let ((row (%platform-query
                          :call-command
                          (list :name (%editor-arg args "name")
                                :args (if (plusp (length argument))
                                          (list argument)
                                          '())
                                :recovery (and (plusp (length recovery))
                                               recovery))
                          exec)))
                (list "text"
                      (format nil "已执行 ~a。~@[~%这个命令进入撤销组：可 editor-undo。~]"
                              (getf row :command)
                              (getf row :undo-group)))))))
(%editor-tool
          "editor-present"
          (format nil "Present a block in the chat transcript as a clickable ~
presentation. PATH is the same block path used by editor commands (e.g. ~
'3' or '0.1.2'); the user can click the resulting chat link to select the ~
block. Use this when the answer refers to a specific document block instead ~
of pasting its text.")
          (list "path"
                (list "type" "string" "required" t
                      "description" "Block path, as accepted by editor commands."))
          (lambda (args exec)
            (let* ((path (%editor-arg args "path"))
                   (row (%platform-query
                         :call-command
                         (list :name "present-block" :args (list path))
                         exec))
                   (id (getf row :value)))
              (list "text"
                    (with-output-to-string (out)
                      (format out "已呈现块 ~a~@[（handle ~a）~]。" path id)
                      (when id
                        (format out "~%presented ~s~%" (list :block path :handle id))))))))

(%editor-tool
          "lisp-source-outline"
          (format nil "List the top-level forms of a Lisp source file or buffer: ~
index, kind, name, package, line range and character offsets. PATH may be a path ~
or buffer name; omit it for the current page. Uses the editor's reader with ~
*read-eval* off and evaluates nothing. The revision it answers is what ~
lisp-source {op:\"replace-form\"} expects.")
          (list "path"
                (list "type" "string"
                      "description" "File path or buffer name (default: current page)."))
          (lambda (args exec)
            (let ((row (%platform-query
                        :lisp-source-outline
                        (list :path (%source-path-argument args))
                        exec)))
              (list "text" (%lisp-source-outline-text row)))))
(%editor-tool
          "lisp-source-form"
          (format nil "Show one top-level form of a Lisp source file or buffer: ~
its outline row plus the exact source text. Select it by NAME (must be unique) ~
or by 0-based INDEX from lisp-inspect {op:\"source-outline\"}.")
          (list "path"
                (list "type" "string"
                      "description" "File path or buffer name (default: current page).")
                "name" (list "type" "string" "description" "Form name (unique).")
                "index" (list "type" "integer" "description" "0-based form index."))
          (lambda (args exec)
            (multiple-value-bind (index index-p) (%platform-arg-value args "index")
              (let ((row (%platform-query
                          :lisp-source-form
                          (list :path (%source-path-argument args)
                                :name (let ((name (%editor-arg args "name")))
                                        (and (plusp (length name)) name))
                                :index (and index-p index))
                          exec)))
                (list "text" (%lisp-source-form-text row))))))
(%editor-tool
          "lisp-source-replace-form"
          (format nil "Replace one whole top-level form of a Lisp source file or ~
buffer. REVISION is mandatory: the revision from lisp-inspect {op:\"source-outline\"} (an open ~
buffer) or its file stamp (a file that is not open; it is opened first, never ~
written directly). NEW-TEXT must be exactly one form; reading uses *read-eval* ~
off. DRY-RUN previews the diff without writing. One transaction, one undo entry. ~
LOAD:true is the default self-development path: replace one form, load it, then ~
run-test {mode:\"image\"}; the image stays unverified until that test is green.")
          (list "path"
                (list "type" "string"
                      "description" "File path or buffer name (default: current page).")
                "name" (list "type" "string" "description" "Form name (unique).")
                "index" (list "type" "integer" "description" "0-based form index.")
                "new-text" (list "type" "string" "required" t
                                 "description" "Replacement source text (exactly one form).")
                "revision" (list "type" "integer" "required" t
                                 "description" "Revision from lisp-inspect {op:\"source-outline\"}.")
                "dry-run" (list "type" "boolean"
                                "description" "Preview only (default false).")
                "save" (list "type" "boolean"
                             "description" "Save the edited buffer to disk before returning.")
                "load" (list "type" "boolean"
                             "description" "Load the saved file into this image (implies save)."))
          (lambda (args exec)
            (multiple-value-bind (index index-p) (%platform-arg-value args "index")
              (multiple-value-bind (dry-run dry-run-p)
                  (%platform-arg-value args "dry-run")
                (multiple-value-bind (save save-p) (%platform-arg-value args "save")
                  (multiple-value-bind (load load-p) (%platform-arg-value args "load")
                    (let ((row (%platform-query
                                :lisp-source-replace-form
                                (list :path (%source-path-argument args)
                                      :new-text (%editor-arg args "new-text")
                                      :name (let ((name (%editor-arg args "name")))
                                              (and (plusp (length name)) name))
                                      :index (and index-p index)
                                      :revision (%platform-arg-value args "revision")
                                      :dry-run (and dry-run-p (not (null dry-run)))
                                      :save (and save-p (not (null save)))
                                      :load (and load-p (not (null load))))
                                exec)))
                      (list "text" (%lisp-source-replace-text row)))))))))
(%editor-tool
          "lisp-source-write-file"
          "Replace the whole of a Lisp source file or buffer with TEXT, through ~
the editor's document transaction. LOAD loads only the replaced form; use
lisp-load load-file/compile-load to reload a whole file. REVISION is mandatory (outline revision for ~
an open buffer, file stamp for a not-open file; it is opened first, never ~
written directly). DRY-RUN previews. SAVE saves the buffer; LOAD implies SAVE ~
and loads the whole file into this image; structural changes return
:restart-required."
          (list "path"
                (list "type" "string"
                      "description" "File path or buffer name (default: current page).")
                "text" (list "type" "string" "required" t
                             "description" "Full replacement text.")
                "revision" (list "type" "integer" "required" t
                                 "description" "Revision from lisp-inspect {op:\"source-outline\"}.")
                "dry-run" (list "type" "boolean"
                                "description" "Preview only (default false).")
                "save" (list "type" "boolean"
                             "description" "Save the buffer to disk.")
                "load" (list "type" "boolean"
                             "description" "Load the saved file (implies save)."))
          (lambda (args exec)
            (multiple-value-bind (dry-run dry-run-p) (%platform-arg-value args "dry-run")
              (multiple-value-bind (save save-p) (%platform-arg-value args "save")
                (multiple-value-bind (load load-p) (%platform-arg-value args "load")
                  (let ((row (%platform-query
                              :lisp-source-write-file
                              (list :path (%source-path-argument args)
                                    :text (%editor-arg args "text")
                                    :revision (%platform-arg-value args "revision")
                                    :dry-run (and dry-run-p (not (null dry-run)))
                                    :save (and save-p (not (null save)))
                                    :load (and load-p (not (null load))))
                              exec)))
                    (list "text"
                          (with-output-to-string (out)
                            (if (getf row :dry-run)
                                (progn
                                  (format out "dry-run：会整文件替换 ~a，没有写任何东西。~%"
                                          (or (getf row :path) "（当前页）"))
                                  (format out "~a" (or (getf row :diff) "")))
                                (progn
                                  (format out "已整文件替换 ~a（revision ~a → ~a）。~%"
                                          (or (getf row :path) "（当前页）")
                                          (getf row :revision-before)
                                          (getf row :revision-after))
                                  (cond
                                    ((getf row :save-error)
                                     (format out "保存失败：~a~%" (getf row :save-error)))
                                    ((getf row :saved)
                                     (format out "已保存：~a~%" (getf row :save-path))))
                                  (case (getf row :load-status)
                                    (:ok (format out "已装载：第 ~a 代~%"
                                                 (getf (getf row :load) :generation)))
                                    (:restart-required
                                     (format out "~a"
                                             (%restart-required-text
                                              :condition (getf row :restart-condition)
                                              :path (or (getf row :save-path)
                                                        (getf row :path))
                                              :pending (getf row :restart-required))))
                                    (:failed
                                     (format out "装载失败：~a~%" (getf row :load-error)))
                                    (t nil))))))))))))
(%editor-tool
          "editor-document"
          "Summarize the current document: node kind counts, objects, revision, ~
dirty state. FULL also lists nodes (up to LIMIT)."
          (list "full"
                (list "type" "boolean"
                      "description" "Also list each node (default false).")
                "limit"
                (list "type" "integer"
                      "description" "Maximum nodes to list when full (default 200)."))
          (lambda (args exec)
            (multiple-value-bind (full present) (%platform-arg-value args "full")
              (multiple-value-bind (limit limit-p) (%platform-arg-value args "limit")
                (declare (ignore limit-p))
                (list "text"
                      (%editor-document-text-with-revision
                       (%platform-query :document
                                        (list :full (and present (not (null full)))
                                              :limit limit)
                                        exec)))))))
(%editor-tool
          "editor-records"
          "Inspect a pane's retained output-record tree: record count, maximum depth,
record-kind counts, and every caret/selection highlight record with its position,
depth, and parent. Duplicate highlight roles are the direct evidence of a caret
ghost; use this instead of comparing screenshots pixel by pixel. PANE: current
(default, the focused caret pane), transcript, input, editor, or all."
          (list "pane"
                (list "type" "string"
                      "description" "Pane to inspect (default current)."
                      "enum" (vector "current" "transcript" "input" "editor" "all")))
          (lambda (args exec)
            (let* ((raw (%editor-arg args "pane"))
                   (pane (if (plusp (length raw))
                             (intern (string-upcase raw) :keyword)
                             :current)))
              (list "text"
                    (%output-records-text
                     (%platform-query :output-records (list :pane pane) exec))))))
))

;;; ---------------------------------------------------------------------------
;;; Live UI state and synthetic input (2026-12-11)
;;; ---------------------------------------------------------------------------
;;;
;;; Named builders added by REGISTER-EDITOR-TOOLS when a bridge is active, not
;;; members of a group list: both need a window, and a headless deployment must
;;; not see a tool that cannot work.

(defun %platform-ui-call (name &rest args)
  "Call an EIKONAL.EDITOR.PLATFORM function through the symbol, not a package
reference: this system also loads in a bare harness image with no editor, where
the platform package does not exist and a compile-time reference would break the
whole backend."
  (let* ((package (find-package "EIKONAL.EDITOR.PLATFORM"))
         (symbol (and package (find-symbol name package))))
    (unless (and symbol (fboundp symbol))
      (error "This image has no editor platform (~a)." name))
    (apply (symbol-function symbol) args)))

(defun %editor-input-pane-arg (args)
  (let ((raw (%editor-arg args "pane")))
    (if (plusp (length raw))
        (intern (string-upcase raw) :keyword)
        nil)))

(defun %editor-state-pane-arg (args)
  "PANE for editor-state: :ALL is the same as omitting the filter."
  (let ((pane (%editor-input-pane-arg args)))
    (and (not (eq pane :all)) pane)))

(defun %editor-input-object-arg (args key fields)
  (multiple-value-bind (raw present) (%platform-arg-value args key)
    (when present
      (loop for field in fields
            append (list (intern (string-upcase field) :keyword)
                         (nth-value 0 (eikonal.harness.util.json:json-object-field
                                       raw field)))))))

(defun %editor-input-number-arg (args key default)
  (multiple-value-bind (value present) (%platform-arg-value args key)
    (if present value default)))

(defun %editor-input-boolean-arg (args key)
  (multiple-value-bind (value present) (%platform-arg-value args key)
    (and present (not (null value)))))

(defun %editor-tool-state-definition ()
  "The read-only `editor-state' tool: focus, panes, caret/scroll, overlays."
  (%editor-tool
   "editor-state"
   "Show the live UI state: window/layout, focus, page, per-pane caret/scroll/selection, chat state, overlays and the input trace. The caret is the focused pane's; editor-selection reads the editor pane only."
   (list "pane"
         (list "type" "string"
               "description" "transcript, input, editor, current (focused pane), or all (default: all panes)."
               "enum" (vector "all" "current" "transcript" "input" "editor"))
         "trace"
         (list "type" "integer"
               "description" "Input-trace entries to include (default 20)."))
   (lambda (args exec)
     (list "text"
           (%platform-ui-call
            "PLATFORM-UI-STATE-TEXT"
            (%platform-query :ui-state
                             (list :pane (%editor-state-pane-arg args)
                                   :records t
                                   :trace (%editor-input-number-arg args "trace" 20))
                             exec))))))

(defun %editor-tool-scene-definition ()
  "The read-only `editor-scene' tool: image + UI target in one call."
  (%editor-tool
   "editor-scene"
   "Identify the live target in one call: image boot mode/id/drift/unverified, window/layout/focus, page, per-pane caret/scroll, composer card/input geometry and the task bar. Use this before judging a UI or repaint claim; a hot-loaded image and a cold start are different targets."
   eikonal.harness.util.json:+empty-object+
   (lambda (args exec)
     (declare (ignore args))
     (list "text"
           (%platform-ui-call "PLATFORM-SCENE-TEXT"
                              (%platform-query :scene '() exec))))))

(defun %editor-tool-paint-trace-definition ()
  "The read-only `editor-paint-trace' tool: who painted which rect last."
  (%editor-tool
   "editor-paint-trace"
   "Show the last paint decisions on the live frame: thread, pane, kind (refresh/partial/expose), entry point and dirty region, plus the newest entry per pane/region (the last writer). Deferred entries mean a worker thread asked and the frame thread drew. Use it with editor-scene's frame geometry when a rectangle looks erased - it answers who erased it instead of guessing."
   (list "limit"
         (list "type" "integer"
               "description" "Max entries (default 50)."))
   (lambda (args exec)
     (list "text"
           (%platform-ui-call
            "PLATFORM-PAINT-TRACE-TEXT"
            (%platform-query :paint-trace
                             (list :limit (%editor-input-number-arg args "limit" 50))
                             exec))))))

(defun %editor-tool-paint-report-definition ()
  "The read-only `editor-paint-report' tool: painted vs presented in one call."
  (%editor-tool
   "editor-paint-report"
   "Answer the ghost-class question in one call: PAINTED rects (the newest paint-trace entry per pane, mapped to window coordinates), PRESENTED rects (what the SDL staging step actually copied for the window), the NOTIFY union (renderer dirty rectangles) and UNPRESENTED = painted but never presented. Paint recorder is off by default: pass enable:true first, do the gesture (editor-act input), then call again to read. clear:true drops retained entries. Rectangles are compared, never inferred pixels."
   (list "limit"
         (list "type" "integer"
               "description" "Max entries per side (default 200).")
         "enable"
         (list "type" "boolean"
               "description" "Start the paint recorder (clears old entries) before reporting.")
         "clear"
         (list "type" "boolean"
               "description" "Drop retained recorder entries."))
   (lambda (args exec)
     (flet ((flag (key)
              (multiple-value-bind (value present)
                  (%platform-arg-value args key)
                (and present (not (null value))))))
       (list "text"
             (%platform-ui-call
              "PLATFORM-PAINT-REPORT-TEXT"
              (%platform-query
               :paint-report
               (list :limit (%editor-input-number-arg args "limit" 200)
                     :enable (flag "enable")
                     :clear (flag "clear"))
               exec)))))))

(defun %editor-tool-input-definition ()
  "The write-class `editor-input' tool: real SDL keys/text/click/wheel."
  (%editor-tool
   "editor-input"
   "Press real SDL keys, type text, click or wheel on the live window and answer the before/after UI state. KEYS is space-separated (up, down, C-a, S-Tab, M-x); TEXT is committed text-input; PANE focuses a pane first; DRY_RUN only parses; RESTORE puts the target caret/scroll/focus back."
   (list "keys"
         (list "type" "string"
               "description" "Space-separated key tokens, e.g. \"up up C-a\".")
         "text"
         (list "type" "string"
               "description" "Text to commit (SDL text-input, CJK included).")
         "click"
         (list "type" "object" "additionalProperties" t
               "description" "Pointer click {x,y,button}.")
         "wheel"
         (list "type" "object" "additionalProperties" t
               "description" "Wheel deltas {dx,dy}.")
         "pane"
         (list "type" "string"
               "description" "Focus this pane before sending."
               "enum" (vector "transcript" "input" "editor"))
         "settle_ms"
         (list "type" "integer"
               "description" "Quiet window between state polls (default 40).")
         "timeout_ms"
         (list "type" "integer"
               "description" "Settle timeout (default 2000).")
         "dry_run"
         (list "type" "boolean"
               "description" "Parse and report without touching the window.")
         "restore"
         (list "type" "boolean"
               "description" "Restore the target caret/scroll/focus afterwards.")
         "steps"
         (list "type" "boolean"
               "description" "Per-key screen trajectory: push one key, settle, record the caret screen rect/scroll."))
   (lambda (args exec)
     (list "text"
           (%platform-ui-call "PLATFORM-INPUT-TEXT"
            (%platform-query :input-simulate
                             (list :keys (%editor-arg args "keys")
                                   :text (%editor-arg args "text")
                                   :click (%editor-input-object-arg args "click" '("x" "y" "button"))
                                   :wheel (%editor-input-object-arg args "wheel" '("dx" "dy"))
                                   :pane (%editor-input-pane-arg args)
                                   :settle-ms (%editor-input-number-arg args "settle_ms" 40)
                                   :timeout-ms (%editor-input-number-arg args "timeout_ms" 2000)
                                   :dry-run (%editor-input-boolean-arg args "dry_run")
                                   :restore (%editor-input-boolean-arg args "restore")
                                   :steps (%editor-input-boolean-arg args "steps"))
                             exec))))))

;;; ---------------------------------------------------------------------------
;;; Dev probe runner (process tool, 2026-12-11)
;;; ---------------------------------------------------------------------------

(defun %dev-probes-directory ()
  "The eikonal checkout's dev/probes, even when the agent cwd is the workspace.

In the self-dev editor the process cwd is the workspace root (the parent of the
checkout), so resolving dev/probes from cwd alone made run-probe work only from
a shell inside eikonal.  Prefer the platform's checkout root; fall back to cwd
for a harness-only caller."
  (let* ((package (find-package "EIKONAL.EDITOR.PLATFORM"))
         (symbol (and package (find-symbol "PLATFORM-EIKONAL-ROOT" package)))
         (root (or (and symbol (fboundp symbol)
                        ; swallow-ok: 开发探针目录探测；失败回落 cwd
                        (ignore-errors (funcall symbol)))
                   ; swallow-ok: 开发探针目录探测；失败回落 cwd
                   (ignore-errors (uiop:getcwd))))
         (dir (and root (merge-pathnames "dev/probes/" root))))
    (when (and dir (probe-file dir)) dir)))

(defun %safe-probe-name-p (name)
  (and (stringp name)
       (plusp (length name))
       (every (lambda (char)
                (or (alphanumericp char)
                    (find char "-_.")))
              name)
       (let ((suffix ".lisp"))
         (and (> (length name) (length suffix))
              (string= suffix name :start2 (- (length name) (length suffix)))))))

(defun %safe-probe-env-p (env)
  (every (lambda (token)
           (and (plusp (length token))
                (find #\= token)
                (every (lambda (char)
                         (or (alphanumericp char)
                             (find char "=_./-:,")))
                       token)))
         (uiop:split-string env)))

;;; ---------------------------------------------------------------------------
;;; read-only git for the verifier (VR1 S1)
;;; ---------------------------------------------------------------------------
;;;
;;; The verifier could not read history or diff, so it had to take the parent
;;; agent's word for "the probe is red on the parent".  This is a bounded,
;;; whitelisted query surface; it cannot checkout/commit/reset/clean/stash/
;;; worktree/config/push, and it never goes through a shell.

(defparameter +git-query-ops+
  '("show" "log" "diff" "rev-parse" "status" "ls-tree")
  "The only git subcommands the read-only query surface accepts.")

(defun %path-prefix-p (prefix path)
  "True when PATH's namestring starts with PREFIX (both directory pathnames)."
  (let ((prefix (string-downcase (namestring (uiop:ensure-directory-pathname prefix))))
        (path (string-downcase (namestring path))))
    (and (>= (length path) (length prefix))
         (string= prefix path :end2 (length prefix)))))

(defun %git-query-root ()
  "The eikonal checkout, or the process cwd when the platform is absent."
  (or (%platform-call "PLATFORM-EIKONAL-ROOT") (uiop:getcwd)))

(defun %git-query-path (path)
  "PATH as a directory inside the workspace/repo; signals outside it."
  (let* ((root (%git-query-root))
         (workspace (or (%platform-call "PLATFORM-WORKSPACE-ROOT") root))
         (directory (uiop:ensure-directory-pathname
                     (if (and path (plusp (length path))) path root))))
    (unless (%path-prefix-p workspace directory)
      (error "GIT_PATH_OUTSIDE_WORKSPACE: ~a is outside ~a" directory workspace))
    directory))

(defun %git-bounded-text (text limit)
  "Bound TEXT to LIMIT lines and ~64 KiB before it reaches the model."
  (let* ((text (if (> (length text) 65536)
                   (concatenate 'string (subseq text 0 65536)
                                (format nil "~%... [truncated at 64 KiB]~%"))
                   text))
         (lines (uiop:split-string text :separator '(#\Newline)))
         (kept (if (> (length lines) limit) (subseq lines 0 limit) lines)))
    (with-output-to-string (out)
      (dolist (line kept)
        (write-string line out)
        (terpri out))
      (when (> (length lines) limit)
        (format out "... [truncated ~d lines]~%" (- (length lines) limit))))))

(defun %run-git-query (op rev file path limit)
  "Run one read-only git query and return bounded text."
  (let* ((op (string-downcase (or op "")))
         (rev (and rev (plusp (length rev)) rev))
         (file (and file (plusp (length file)) file))
         (limit (max 1 (min 1000 (or limit 400))))
         (directory (%git-query-path path)))
    (unless (member op +git-query-ops+ :test #'string=)
      (error "GIT_OP_REFUSED: ~s is not one of ~{~a~^, ~}"
             op +git-query-ops+))
    (when (and rev (char= (char rev 0) #\-))
      (error "GIT_REV_REFUSED: a revision may not start with '-' (~s)" rev))
    (let ((args (cond
                  ((string= op "show")
                   (append (list "show" (or rev "HEAD"))
                           (when file (list "--" file))))
                  ((string= op "log")
                   (append (list "log" "--oneline"
                                 (format nil "-n~d" limit)
                                 (or rev "HEAD"))
                           (when file (list "--" file))))
                  ((string= op "diff")
                   (if rev
                       (append (list "diff" rev)
                               (when file (list "--" file)))
                       (append (list "diff" "HEAD^" "HEAD")
                               (when file (list "--" file)))))
                  ((string= op "rev-parse")
                   (list "rev-parse" "--short" (or rev "HEAD")))
                  ((string= op "status")
                   (list "status" "--porcelain" "-uno"))
                  ((string= op "ls-tree")
                   (append (list "ls-tree" "-r" "--name-only" (or rev "HEAD"))
                           (when file (list "--" file))))
                  (t (error "GIT_OP_REFUSED: ~s" op)))))
      (let ((output (uiop:run-program
                     (append (list "git" "-C" (namestring directory)) args)
                     :output '(:string :stripped t)
                     :error-output :output
                     :ignore-error-status t)))
        (%git-bounded-text (or output "") limit)))))

(defun %lisp-git-definition ()
  "The `git' op behind lisp-inspect (VR1 S1); read-only and bounded."
  (%editor-tool
   "lisp-git"
   "Read-only git history/diff inside the workspace. query: show/log/diff/rev-parse/status/ls-tree. No checkout, commit, reset, clean, stash, worktree, config or push; output is bounded."
   (list "query"
         (list "type" "string" "required" t
               "description" "Read-only git subcommand."
               "enum" (coerce +git-query-ops+ 'vector))
         "rev"
         (list "type" "string"
               "description" "Revision for show/log/diff/rev-parse/ls-tree (default HEAD; diff defaults to HEAD^ HEAD).")
         "file"
         (list "type" "string"
               "description" "Optional path relative to the repository, after a literal --.")
         "path"
         (list "type" "string"
               "description" "Repository directory to query (default eikonal checkout).")
         "limit"
         (list "type" "integer"
               "description" "Maximum output lines (default 400, max 1000)."))
   (lambda (args exec)
     (declare (ignore exec))
     (multiple-value-bind (limit present)
         (%platform-arg-value args "limit")
       (list "text"
             (%run-git-query (%editor-arg args "query")
                             (%editor-arg args "rev")
                             (%editor-arg args "file")
                             (%editor-arg args "path")
                             (and present limit)))))))

(defun %probe-checkout-root ()
  (or (%platform-call "PLATFORM-EIKONAL-ROOT") (uiop:getcwd)))

(defun %probe-workspace-root ()
  (or (%platform-call "PLATFORM-WORKSPACE-ROOT")
      (uiop:pathname-parent-directory-pathname (%probe-checkout-root))))

(defun %probe-state-root ()
  "run-probe 的 worktree/state 临时根：`<tmp>/eikonal/`（通常 /tmp/eikonal/）。"
  ; swallow-ok: 状态目录探测；失败回落默认
  (or (ignore-errors (eikonal.chat:chat-temp-directory))
      (merge-pathnames "eikonal/" (uiop:temporary-directory))))

;;; --- S4: cache parent worktrees by commit (2026-12-11) ------------------
;;;
;;; 每次 run-probe {rev} 都重建 worktree + 冷编译（实测 46s），而 revision 是不可变
;;; 的：同一 SHA 的第二次验收没有理由再建一遍。worktree 留在临时目录里，按 SHA
;;; 命名；探针文件每次从当前 checkout 覆盖（所以探针改动仍然生效），fasl 留着。
;;; 上限与 TTL 防泄漏，`run-probe {prune:true}` 是显式清理入口。

(defparameter +probe-worktree-ttl-default+ (* 7 24 60 60)
  "缓存的父提交 worktree 多久没用就删（秒）；EIKONAL_PROBE_WORKTREE_TTL_SECONDS 覆盖。")

(defparameter +probe-worktree-max-default+ 8
  "最多保留几个缓存 worktree；EIKONAL_PROBE_WORKTREE_MAX 覆盖。")

(defun %probe-worktree-setting (name default minimum)
  "读 NAME 环境变量的非负整数，坏值/空值回 DEFAULT。"
  (let ((value (uiop:getenv name)))
    (if (or (null value) (zerop (length value)))
        default
        (multiple-value-bind (parsed end)
            (parse-integer value :junk-allowed t)
          (if (and parsed (= end (length value)) (>= parsed minimum))
              parsed
              default)))))

(defun %probe-worktree-root ()
  (merge-pathnames "verify-worktrees/" (%probe-state-root)))

(defun %probe-worktree-stamp (dir)
  (merge-pathnames ".eikonal-probe-used" dir))

(defun %probe-worktree-age (dir)
  "DIR 的最近使用时间（universal time），没有 stamp 就退回目录 mtime。"
  ; swallow-ok: mtime 探测是可选元数据
  (or (ignore-errors (file-write-date (%probe-worktree-stamp dir)))
      ; swallow-ok: mtime 探测是可选元数据
      (ignore-errors (file-write-date dir))
      0))

(defun %probe-touch-worktree (dir)
  "记下 DIR 刚被用过，供 TTL/容量回收。"
  ; swallow-ok: 更新 worktree 时间戳是可选元数据
  (ignore-errors
    (with-open-file (out (%probe-worktree-stamp dir)
                         :direction :output :if-exists :supersede
                         :if-does-not-exist :create :external-format :utf-8)
      (format out "~d~%" (get-universal-time))))
  dir)

(defun %probe-remove-worktree (dir)
  "删掉 DIR 的 worktree 注册与目录；只接受 verify-worktrees 下的路径。"
  (let ((root (%probe-worktree-root)))
    (when (%path-prefix-p root dir)
      ; swallow-ok: 清理临时 worktree/目录；失败下次重试
      (ignore-errors
        (uiop:run-program
         (list "git" "-C" (namestring (%probe-checkout-root))
               "worktree" "remove" "--force" (namestring dir))
         :output '(:string :stripped t) :error-output :output
         :ignore-error-status t))
      (when (uiop:directory-exists-p dir)
        ; swallow-ok: 清理临时 worktree/目录；失败下次重试
        (ignore-errors (uiop:delete-directory-tree dir :validate t)))
      t)))

(defun %probe-worktree-fresh-p (dir sha)
  "DIR 已经是 SHA 的 detached worktree 且仍然可读吗？"
  (and (uiop:directory-exists-p dir)
       (probe-file (merge-pathnames "dev/probes/" dir))
       (let ((head (string-trim
                    '(#\Space #\Tab #\Newline #\Return)
                    (or (uiop:run-program
                         (list "git" "-C" (namestring dir) "rev-parse" "HEAD")
                         :output '(:string :stripped t) :ignore-error-status t)
                        ""))))
         (and (plusp (length head)) (string= head sha)))))

(defun %probe-prune-worktrees (&key force)
  "按 TTL 与容量上限清理缓存 worktree；FORCE 时全删。返回可读摘要。"
  (let* ((root (%probe-worktree-root))
         (dirs (and (uiop:directory-exists-p root) (uiop:subdirectories root)))
         (ttl (%probe-worktree-setting "EIKONAL_PROBE_WORKTREE_TTL_SECONDS"
                                       +probe-worktree-ttl-default+ 0))
         (max (%probe-worktree-setting "EIKONAL_PROBE_WORKTREE_MAX"
                                       +probe-worktree-max-default+ 1))
         (now (get-universal-time))
         (entries (mapcar (lambda (dir) (cons (%probe-worktree-age dir) dir)) dirs))
         (sorted (sort entries #'> :key #'car))
         (removed 0))
    (loop for (age . dir) in sorted
          for index from 0
          when (or force
                   (> (- now age) ttl)
                   (>= index max))
            do (when (%probe-remove-worktree dir) (incf removed)))
    ; swallow-ok: 清理临时 worktree/目录；失败下次重试
    (ignore-errors
      (uiop:run-program (list "git" "-C" (namestring (%probe-checkout-root))
                              "worktree" "prune")
                        :output '(:string :stripped t) :ignore-error-status t))
    (format nil "probe-worktrees: removed ~d, kept ~d (root ~a; ttl ~ds, max ~d)~%"
            removed (- (length dirs) removed) (namestring root) ttl max)))

(defun %probe-worktree (rev)
  "REV 的 detached worktree，复用同一 SHA 的缓存；返回 (VALUES SHA DIR REUSED-P)。"
  (let* ((root (%probe-checkout-root))
         (rev (string-trim " " rev))
         (spec (format nil "~a^{commit}" rev))
         (sha (string-trim
               '(#\Space #\Tab #\Newline #\Return)
               (or (uiop:run-program
                    (list "git" "-C" (namestring root) "rev-parse" "--verify" spec)
                    :output '(:string :stripped t) :ignore-error-status t)
                   ""))))
    (when (zerop (length sha))
      (error "PROBE_REV_UNRESOLVED: git cannot resolve ~s" rev))
    (let ((dir (merge-pathnames (format nil "~a/" sha) (%probe-worktree-root))))
      (%probe-prune-worktrees)
      (ensure-directories-exist (merge-pathnames "verify-worktrees/"
                                                 (%probe-state-root)))
      (if (%probe-worktree-fresh-p dir sha)
          (values sha (%probe-touch-worktree dir) t)
          (progn
            (when (uiop:directory-exists-p dir)
              (%probe-remove-worktree dir))
            (let ((output (uiop:run-program
                           (list "git" "-C" (namestring root)
                                 "worktree" "add" "--detach" (namestring dir) sha)
                           :output '(:string :stripped t)
                           :error-output :output
                           :ignore-error-status t)))
              (unless (probe-file (merge-pathnames "dev/probes/" dir))
                (error "PROBE_WORKTREE_FAILED: ~a" output)))
            (values sha (%probe-touch-worktree dir) nil))))))

(defun %probe-copy-current (name worktree)
  "Copy the HEAD probe into WORKTREE so the same probe runs on parent code."
  (let* ((src (merge-pathnames (format nil "dev/probes/~a" name)
                               (%probe-checkout-root)))
         (dst (merge-pathnames (format nil "dev/probes/~a" name) worktree)))
    (when (probe-file src)
      (ensure-directories-exist dst)
      (uiop:copy-file src dst)
      dst)))

(defun %probe-shell (workdir probe env seconds &key rev)
  "Run PROBE cold in WORKDIR.

SE1.2: a cold probe never shares the live image's FASL directory.  A detached
worktree already has its own fixed-content cache; a run in the live checkout
gets a fresh cache directory that is deleted afterwards, so an old same-second
FASL can never be mistaken for the new source.
"
  (let* ((root (%probe-checkout-root))
         (workspace (%probe-workspace-root))
         (state (merge-pathnames (if rev "verify-state/" "probe-state/")
                                 (%probe-state-root)))
         (fasl (if rev
                   (merge-pathnames "_eikonal-fasl/" workdir)
                   (merge-pathnames
                    (format nil "cold-fasl-~d-~6,'0x/"
                            (get-universal-time) (random (expt 16 6)))
                    (%probe-state-root))))
         (fresh-fasl (not rev))
         (command nil))
    (when fresh-fasl
      (ensure-directories-exist (merge-pathnames "dummy" fasl)))
    (setf command
          (format nil
                  "cd ~s && env SDL_VIDEODRIVER=offscreen EIKONAL_RUN=0 EIKONAL_WORKSPACE=~s EIKONAL_FASL_DIR=~s EIKONAL_STATE_DIR=~s ~@[~a ~]timeout ~d sbcl --non-interactive --disable-debugger --load ~s 2>&1; printf '~%@@@ EXIT:%d~%' $?"
                  (namestring workdir)
                  (namestring workspace)
                  (namestring fasl)
                  (namestring state)
                  (and env (plusp (length env)) env)
                  seconds
                  (namestring probe)))
    (unwind-protect
         (uiop:run-program (list "bash" "-lc" command)
                           :output '(:string :stripped t)
                           :ignore-error-status t)
      (when (and fresh-fasl (uiop:directory-exists-p fasl))
        ; swallow-ok: 删除临时 fasl 目录；失败只是留下临时产物
        (ignore-errors (uiop:delete-directory-tree fasl :validate t))))))

(defun %probe-output-text (name seconds output)
  (let* ((lines (uiop:split-string output :separator '(#\Newline)))
         (checks (remove-if-not (lambda (line) (search "@@@" line)) lines)))
    (with-output-to-string (out)
      (format out "probe ~a (timeout ~ds)~%" name seconds)
      (if checks
          (dolist (line checks)
            (format out "  ~a~%" (string-trim " " line)))
          (dolist (line (last lines (min 12 (length lines))))
            (format out "  ~a~%" (string-trim " " line)))))))

(defun %run-dev-probe (name env timeout-ms &key rev cwd exec)
  "Run dev/probes/NAME.lisp offscreen; with REV, inside a detached worktree.

REV makes the probe run against another commit's source: the current probe file
is copied into the worktree, the bootstrap gets the real workspace and a local
build cache, and the worktree is KEPT and reused for the same commit (S4).  The
default timeout is 10 minutes for REV (cold build) and 5 minutes otherwise."
  (let* ((name (string-trim " " (or name "")))
         (env (and env (string-trim " " env)))
         (root (%probe-checkout-root))
         (cwd (and cwd (plusp (length cwd))
                   (uiop:ensure-directory-pathname cwd))))
    (unless (%safe-probe-name-p name)
      (error "Probe name must be a plain *.lisp file name: ~s" name))
    (when (and env (plusp (length env)) (not (%safe-probe-env-p env)))
      (error "Probe env must be space-separated KEY=VALUE tokens: ~s" env))
    (when (and cwd (not (%path-prefix-p (%probe-workspace-root) cwd)))
      (error "PROBE_CWD_REFUSED: ~a is outside ~a" cwd (%probe-workspace-root)))
    (let ((seconds (max 1 (round (or timeout-ms (if rev 600000 300000)) 1000))))
      (if (and rev (plusp (length rev)))
          (multiple-value-bind (sha worktree reused)
              (%probe-worktree rev)
            (let ((probe (or (%probe-copy-current name worktree)
                             (probe-file (merge-pathnames
                                          (format nil "dev/probes/~a" name)
                                          worktree)))))
              (unless probe
                (error "PROBE_NOT_FOUND: ~a in ~a" name worktree))
              (let* ((start (get-internal-real-time))
                     (output (%probe-shell worktree probe env seconds :rev t))
                     (elapsed (round (* 1000 (- (get-internal-real-time) start))
                                     internal-time-units-per-second))
                     (source-line (%probe-source-line
                                   (%probe-source-identity name :exec exec
                                                           :path probe)))
                     (built (and (probe-file (merge-pathnames
                                              "_eikonal-fasl/" worktree))
                                 t))
                     (text (format nil "rev ~a (~a) worktree ~a; ~dms; built-p ~a; reused ~a~%~a~%~a~a"
                                   sha rev (namestring worktree) elapsed built reused
                                   source-line
                                   (eikonal.selfmod:selfmod-provenance-text)
                                   (%probe-output-text name seconds output))))
                (record-runtime-snapshot-probe name text elapsed :rev rev)
                text)))
          (let* ((workdir (or cwd root))
                 (probe (or (probe-file (merge-pathnames
                                         (format nil "dev/probes/~a" name) workdir))
                            (probe-file (merge-pathnames
                                         (format nil "dev/probes/~a" name) root)))))
            (unless probe
              (error "PROBE_NOT_FOUND: ~a under ~a" name workdir))
            (let* ((start (get-internal-real-time))
                   (output (%probe-shell workdir probe env seconds))
                   (elapsed (round (* 1000 (- (get-internal-real-time) start))
                                   internal-time-units-per-second))
                   (source-line (%probe-source-line
                                 (%probe-source-identity name :exec exec
                                                         :path probe)))
                   (text (format nil "~dms~%~a~%~a~a"
                                 elapsed
                                 source-line
                                 (eikonal.selfmod:selfmod-provenance-text)
                                 (%probe-output-text name seconds output))))
              (record-runtime-snapshot-probe name text elapsed)
              text))))))

;;; ---------------------------------------------------------------------------
;;; EM4: delta edit + live probe + rollback (repair-attempt)
;;; ---------------------------------------------------------------------------
;;;
;;; The self-development loop's biggest costs are not the model's reasoning but
;;; the shape of each iteration: a whole-form rewrite, a cold child SBCL (~40s),
;;; a log read, and a manual rollback.  These helpers make one call do all four:
;;;
;;;   patch-form       replace OLD→NEW inside one form (the model writes a delta,
;;;                    not a 150-line form), save+load; returns the diff.
;;;   repair-attempt   patch-form + one probe; on red, restore the old form.
;;;   live:true        run a GUI-free probe in *this* image (1-3s) instead of a
;;;                    cold child; the probe must carry a LIVE-PROBE marker.
;;;
;;; A live green is a candidate, not evidence: cold repair-verify / editor-finish
;;; is still the final gate (hot-load ≠ cold start).

(defun %patch-form-text (form-text old new)
  "Replace the single occurrence of OLD in FORM-TEXT with NEW.

Signals when OLD is empty, absent, or occurs more than once.  The caller is a
tool, so the condition text is the model's error message; keep it actionable."
  (unless (and (stringp old) (plusp (length old)))
    (error "PATCH_OLD_REQUIRED: old must be a non-empty string."))
  (unless (stringp new)
    (error "PATCH_NEW_INVALID: new must be a string (empty deletes old)."))
  (let ((first (search old form-text)))
    (unless first
      (error "PATCH_OLD_NOT_FOUND: ~s is not inside this form." old))
    (when (search old form-text :start2 (1+ first))
      (error "PATCH_OLD_NOT_UNIQUE: ~s appears more than once in this form; include more context." old))
    (concatenate 'string
                 (subseq form-text 0 first)
                 new
                 (subseq form-text (+ first (length old))))))

(defun %definition-snapshot-kind-p (kind)
  "True when KIND is a form whose live definition snapshot can restore it."
  (not (null
        (member (and kind (intern (string-upcase (string kind)) :keyword))
                '(:defun :defgeneric :defmethod :defmacro)))))

(defun %patch-form-source (args exec &key save load (dry-run :auto)
                                           snapshot-definition
                                           snapshot-registry)
  "Read one form, apply an OLD→NEW patch, and replace it.

DRY-RUN is :AUTO (read the tool argument) or a boolean.  SNAPSHOT-DEFINITION
captures the live function/generic/methods before the edit (SE1.6).
Returns the platform row plus :PATCH-OLD / :PATCH-NEW / :FORM-NAME /
:FORM-INDEX / :FORM-PACKAGE and, when requested, :DEFINITION-SNAPSHOT so the
caller can report the delta and roll it back."
  (let* ((path (%source-path-argument args))
         (old (%editor-arg args "old"))
         (new (%editor-arg args "new"))
         (name (let ((name (%editor-arg args "name")))
                 (and (plusp (length name)) name)))
         (form-row (multiple-value-bind (index index-p)
                       (%platform-arg-value args "index")
                     (%platform-query
                      :lisp-source-form
                      (list :path path
                            :name name
                            :index (and index-p index))
                      exec)))
         (form-text (getf form-row :text)))
    (unless (and (stringp form-text) (plusp (length form-text)))
      (error "PATCH_FORM_NOT_FOUND: no source form at ~s." (or name path "the current page")))
    (let* ((new-form-text (%patch-form-text form-text old new))
           (dry (if (eq dry-run :auto)
                    (multiple-value-bind (value present)
                        (%platform-arg-value args "dry-run")
                      (and present (not (null value))))
                    dry-run))
           ;; A disk stamp and an open buffer's revision are different numbers.
           ;; If the file is open, the buffer is the document the edit lands in,
           ;; so use its revision even when the caller passed the disk stamp;
           ;; report the substitution instead of failing the whole attempt.
           (read-row (and path
                          (handler-case
                              (%platform-query :read-file (list :path path) exec)
                            (error () nil))))
           (buffer-revision (and read-row
                                 (eq (getf read-row :source) :buffer)
                                 (getf read-row :revision)))
           (passed-revision (nth-value 0 (%platform-arg-value args "revision")))
           (revision (or buffer-revision passed-revision))
           (override (and buffer-revision
                          passed-revision
                          (not (eql buffer-revision passed-revision))
                          (list :from passed-revision :to buffer-revision)))
         (definition-snapshot-error nil)
         (definition-snapshot
           (and snapshot-definition (not dry) (getf form-row :name)
                (handler-case
                    (eikonal.selfmod:selfmod-snapshot-definition
                     (getf form-row :name)
                     (getf form-row :package))
                  (error (condition)
                    (if (%definition-snapshot-kind-p (getf form-row :kind))
                        (error "DEFINITION_SNAPSHOT_FAILED: ~a"
                               (princ-to-string condition))
                        (progn
                          (setf definition-snapshot-error
                                (princ-to-string condition))
                          nil))))))
         (registry-snapshot
           (and snapshot-registry (not dry) load
                ;; RG1: registry snapshot failure aborts before load; the
                ;; condition names the provider that failed.
                (eikonal.selfmod:selfmod-snapshot-live-state)))
         (row (%platform-query
                 :lisp-source-replace-form
                 (list :path path
                       :new-text new-form-text
                       :name (or name (getf form-row :name))
                       :index (getf form-row :index)
                       :revision revision
                       :dry-run dry
                       :save (and save t)
                       :load (and load t))
                 exec)))
      (append row
              (list :patch-old old
                    :patch-new new
                    :form-name (getf form-row :name)
                    :form-index (getf form-row :index)
                    :form-kind (getf form-row :kind)
                    :form-package (getf form-row :package)
                    :definition-snapshot definition-snapshot
                    :definition-snapshot-error definition-snapshot-error
                    :registry-snapshot registry-snapshot
                    :revision-override override)))))

(defun %lisp-source-patch-text (row)
  "Render a PATCH-FORM result: the delta, then the normal replace rendering."
  (with-output-to-string (out)
    (format out "patch ~s → ~s~%"
            (getf row :patch-old) (getf row :patch-new))
    (write-string (%lisp-source-replace-text row) out)))

(defparameter +live-probe-timeout-ms-default+ 5000
  "Default wall timeout for a live probe.  The probe shares the agent's image;
keep it short so a stuck check cannot wedge the turn.")

(defun %live-probe-marked-p (path)
  "Does PATH carry a `LIVE-PROBE' marker in its first 80 lines?

The marker is an explicit promise that the probe is GUI-free and safe to load
into the editor's image (no frame/repaint/cold-start assumptions)."
  (with-open-file (in path :external-format :utf-8)
    (loop repeat 80
          for line = (read-line in nil nil)
          while line
          thereis (search "LIVE-PROBE" line))))

(defun %live-probe-text (name timeout-ms &key exec)
  "Load dev/probes/NAME.lisp in this image and answer its @@@ lines.

Only marked, GUI-free probes are allowed: loading a frame/repaint probe into the
live editor would fight the user's window.  The output gets a synthetic
`@@@ EXIT:0|1' so %PROBE-PASS-P can judge it exactly like a cold probe."
  (let* ((name (string-trim " " (or name "")))
         (source (%probe-source-identity name :exec exec))
         (path (uiop:parse-native-namestring (getf source :path))))
    (unless (%live-probe-marked-p path)
      (error "LIVE_PROBE_NOT_MARKED: ~a has no LIVE-PROBE marker; run it cold (live:false) or add the marker only after proving it is GUI-free." name))
    (let* ((seconds (max 1 (round (or timeout-ms +live-probe-timeout-ms-default+) 1000)))
           (start (get-internal-real-time))
           (output
             (with-output-to-string (out)
               (let ((*standard-output* out)
                     (*trace-output* out)
                     (*error-output* out)
                     (*package* (find-package :cl-user)))
                 (handler-case
                     (sb-ext:with-timeout seconds
                       (load path))
                   (sb-ext:timeout ()
                     (format out "~&@@@ LIVE-PROBE TIMEOUT after ~ds~%" seconds))
                   (error (condition)
                     (format out "~&@@@ LIVE-PROBE ERROR: ~a~%"
                             (princ-to-string condition)))))))
           (elapsed (round (* 1000 (- (get-internal-real-time) start))
                           internal-time-units-per-second))
           (failed (or (search "@@@ 失败" output)
                       (search "LIVE-PROBE ERROR" output)
                       (search "LIVE-PROBE TIMEOUT" output)))
           (text (concatenate 'string
                              (format nil "live probe ~a (~dms, timeout ~ds)~%"
                                      name elapsed seconds)
                              (%probe-source-line source)
                              (format nil "~%")
                              output
                              (format nil "@@@ EXIT:~d~%" (if failed 1 0)))))
      (record-runtime-snapshot-probe name text elapsed)
      text)))

(defun %editor-tool-patch-form-definition ()
  "The `lisp-source {op:\"patch-form\"}' delta edit."
  (%editor-tool
   "lisp-source-patch-form"
   "Patch one top-level form in place: replace OLD with NEW inside the form text ~
(OLD must occur exactly once), validate that the result still reads as exactly one ~
form, then replace/save/load through the editor transaction. REVISION is mandatory. ~
This is the cheap edit path for a small change: the model writes only the delta, not ~
the whole form. DRY-RUN previews the diff; SAVE/LOAD default false."
   (list "path"
         (list "type" "string"
               "description" "File path or buffer name (default: current page).")
         "old" (list "type" "string" "required" t
                     "description" "Text inside the form to replace (must be unique).")
         "new" (list "type" "string"
                     "description" "Replacement text; empty deletes OLD.")
         "name" (list "type" "string" "description" "Form name (unique).")
         "index" (list "type" "integer" "description" "0-based form index.")
         "revision" (list "type" "integer" "required" t
                          "description" "Revision from lisp-inspect {op:\"source-outline\"}.")
         "dry-run" (list "type" "boolean"
                         "description" "Preview only (default false).")
         "save" (list "type" "boolean"
                      "description" "Save the edited buffer to disk.")
         "load" (list "type" "boolean"
                      "description" "Load the saved file into this image (implies save)."))
   (lambda (args exec)
     (multiple-value-bind (save save-p) (%platform-arg-value args "save")
       (multiple-value-bind (load load-p) (%platform-arg-value args "load")
         (let ((row (%patch-form-source args exec
                                        :save (and save-p (not (null save)))
                                        :load (and load-p (not (null load))))))
           (list "text" (%lisp-source-patch-text row))))))))

(defun %editor-tool-probe-definition ()
  "The `run-probe' process tool: run a dev probe and return its @@@ evidence."
  (%editor-tool
   "run-probe"
   "Run dev/probes/NAME.lisp offscreen with an optional env (e.g. OLD_MOTION=1) and a wall timeout; return the @@@ lines plus the exit code. With rev, run the current probe file inside a detached worktree of that revision (cold build, default timeout 10 minutes); the worktree is cached per commit and reused on the next run (S4), so repeated HEAD/parent checks only pay the cold build once. With cwd, run inside a workspace directory. prune=true removes cached worktrees instead of running a probe. Offscreen only: it cannot reproduce cold-start, layout or repaint states seen in the real window; reproduce those with editor-act {op:\"input\"} on a restarted window."
   (list "name"
         (list "type" "string"
               "description" "Probe file name under dev/probes, e.g. check-chat-transcript-up-motion.lisp.")
         "env"
         (list "type" "string"
               "description" "Optional space-separated KEY=VALUE tokens, e.g. OLD_MOTION=1.")
         "rev"
         (list "type" "string"
               "description" "Optional revision (HEAD, hash, tag, HEAD^): run in a detached worktree of that code. The current probe file is copied in.")
         "cwd"
         (list "type" "string"
               "description" "Optional working directory inside the workspace/checkout.")
         "timeout_ms"
         (list "type" "integer"
               "description" "Wall timeout in ms (default 300000; 600000 with rev).")
         "prune"
         (list "type" "boolean"
               "description" "Remove cached parent worktrees (TTL/capacity) instead of running a probe."))
   (lambda (args exec)
     (multiple-value-bind (prune prune-p)
         (%platform-arg-value args "prune")
       (if (and prune-p (not (null prune)))
           (list "text" (%probe-prune-worktrees :force t))
           (multiple-value-bind (timeout present)
               (%platform-arg-value args "timeout_ms")
             (list "text"
                   (%run-dev-probe (%editor-arg args "name")
                                   (%editor-arg args "env")
                                   (and present timeout)
                                   :rev (%editor-arg args "rev")
                                   :cwd (%editor-arg args "cwd")
                                   :exec exec))))))))

;;; ---------------------------------------------------------------------------
;;; 工单（BL1.2）：一个症状一张票，跨回合活着
;;; ---------------------------------------------------------------------------
;;;
;;; 票的机器状态在 EIKONAL.CHAT 的 BUG-TICKET.LISP（`<状态目录>/bugs/<id>.sexp`），
;;; 现场由平台在 frame 线程上抓（`:bug-capture`）。这里只做两件事：参数 → op，
;;; 结果 → 一行/一列文本。不存票、不写索引：目录就是清单，ledger 只在 close 时
;;; 由 BUG-TICKET-WRITE-LEDGER 渲染一次。

(defun %bug-tool-text (op value)
  "把 `bug` 查询返回的 plist 渲染成模型读的文本。
LIST 一票一行（新→旧），其余给出那一张票的行；CLOSE 多一行 ledger 路径。"
  (case op
    (:list
     (let ((tickets (getf value :tickets)))
       (if (null tickets)
           "没有工单。"
           (with-output-to-string (out)
             (format out "~d 张工单（新→旧）：~%" (length tickets))
             (dolist (ticket tickets)
               (format out "  ~a~%" (chat:bug-ticket-one-line ticket)))))))
    (t
     (let ((ticket (getf value :ticket))
           (ledger (getf value :ledger)))
       (with-output-to-string (out)
         (format out "~a~%"
                 (if ticket
                     (chat:bug-ticket-one-line ticket)
                     "（没有票）"))
         (when (and ledger (plusp (length ledger)))
           (format out "ledger：~a~%" ledger)))))))

(defun %editor-tool-bug-definition ()
  "The `bug' ticket tool (BL1.2): open / capture / list / update / note / close."
  (%editor-tool
   "bug"
   "The ticket of this development loop: one symptom, one ticket, alive across turns and restarts. op=open (TITLE/SYMPTOM/KIND) writes `<state-dir>/bugs/<id>.sexp`; op=capture saves the CURRENT window's scene, editor state, output records and paint trace into ticket ID (frame thread); op=list shows tickets newest-first (optional STATUS filter); op=update advances STATUS (open → reproducing → patching → verified → closed, forward only) and/or appends NOTES; op=note appends NOTES only; op=close finalises the ticket, records COMMIT and renders the ledger skeleton under documentation/tasks/bugs/. The ticket is machine state, the ledger is the human projection: keep hypotheses and ruled-out paths in the ledger, never copy state into prose."
   (list "op"
         (list "type" "string"
               "description" "open | capture | list | update | note | close (default list).")
         "id"
         (list "type" "string"
               "description" "Ticket id, e.g. 20261213-101500-0042 (from op=list).")
         "title"
         (list "type" "string" "description" "op=open: one-line title.")
         "symptom"
         (list "type" "string"
               "description" "op=open: what the user reported, in their words.")
         "kind"
         (list "type" "string"
               "description" "op=open: ui | layer | startup | data | perf | other.")
         "status"
         (list "type" "string"
               "description" "op=update: open | reproducing | patching | verified | closed.")
         "notes"
         (list "type" "string"
               "description" "op=update/note/close: free text appended to the ticket.")
         "commit"
         (list "type" "string"
               "description" "op=close: the commit that closes the ticket."))
   (lambda (args exec)
     (let* ((op-text (string-downcase (%editor-arg args "op")))
            (op-text (if (plusp (length op-text)) op-text "list"))
            (op-key (intern (string-upcase op-text) :keyword))
            (value (%platform-query
                    (if (string= op-text "capture") :bug-capture :bug)
                    (list :op op-text
                          :id (%editor-arg args "id")
                          :title (%editor-arg args "title")
                          :symptom (%editor-arg args "symptom")
                          :kind (%editor-arg args "kind")
                          :status (%editor-arg args "status")
                          :notes (%editor-arg args "notes")
                          :commit (%editor-arg args "commit"))
                    exec)))
       (list "text" (%bug-tool-text op-key value))))))

;;; ---------------------------------------------------------------------------
;;; repair-verify: one call for the whole acceptance loop (EM3 S2)
;;; ---------------------------------------------------------------------------
;;;
;;; EM1 的 v5 在第一次源码编辑之后还有 ~37 次调用：run-probe、bash 读日志、run-test、
;;; 再 run-probe 父提交。每一步都要模型自己串，且父提交那次冷建最容易半途而废。
;;; 这里把「HEAD 绿、父提交红、回归绿」合成一次调用：失败只回 `@@@' 行，成功只回
;;; 每项的 PASS/FAIL 与计数。它仍然只是工具，不是门禁：写 ledger/commit 与
;;; editor-finish 的证据声明仍由模型按 next step 做。

(defun %verify-probe-failure-lines (text &key (limit 20))
  "TEXT 里失败的 `@@@' 行，最多 LIMIT 行。"
  (let* ((lines (remove-if-not (lambda (line) (search "@@@" line))
                               (uiop:split-string (or text "")
                                                  :separator '(#\Newline))))
         (failed (remove-if-not
                  (lambda (line)
                    (or (search "@@@ 失败" line)
                        (and (search "@@@ EXIT:" line)
                             (not (search "@@@ EXIT:0" line)))
                        (and (search "@@@" line) (search "FAILED" line))))
                  lines)))
    (if failed
        (last failed (min limit (length failed)))
        (last lines (min 3 (length lines))))))

(defun %verify-probe-first-line (text)
  "TEXT 的第一行（run-probe 的耗时/rev 摘要）。"
  (let ((lines (uiop:split-string (or text "") :separator '(#\Newline))))
    (or (first lines) "")))

(defun %verify-render-probe (label status text)
  "一项探针的 STATUS 行（PASS/FAIL/RED/GREEN）加上有界的 `@@@' 证据。"
  (with-output-to-string (out)
    (format out "~a: ~a  ~a~%" label status
            (%verify-probe-first-line text))
    (dolist (line (uiop:split-string (or text "") :separator '(#\Newline)))
      (when (search "PROBE-SOURCE:" line)
        (format out "  ~a~%" (string-trim " " line))))
    (dolist (line (%verify-probe-failure-lines text))
      (format out "  ~a~%" (string-trim " " line)))))

(defun %verify-regression-names (raw)
  "RAW 里逗号/空白分隔的探针名；每个都要过 %SAFE-PROBE-NAME-P。"
  (let ((names (when (and raw (plusp (length raw)))
                 (remove "" (uiop:split-string raw :separator '(#\, #\Space #\Tab #\Newline))
                         :test #'string=))))
    (dolist (name names)
      (unless (%safe-probe-name-p name)
        (error "Regression probe must be a plain *.lisp file name: ~s" name)))
    names))

(defparameter +verify-startup-frame-probe+ "check-startup-frame.lisp"
  "GE1.2 的冷启动守卫：离屏起完整 editor frame、等 panes、退出。

2026-12-14 的启动崩溃只在冷启动暴露，`make smoke` 会撞上但不在日常回路。
GUI/启动/重绘类改动的 repair-verify 默认带上它，不再靠人记得另跑。")

(defparameter +verify-startup-frame-kinds+ '("ui" "startup" "repaint")
  "这些 kind 的 repair-verify 默认加冷启动守卫（kind 原本只给 finish 用）。")

(defun %verify-default-regressions (kind probe explicit)
  "EXPLICIT 之外，按 KIND 补默认回归；和 PROBE 重名时不重复跑。"
  (let ((names (copy-list explicit)))
    (when (member (string-downcase (or kind "")) +verify-startup-frame-kinds+
                  :test #'string=)
      (unless (string= (string-trim " " (or probe ""))
                       +verify-startup-frame-probe+)
        (pushnew +verify-startup-frame-probe+ names :test #'string=)))
    names))

(defun %verify-failed-names (row)
  "ROW 的失败名，最多 6 个，压成一行。"
  (let ((names (getf row :failed-names)))
    (when (and names (plusp (length names)))
      (format nil " [~{~a~^, ~}~a]"
              (coerce (subseq names 0 (min 6 (length names))) 'list)
              (if (> (length names) 6) ", ..." "")))))

(defun %verify-test-line (row reason)
  "run-test 结果的一行；没有 row 时给 reason。失败名要让模型一眼看出是不是
无关的既有失败，而不是再去翻整份日志。"
  (cond
    (row (format nil "TESTS: ~a ~a ~d tests / ~d failures~a~a"
                 (if (eq (getf row :status) :ok) "PASS" "FAIL")
                 (string-downcase (string (or (getf row :mode) "?")))
                 (or (getf row :tests) 0)
                 (or (getf row :failures) 0)
                 (if (getf row :duration-ms)
                     (format nil " (~dms)" (getf row :duration-ms))
                     "")
                 (if (eq (getf row :status) :ok)
                     ""
                     (or (%verify-failed-names row) ""))))
    (reason (format nil "TESTS: CANNOT_CHECK  ~a" reason))
    (t "TESTS: SKIPPED")))

(defun %repair-finish-args (args probe parent-rev skip-parent)
  "The editor-finish claim implied by a PASS, with the probe fields filled.

The model supplies bug/kind/level/before/after/reproduced/screenshot/commit;
the verify result supplies probe_name/probe_parent/probe_head."
  (list "bug" (%editor-arg args "bug")
        "kind" (%editor-arg args "kind")
        "level" (%editor-arg args "level")
        "reproduced" (%editor-arg args "reproduced")
        "before" (%editor-arg args "before")
        "after" (%editor-arg args "after")
        "screenshot" (%editor-arg args "screenshot")
        "commit" (%editor-arg args "commit")
        "probe_name" probe
        "probe_parent" (if skip-parent
                            "none (parent_rev=none)"
                            (format nil "fail on ~a" parent-rev))
        "probe_head" "pass"
        "restarted" (multiple-value-bind (value present)
                        (%platform-arg-value args "restarted")
                      (and present (not (null value))))))

(defun %repair-finish-text (args probe parent-rev skip-parent exec &key closing)
  "Run the finish evidence gate after a PASS; answer (values text accepted).

CLOSING says repair-verify is about to close the ticket itself, so the NEXT line
must not tell the model to write the ledger by hand."
  (multiple-value-bind (accepted missing reasons text)
      (%editor-finish-verdict (%repair-finish-args args probe parent-rev skip-parent)
                              :exec exec)
    (declare (ignore missing reasons))
    (values
     (concatenate
      'string
      text
      (cond
        ((not accepted)
         (format nil "NEXT: fill the missing finish fields and call repair-verify with finish:true (or close:true) again; do not claim fixed yet.~%"))
        (closing
         (format nil "NEXT: the ticket closes below; the ledger skeleton is written by the close.~%"))
        (t
         (format nil "NEXT: write the ledger and commit, or call repair-verify with close:true to do both in one call.~%"))))
     accepted)))

(defun %repair-open-ticket (name)
  "收口要用的票：`(values ticket problem)`。

NAME 是票号就用它；否则取唯一一张未收口的票。不能收时 PROBLEM 是一句人话 ——
不报错、也不现开一张（开票是模型的动作，见 `bug {op:\"open\"}`）。"
  (let* ((name (and (stringp name) (string-trim " " name)))
         (named (and name (plusp (length name))
                     ; swallow-ok: repair 收口时的 bug ticket 查找回落；找不到票由后续文案报告
                     (ignore-errors (chat:bug-ticket-load name))))
         ; swallow-ok: repair 收口时的 bug ticket 查找回落；找不到票由后续文案报告
         (open (ignore-errors
                 (remove-if (lambda (ticket)
                              (eq (chat:bug-ticket-status ticket) :closed))
                            (chat:bug-ticket-list)))))
    (cond
      (named named)
      ((null open)
       (values nil "没有 open 票，未写 ledger（开一张用 bug {op:\"open\"}）。"))
      ((null (rest open))
       (first open))
      (t
       (values nil
               (format nil "有 ~d 张未收口的票（~{~a~^, ~}），不知道该收哪一张：传 bug=<票号>。"
                       (length open)
                       (mapcar #'chat:bug-ticket-id open)))))))

(defun %repair-close-text (args probe accepted)
  "收口一次完成：票推到 `:closed`、记 COMMIT、把 ledger 写进 checkout 的
`documentation/tasks/bugs/`。

证据门没 ACCEPTED 就**不关**：这一片的意义就是 ledger 与 commit 不再靠自觉。
票是机器状态、ledger 是投影：这里只调票的 API，不建索引、不复制叙事。"
  (if (not accepted)
      (format nil "CLOSE: not closed — 证据门没有 ACCEPTED；先补齐上面的字段再调一次。~%")
      (handler-case
          (multiple-value-bind (ticket problem)
              (%repair-open-ticket (%editor-arg args "bug"))
            (if (null ticket)
                (format nil "CLOSE: not closed — ~a~%" problem)
                (let ((commit (string-trim " " (%editor-arg args "commit"))))
                  (when (plusp (length probe))
                    (setf (chat:bug-ticket-probe ticket) probe))
                  (multiple-value-bind (closed ledger)
                      (chat:bug-ticket-close
                       ticket
                       :commit (and (plusp (length commit)) commit)
                       :ledger-directory
                       (merge-pathnames "documentation/tasks/bugs/"
                                        (%probe-checkout-root)))
                    (format nil "CLOSE: ticket ~a [~a]~%  ledger: ~:[（没写）~;~:*~a~]~%  commit: ~:[（没记）~;~:*~a~]~%NEXT: 票已收口（:probe 记的是 ~a）；把假设与排除过程补进那份 ledger，然后 commit。~%"
                            (chat:bug-ticket-id closed)
                            (or (chat:bug-ticket-status-label
                                 (chat:bug-ticket-status closed))
                                (string-downcase
                                 (string (chat:bug-ticket-status closed))))
                            (and ledger (namestring ledger))
                            (and (plusp (length commit)) commit)
                            probe)))))
        (error (condition)
          (format nil "CLOSE: FAILED  ~a~%" condition)))))

(defun %repair-verify-text (args exec)
  "Run the acceptance loop once and answer a compact PASS/FAIL report."
  (let* ((probe (string-trim " " (or (%editor-arg args "probe") "")))
         (env (let ((value (%editor-arg args "env")))
                (and (plusp (length value)) (string-trim " " value))))
         (raw-parent (%editor-arg args "parent_rev"))
         (parent-rev (if (plusp (length raw-parent)) raw-parent "HEAD^"))
         (skip-parent (member (string-downcase parent-rev) '("none" "-" "skip")
                              :test #'string=))
         (regressions (%verify-default-regressions
                       (%editor-arg args "kind")
                       probe
                       (%verify-regression-names (%editor-arg args "regressions"))))
         (test-timeout (multiple-value-bind (value present)
                           (%platform-arg-value args "test_timeout_sec")
                         (if present value 120)))
         (skip-tests (multiple-value-bind (value present)
                         (%platform-arg-value args "skip_tests")
                       (and present (not (null value)))))
         (timeout-ms (multiple-value-bind (value present)
                         (%platform-arg-value args "timeout_ms")
                       (if present value 300000)))
         (finish (multiple-value-bind (value present)
                     (%platform-arg-value args "finish")
                   (and present (not (null value)))))
         ;; BL1.4：close 自带证据门（没有 ACCEPTED 就不关票），所以它隐含 finish。
         (close (multiple-value-bind (value present)
                    (%platform-arg-value args "close")
                  (and present (not (null value)))))
         (start (get-internal-real-time)))
    (unless (%safe-probe-name-p probe)
      (error "probe must be a plain *.lisp file name under dev/probes: ~s" probe))
    (when (and env (not (%safe-probe-env-p env)))
      (error "env must be space-separated KEY=VALUE tokens: ~s" env))
    (let* ((head-text (%run-dev-probe probe env timeout-ms :exec exec))
           (head-pass (%probe-pass-p head-text)))
      (if (not head-pass)
          (progn
            ; swallow-ok: repair-verify 的 loop-log 审计记录失败不影响已验证结果
            (ignore-errors
              (eikonal.selfmod:selfmod-record-loop-event
               (list :kind :repair-verify
                     :probe probe
                     :session eikonal.selfmod:*selfmod-agent-session-id*
                     :head-pass nil
                     :parent-pass nil
                     :parent-skipped skip-parent
                     :tests-ok nil
                     :regressions-ok nil
                     :ok nil
                     :elapsed-ms (round (* 1000 (- (get-internal-real-time) start))
                                       internal-time-units-per-second))))
            (with-output-to-string (out)
            (format out "VERIFY: FAIL~%~a"
                    (%verify-render-probe "HEAD" "FAIL" head-text))
            (format out "reason: the acceptance probe is red on HEAD.~%")
            (format out "NEXT: fix the failing line above; do not run the cold parent build, write the ledger or claim fixed.~%")))
          (let* ((parent-error nil)
                 (parent-text (unless skip-parent
                                (handler-case
                                    (%run-dev-probe probe env 600000 :rev parent-rev
                                                    :exec exec)
                                  (error (condition)
                                    (setf parent-error (princ-to-string condition))
                                    nil))))
                 (parent-pass (and parent-text (%probe-pass-p parent-text)))
                 (parent-ok (or skip-parent (and parent-text (not parent-pass))))
                 (test-row nil)
                 (test-error nil))
            (unless skip-tests
              (handler-case
                  (setf test-row
                        (%platform-query :run-test-image
                                         (list :timeout (or test-timeout 120)) exec))
                (error (condition)
                  (setf test-error (princ-to-string condition)))))
            (when test-row (record-runtime-snapshot-test test-row))
            (let* ((regression-results
                     (loop for name in regressions
                           collect (cons name (%probe-pass-p
                                               (%run-dev-probe name nil timeout-ms
                                                               :exec exec)))))
                   (regressions-ok (every #'cdr regression-results))
                   (tests-ok (or skip-tests (and test-row (eq (getf test-row :status) :ok))))
                   (ok (and parent-ok regressions-ok tests-ok)))
              ; swallow-ok: repair-verify 的 loop-log 审计记录失败不影响已验证结果
              (ignore-errors
                (eikonal.selfmod:selfmod-record-loop-event
                 (list :kind :repair-verify
                       :probe probe
                       :session eikonal.selfmod:*selfmod-agent-session-id*
                       :head-pass (and head-pass t)
                       :parent-pass (and parent-pass t)
                       :parent-skipped skip-parent
                       :tests-ok (and tests-ok t)
                       :regressions-ok (and regressions-ok t)
                       :ok (and ok t)
                       :elapsed-ms (round (* 1000 (- (get-internal-real-time) start))
                                         internal-time-units-per-second))))
              (with-output-to-string (out)
                (format out "VERIFY: ~a~%" (if ok "PASS" "FAIL"))
                (format out "~a" (%verify-render-probe "HEAD" "PASS" head-text))
                (cond
                  (skip-parent
                   (format out "PARENT: SKIPPED  (parent_rev=none; this is not a fix-vs-parent claim)~%"))
                  (parent-error
                   (format out "PARENT: CANNOT_CHECK  ~a~%" parent-error))
                  (t
                   (format out "~a" (%verify-render-probe
                                     "PARENT"
                                     (if parent-pass
                                         "GREEN (unexpected: not a fix-vs-parent claim)"
                                         "RED (expected)")
                                     parent-text))))
                (format out "~a~%" (%verify-test-line test-row test-error))
                (when regression-results
                  (format out "REGRESSIONS: ~a  ~{~a~^, ~}~%"
                          (if regressions-ok "PASS" "FAIL")
                          (mapcar (lambda (pair)
                                    (format nil "~a ~a" (car pair)
                                            (if (cdr pair) "PASS" "FAIL")))
                                  regression-results)))
                (cond
                  (parent-error
                   (format out "reason: the parent probe could not run (see PARENT).~%"))
                  ((not parent-ok)
                   (format out "reason: the probe also passes on ~a; a green probe on both sides is an invariant, not a fix. If this is not a fix-vs-parent claim, pass parent_rev=none.~%"
                           parent-rev))
                  ((and (not skip-tests) (null test-row))
                   (format out "reason: the image regression could not run (see TESTS). Fix or rerun with skip_tests=true.~%"))
                  ((and test-row (not (eq (getf test-row :status) :ok)))
                   (format out "reason: the image regression is red~@[ (~{~a~^, ~})~]; if those are pre-existing failures unrelated to this probe, rerun with skip_tests=true or a narrower regressions list.~%"
                           (getf test-row :failed-names)))
                  ((not regressions-ok)
                   (format out "reason: a regression probe is red.~%")))
                (if ok
                    (cond
                      ((or finish close)
                       (format out "NEXT: ~a~%"
                               (if close
                                   "finish evidence gate, then the ticket closes below."
                                   "finish verdict below.")))
                      (t
                       (format out "NEXT: update documentation/tasks/bugs/<date>-<slug>.md and commit; then call editor-finish with probe_name=\"~a\" probe_parent=\"~a\" probe_head=\"pass\" (and a fresh screenshot for ui/startup/repaint). Or rerun with close:true to write the ledger and commit in one call.~%"
                               probe
                               (if skip-parent
                                   "skipped (parent_rev=none)"
                                   (format nil "fail on ~a" parent-rev)))))
                    (format out "NEXT: fix the failure above; do not write the ledger or claim fixed.~%"))
                (when (and ok (or finish close))
                  (multiple-value-bind (text accepted)
                      (%repair-finish-text args probe parent-rev skip-parent exec
                                           :closing close)
                    (write-string text out)
                    (when close
                      (write-string (%repair-close-text args probe accepted) out)))))))))))

(defun %editor-tool-repair-verify-definition ()
  "The `repair-verify' process tool: HEAD/parent probe + image regression in one call."
  (%editor-tool
   "repair-verify"
   "Run the whole acceptance loop for a dev probe in one call: the probe on HEAD, the same probe on the parent revision (detached worktree, cold build up to 10 minutes), and the eikonal.test image regression; optional extra regression probes. Returns a compact VERIFY: PASS|FAIL with the @@@ evidence lines only, not full logs. The parent must be red and HEAD green for a fix-vs-parent claim; pass parent_rev=none to skip that check (new/invariant probes), or skip_tests=true. With finish:true on PASS, it also runs the editor-finish evidence gate using the probe fields it just measured: pass bug/kind/level/reproduced/before/after (and screenshot for ui/startup/repaint, restarted for L3). That writes the finish evidence when accepted. With close:true on PASS it runs the same gate and then closes the bug ticket: status closed, the probe recorded on the ticket, commit recorded, and the ledger skeleton written under documentation/tasks/bugs/; nothing is closed when the gate does not accept. Without finish/close it returns the NEXT line and writes nothing."
   (list "probe"
         (list "type" "string" "required" t
               "description" "Probe file name under dev/probes, e.g. check-caret-escape.lisp.")
         "env"
         (list "type" "string"
               "description" "Optional space-separated KEY=VALUE tokens, e.g. OLD_MOTION=1.")
         "parent_rev"
         (list "type" "string"
               "description" "Parent revision for the red check (default HEAD^; none skips it).")
         "regressions"
         (list "type" "string"
               "description" "Optional comma/space-separated extra probe names that must stay green.")
         "timeout_ms"
         (list "type" "integer"
               "description" "Wall timeout per probe run in ms (default 300000; parent always 600000).")
         "test_timeout_sec"
         (list "type" "integer"
               "description" "Timeout for the image regression in seconds (default 120).")
         "skip_tests"
         (list "type" "boolean"
               "description" "Skip the image regression (for probes that cannot load eikonal.test).")
         "finish"
         (list "type" "boolean"
               "description" "On PASS, run the editor-finish evidence gate with the probe fields filled from this run.")
         "close"
         (list "type" "boolean"
               "description" "On PASS, run the evidence gate and then close the bug ticket (ledger + commit recorded). Implies finish.")
         "bug"
         (list "type" "string"
               "description" "Ticket id to close (default: the only open ticket), also used as the bug/ledger title for finish.")
         "kind"
         (list "type" "string"
               "description" "ui|startup|repaint|pure (finish:true; ui/startup/repaint also add the cold-start guard check-startup-frame.lisp to the regressions).")
         "level"
         (list "type" "string"
               "description" "L1 offscreen / L2 hot-loaded / L3 cold-start live (finish:true).")
         "reproduced"
         (list "type" "string"
               "description" "What reproduced before the change (finish:true).")
         "before"
         (list "type" "string"
               "description" "What failed before the change (finish:true).")
         "after"
         (list "type" "string"
               "description" "What passed after the change (finish:true).")
         "screenshot"
         (list "type" "string"
               "description" "Real-window screenshot path (ui/startup/repaint, finish:true).")
         "commit"
         (list "type" "string"
               "description" "Optional commit/HEAD id for the claim.")
         "restarted"
         (list "type" "boolean"
               "description" "Cold-start restart flag (required for L3)."))
   (lambda (args exec)
     (list "text" (%repair-verify-text args exec)))))

;;; ---------------------------------------------------------------------------
;;; repair-attempt: patch + one probe + rollback in one call
;;; ---------------------------------------------------------------------------

(defun %repair-rollback-status (probe-pass rollback rolled-back definition-snapshot
                                definition-restored coverage)
  "Classify what a repair-attempt rollback actually restored.

:COMPLETE needs the source form AND the live definition snapshot restored for
a form kind the snapshot covers.  A partial restore, an uncovered kind, a
failed source restore or a missing snapshot is :PARTIAL.  Nothing restored is
:FAILED; probe PASS is :NOT-NEEDED and rollback:false is :SKIPPED."
  (cond
    (probe-pass :not-needed)
    ((not rollback) :skipped)
    ((and rolled-back
          definition-snapshot
          definition-restored
          (eq coverage :function))
     :complete)
    ((or rolled-back definition-restored) :partial)
    (t :failed)))

(defun %repair-registry-lines (snapshot result &optional restore-error)
  "Render the RG1 registry-rollback report independently of definition rollback."
  (with-output-to-string (out)
    (format out "REGISTRY COVERAGE: :~a~%"
            (string-upcase
             (symbol-name
              (cond
                (restore-error :failed)
                ((null snapshot) :not-captured)
                (t (eikonal.selfmod:selfmod-state-coverage snapshot result))))))
    (when restore-error
      (format out "REGISTRY ROLLBACK: FAILED: ~a~%" restore-error))
    (when result
      (format out "REGISTRY PROVIDERS: ~{~a~^, ~}~%"
              (loop for row in (getf result :providers)
                    collect (format nil "~a :~a~@[ (~a)~]"
                                    (string-downcase
                                     (string (getf row :id)))
                                    (string-downcase
                                     (string (getf row :status)))
                                    (or (getf row :condition)
                                        (getf row :message))))))))

(defun %repair-attempt-text (args exec)
  "Patch one form, load it, run one probe, and restore the form if still red.

The point is the loop shape: the model asks once and gets the delta, the probe
verdict and the rollback result.  A live pass is explicitly a candidate, not
cold evidence."
  (let* ((probe (string-trim " " (or (%editor-arg args "probe") "")))
         (env (let ((value (%editor-arg args "env")))
                (and (plusp (length value)) (string-trim " " value))))
         (live (multiple-value-bind (value present)
                   (%platform-arg-value args "live")
                 (and present (not (null value)))))
         (rollback (multiple-value-bind (value present)
                       (%platform-arg-value args "rollback")
                     (if present (not (null value)) t)))
         (timeout (multiple-value-bind (value present)
                      (%platform-arg-value args "timeout_ms")
                    (and present value)))
         (start (get-internal-real-time)))
    (unless (%safe-probe-name-p probe)
      (error "probe must be a plain *.lisp file name under dev/probes: ~s" probe))
    (when (and env (not (%safe-probe-env-p env)))
      (error "env must be space-separated KEY=VALUE tokens: ~s" env))
    (let ((patch (handler-case
                     (%patch-form-source args exec :save t :load t :dry-run nil
                                         :snapshot-definition t
                                         :snapshot-registry t)
                   (error (condition)
                     (return-from %repair-attempt-text
                       (format nil "REPAIR-ATTEMPT: PATCH FAILED~%~a"
                               (princ-to-string condition)))))))
      (let ((load-status (getf patch :load-status)))
       (let ((load-registry-result nil)
             (load-registry-error nil)
             (restart-request-error nil)
             (loop-log-error nil))
        (when (member load-status '(:failed :restart-required))
          (when (and (eq load-status :failed)
                     (getf patch :registry-snapshot))
            ;; A failed load may already have run part of the form; put the
            ;; authoritative registry tables back even though the source form
            ;; itself stays saved.
            (handler-case
                (setf load-registry-result
                      (eikonal.selfmod:selfmod-restore-live-state
                       (getf patch :registry-snapshot)))
              (error (condition)
                (setf load-registry-error (princ-to-string condition)))))
          (when (and (eq load-status :restart-required)
                     (eikonal.selfmod:selfmod-pending-restart-p))
            (handler-case
                (eikonal.selfmod:selfmod-request-pending-restart
                 (format nil "repair-attempt saved a structural change to ~a"
                         (or (getf patch :form-name)
                             (getf patch :form-index)
                             "a source form"))
                 :operation :restart-required
                 :target (or (getf patch :form-name) (getf patch :form-index))
                 :session-id eikonal.selfmod:*selfmod-agent-session-id*
                :pending-verification
                 (list (format nil "run probe ~a cold after restart" probe)
                       (format nil "repair-verify ~a (HEAD green, parent red)" probe)))
              (error (condition)
                (setf restart-request-error (princ-to-string condition)))))
          (handler-case
              (eikonal.selfmod:selfmod-record-loop-event
               (list :kind :repair-attempt
                     :tool "lisp-source"
                     :op "repair-attempt"
                     :session eikonal.selfmod:*selfmod-agent-session-id*
                     :live (and live t)
                     :probe probe
                     :form-name (getf patch :form-name)
                     :form-index (getf patch :form-index)
                     :form-kind (getf patch :form-kind)
                     :probe-pass nil
                     :rolled-back nil
                     :rollback-status (if (eq load-status :restart-required)
                                          :restart-required
                                          :load-failed)
                     :definition-restored nil
                     :restart-requested (and (eq load-status :restart-required)
                                             (null restart-request-error))
                     :elapsed-ms (round (* 1000 (- (get-internal-real-time) start))
                                       internal-time-units-per-second)))
            (error (condition)
              (setf loop-log-error (princ-to-string condition))))
          (return-from %repair-attempt-text
            (with-output-to-string (out)
              (format out "REPAIR-ATTEMPT: PATCH SAVED BUT NOT LOADED (~a)~%"
                      load-status)
              (format out "~a" (%lisp-source-patch-text patch))
              (format out "DEFINITION COVERAGE: ~s~%"
                      (eikonal.selfmod:selfmod-definition-coverage
                       (getf patch :form-kind)))
              (when (getf patch :definition-snapshot-error)
                (format out "DEFINITION SNAPSHOT: FAILED: ~a~%"
                        (getf patch :definition-snapshot-error)))
              (format out "ROLLBACK-STATUS: ~a~%"
                      (if (eq load-status :restart-required)
                          ":RESTART-REQUIRED"
                          ":LOAD-FAILED"))
              (when restart-request-error
                (format out "RESTART REQUEST: FAILED: ~a~%"
                        restart-request-error))
              (when loop-log-error
                (format out "LOOP-LOG: FAILED: ~a~%" loop-log-error))
              (when (eq load-status :failed)
                (format out "~a"
                        (%repair-registry-lines
                         (getf patch :registry-snapshot)
                         load-registry-result load-registry-error)))
              (format out "NEXT: ~a~%"
                      (if (eq load-status :restart-required)
                          "structural change: restart the image; this cannot hot-load."
                          "the load failed; fix the form before probing.")))))))
      (let* ((probe-text
               (handler-case
                   (if live
                       (%live-probe-text probe timeout :exec exec)
                       (%run-dev-probe probe env timeout :exec exec))
                 (error (condition)
                   (format nil "@@@ PROBE ERROR: ~a~%"
                           (princ-to-string condition)))))
             (probe-pass (%probe-pass-p probe-text))
             (rolled-back nil)
             (rollback-error nil)
             (coverage (eikonal.selfmod:selfmod-definition-coverage
                        (getf patch :form-kind))))
        (let ((definition-restored nil)
              (definition-restore-error nil)
              (registry-result nil)
              (registry-restore-error nil)
              (loop-log-error nil))
          (when (and (not probe-pass) rollback)
            (handler-case
                (let ((row (%platform-query
                            :lisp-source-replace-form
                            (list :path (%source-path-argument args)
                                  :new-text (getf patch :old-text)
                                  :name (getf patch :form-name)
                                  :index (getf patch :form-index)
                                  :revision (getf patch :revision-after)
                                  :save t
                                  :load t)
                            exec)))
                  (setf rolled-back (eq (getf row :status) :ok)))
              (error (condition)
                (setf rollback-error (princ-to-string condition))))
            ;; SE1.6: source reload can fail or be refused as structural;
            ;; restore the captured live definition independently.
            (when (getf patch :definition-snapshot)
              (handler-case
                  (progn
                    (eikonal.selfmod:selfmod-restore-definition
                     (getf patch :definition-snapshot))
                    (setf definition-restored t))
                (error (condition)
                  (setf definition-restore-error (princ-to-string condition)))))
            ;; RG1: registry tables are restored after source/definition
            ;; rollback, and reported as their own layer.
            (when (and (getf patch :registry-snapshot)
                       (not probe-pass) rollback)
              (handler-case
                  (setf registry-result
                        (eikonal.selfmod:selfmod-restore-live-state
                         (getf patch :registry-snapshot)))
                (error (condition)
                  (setf registry-restore-error
                        (princ-to-string condition))))))
          (let* ((status (%repair-rollback-status
                          probe-pass rollback rolled-back
                          (getf patch :definition-snapshot)
                          definition-restored coverage)))
            (handler-case
                (eikonal.selfmod:selfmod-record-loop-event
                 (list :kind :repair-attempt
                       :tool "lisp-source"
                       :op "repair-attempt"
                       :session eikonal.selfmod:*selfmod-agent-session-id*
                       :live (and live t)
                       :probe probe
                       :form-name (getf patch :form-name)
                       :form-index (getf patch :form-index)
                       :form-kind (getf patch :form-kind)
                       :probe-pass (and probe-pass t)
                       :rolled-back (and rolled-back t)
                       :rollback-status status
                       :definition-restored (and definition-restored t)
                       :restart-requested (eikonal.selfmod:selfmod-pending-restart-p)
                       :elapsed-ms (round (* 1000 (- (get-internal-real-time) start))
                                         internal-time-units-per-second)))
              (error (condition)
                (setf loop-log-error (princ-to-string condition))))
            (with-output-to-string (out)
          (format out "REPAIR-ATTEMPT: patched [~a] ~a  revision ~a → ~a~%"
                  (getf patch :form-index) (getf patch :form-name)
                  (getf patch :revision-before) (getf patch :revision-after))
          (when (getf patch :revision-override)
            (format out "REVISION: used the open buffer's ~a instead of the passed disk stamp ~a~%"
                    (getf (getf patch :revision-override) :to)
                    (getf (getf patch :revision-override) :from)))
          (format out "DELTA: ~s → ~s~%"
                  (getf patch :patch-old) (getf patch :patch-new))
          (format out "FORM KIND: ~s; DEFINITION COVERAGE: ~s~%"
                  (or (getf patch :form-kind) :unknown) coverage)
          (when (getf patch :definition-snapshot-error)
            (format out "DEFINITION SNAPSHOT: FAILED: ~a~%"
                    (getf patch :definition-snapshot-error)))
          (when loop-log-error
            (format out "LOOP-LOG: FAILED: ~a~%" loop-log-error))
          (format out "PROBE: ~a (~a)~%" (if probe-pass "PASS" "FAIL")
                  (if live "live" "cold"))
          (dolist (line (uiop:split-string probe-text :separator '(#\Newline)))
            (when (search "PROBE-SOURCE:" line)
              (format out "  ~a~%" (string-trim " " line))))
          (dolist (line (%verify-probe-failure-lines probe-text :limit 12))
            (format out "  ~a~%" (string-trim " " line)))
          (when definition-restore-error
            (format out "DEFINITION ROLLBACK: FAILED: ~a~%" definition-restore-error))
          (when definition-restored
            (format out "DEFINITION ROLLBACK: restored ~a~%"
                    (eikonal.selfmod:selfmod-definition-snapshot-name
                     (getf patch :definition-snapshot))))
          (when (and (not probe-pass) rollback)
            (format out "~a"
                    (%repair-registry-lines
                     (getf patch :registry-snapshot)
                     registry-result registry-restore-error)))
          (cond
            (probe-pass
             (format out "ROLLBACK: not needed~%"))
            (rolled-back
             (format out "ROLLBACK: restored the old form (revision ~a)~%"
                     (getf patch :revision-after)))
            (rollback-error
             (format out "ROLLBACK: FAILED: ~a~%" rollback-error))
            (t
             (format out "ROLLBACK: skipped; the failing patch is still loaded.~%")))
          (format out "ROLLBACK-STATUS: :~a~%"
                  (string-upcase (symbol-name status)))
          (when (eq coverage :function)
            (format out "ROLLBACK-SCOPE: source form + live function/generic definition; not a semantic rollback of already-compiled/inlined callers, specials, registries, caches or threads.~%"))
          (format out "NEXT: ~a~%"
                  (cond
                    ((and probe-pass live)
                     "a live PASS is a candidate, not cold evidence: run repair-verify (cold HEAD + parent) before editor-finish.")
                    (probe-pass
                     "run repair-verify for the parent-red check, then the ledger/commit/editor-finish.")
                    (rolled-back
                     "the form is back to the old text; revise the patch and retry.")
                    (t
                     "the failing patch is still loaded; patch again, or restore it with lisp-source replace-form."))))))))))

(defun %editor-tool-repair-attempt-definition ()
  "The `lisp-source {op:\"repair-attempt\"}' patch+probe+rollback tool."
  (%editor-tool
   "lisp-source-repair-attempt"
   "One repair iteration: patch one form (OLD→NEW, OLD unique), save+load it, run ~
one probe, and restore the old form when the probe is still red. Use this instead ~
of edit + run-probe + read-log + manual revert. REVISION is mandatory. LIVE:true ~
runs a GUI-free dev probe carrying a LIVE-PROBE marker in this image (1-3s, candidate ~
evidence); the default is a cold child. ROLLBACK defaults to true. A live PASS still ~
needs one cold repair-verify before editor-finish."
   (list "path"
         (list "type" "string"
               "description" "File path or buffer name (default: current page).")
         "old" (list "type" "string" "required" t
                     "description" "Text inside the form to replace (must be unique).")
         "new" (list "type" "string"
                     "description" "Replacement text; empty deletes OLD.")
         "probe" (list "type" "string" "required" t
                       "description" "Probe file name under dev/probes.")
         "name" (list "type" "string" "description" "Form name (unique).")
         "index" (list "type" "integer" "description" "0-based form index.")
         "revision" (list "type" "integer" "required" t
                          "description" "Revision from lisp-inspect {op:\"source-outline\"}.")
         "env" (list "type" "string"
                     "description" "Space-separated KEY=VALUE tokens for the probe.")
         "live" (list "type" "boolean"
                      "description" "Run a marked GUI-free probe in this image (candidate evidence); default false = cold.")
         "rollback" (list "type" "boolean"
                          "description" "Restore the old form on a red probe (default true).")
         "timeout_ms" (list "type" "integer"
                            "description" "Probe wall timeout in ms (live default 5000, cold default 300000)."))
   (lambda (args exec)
     (list "text" (%repair-attempt-text args exec)))))

;;; ---------------------------------------------------------------------------
;;; editor-finish: the evidence gate before "fixed"
;;; ---------------------------------------------------------------------------
;;;
;;; 2026-12-11 的输入框圆角连修 8 轮，探针 5 次全绿而用户看到的弧仍然断；根因之一是
;;; "修好了"只是一句自然语言。这个工具把完成声明变成必填字段：级别、复现状态、修前/
;;; 修后、父提交红/当前绿、真窗截图。它不证明证据为真（verifier 仍要重跑），但缺项
;;; 或级别不匹配就不能返回 ACCEPTED，模型没法只靠措辞过关。

(defparameter +editor-finish-parameters+
  (list "bug"
        (list "type" "string" "required" t
              "description" "Short bug or symptom name.")
        "kind"
        (list "type" "string" "required" t
              "description" "ui, startup, repaint or pure."
              "enum" (vector "ui" "startup" "repaint" "pure"))
        "level"
        (list "type" "string" "required" t
              "description" "Evidence level: L1 offscreen probe, L2 hot-loaded live window, L3 cold-start live window + real keys + screenshot."
              "enum" (vector "L1" "L2" "L3"))
        "reproduced"
        (list "type" "string" "required" t
              "description" "The exact reported state reproduced: focus, keystrokes, cold start, task bar, scroll.")
        "restarted"
        (list "type" "boolean"
              "description" "Did you restart after the change? Required for L3 and for startup/repaint.")
        "before"
        (list "type" "string" "required" t
              "description" "What failed before the change: probe output, missing pixels, screenshot observation.")
        "after"
        (list "type" "string" "required" t
              "description" "What passed after the change, with the same observation.")
        "probe_name"
        (list "type" "string" "required" t
              "description" "Committed probe file, e.g. check-composer-corners.lisp.")
        "probe_parent"
        (list "type" "string" "required" t
              "description" "Result on the parent commit (must be a failure).")
        "probe_head"
        (list "type" "string" "required" t
              "description" "Result on HEAD (must be a pass).")
        "screenshot"
        (list "type" "string"
              "description" "Real-window screenshot path (required for ui/startup/repaint).")
        "commit"
        (list "type" "string"
              "description" "Optional commit/HEAD id this claim is about."))
  "editor-finish 的联合参数：只要求证据字段，不写文件。")

(defun %finish-string (args key)
  "KEY as a trimmed non-empty string, or NIL."
  (let* ((value (%editor-arg args key))
         (trimmed (and (stringp value)
                       (string-trim '(#\Space #\Tab #\Newline #\Return) value))))
    (and trimmed (plusp (length trimmed)) trimmed)))

(defun %finish-screenshot-p (path)
  "True when PATH names an existing image file."
  (and (stringp path)
       (plusp (length path))
       ; swallow-ok: finish 截图路径解析回落；非法路径按不存在处理
       (let* ((parsed (ignore-errors (uiop:parse-native-namestring path)))
              (full (and parsed (uiop:merge-pathnames* parsed (uiop:getcwd))))
              (type (and full (pathname-type full))))
         (and full
              (probe-file full)
              (member (string-downcase (or type "")) '("png" "ppm" "jpg" "jpeg")
                      :test #'equal)
              t))))

(defun %finish-turn-context (exec)
  "Return (VALUES TURN-ID TURN-START-UNIVERSAL SESSION) for EXEC's chat turn.

The turn start is the wall clock at CHAT-BEGIN-TURN, reconstructed from the
session's monotonic start (the session stores GET-INTERNAL-REAL-TIME).  A direct
caller with no chat turn gets a manual id and a 15-minute freshness window."
  (let* ((session (%editor-session exec))
         (now (get-universal-time))
         (serial (and session
                      ; swallow-ok: finish 回合序列/开始时间探测回落；直接调用使用 manual id 和 15 分钟窗口
                      (ignore-errors
                        (eikonal.chat::chat-session-turn-serial session))))
         (started (and session
                       ; swallow-ok: finish 回合序列/开始时间探测回落；直接调用使用 manual id 和 15 分钟窗口
                       (ignore-errors
                         (eikonal.chat::chat-session-turn-started-at session))))
         (start (and started
                     (- now (round (/ (- (get-internal-real-time) started)
                                      internal-time-units-per-second))))))
    (values (if serial
                (format nil "turn-~d-~d" serial now)
                (format nil "manual-~d" now))
            (if session (or start now) (- now 900))
            session)))

(defun %platform-function (name)
  "Symbol-function for NAME in EIKONAL.EDITOR.PLATFORM, or NIL.

The harness system does not depend on the platform package (only eikonal.editor
loads it), so the evidence code reaches it by name at runtime instead of making
the package part of the read-time image."
  (let* ((package (find-package "EIKONAL.EDITOR.PLATFORM"))
         (symbol (and package (find-symbol name package))))
    (and symbol (fboundp symbol) (symbol-function symbol))))

(defun %platform-call (name &rest args)
  (let ((function (%platform-function name)))
    (and function (apply function args))))

(defun %probe-source-file (name)
  "The probe file for NAME under the eikonal checkout's dev/probes, or NIL."
  (let ((dir (%dev-probes-directory)))
    (and dir
         (stringp name)
         (plusp (length name))
         (probe-file (merge-pathnames name dir)))))

(defun %probe-source-identity (name &key exec path)
  "Source provenance for the probe NAME: path, SHA256, author and turn change.

Author is a tool-level heuristic, not a security boundary: a probe whose file
mtime is at or after the current turn start is marked :AGENT / :SELF-CHECK;
otherwise :OWNER / :OWNER-ACCEPTANCE.  The hash and changed-in-turn flag are
always recorded so a changed probe can never be silently presented as an
independent acceptance probe."
  (let ((name (string-trim " " (or name ""))))
    (unless (%safe-probe-name-p name)
      (error "probe must be a plain *.lisp file name under dev/probes: ~s" name))
    (let* ((file (or (and path (probe-file path))
                     (%probe-source-file name)))
           (full (and file (probe-file file))))
      (unless full
        (error "PROBE_NOT_FOUND: ~a under ~a" name (%dev-probes-directory)))
      (multiple-value-bind (turn-id turn-start session)
          (%finish-turn-context exec)
        (declare (ignore session))
        (let* ((mtime (file-write-date full))
               (sha (%platform-call "PLATFORM-FILE-SHA256" full))
               (changed (and mtime turn-start (>= mtime turn-start)))
               (author (if changed :agent :owner)))
          (unless sha
            (error "PROBE_SOURCE_HASH_FAILED: ~a" (namestring full)))
          (list :name name
                :path (namestring full)
                :sha256 sha
                :author author
                :changed-in-turn (and changed t)
                :evidence-class (if changed :self-check :owner-acceptance)
                :mtime mtime
                :turn turn-id
                :turn-start turn-start))))))

(defun %probe-source-line (identity)
  "One machine-readable PROBE-SOURCE line for a probe identity plist."
  (format nil "PROBE-SOURCE: name=~a path=~a sha256=~a author=~a changed-in-turn=~a evidence-class=~a"
          (getf identity :name)
          (getf identity :path)
          (getf identity :sha256)
          (string-downcase (symbol-name (getf identity :author)))
          (if (getf identity :changed-in-turn) "true" "false")
          (string-downcase (symbol-name (getf identity :evidence-class)))))

(defun %finish-screenshot-evidence (path turn-start current-scene)
  "Validate PATH: fresh for TURN-START, hashed, and from CURRENT-SCENE.

Returns (VALUES INFO REASONS).  INFO is NIL when any check fails; REASONS is the
list of human-readable refusals.  The three checks are all required: an old
screenshot, a mutated screenshot and a screenshot of another window are each
enough to make the claim unverifiable."
  (let ((reasons '()))
    (if (not (%finish-screenshot-p path))
        (values nil
                (list (format nil "screenshot does not name an existing png/ppm/jpg: ~s"
                              path)))
        (let* ((parsed (uiop:parse-native-namestring path))
               (full (uiop:merge-pathnames* parsed (uiop:getcwd)))
               ; swallow-ok: 截图 mtime 读不到会进入失败原因列表，不是静默吞
               (mtime (ignore-errors (file-write-date full)))
               (sha (%platform-call "PLATFORM-FILE-SHA256" full))
               (side (%platform-call "PLATFORM-READ-SCREENSHOT-SCENE" full))
               (side-scene (getf side :scene))
               (side-image (getf side-scene :image))
               (current-image (getf current-scene :image)))
          (unless mtime
            (push (format nil "cannot read the screenshot mtime: ~s" full) reasons))
          (when (and mtime turn-start (< mtime turn-start))
            (push (format nil "screenshot older than turn (mtime ~d < turn start ~d)"
                          mtime turn-start)
                  reasons))
          (cond
            ((null side)
             (push "screenshot has no .scene.sexp sidecar (capture it with editor-snapshot)"
                   reasons))
            (t
             (unless (equal sha (getf side :sha256))
               (push "screenshot sha256 does not match its sidecar" reasons))
             (unless (eql mtime (getf side :mtime))
               (push "screenshot mtime changed after capture (sidecar mtime mismatch)"
                     reasons))
             (unless (and current-image side-image
                          (equal (getf current-image :image-id)
                                 (getf side-image :id)))
               (push (format nil "screenshot scene image id ~s does not match current scene ~s"
                             (getf side-image :id)
                             (getf current-image :image-id))
                     reasons))
             ;; A screenshot of a window of another size is another target:
             ;; the 2026-12-11 blur only exists while the sheet is bigger than
             ;; the window, so the pair must match.
             (let ((side-window (getf side-scene :window))
                   (current-window (getf current-scene :window)))
               (unless (and side-window current-window
                            (= (or (getf side-window :width) -1)
                               (or (getf current-window :width) -2))
                            (= (or (getf side-window :height) -1)
                               (or (getf current-window :height) -2)))
                 (push (format nil "screenshot window ~s does not match current window ~s"
                               side-window current-window)
                       reasons)))
             ;; A frame whose sheet overflows (or a pane whose minimum exceeds
             ;; its region) is still the bug: a UI claim on that state is not a
             ;; fix, however good the screenshot looks.
             (let ((frame (getf current-scene :frame)))
               (when (getf frame :overflow)
                 (push (format nil "current frame overflows (~d pane(s): ~s); fix the layout before claiming"
                               (length (getf frame :panes))
                               (mapcar (lambda (pane) (getf pane :pane))
                                       (getf frame :panes)))
                       reasons)))))
          (values (and (null reasons)
                       (list :path (namestring full)
                             :mtime mtime
                             :sha256 sha
                             :scene side-scene
                             :sidecar (getf side :sidecar)))
                  (nreverse reasons))))))

(defun %git-common-directory (root)
  "ROOT's git common directory (the one that holds eikonal-evidence), or NIL.

A linked worktree has `.git' as a FILE pointing at <main>/.git/worktrees/<name>;
evidence belongs to the repository, so ask git instead of assuming ROOT/.git is a
directory.  `git rev-parse --git-common-dir' answers `.git' for the main checkout
(relative to ROOT) and an absolute path for a linked worktree."
  (when root
    (handler-case
        (let* ((output (uiop:run-program
                        (list "git" "-C" (namestring root)
                              "rev-parse" "--git-common-dir")
                        :output '(:string :stripped t)
                        :error-output :output
                        :ignore-error-status t))
               (trimmed (string-trim '(#\Space #\Tab #\Newline #\Return)
                                     (or output ""))))
          (when (plusp (length trimmed))
            (let ((dir (uiop:ensure-directory-pathname
                        (uiop:parse-native-namestring trimmed))))
              (if (uiop:absolute-pathname-p dir)
                  dir
                  (merge-pathnames dir (uiop:ensure-directory-pathname root))))))
      (error () nil))))

(defun %finish-evidence-directory ()
  "The repository's <git-common-dir>/eikonal-evidence/ (worktree-safe), or NIL."
  ; swallow-ok: 证据目录的 EIKONAL 根探测回落；找不到时后续报告无证据目录
  (let* ((root (ignore-errors (%platform-call "PLATFORM-EIKONAL-ROOT")))
         (git-dir (and root (%git-common-directory root))))
    (and git-dir (merge-pathnames "eikonal-evidence/" git-dir))))

(defun %finish-write-evidence (turn-id claim scene screenshot)
  "Write <git-common-dir>/eikonal-evidence/<TURN-ID>.json (0600).

Returns (VALUES PATH REASONS).  Evidence may not live only in the tool result:
if the file cannot be written the caller must turn an otherwise accepted claim
into NOT ACCEPTED."
  (let ((dir (%finish-evidence-directory)))
    (if (null dir)
        (values nil (list "cannot locate the git common directory for eikonal-evidence"))
        (let ((file (merge-pathnames (format nil "~a.json" turn-id) dir)))
          (handler-case
              (progn
                (ensure-directories-exist file)
                (with-open-file (out file :direction :output :if-exists :supersede
                                          :external-format :utf-8)
                  (write-string
                   (eikonal.harness.util.json:json-stringify
                    (list :schema 1
                          :turn turn-id
                          :created (get-universal-time)
                          :claim claim
                          :scene scene
                          :screenshot (and screenshot
                                            (list :path (getf screenshot :path)
                                                  :mtime (getf screenshot :mtime)
                                                  :sha256 (getf screenshot :sha256)))
                          :probe (getf claim :probe)))
                   out)
                  (terpri out))
                ; swallow-ok: 写证据后 chmod 是权限清理
                (ignore-errors (sb-posix:chmod (namestring file) #o600))
                (values (namestring file) nil))
            (error (condition)
              (values nil
                      (list (format nil "could not write the evidence file: ~a"
                                    condition)))))))))

(defun %editor-finish-verdict (args &key exec)
  "Validate a fix claim.  Returns (VALUES ACCEPTED-P MISSING REASONS TEXT).

On acceptance, writes <git-common-dir>/eikonal-evidence/<turn-id>.json and includes its path
in the verdict; a write failure turns the verdict into NOT ACCEPTED."
  (let* ((bug (%finish-string args "bug"))
         (kind (string-downcase (or (%finish-string args "kind") "")))
         (level (string-upcase (or (%finish-string args "level") "")))
         (reproduced (%finish-string args "reproduced"))
         (before (%finish-string args "before"))
         (after (%finish-string args "after"))
         (probe-name (%finish-string args "probe_name"))
         (probe-parent (%finish-string args "probe_parent"))
         (probe-head (%finish-string args "probe_head"))
         (screenshot (%finish-string args "screenshot"))
         (commit (%finish-string args "commit"))
         (restarted (multiple-value-bind (value present)
                        (%platform-arg-value args "restarted")
                      (and present (not (null value)) t)))
         (missing '())
         (reasons '())
         (probe-source
           (when (and probe-name (plusp (length probe-name)))
             (handler-case
                 (%probe-source-identity probe-name :exec exec)
               (error (condition)
                 (push (format nil "probe source could not be read: ~a"
                               (princ-to-string condition))
                       reasons)
                 nil))))
         (probe-class (and probe-source (getf probe-source :evidence-class)))
         (screenshot-info nil)
         (screenshot-reasons '())
         (evidence-path nil))
    (multiple-value-bind (turn-id turn-start session)
        (%finish-turn-context exec)
      (declare (ignore session))
      ;; SE1.2: a structural change mid-turn makes pending-restart a legal
      ;; terminal.  Do not keep testing the old image and do not force a fake
      ;; PASS: say what was validated and how to continue after restart.
      ;; A pending-restart query failure must not look like "no pending
      ;; restart": let it fail the finish call instead of accepting a fix
      ;; while the image still owes a restart.
      (let ((pending (eikonal.selfmod:selfmod-pending-restart-state)))
        (when (and pending (not restarted))
          (return-from %editor-finish-verdict
            (values :pending-restart
                    nil
                    nil
                    (format nil "FINISH: PENDING-RESTART~%~aAuto-restart: ~a~%This is a legal turn terminal, not an accepted fix.~%"
                            ; swallow-ok: summary is optional presentation; the raw pending state is the fallback
                            (or (ignore-errors
                                  (eikonal.selfmod:selfmod-pending-restart-summary))
                                (format nil "pending state: ~s~%" pending))
                            (if (eikonal.selfmod:selfmod-auto-restart-enabled-p)
                                "enabled (the supervisor restarts after this turn)"
                                "disabled (pending request waits for the user)"))))))
      (when screenshot
        (let ((current-scene (and exec
                                  ; swallow-ok: scene failure leaves current-scene NIL and the screenshot check rejects it with reasons
                                  (ignore-errors
                                    (%platform-query :scene '() exec)))))
          (multiple-value-setq (screenshot-info screenshot-reasons)
            (%finish-screenshot-evidence screenshot turn-start current-scene))))
      (dolist (pair (list (cons bug "bug")
                          (cons kind "kind")
                          (cons level "level")
                          (cons reproduced "reproduced")
                          (cons before "before")
                          (cons after "after")
                          (cons probe-name "probe_name")
                          (cons probe-parent "probe_parent")
                          (cons probe-head "probe_head")))
        (unless (car pair) (push (cdr pair) missing)))
      (unless (member kind '("ui" "startup" "repaint" "pure") :test #'string=)
        (push (format nil "kind must be ui|startup|repaint|pure, got ~s" kind) reasons))
      (unless (member level '("L1" "L2" "L3") :test #'string=)
        (push (format nil "level must be L1|L2|L3, got ~s" level) reasons))
      (when (and (member kind '("ui" "startup" "repaint") :test #'string=)
                 (not (string= level "L3")))
        (push "ui/startup/repaint claims require L3 (cold-start live window + real keys + screenshot)"
              reasons))
      (when (and (string= level "L3") (not restarted))
        (push "L3 means a cold start: restarted must be true" reasons))
      (when (and (member kind '("ui" "startup" "repaint") :test #'string=)
                 (null screenshot))
        (push "ui/startup/repaint claims require a real-window screenshot path" reasons))
      (when (and screenshot (null screenshot-info))
        (push "screenshot facts could not be validated" reasons))
      (when screenshot-reasons
        (setf reasons (append reasons screenshot-reasons)))
      (let ((accepted (and (null missing) (null reasons))))
        (when accepted
          (multiple-value-bind (file write-reasons)
              (%finish-write-evidence
               turn-id
               (list :bug bug :kind kind :level level :reproduced reproduced
                     :before before :after after :commit commit
                     :probe (list :name probe-name
                                  :parent probe-parent
                                  :head probe-head
                                  :source probe-source
                                  :class probe-class
                                  :evidence-class probe-class))
               (and screenshot-info (getf screenshot-info :scene))
               screenshot-info)
            (if file
                (setf evidence-path file)
                (setf reasons (append reasons write-reasons)
                      accepted nil))))
        (values accepted
                (nreverse missing)
                (nreverse reasons)
                (with-output-to-string (out)
                  (if accepted
                      (format out "FINISH: ACCEPTED (~a ~a)~%bug: ~a~@[ commit ~a~]~%reproduced: ~a~%probe: ~a (parent: ~a; HEAD: ~a)~%~@[screenshot: ~a~%~]~@[evidence: ~a~%~]"
                              level kind bug commit reproduced probe-name
                              probe-parent probe-head screenshot evidence-path)
                      (progn
                        (format out "FINISH: NOT ACCEPTED~%")
                        (when missing
                          (format out "missing: ~{~a~^, ~}~%" missing))
                        (when reasons
                          (format out "reasons:~%~{  - ~a~%~}" reasons))))
                  (when probe-source
                    (format out "probe-source: ~a~%"
                            (%probe-source-line probe-source)))
                  (format out "Note: this checks the shape of the evidence, not its truth; a verifier must re-run the probe and inspect the screenshot.~%")))))))

(defun %editor-tool-finish-definition ()
  "The `editor-finish' evidence gate: refuse an unstructured \"fixed\"."
  (%editor-tool
   "editor-finish"
   "Validate a fix claim before you say fixed. Requires bug, kind (ui/startup/repaint/pure), level (L1 offscreen/L2 hot-loaded/L3 cold-start live), reproduced, before, after, probe_name, probe_parent, probe_head. ui/startup/repaint need L3 + restarted + a real-window screenshot path. Returns ACCEPTED only when every field is present, the level matches the kind, and the screenshot exists. It does not prove the evidence is true."
   +editor-finish-parameters+
   (lambda (args exec)
     (declare (ignore exec))
     (list "text" (nth-value 3 (%editor-finish-verdict args :exec exec))))))

;;; ---------------------------------------------------------------------------
;;; editor-verify: build the independent verifier prompt
;;; ---------------------------------------------------------------------------
;;;
;;; 同一进程里的 builder 不能既写又判。这里不自动 spawn（eikonal.harness 的
;;; subagent 工具只接受 preset，不能从工具里安全地再调一个工具），而是把验收
;;; 角色写死成一段可复制的 prompt：lead 用 subagent 把它发出去，子代理在 fresh
;;; context 里只看用户报告与证据，不看补丁理由。

(defun %editor-verify-text (args &key exec)
  "Turn a complete finish claim into a verifier subagent prompt."
  (multiple-value-bind (accepted missing reasons finish-text)
      (%editor-finish-verdict args :exec exec)
    (declare (ignore missing reasons))
    (if (not accepted)
        (concatenate 'string
                     finish-text
                     (format nil "~%VERIFY: cannot build a verifier prompt until the claim is complete; fix the fields/reasons above.~%"))
        (let ((bug (%finish-string args "bug"))
              (kind (%finish-string args "kind"))
              (level (%finish-string args "level"))
              (reproduced (%finish-string args "reproduced"))
              (before (%finish-string args "before"))
              (after (%finish-string args "after"))
              (probe (%finish-string args "probe_name"))
              (parent (%finish-string args "probe_parent"))
              (head (%finish-string args "probe_head"))
              (screenshot (%finish-string args "screenshot")))
          (with-output-to-string (out)
            (format out "You are a verifier for an eikonal fix. You did NOT write this fix; do not trust its commit message. ~
You must not edit source or call lisp-source, lisp-load, lisp-eval, write, edit, apply_patch or bash. ~
Use only read/grep/glob/read_image/editor/run-probe/lisp-inspect. editor-act is NOT in your tool surface.~%~%")
            (format out "Claim:~%  bug: ~a~%  kind/level: ~a / ~a~%  reproduced: ~a~%  before: ~a~%  after: ~a~%  probe: ~a (parent: ~a; HEAD: ~a)~@[~%  screenshot: ~a~]~%~%"
                    bug kind level reproduced before after probe parent head screenshot)
            (format out "Verify, in this order:~%~
1. Call editor {op:\"scene\"} and record image mode/hot, window, focus, composer ring/region. ~
If the claim is L3, the target must be a cold start; if hot=yes or the image id differs, say so and FAIL.~%~
2. Reproduce from the committed probe and screenshot. You have no editor-act in this child: live key input is the parent's L3 evidence; if you cannot push it, put the live reproduction under CANNOT_CHECK.~%~
3. Run the probe on HEAD with run-probe; it must pass. You can read history/diff with lisp-inspect {op:\"git\", query:\"diff\", rev, file} and run the same probe on the parent with run-probe {rev:\"<parent>\"} (detached worktree, cold build up to 10 minutes; the result prints built-p and elapsed). If the worktree cannot build, put parent-red under CANNOT_CHECK with the error.~%~
4. Inspect the screenshot; confirm it is the same target and the reported defect is gone. A synthetic ideal ring is not evidence.~%~
5. Try one adjacent path only if your read-only surface can express it (probe env, screenshot region, records); otherwise put the missing path under CANNOT_CHECK.~%~%")
            (format out "Return exactly:~%VERDICT: PASS|FAIL~%REPRODUCED: ...~%EVIDENCE: ...~%CANNOT_CHECK: ...~%")
            (format out "If any step fails or cannot be checked, answer FAIL; do not write source.~%"))))))

(defun %editor-tool-verify-definition ()
  "The `editor-verify' prompt builder: a fresh-context, read-only verifier."
  (%editor-tool
   "editor-verify"
   "Build a verifier prompt from a complete fix claim. It first runs the same evidence gate as editor-finish, then returns a prompt to pass to subagent: the verifier must reproduce the reported state, run the probe, inspect the screenshot, and answer VERDICT: PASS|FAIL. The verifier is instructed to be read-only and not to trust the fix."
   +editor-finish-parameters+
   (lambda (args exec)
     (list "text" (%editor-verify-text args :exec exec)))))

;;; ---------------------------------------------------------------------------
;;; editor-verify-run: actually run the verifier child
;;; ---------------------------------------------------------------------------
;;;
;;; `editor {op:"verify"}' 只造 prompt；这一段把它真的交给 subagent。子代理是独立
;;; 上下文（fresh spawn），用 verifier persona，tool-filter 是严格只读：`editor-act`
;;; 整体不在 allow 里（它的 edit 与 input 无法按 op 分开），live key input 由父代理做，
;;; verifier 只看 probe/截图并把无法复核的项写进 CANNOT_CHECK。

(defparameter +verifier-persona+
  (concatenate
   'string
   "You are a verifier for an eikonal fix. You did NOT write this fix; you do not "
   "trust its commit message. You are strictly read-only: never edit source, never "
   "call lisp-source, lisp-load, lisp-eval, write, edit, apply_patch or bash. "
   "editor-act is not in your tool surface, so you cannot push live input; use the "
   "committed probe and screenshot, and put live reproduction under CANNOT_CHECK. "
   "You may read git history/diff with lisp-inspect {op:\"git\"} and run a probe "
   "against a revision with run-probe {rev:\"...\"}. "
   "Run the probe, inspect the screenshot, and answer VERDICT: PASS|FAIL with "
   "evidence. If you cannot check a step, say CANNOT_CHECK; do not guess.")
  "The child persona for editor-verify-run. The prompt repeats the prohibition; the
persona is what the child sees even if it never reads the prompt twice.")

(defun %verifier-tool-filter ()
  "A hard read-only allow list: read path + editor query + probe/image tools.

`editor-act' is deliberately absent.  It carries edit/undo/redo and its input op
cannot be separated by this filter; live key input stays the parent's L3 evidence,
while the verifier inspects the committed probe and screenshot.  That makes the
child strictly read-only instead of relying on the persona alone."
  (list :allow (vector "read" "grep" "glob" "read_image"
                       "editor" "run-probe" "lisp-inspect")))

(defun %subagent-block-text (block)
  (when block
    (or (nth-value 0 (eikonal.harness.util.json:json-object-field block "text"))
        (nth-value 0 (eikonal.harness.util.json:json-object-field block :text))
        (and (stringp block) block))))

(defun %subagent-output-text (value)
  "Render a child run's output content blocks as text."
  (let ((output (or (nth-value 0 (eikonal.harness.util.json:json-object-field value "output"))
                    (nth-value 0 (eikonal.harness.util.json:json-object-field value :output)))))
    (cond
      ((stringp output) output)
      ((vectorp output)
       (with-output-to-string (out)
         (loop for block across output
               for text = (%subagent-block-text block)
               when text do (write-string text out))))
      ((listp output)
       (with-output-to-string (out)
         (dolist (block output)
           (let ((text (%subagent-block-text block)))
             (when text (write-string text out))))))
      (output (format nil "~s" output))
      (t ""))))

(defun %editor-verify-run-text (args exec)
  "Build the verifier prompt, spawn a fresh read-only child, and return its output."
  (let ((prompt (%editor-verify-text args :exec exec)))
    (if (search "cannot build a verifier prompt" prompt)
        prompt
        (let* ((agent (eikonal.harness.api.values:execution-agent exec))
               (ctx (and agent (eikonal.harness.api.values:agent-ctx agent)))
               (runtime (and ctx
                             (eikonal.harness.api.values:context-get
                              ctx
                              eikonal.harness.api.values:+subagents-service-name+
                              :strict nil))))
          (unless agent
            (error "editor-verify-run needs a calling agent"))
          (unless runtime
            (error "editor-verify-run needs the subagent runtime service"))
          (let* ((signal (eikonal.harness.api.values:execution-signal exec))
                 (run (eikonal.harness.native.subagent:subagent-runtime-start
                       runtime "spawn"
                       (list :label (format nil "verify ~a"
                                            (or (%finish-string args "bug") "fix"))
                             :prompt (vector (list :type :text :text prompt))
                             :parent agent
                             :persona +verifier-persona+
                             :tool-filter (%verifier-tool-filter)
                             :signal signal)))
                 (result (eikonal.harness.native.tool-subagent:settle-foreground-run run)))
            (format nil "VERIFIER RUN: ~a~%--- verifier output ---~%~a~%--- end ---~%The verifier is a separate child agent; its verdict is evidence, not a substitute for the final claim.~%"
                    (or (nth-value 0 (eikonal.harness.util.json:json-object-field
                                      result "runId"))
                        "?")
                    (%subagent-output-text result)))))))

(defun %editor-tool-verify-run-definition ()
  "The `editor-verify-run' child verifier: spawn, wait, return the verdict."
  (%editor-tool
   "editor-verify-run"
   "Build the verifier prompt from a complete claim and run it in a fresh child agent. The child is strictly read-only (no editor-act, no file/source writes): it runs the probe and inspects the screenshot; live key input is the parent's L3 evidence and goes under CANNOT_CHECK. It must answer VERDICT: PASS|FAIL. This blocks until the child finishes; the result is evidence, not a substitute for the final claim."
   +editor-finish-parameters+
   (lambda (args exec)
     (list "text" (%editor-verify-run-text args exec)))))
