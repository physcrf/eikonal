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

(defun register-devtools (ctx)
  "Register the in-image compile/introspection tools on CTX.

Read-only: COMPILE-FILE never loads here; loading stays behind the gated
LISP-LOAD-FILE / LISP-LOAD-SYSTEM tools."
  (when (chat:editor-bridge-active-p)
    (let ((registry (eikonal.harness.native.host:context-get
                     ctx eikonal.harness.native.tools:+tool-runtime-service-name+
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
                (list "text"
                      (with-output-to-string (out)
                        (dolist (symbol (getf row :symbols))
                          (format out "~a ~a:~a~@[  ~a~]~%"
                                  (getf symbol :kind)
                                  (getf symbol :package)
                                  (getf symbol :name)
                                  (first (getf symbol :documentation))))))))))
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
                        (format nil "failed: ~a" (getf row :error))))))))))))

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
                (eikonal.harness.native.host:context-get
                 ctx eikonal.harness.native.tools:+tool-runtime-service-name+)))
          (dolist (definition (append (register-editor-tools ctx)
                                     (if (fboundp 'register-devtools)
                                         (funcall 'register-devtools ctx)
                                         '())))
            ;; 定义是按线格式的字符串键存的；GETF 用 EQ 比较字符串，拿不到名字，
            ;; 所以走 wire-object 读取器（与工具注册表自己读名字用的是同一个）。
            (let ((name (nth-value
                         0 (eikonal.harness.util.json:json-object-field
                            definition "name"))))
              (handler-case
                  (progn
                    (eikonal.harness.native.tools:tool-runtime-register
                     registry ctx definition)
                    (push name registered))
                (error (condition)
                  (warn "编辑器工具 ~a 没注册上（模式表里不会 deny 这个名字）：~a"
                        name condition)))))
          (when (chat:editor-bridge-active-p)
            ;; 注册符号而不是函数对象：钩子存的是回调本身，重新 --load 只换符号的
            ;; 函数定义；传 #'%EDITOR-COMMAND-GATE 会让活树一直调用旧对象。
            (eikonal.harness.native.host:context-on ctx 'tools/pre-execute '%editor-command-gate :prepend t)))
      (error (condition)
        (warn "编辑器工具没注册上（聊天照常）：~a" condition)))
    (nreverse registered)))

