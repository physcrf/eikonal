;;; register-editor-tools 的工具定义（GB1：按族拆开，见 harness-tool-registration.lisp）。
(cl:in-package #:eikonal.chat.harness)

(defun %editor-tool-group-1 ()
  "Editor tool definitions, group 1."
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
          "editor-read-file"
          (format nil "Read a file or buffer for source work: when PATH is ~
already open, answer the live buffer text (including unsaved edits) with ~
modified/revision/disk-stale; otherwise read the disk file (only inside the ~
eikonal checkout or the conversation workspace, at most 8 MiB).  ~
Line-numbered and windowed like READ, but buffer-aware.  Use this instead of ~
READ for files you may be editing in the editor.")
          (list "path"
                (list "type" "string" "required" t
                      "description" "File path or buffer name.")
                "offset"
                (list "type" "integer" "description" "1-based first line (default 1).")
                "limit"
                (list "type" "integer" "description" "Maximum lines (default 2000)."))
          (lambda (args exec)
            (multiple-value-bind (offset offset-p) (%platform-arg-value args "offset")
              (multiple-value-bind (limit limit-p) (%platform-arg-value args "limit")
                (let* ((workspace (%editor-workspace exec))
                       (row (%platform-query :read-file
                                             (list :path (%editor-arg args "path")
                                                   :workspace (and workspace
                                                                   (namestring workspace)))
                                             exec))
                       (text (or (getf row :text) ""))
                       (lines (uiop:split-string text :separator '(#\Newline)))
                       (first (max 0 (1- (or (and offset-p offset) 1))))
                       (last (min (length lines)
                                  (+ first (or (and limit-p limit) 2000)))))
                  (list "text"
                        (with-output-to-string (out)
                          (format out "source=~a path=~a~@[ modified~]~@[ revision=~a~]~@[ disk-stale~]~%"
                                  (getf row :source) (getf row :path)
                                  (getf row :modified) (getf row :revision)
                                  (getf row :disk-stale))
                          (loop for index from first below last
                                for line = (nth index lines)
                                do (format out "~6d  ~a~%" (1+ index) line)))))))))
(%editor-tool
          "editor-edit"
          (format nil "Edit an open buffer or document by position, atomically. ~
Send expect_revision (from editor-buffers / editor-document) and one or more ~
ops: replace/insert/delete use [index, offset] document positions; ~
replace_text keeps the old OLD->NEW convenience. Ops are interpreted against ~
the snapshot and applied back to front, so coordinates never shift under you. ~
One call is one undo entry; a stale revision, an invalid range or an object/ ~
tree-node boundary refuses the whole batch (DOCUMENT_CHANGED / INVALID_RANGE / ~
OBJECT_IN_RANGE / READ_ONLY_BUFFER / PLATFORM_BUSY).  For a Lisp buffer the ~
final text must be structurally balanced; PAREDIT_UNBALANCED rolls the whole ~
batch back.")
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
            (list "text" (%platform-selection-text (%platform-query :selection '() exec)))))))
