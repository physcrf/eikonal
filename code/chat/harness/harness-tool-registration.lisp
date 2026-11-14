;;; 自 HARNESS.LISP 拆出：编辑器工具注册。
;;; 文件头、档位与装树入口见 HARNESS-BACKEND.LISP。
(cl:in-package #:eikonal.chat.harness)

;;; ---------------------------------------------------------------------------
;;; EDITOR-EDIT：JSON ops -> Lisp ops，结果 plist -> 单字符串
;;; ---------------------------------------------------------------------------

(defun %editor-edit-int (value key)
  (unless (and (realp value) (= value (round value)))
    (error "INVALID_RANGE: ~a 必须是整数。" key))
  (round value))

(defun %editor-edit-position (value key)
  (unless (and (vectorp value) (= 2 (length value))
               (every (lambda (number)
                        (and (realp number) (= number (round number))))
                      value))
    (error "INVALID_RANGE: ~a 必须是 [index, offset]。" key))
  (list (round (aref value 0)) (round (aref value 1))))

(defun %editor-edit-op (raw)
  (let* ((kind-value (nth-value 0 (%platform-arg-value raw "op")))
         (kind (and (stringp kind-value)
                    (intern (string-upcase kind-value) :keyword))))
    (cond
      ((eq kind :replace)
       (list :op :replace
             :start (%editor-edit-position
                     (nth-value 0 (%platform-arg-value raw "start")) "start")
             :end (%editor-edit-position
                   (nth-value 0 (%platform-arg-value raw "end")) "end")
             :text (or (nth-value 0 (%platform-arg-value raw "text")) "")))
      ((eq kind :insert)
       (list :op :insert
             :at (%editor-edit-position
                  (nth-value 0 (%platform-arg-value raw "at")) "at")
             :text (or (nth-value 0 (%platform-arg-value raw "text")) "")))
      ((eq kind :delete)
       (list :op :delete
             :start (%editor-edit-position
                     (nth-value 0 (%platform-arg-value raw "start")) "start")
             :end (%editor-edit-position
                   (nth-value 0 (%platform-arg-value raw "end")) "end")))
      ((eq kind :replace_text)
       (let ((occurrence (nth-value 0 (%platform-arg-value raw "occurrence"))))
         (list :op :replace_text
               :old (or (nth-value 0 (%platform-arg-value raw "old")) "")
               :new (or (nth-value 0 (%platform-arg-value raw "new")) "")
               :occurrence (if (null occurrence)
                               1
                               (%editor-edit-int occurrence "occurrence")))))
      (t
       (error "INVALID_RANGE: 未知的 op ~s。" kind-value)))))

(defun %editor-edit-ops (value)
  (unless (and (vectorp value) (plusp (length value)))
    (error "INVALID_RANGE: ops 必须是非空数组。"))
  (loop for raw across value
        collect (%editor-edit-op raw)))

(defun %editor-position-text (position)
  (if (and (listp position) (= 2 (length position)))
      (format nil "~a:~a" (first position) (second position))
      (format nil "~s" position)))

(defun %editor-edit-op-line (op)
  (let ((kind (getf op :kind))
        (start (getf op :start))
        (end (getf op :end))
        (text (getf op :text)))
    (case kind
      (:replace
       (format nil "replace ~a-~a → ~s"
               (%editor-position-text start)
               (%editor-position-text end)
               text))
      (:insert
       (format nil "insert ~a → ~s" (%editor-position-text start) text))
      (:delete
       (format nil "delete ~a-~a"
               (%editor-position-text start)
               (%editor-position-text end)))
      (:replace_text
       (format nil "replace_text ~s → ~s（occurrence ~a）"
               (getf op :old) (getf op :new) (getf op :occurrence)))
      (t (format nil "~a ~s" kind op)))))

(defun %editor-edit-result-text (result)
  (cond
    ((stringp result) result)
    ((null result) "编辑完成。")
    (t
     (let ((ops (getf result :ops)))
       (with-output-to-string (out)
         (format out "~a：~a 条 op 已应用（revision ~a → ~a）~%"
                 (or (getf result :name) "文档")
                 (length ops)
                 (getf result :revision-before)
                 (getf result :revision-after))
         (dolist (op ops)
           (format out "  ~a~%" (%editor-edit-op-line op)))
         (format out "~a 个撤销条目（C-_ 一次撤回）"
                 (or (getf result :undo-count) 1)))))))

(defun %editor-buffers-text-with-revision (&optional filter session)
  "The editor-buffers rendering, with the buffer's revision on each line.

The revision is what the model passes back as EDITOR-EDIT's expect_revision, so
it has to be visible in the listing; keep the old renderer's filtering/empty
cases intact.
"
  (if (not (chat:editor-bridge-active-p))
      "当前窗口没有提供编辑器桥。"
      (let ((buffers (chat:editor-buffers session)))
        (setf buffers
              (if (and filter (plusp (length filter)))
                  (remove-if-not
                   (lambda (buffer)
                     (search filter
                             (format nil "~a ~a"
                                     (getf buffer :name)
                                     (or (getf buffer :path) ""))
                             :test #'char-equal))
                   buffers)
                  buffers))
        (if (null buffers)
            "没有匹配的缓冲区。"
            (with-output-to-string (out)
              (dolist (buffer buffers)
                (format out "~a~@[  (~a)~]~:[~;  [未保存]~]~:[~;  [当前]~]~@[  r~a~]~%"
                        (getf buffer :name)
                        (getf buffer :path)
                        (getf buffer :modified)
                        (getf buffer :current)
                        (getf buffer :revision))))))))

(defun %editor-document-text-with-revision (row)
  (let ((text (%platform-document-text row)))
    (if (and row (getf row :revision))
        (format nil "~a~%revision ~a" text (getf row :revision))
        text)))

(defun register-editor-tools (ctx)
  "Register the editor tools on CTX, answering the definitions.

No bridge (a headless run, or a backend booted before the window exists) registers
nothing: the model then simply has no editor tools, which is honest.  A bridge
added later is not picked up until the tree is torn down and booted again; the
editor installs it before any chat turn starts in practice.
"
  (when (chat:editor-bridge-active-p)
    (let ((registry (cordis:context-get
                     ctx eikonal.harness.core.tools:+tool-runtime-service-name+
                     :strict nil)))
      (when registry
        (list
         (%editor-tool
          "editor-buffers"
          "List the editor's open buffers (name, path, unsaved state, current, revision)."
          (list "filter"
                (list "type" "string"
                      "description" "Optional name/path substring filter."))
          (lambda (args exec)
            (list "text" (%editor-buffers-text-with-revision
                          (%editor-arg args "filter")
                          (%editor-session exec)))))
         (%editor-tool
          "editor-read"
          (format nil "Read an open editor buffer by name or file path, ~
including unsaved edits. Object-bearing buffers are returned as their .eikon ~
document form.")
          (list "buffer"
                (list "type" "string" "required" t
                      "description" "Buffer name or file path."))
          (lambda (args exec)
            (list "text" (%editor-read-text
                          (%editor-arg args "buffer")
                          (%editor-session exec)))))
         (%editor-tool
          "editor-edit"
          (format nil "Edit an open buffer or document by position, atomically. ~
Send expect_revision (from editor-buffers / editor-document) and one or more ~
ops: replace/insert/delete use [index, offset] document positions; ~
replace_text keeps the old OLD->NEW convenience. Ops are interpreted against ~
the snapshot and applied back to front, so coordinates never shift under you. ~
One call is one undo entry; a stale revision, an invalid range or an object/ ~
tree-node boundary refuses the whole batch (DOCUMENT_CHANGED / INVALID_RANGE / ~
OBJECT_IN_RANGE / READ_ONLY_BUFFER / PLATFORM_BUSY).")
          (list "buffer"
                (list "type" "string"
                      "description" "Buffer name or file path; omit for the current editor page.")
                "expect_revision"
                (list "type" "integer" "required" t
                      "description" "document-revision the edit is based on.")
                "ops"
                (list "type" "array" "required" t
                      "description" "Snapshots ops, applied back to front."
                      "items"
                      (list "type" "object"
                            "additionalProperties" nil
                            "properties"
                            (list "op"
                                  (list "type" "string" "required" t
                                        "description" "replace | insert | delete | replace_text.")
                                  "start"
                                  (list "type" "array"
                                        "items" (list "type" "integer")
                                        "description" "[index, offset] for replace/delete.")
                                  "end"
                                  (list "type" "array"
                                        "items" (list "type" "integer")
                                        "description" "[index, offset] for replace/delete.")
                                  "at"
                                  (list "type" "array"
                                        "items" (list "type" "integer")
                                        "description" "[index, offset] for insert.")
                                  "text"
                                  (list "type" "string"
                                        "description" "New text for replace/insert.")
                                  "old"
                                  (list "type" "string"
                                        "description" "Exact text for replace_text.")
                                  "new"
                                  (list "type" "string"
                                        "description" "Replacement text for replace_text.")
                                  "occurrence"
                                  (list "type" "integer"
                                        "description" "1-based occurrence for replace_text (default 1).")))))
          (lambda (args exec)
            (let* ((revision-raw (nth-value 0 (%platform-arg-value
                                               args "expect_revision")))
                   (revision (and revision-raw
                                  (%editor-edit-int revision-raw
                                                    "expect_revision")))
                   (result
                     (chat:editor-edit
                      (%editor-arg args "buffer")
                      revision
                      (%editor-edit-ops (%platform-arg-value args "ops"))
                      (%editor-session exec))))
              (list "text" (%editor-edit-result-text result)))))
         (%editor-tool
          "editor-commands"
          "List the editor's user commands (name, display name, keys, source)."
          (list "filter"
                (list "type" "string"
                      "description" "Optional name/display substring filter."))
          (lambda (args exec)
            (let ((rows (%platform-query :commands
                                         (list :filter (%editor-arg args "filter"))
                                         exec)))
              (list "text"
                    (if rows
                        (with-output-to-string (out)
                          (dolist (row rows)
                            (format out "~a~%" (%platform-command-line row))))
                        "没有匹配的用户命令。")))))
         (%editor-tool
          "editor-command"
          "Describe one user command: display name, keys, source, documentation."
          (list "name"
                (list "type" "string" "required" t
                      "description" "Command name as used by M-x."))
          (lambda (args exec)
            (list "text"
                  (%platform-command-text
                   (%platform-query :command
                                    (list :name (%editor-arg args "name"))
                                    exec)))))
         (%editor-tool
          "editor-where-is"
          "Reverse key lookup: a key sequence (e.g. C-x C-f) to its command."
          (list "sequence"
                (list "type" "string" "required" t
                      "description" "Key sequence, space separated."))
          (lambda (args exec)
            (let ((row (%platform-query :where-is
                                        (list :sequence (%editor-arg args "sequence"))
                                        exec)))
              (list "text"
                    (if row
                        (format nil "~a → ~a~@[  (~a)~]"
                                (getf row :sequence) (getf row :command)
                                (getf row :display))
                        "没有绑定到这个按键序列的命令。")))))
         (%editor-tool
          "editor-modes"
          "List every registered major/minor mode with its documentation."
          eikonal.harness.util.json:+empty-object+
          (lambda (args exec)
            (declare (ignore args))
            (list "text" (%platform-modes-text (%platform-query :modes '() exec)))))
         (%editor-tool
          "editor-mode"
          "Show the current buffer's major and minor modes."
          eikonal.harness.util.json:+empty-object+
          (lambda (args exec)
            (declare (ignore args))
            (list "text" (%platform-buffer-text (%platform-query :buffer '() exec)))))
         (%editor-tool
          "editor-selection"
          "Show the cursor, selection range and mark as (index . offset) pairs."
          eikonal.harness.util.json:+empty-object+
          (lambda (args exec)
            (declare (ignore args))
            (list "text" (%platform-selection-text (%platform-query :selection '() exec)))))
         (%editor-tool
          "editor-node-at-point"
          "Show the document node under the cursor (kind, type, text, formula path)."
          eikonal.harness.util.json:+empty-object+
          (lambda (args exec)
            (declare (ignore args))
            (list "text" (%platform-node-text (%platform-query :node-at-point '() exec)))))
         (%editor-tool
          "editor-page"
          (format nil "Render one page of a PDF to a PNG and return its path. ~
Call read_image on that path to see the page (read_image does the image ~
capability check and downscaling).")
          (list "pdf"
                (list "type" "string" "required" t
                      "description" "Path to the PDF file.")
                "page"
                (list "type" "integer"
                      "description" "Page number, 1-based (default 1).")
                "dpi"
                (list "type" "integer"
                      "description" "Render resolution (default 96)."))
          (lambda (args exec)
            (multiple-value-bind (page present) (%platform-arg-value args "page")
              (multiple-value-bind (dpi dpi-present) (%platform-arg-value args "dpi")
                (declare (ignore present dpi-present))
                (let ((row (%platform-query
                            :page
                            (list :pdf (%editor-arg args "pdf")
                                  :page page
                                  :dpi dpi)
                            exec)))
                  (list "text"
                        (format nil "已渲染第 ~a 页（~a DPI）：~a~%用 read_image 打开这个路径。"
                                (getf row :page) (getf row :dpi) (getf row :path))))))))
         (%editor-tool
          "editor-undo"
          "Undo one step in the current editor buffer (same as the undo command)."
          eikonal.harness.util.json:+empty-object+
          (lambda (args exec)
            (declare (ignore args))
            (let ((row (%platform-query :call-command
                                        (list :name "undo" :args '()) exec)))
              (list "text" (format nil "已撤销：~a" (getf row :command))))))
         (%editor-tool
          "editor-redo"
          "Redo one step in the current editor buffer (same as the redo command)."
          eikonal.harness.util.json:+empty-object+
          (lambda (args exec)
            (declare (ignore args))
            (let ((row (%platform-query :call-command
                                        (list :name "redo" :args '()) exec)))
              (list "text" (format nil "已重做：~a" (getf row :command))))))
         (%editor-tool
          "lisp-describe"
          "Describe a host symbol: kind, package, value, documentation, arglist, source."
          (list "name"
                (list "type" "string" "required" t
                      "description" "Symbol name, possibly package-qualified."))
          (lambda (args exec)
            (list "text"
                  (%runtime-describe-text
                   (%platform-query :lisp-describe
                                    (list :name (%editor-arg args "name"))
                                    exec)))))
         (%editor-tool
          "lisp-arglist"
          "Show the lambda list of a host function or macro."
          (list "name"
                (list "type" "string" "required" t
                      "description" "Function or macro name."))
          (lambda (args exec)
            (let ((row (%platform-query :lisp-arglist
                                        (list :name (%editor-arg args "name"))
                                        exec)))
              (list "text" (if row (getf row :arglist) "拿不到 arglist。")))))
         (%editor-tool
          "lisp-callers"
          "List callers of a host function (best effort, from SBCL xref)."
          (list "name"
                (list "type" "string" "required" t
                      "description" "Function name."))
          (lambda (args exec)
            (list "text"
                  (%runtime-callers-text
                   (%platform-query :lisp-callers
                                    (list :name (%editor-arg args "name"))
                                    exec)))))
         (%editor-tool
          "lisp-macroexpand"
          "Macroexpand a form given as a string (default: full expansion)."
          (list "form"
                (list "type" "string" "required" t
                      "description" "Lisp form to expand, e.g. (when x 1).")
                "all"
                (list "type" "boolean"
                      "description" "Full expansion (default true); false = macroexpand-1."))
          (lambda (args exec)
            (multiple-value-bind (all present) (%platform-arg-value args "all")
              (list "text"
                    (%runtime-macroexpand-text
                     (%platform-query :lisp-macroexpand
                                      (list :form (%editor-arg args "form")
                                            :all (if present (not (null all)) t))
                                      exec))))))
         (%editor-tool
          "lisp-class"
          "Show a class: superclasses, slots and documentation."
          (list "name"
                (list "type" "string" "required" t
                      "description" "Class name."))
          (lambda (args exec)
            (list "text"
                  (%runtime-class-text
                   (%platform-query :lisp-class
                                    (list :name (%editor-arg args "name"))
                                    exec)))))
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
          "lisp-build"
          (format nil "Compile an eikonal system in a one-shot SBCL subprocess (cold ~
build); never compiles in this image. Load it afterwards with lisp-load-system ~
if the build succeeded. Only eikonal* systems are allowed.")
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
          "Run one dev/audits/check-<name>.lisp in a child SBCL and return ~
structured checks, failures, failed names, duration and log path."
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
                          (format out "~a~%" (getf row :status))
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
          "Run a FiveAM suite from an eikonal test system in a child SBCL. ~
Returns tests, failures, failed names, duration and log path."
          (list "system"
                (list "type" "string" "required" t
                      "description" "Test system, e.g. eikonal.document/tests.")
                "suite"
                (list "type" "string" "required" t
                      "description" "FiveAM suite name, e.g. DOCUMENT.")
                "package"
                (list "type" "string"
                      "description" "Suite package (optional; default keyword suite).")
                "timeout"
                (list "type" "integer"
                      "description" "Seconds before the child is killed (default 120)."))
          (lambda (args exec)
            (multiple-value-bind (timeout present)
                (%platform-arg-value args "timeout")
              (let ((row (%platform-query
                          :run-test
                          (list :system (%editor-arg args "system")
                                :suite (%editor-arg args "suite")
                                :package (%editor-arg args "package")
                                :timeout (and present timeout))
                          exec)))
                (list "text"
                      (with-output-to-string (out)
                        (let ((*print-circle* t)
                              (*print-length* 50)
                              (*print-level* 10))
                          (format out "~a~%" (getf row :status))
                          (prin1 row out))))))))
         (%editor-tool
          "eval"
          "Evaluate one form in a fresh child SBCL image (no approval; not the ~
live image). PROFILE core = bare CL, workspace = eikonal.editor loaded."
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
                      "description" "Restart name to invoke on the first error (e.g. retry)."))
          (lambda (args exec)
            (multiple-value-bind (timeout present)
                (%platform-arg-value args "timeout")
              (let ((restart (%editor-arg args "restart")))
                (let ((row (%platform-query
                            :eval-child
                            (list :form (%editor-arg args "form")
                                  :profile (%editor-arg args "profile")
                                  :package (%editor-arg args "package")
                                  :timeout (and present timeout)
                                  :restart (and (plusp (length restart)) restart))
                            exec)))
                (list "text"
                      (with-output-to-string (out)
                        (let ((*print-circle* t)
                              (*print-length* 50)
                              (*print-level* 10))
                          (format out "~a~%" (getf row :status))
                          (prin1 row out)))))))))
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
              (list "text" (format nil "~a~%→ ~a" (getf row :form) (getf row :value))))))
         (%editor-tool
          "lisp-eval"
          "Evaluate one form in this image (approval required; deployment gate ~
EIKONAL_AGENT_RUNTIME_WRITE)."
          (list "form"
                (list "type" "string" "required" t
                      "description" "Form to evaluate.")
                "restart"
                (list "type" "string"
                      "description" "Restart name to invoke on the first error (e.g. retry)."))
          (lambda (args exec)
            (let* ((restart (%editor-arg args "restart"))
                   (row (%platform-query :lisp-eval
                                         (list :form (%editor-arg args "form")
                                               :restart (and (plusp (length restart)) restart)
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
                        (format out "~a~%"
                                (if (eq (getf row :status) :ok) "ok" "failed"))
                        (prin1 row out)))))))
         (eval-batch-tool)
         (%editor-tool
          "lisp-load-system"
          "Load an ASDF system into this image (approval required; deployment gate)."
          (list "system"
                (list "type" "string" "required" t
                      "description" "ASDF system name."))
          (lambda (args exec)
            (let ((row (%platform-query :lisp-load-system
                                        (list :system (%editor-arg args "system"))
                                        exec)))
              (list "text" (format nil "已加载 ~a~@[ (~a)~]"
                                   (getf row :system) (getf row :version))))))
         (%editor-tool
          "lisp-load-file"
          (format nil "Load one eikonal source file into this image (approval required; ~
deployment gate). Only .lisp files inside the eikonal checkout, and only when every ~
top-level form is a definition (defun/defmethod/defmacro/defgeneric/defparameter/~
defvar/defconstant/in-package/declaim). Files that touch classes, command tables or ~
eval-when are refused: those need a restart.")
          (list "file"
                (list "type" "string" "required" t
                      "description" "Path to the .lisp file."))
          (lambda (args exec)
            (let ((row (%platform-query :lisp-load-file
                                        (list :file (%editor-arg args "file"))
                                        exec)))
              (list "text"
                    (format nil "已装载 ~a：~a 条顶层形式~@[，定义 ~{~a~^, ~}~]，现在第 ~a 代"
                            (getf row :file) (getf row :forms)
                            (getf row :definitions) (getf row :generation))))))
         (%editor-tool
          "lisp-generation"
          "Show which image generation this process is on. 0 means the image matches the ~
source tree; every lisp-compile / lisp-load-file / lisp-load-system bumps it. Code loaded ~
into this image never survives a restart."
          eikonal.harness.util.json:+empty-object+
          (lambda (args exec)
            (declare (ignore args))
            (let ((row (%platform-query :lisp-generation '() exec)))
              (list "text"
                    (format nil "第 ~a 代~:[（装过东西；重启回到源码那一代）~;（冷启动，和源码一致）~]~@[~%~{  ~a ~a~}~]"
                            (getf row :generation)
                            (getf row :cold-p)
                            (loop for load in (getf row :loads)
                                  append (list (getf load :kind) (getf load :name))))))))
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
                                        exec))))))))))))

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
                (cordis:context-get
                 ctx eikonal.harness.core.tools:+tool-runtime-service-name+)))
          (dolist (definition (register-editor-tools ctx))
            ;; 定义是按线格式的字符串键存的；GETF 用 EQ 比较字符串，拿不到名字，
            ;; 所以走 wire-object 读取器（与工具注册表自己读名字用的是同一个）。
            (let ((name (nth-value
                         0 (eikonal.harness.util.json:json-object-field
                            definition "name"))))
              (handler-case
                  (progn
                    (eikonal.harness.core.tools:tool-runtime-register
                     registry ctx definition)
                    (push name registered))
                (error (condition)
                  (warn "编辑器工具 ~a 没注册上（模式表里不会 deny 这个名字）：~a"
                        name condition)))))
          (when (chat:editor-bridge-active-p)
            (cordis:context-on ctx 'tools/pre-execute #'%editor-command-gate :prepend t)))
      (error (condition)
        (warn "编辑器工具没注册上（聊天照常）：~a" condition)))
    (nreverse registered)))

