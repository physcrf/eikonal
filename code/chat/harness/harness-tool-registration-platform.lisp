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
           (format out "未装载：文件含结构改动（类/结构/命令表/eval-when），需要重启。~%"))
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
:change and the image becomes unverified until a green run-test.")
          (list "file"
                (list "type" "string" "required" t
                      "description" "Path to the .lisp file.")
                "thread"
                (list "type" "string"
                      "description" "worker (default) or frame (CLIM/UI definitions)."
                      "enum" (vector "worker" "frame")))
          (lambda (args exec)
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
                            (getf row :definitions) (getf row :generation))))))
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
or by 0-based INDEX from lisp-source-outline.")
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
buffer. REVISION is mandatory: the revision from lisp-source-outline (an open ~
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
                                 "description" "Revision from lisp-source-outline.")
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
                                 "description" "Revision from lisp-source-outline.")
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
                                     (format out "未装载：文件含结构改动，需要重启。~%"))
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
   "Show the live UI state: window/layout, focus, page, per-pane caret/scroll/selection, chat state, overlays and the input trace. Call this before judging UI behavior — unlike editor-selection (editor pane only), the caret it reports belongs to the focused pane."
   (list "pane"
         (list "type" "string"
               "description" "transcript, input or editor (default all panes)."
               "enum" (vector "transcript" "input" "editor"))
         "trace"
         (list "type" "integer"
               "description" "Input-trace entries to include (default 20)."))
   (lambda (args exec)
     (list "text"
           (%platform-ui-call
            "PLATFORM-UI-STATE-TEXT"
            (%platform-query :ui-state
                             (list :pane (%editor-input-pane-arg args)
                                   :records t
                                   :trace (%editor-input-number-arg args "trace" 20))
                             exec))))))

(defun %editor-tool-input-definition ()
  "The write-class `editor-input' tool: real SDL keys/text/click/wheel."
  (%editor-tool
   "editor-input"
   "Press real SDL keys, type text, click or wheel on the live window and answer the before/after UI state. KEYS is space-separated (up, down, C-a, S-Tab, M-x); TEXT is committed text-input; PANE focuses a pane first. DRY_RUN only parses; RESTORE puts the target caret/scroll/focus back. Use this to reproduce interaction bugs; it never draws from a worker thread."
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
               "description" "Per-key screen trajectory: push one key, settle, record the caret screen rect/scroll so \"position moved but screen did not\" is visible."))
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
  (let* ((root (ignore-errors (uiop:getcwd)))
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

(defun %run-dev-probe (name env timeout-ms)
  "Run dev/probes/NAME.lisp offscreen with ENV and a wall timeout; return @@@ lines."
  (let* ((dir (%dev-probes-directory))
         (name (string-trim " " (or name "")))
         (env (and env (string-trim " " env))))
    (unless dir
      (error "No dev/probes directory under ~a." (uiop:getcwd)))
    (unless (%safe-probe-name-p name)
      (error "Probe name must be a plain *.lisp file name: ~s" name))
    (when (and env (plusp (length env)) (not (%safe-probe-env-p env)))
      (error "Probe env must be space-separated KEY=VALUE tokens: ~s" env))
    (let* ((path (merge-pathnames name dir))
           (seconds (max 1 (round (or timeout-ms 300000) 1000)))
           (command (format nil
                            "cd ~s && env SDL_VIDEODRIVER=offscreen ~@[~a ~]timeout ~d sbcl --non-interactive --disable-debugger --load ~s 2>&1; printf '\\n@@@ EXIT:%d\\n' $?"
                            (namestring (uiop:getcwd))
                            (and env (plusp (length env)) env)
                            seconds
                            (namestring path))))
      (let* ((output (uiop:run-program (list "bash" "-lc" command)
                                       :output '(:string :stripped t)
                                       :ignore-error-status t))
             (lines (uiop:split-string output :separator '(#\Newline)))
             (checks (remove-if-not (lambda (line) (search "@@@" line)) lines)))
        (with-output-to-string (out)
          (format out "probe ~a (timeout ~ds)~%" name seconds)
          (if checks
              (dolist (line checks)
                (format out "  ~a~%" (string-trim " " line)))
              (dolist (line (last lines (min 12 (length lines))))
                (format out "  ~a~%" (string-trim " " line)))))))))

(defun %editor-tool-probe-definition ()
  "The `run-probe' process tool: run a dev probe and return its @@@ evidence."
  (%editor-tool
   "run-probe"
   "Run dev/probes/NAME.lisp offscreen with an optional env (e.g. OLD_MOTION=1) and a wall timeout; return the @@@ lines plus the exit code. Use it to produce red-before/green-after probe evidence instead of a one-off lisp-eval; a probe that cannot run is an error, not a result."
   (list "name"
         (list "type" "string"
               "description" "Probe file name under dev/probes, e.g. check-chat-transcript-up-motion.lisp.")
         "env"
         (list "type" "string"
               "description" "Optional space-separated KEY=VALUE tokens, e.g. OLD_MOTION=1.")
         "timeout_ms"
         (list "type" "integer"
               "description" "Wall timeout in ms (default 300000)."))
   (lambda (args exec)
     (declare (ignore exec))
     (list "text"
           (%run-dev-probe (%editor-arg args "name")
                           (%editor-arg args "env")
                           (%editor-input-number-arg args "timeout_ms" 300000))))))
