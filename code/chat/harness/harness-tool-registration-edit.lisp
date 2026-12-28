;;; register-editor-tools 的工具定义（GB1：按族拆开，见 harness-tool-registration.lisp）。
(cl:in-package #:eikonal.chat.harness)

(defun %runtime-row-text (row &optional (limit 8000))
  "Print a platform row as one bounded sexp; tool text, not prose."
  (let ((*print-length* 100)
        (*print-level* 12)
        (*print-circle* t))
    (let ((text (format nil "~s" row)))
      (if (> (length text) limit)
          (concatenate 'string (subseq text 0 limit) "…")
          text))))

(defun %editor-tool-group-2 ()
  "Editor tool definitions, group 2."
  (list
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
          "lisp-methods"
          "List a generic function's methods (qualifiers, specializers, source) plus its lambda list, documentation and method combination. With class (one required argument) or specializers (class names in required-argument order), mark whether each method is class-compatible. This is a class-based candidate query, not CLOS exact dispatch: eql specializers stay unknown."
          (list "name"
                (list "type" "string" "required" t
                      "description" "Generic function name.")
                "class"
                (list "type" "string"
                      "description" "Optional single class name; class-compatible methods for a one-argument generic.")
                "specializers"
                (list "type" "array"
                      "description" "Optional class names in required-argument order; class-compatible candidate query, not exact dispatch."
                      "items" (list "type" "string"))
                "limit"
                (list "type" "integer"
                      "description" "Maximum methods (default 50)."))
          (lambda (args exec)
            (multiple-value-bind (limit present) (%platform-arg-value args "limit")
              (declare (ignore present))
              (multiple-value-bind (specializers specializers-present)
                  (%platform-arg-value args "specializers")
                (let ((query (list :name (%editor-arg args "name")
                                   :class (%editor-arg args "class")
                                   :limit limit)))
                  (when specializers-present
                    (setf query (append query (list :specializers specializers))))
                  (list "text"
                        (%runtime-row-text
                         (%platform-query :lisp-methods query exec))))))))
(%editor-tool
          "lisp-who-references"
          "Who references a host symbol (SBCL xref), with sources when available."
          (list "name"
                (list "type" "string" "required" t
                      "description" "Symbol name."))
          (lambda (args exec)
            (list "text"
                  (%runtime-row-text
                   (%platform-query :lisp-who-references
                                    (list :name (%editor-arg args "name"))
                                    exec)))))
(%editor-tool
          "lisp-who-binds"
          "Who binds a host variable (SBCL xref), with sources when available."
          (list "name"
                (list "type" "string" "required" t
                      "description" "Symbol name."))
          (lambda (args exec)
            (list "text"
                  (%runtime-row-text
                   (%platform-query :lisp-who-binds
                                    (list :name (%editor-arg args "name"))
                                    exec)))))
(%editor-tool
          "lisp-who-sets"
          "Who sets a host variable (SBCL xref), with sources when available."
          (list "name"
                (list "type" "string" "required" t
                      "description" "Symbol name."))
          (lambda (args exec)
            (list "text"
                  (%runtime-row-text
                   (%platform-query :lisp-who-sets
                                    (list :name (%editor-arg args "name"))
                                    exec)))))
(%editor-tool
          "lisp-slots"
          "Show a class's slots as rows: name, initargs, readers, writers, type, initform."
          (list "name"
                (list "type" "string" "required" t
                      "description" "Class name."))
          (lambda (args exec)
            (list "text"
                  (%runtime-row-text
                   (%platform-query :lisp-slots
                                    (list :name (%editor-arg args "name"))
                                    exec)))))
(%editor-tool
          "lisp-state"
          "Show the current document/buffer/transaction/view/surface state as a plist."
          eikonal.harness.util.json:+empty-object+
          (lambda (args exec)
            (declare (ignore args))
            (list "text"
                  (%runtime-row-text
                   (%platform-query :lisp-state '() exec)))))
(%editor-tool
          "lisp-debug-report"
          "Show the merged failure report: condition, restarts, backtrace, command outcome, document state, recent input and evals."
          eikonal.harness.util.json:+empty-object+
          (lambda (args exec)
            (declare (ignore args))
            (let ((row (%platform-query :debug-report '() exec)))
              (list "text"
                    (with-output-to-string (out)
                      (format out "~a" (getf row :text))
                      (format out "report: ")
                      (let ((*print-length* 50)
                            (*print-level* 10)
                            (*print-circle* t))
                        (prin1 (loop for (key value) on row by #'cddr
                                     unless (eq key :text)
                                       append (list key value))
                               out)))))))))
