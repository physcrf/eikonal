;;; 自 HARNESS.LISP 拆出：编辑器工具注册。
;;; 文件头、档位与装树入口见 HARNESS-BACKEND.LISP。
(cl:in-package #:eikonal.chat.harness)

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
          "List the editor's open buffers (name, path, unsaved state, current)."
          (list "filter"
                (list "type" "string"
                      "description" "Optional name/path substring filter."))
          (lambda (args exec)
            (list "text" (%editor-buffers-text
                          (%editor-arg args "filter")
                          (%editor-session exec)))))
         (%editor-tool
          "editor-read"
          (format nil "Read an open editor buffer by name or file path, ~
including unsaved edits. Object-bearing buffers are returned as their .eik ~
document form.")
          (list "buffer"
                (list "type" "string" "required" t
                      "description" "Buffer name or file path."))
          (lambda (args exec)
            (list "text" (%editor-read-text
                          (%editor-arg args "buffer")
                          (%editor-session exec)))))
         (%editor-tool
          "editor-write"
          (format nil "Replace the first occurrence of OLD with NEW in an open ~
buffer. Unsaved edits are kept; the change goes through the editor's undo group. ~
In a buffer with objects (formulas, rich text, images), OLD must lie entirely in ~
character items on one line; objects are never rewritten.")
          (list "buffer"
                (list "type" "string" "required" t
                      "description" "Buffer name or file path.")
                "old" (list "type" "string" "required" t
                            "description" "Exact text to replace.")
                "new" (list "type" "string" "required" t
                            "description" "Replacement text."))
          (lambda (args exec)
            (list "text"
                  (chat:editor-replace-text
                   (%editor-arg args "buffer")
                   (%editor-arg args "old")
                   (%editor-arg args "new")
                   (%editor-session exec)))))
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
                      "description" "Form to evaluate."))
          (lambda (args exec)
            (let ((row (%platform-query :lisp-eval
                                        (list :form (%editor-arg args "form"))
                                        exec)))
              (list "text" (format nil "~a~%→ ~a" (getf row :form) (getf row :value))))))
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
          (format nil "Run one whitelisted editor command by name (same path as M-x). ~
Pass the single required argument as a string when the command needs one. ~
Only the 15 commands listed in the platform contract are callable; others are ~
refused.")
          (list "name"
                (list "type" "string" "required" t
                      "description" "User command name as used by M-x.")
                "argument"
                (list "type" "string"
                      "description" "Optional single required argument."))
          (lambda (args exec)
            (let ((argument (%editor-arg args "argument")))
              (let ((row (%platform-query
                          :call-command
                          (list :name (%editor-arg args "name")
                                :args (if (plusp (length argument))
                                          (list argument)
                                          '()))
                          exec)))
                (list "text"
                      (format nil "已执行 ~a。~@[~%这个命令进入撤销组：可 editor-undo。~]"
                              (getf row :command)
                              (getf row :undo-group)))))))
         (%editor-tool
          "editor-document"
          "Summarize the current document: node kind counts, objects, dirty state. ~
FULL also lists nodes (up to LIMIT)."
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
                      (%platform-document-text
                       (%platform-query :document
                                        (list :full (and present (not (null full)))
                                              :limit limit)
                                        exec))))))))))))

(defun %install-editor-tools (ctx)
  "Register the editor tools, containing a failure so it cannot take the tree down."
  (handler-case
      (progn
        (dolist (definition (register-editor-tools ctx))
          (eikonal.harness.core.tools:tool-runtime-register
           (cordis:context-get ctx eikonal.harness.core.tools:+tool-runtime-service-name+)
           ctx definition))
        (when (chat:editor-bridge-active-p)
          (cordis:context-on ctx 'tools/pre-execute #'%editor-command-gate :prepend t)))
    (error (condition)
      (warn "编辑器工具没注册上（聊天照常）：~a" condition)))
  t)

