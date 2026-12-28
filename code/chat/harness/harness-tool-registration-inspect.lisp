;;; register-editor-tools 的工具定义（GB1：按族拆开，见 harness-tool-registration.lisp）。
(cl:in-package #:eikonal.chat.harness)

;;; U0: one stable first line for every result that carries an image identity.
;;; The full plist still follows, so this is an addition, not a schema rewrite.
(defun %image-identity-line (row)
  "One line: status plus boot/load/mut/drift/suspect/core from ROW's :IMAGE."
  (let ((image (getf row :image)))
    (if (null image)
        (format nil "~a" (if (eq (getf row :status) :failed) "failed" "ok"))
        (format nil "~a load=~a mut=~a drift=~a suspect=~a core=~a boot=~a"
                (if (eq (getf row :status) :failed) "failed" "ok")
                (getf image :load-generation)
                (getf image :mutation-generation)
                (getf image :drift)
                (if (getf image :suspect) "yes" "-")
                (cond ((getf image :core-exists-p) "present")
                      (t "missing"))
                (getf image :boot-mode)))))

(defun %editor-tool-group-3 ()
  "Editor tool definitions, group 3."
  (list
(%editor-tool
          "lisp-system"
          "Show the host Lisp implementation, features, loaded systems and package count."
          eikonal.harness.util.json:+empty-object+
          (lambda (args exec)
            (declare (ignore args))
            (list "text"
                  (%runtime-system-text
                   (%platform-query :lisp-system '() exec)))))
(%editor-tool
          "lisp-project"
          (format nil "Query the ASDF project index (loads eikonal.project on first ~
use): systems | system | file | find-definition | search | dependents | ~
closure | check. Returns bounded plists with path/line, never file bodies.")
          (list "query"
                (list "type" "string" "required" t
                      "description"
                      (concatenate 'string
                                   "systems|system|file|find-definition|"
                                   "search|dependents|closure|check (default systems)."))
                "system" (list "type" "string" "description" "ASDF system name.")
                "path" (list "type" "string" "description" "File path, relative to the checkout.")
                "symbol" (list "type" "string" "description" "Definition name.")
                "pattern" (list "type" "string" "description" "Glob/substring for search.")
                "limit" (list "type" "integer" "description" "Max rows (default 20)."))
          (lambda (args exec)
            (let ((call-args (list :query (let ((query (%editor-arg args "query")))
                                            (if (plusp (length query)) query "systems")))))
              (dolist (pair '((:system . "system")
                              (:path . "path")
                              (:symbol . "symbol")
                              (:pattern . "pattern")))
                (let ((value (%editor-arg args (cdr pair))))
                  (when (plusp (length value))
                    (setf call-args (append call-args (list (car pair) value))))))
              (multiple-value-bind (limit present) (%platform-arg-value args "limit")
                (when present
                  (setf call-args (append call-args (list :limit limit)))))
              (let* ((row (%platform-query :project call-args exec))
                     (text (with-output-to-string (out)
                             (let ((*print-circle* t)
                                   (*print-length* 50)
                                   (*print-level* 8))
                               (prin1 row out)))))
                (list "text"
                      (if (> (length text) 8000)
                          (concatenate 'string (subseq text 0 8000) "…")
                          text))))))
(%editor-tool
          "lisp-stale"
          "List files whose loaded definitions may be older than the disk: the ~
file (or an ASDF component of a loaded system) was loaded into this image, ~
then its CONTENT hash changed.  Empty means no tracked file's bytes changed ~
since load; a same-second rewrite is still caught.  Use it before trusting a ~
live probe after editing a file; restart clears the table."
          eikonal.harness.util.json:+empty-object+
          (lambda (args exec)
            (declare (ignore args))
            (let ((row (%platform-query :lisp-stale '() exec)))
              (list "text"
                    (if (null row)
                        "没有过期文件。~%"
                        (with-output-to-string (out)
                          (dolist (entry row)
                            (format out "~a  ~a~@[（磁盘已删）~]  ~a → ~a~%"
                                    (getf entry :status) (getf entry :file)
                                    (eq (getf entry :status) :missing)
                                    (getf entry :loaded-hash)
                                    (getf entry :current-hash)))))))))
(%editor-tool
          "lisp-build"
          (format nil "Compile an eikonal system in a one-shot SBCL subprocess (cold ~
build); never compiles in this image. Load it afterwards with lisp-load {op:\"load-system\"} ~
if the build succeeded. Only eikonal* systems are allowed. No per-call ~
approval in trusted deployments (guarded still asks).")
          (list "system"
                (list "type" "string"
                      "description" "ASDF system name (default eikonal.editor).")
                "force"
                (list "type" "boolean"
                      "description" "Force recompilation (default false)."))
          (lambda (args exec)
            (multiple-value-bind (force present) (%platform-arg-value args "force")
              (let* ((system (%editor-arg args "system"))
                     (system (if (plusp (length system)) system "eikonal.editor"))
                     (row (%platform-query :lisp-build
                                           (list :system system
                                                 :force (and present (not (null force))))
                                           exec)))
                (list "text"
                      (format nil "~a：~:[失败~;成功~]（exit ~a）~%~a"
                              (getf row :system) (getf row :ok) (getf row :exit)
                              (getf row :output)))))))
(%editor-tool
          "run-audit"
          "Run one dev/checks/check-<name>.lisp or dev/probes/check-<name>.lisp in a child SBCL and return ~
structured checks, failures, failed names, duration and log path. No per-call ~
approval in trusted deployments (guarded still asks)."
          (list "name"
                (list "type" "string" "required" t
                      "description" "Audit name, e.g. word-motion.")
                "timeout"
                (list "type" "integer"
                      "description" "Seconds before the child is killed (default 180)."))
          (lambda (args exec)
            (multiple-value-bind (timeout present)
                (%platform-arg-value args "timeout")
              (let ((row (%platform-query
                          :run-audit
                          (list :name (%editor-arg args "name")
                                :timeout (and present timeout))
                          exec)))
                (list "text"
                      (with-output-to-string (out)
                        (let ((*print-circle* t)
                              (*print-length* 50)
                              (*print-level* 10))
                          (format out "~a~%" (%image-identity-line row))
                          (prin1 row out))))))))
(%editor-tool
          "image-status"
          "Compare the dumped core with the current source tree: built-at, ~
git head, source hash, stale flag and live image generation."
          eikonal.harness.util.json:+empty-object+
          (lambda (args exec)
            (declare (ignore args))
            (let ((row (%platform-query :image-status '() exec)))
              (list "text"
                    (with-output-to-string (out)
                      (let ((*print-circle* t)
                            (*print-length* 50)
                            (*print-level* 10))
                        (format out "~a~%" (if (getf row :stale) "stale" "fresh"))
                        (prin1 row out)))))))
(%editor-tool
          "editor-snapshot"
          "Capture the live Eikonal frame to a PNG and return its path and ~
dimensions.  This reads the last painted CLIM mirror in this image (no OS ~
screenshot, no socket); call read_image on the path to see it.  Use it after ~
UI edits, or when the answer depends on what the window actually shows.  The ~
output path must be inside the temp dir or the conversation workspace; the ~
default is <tmp>/eikonal/screenshots/.  Temporary test/probe artifacts never go ~
to ~/.eikonal.d/."
          (list "path"
                (list "type" "string"
                      "description" "PNG output path (default: <tmp>/eikonal/screenshots/)."))
          (lambda (args exec)
            (let* ((workspace (%editor-workspace exec))
                   (path (%editor-arg args "path"))
                   (row (%platform-query :screenshot
                                         (list :path (and (plusp (length path)) path)
                                               :format :png
                                               :workspace (and workspace
                                                               (namestring workspace)))
                                         exec)))
              (list "text"
                    (format nil "已截图：~a（~ax~a）~%用 read_image 打开这个路径。"
                            (getf row :path) (getf row :width) (getf row :height))))))
(%editor-tool
          "inspect"
          "Inspect a live editor object without changing it: a buffer, one of ~
its decorations (by index), or a chat message (by index).  Returns type, ~
slots, elements and the source path, already printed and bounded."
          (list "target"
                (list "type" "string" "required" t
                      "description" "buffer (default), decoration or message.")
                "buffer"
                (list "type" "string"
                      "description" "Buffer name; default is the current buffer.")
                "index"
                (list "type" "integer"
                      "description" "Decoration or message index (default 0)."))
          (lambda (args exec)
            (let* ((raw-target (string-downcase (%editor-arg args "target")))
                   (buffer (%editor-arg args "buffer"))
                   (index (%platform-arg-value args "index"))
                   (target (cond ((or (string= raw-target "")
                                      (string= raw-target "buffer"))
                                  :buffer)
                                 ((string= raw-target "decoration") :decoration)
                                 ((string= raw-target "message") :message)
                                 (t (error "inspect target 只支持 buffer / ~
decoration / message，拿到 ~s。" raw-target))))
                   (row (%platform-query
                         :inspect
                         (list :target target
                               :buffer (and (plusp (length buffer)) buffer)
                               :index index)
                         exec)))
              (list "text"
                    (with-output-to-string (out)
                      (let ((*print-circle* t)
                            (*print-length* 50)
                            (*print-level* 10))
                        (prin1 row out)))))))
(%editor-tool
          "eval-log"
          "Read the shared eval log (oldest first): time, source, status, form, ~
printed, condition.  Disabled writes leave the list unchanged."
          (list "limit"
                (list "type" "integer"
                      "description" "How many recent entries (default 20)."))
          (lambda (args exec)
            (multiple-value-bind (limit present)
                (%platform-arg-value args "limit")
              (let ((row (%platform-query :eval-log
                                          (list :limit (and present limit)) exec)))
                (list "text"
                      (with-output-to-string (out)
                        (let ((*print-circle* t)
                              (*print-length* 50)
                              (*print-level* 10))
                          (format out "~a entries~%" (length (getf row :entries)))
                          (prin1 row out))))))))
(%editor-tool
          "run-test"
          "Run an eikonal FiveAM/test suite. MODE child (default) spawns a ~
fresh SBCL and returns structured tests/failures; it REQUIRES both :system and ~
:suite. MODE image loads EIKONAL.TEST through the recorded image-load path and ~
runs EIKONAL.TEST:RUN-ALL in this image (the pure-layer make-test equivalent, ~
no cold process, no :system/:suite required); it returns counts, failed names ~
and a bounded output, never the 382 passing lines. If you do not know the ~
system/suite for child, use mode:\"image\". Use child for UI/offscreen isolation ~
or when the image is suspect. No per-call approval in trusted deployments ~
(guarded still asks); image mode still needs EIKONAL_AGENT_RUNTIME_WRITE."
          (list "mode"
                (list "type" "string"
                      "description" "child (default) or image."
                      "enum" (vector "child" "image"))
                "system"
                (list "type" "string"
                      "description" "Test system, e.g. eikonal.document/tests (child mode).")
                "suite"
                (list "type" "string"
                      "description" "FiveAM suite name, e.g. DOCUMENT (child mode).")
                "package"
                (list "type" "string"
                      "description" "Suite package (optional; default keyword suite).")
                "timeout"
                (list "type" "integer"
                      "description" "Seconds before the run is stopped (default 120)."))
          (lambda (args exec)
            (multiple-value-bind (timeout present)
                (%platform-arg-value args "timeout")
              (let* ((mode-name (%editor-arg args "mode"))
                     (mode (if (string-equal mode-name "image") :image :child))
                     (row (if (eq mode :image)
                              (%platform-query
                               :run-test-image
                               (list :timeout (or (and present timeout) 120))
                               exec)
                              (let ((system (%editor-arg args "system"))
                                    (suite (%editor-arg args "suite")))
                                (when (or (zerop (length system))
                                          (zerop (length suite)))
                                  (error "TEST_TARGET_REQUIRED: child mode needs both :system and :suite; use mode:\"image\" for the default pure-layer suite (no :system/:suite), or pass both from dev/checks/run.lisp. Do not retry child without them."))
                                (%platform-query
                                 :run-test
                                 (list :system system
                                       :suite suite
                                       :package (%editor-arg args "package")
                                       :timeout (and present timeout))
                                 exec)))))
                ;; EM3 S1: the next turn's runtime snapshot says what last ran.
                (record-runtime-snapshot-test row)
                (list "text"
                      (with-output-to-string (out)
                        (let ((*print-circle* t)
                              (*print-length* 50)
                              (*print-level* 10))
                          (format out "~a~%" (getf row :status))
                          (prin1 row out))))))))
(%editor-tool
          "eval"
          (format nil "Evaluate one form in a fresh child SBCL image (no approval; ~
not the live image). PROFILE core = bare CL, workspace = eikonal.editor loaded, ~
and neither has eikonal.chat.harness — for live image state (definitions, ~
action-space lists, buffers) use lisp-eval instead. REPLAY-SESSION first ~
re-evaluates this conversation's successful forms (workspace only); the answer ~
then carries :REPLAY.")
          (list "form"
                (list "type" "string" "required" t
                      "description" "Form to evaluate.")
                "profile"
                (list "type" "string"
                      "description" "core or workspace (default workspace).")
                "package"
                (list "type" "string"
                      "description" "Package for reading/evaluating the form (default CL-USER).")
                "timeout"
                (list "type" "integer"
                      "description" "Seconds before the child is killed (default 60).")
                "restart"
                (list "type" "string"
                      "description" "Restart name to invoke on the first error (e.g. retry).")
                "replay-session"
                (list "type" "boolean"
                      "description" "Replay this conversation's successful forms first (default false).")
                "replay-limit"
                (list "type" "integer"
                      "description" "Replay forms to take from the transcript (default 20, max 20).")
                "replay-stop-on-error"
                (list "type" "boolean"
                      "description" "Stop at the first replay failure (default true)."))
          (lambda (args exec)
            (multiple-value-bind (timeout present)
                (%platform-arg-value args "timeout")
              (multiple-value-bind (replay present-replay)
                  (%platform-arg-value args "replay-session")
                (multiple-value-bind (limit limit-p)
                    (%platform-arg-value args "replay-limit")
                  (multiple-value-bind (stop stop-p)
                      (%platform-arg-value args "replay-stop-on-error")
                    (let ((restart (%editor-arg args "restart")))
                      (let ((row (%platform-query
                                  :eval-child
                                  (list :form (%editor-arg args "form")
                                        :profile (%editor-arg args "profile")
                                        :package (%editor-arg args "package")
                                        :timeout (and present timeout)
                                        :restart (and (plusp (length restart)) restart)
                                        :replay-session (and present-replay (not (null replay)))
                                        :replay-limit (and limit-p limit)
                                        :replay-stop-on-error (if stop-p
                                                                  (not (null stop))
                                                                  t))
                                  exec)))
                        (list "text"
                              (with-output-to-string (out)
                                (let ((*print-circle* t)
                                      (*print-length* 50)
                                      (*print-level* 10))
                                  (format out "~a~%" (%image-identity-line row))
                                  (prin1 row out))))))))))))
(%editor-tool
          "lisp-compile"
          "Compile one definition (DEFUN/DEFMETHOD/DEFMACRO/DEFGENERIC) in this image. ~
Only enabled when the deployment sets EIKONAL_AGENT_RUNTIME_WRITE."
          (list "form"
                (list "type" "string" "required" t
                      "description" "Definition form, e.g. (defun f (x) (* x 2))."))
          (lambda (args exec)
            (let ((row (%platform-query :lisp-compile
                                        (list :form (%editor-arg args "form"))
                                        exec)))
              (list "text"
                    (format nil "~a~%→ ~a~%~a"
                            (getf row :form) (getf row :value)
                            (%image-identity-line
                             (list :image (getf row :image) :status :ok)))))))))
