;;; register-editor-tools 的工具定义（GB1：按族拆开，见 harness-tool-registration.lisp）。
(cl:in-package #:eikonal.chat.harness)

(defun %editor-tool-group-4 ()
  "Editor tool definitions, group 4."
  (list
(%editor-tool
          "lisp-eval"
          "Evaluate one form in this image (approval required; deployment gate ~
EIKONAL_AGENT_RUNTIME_WRITE)."
          (list "form"
                (list "type" "string" "required" t
                      "description" "Form to evaluate.")
                "restart"
                (list "type" "string"
                      "description" "Restart name to invoke on the first error (e.g. retry).")
                "package" (list "type" "string" "description" "Package (default CL-USER)."))
          (lambda (args exec)
            (let* ((restart (%editor-arg args "restart"))
                   (row (%platform-query :lisp-eval
                                         (list :form (%editor-arg args "form")
                                               :restart (and (plusp (length restart)) restart)
                                               :package (%editor-arg args "package")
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
                                        exec)))))))))
