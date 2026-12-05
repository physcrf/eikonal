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

;;; ---------------------------------------------------------------------------
;;; lisp-inspect：16 个只读镜像工具合成一个（2026-12-05 工具面收口试点）
;;; ---------------------------------------------------------------------------
;;;
;;; 开窗后 35 个平台工具里有 16 个是只读镜像查询，每个请求都带一份 schema；实测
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
    ("system" . "lisp-system")
    ("image-status" . "image-status")
    ("inspect" . "inspect")
    ("debug-report" . "lisp-debug-report")
    ("session" . "lisp-session")
    ("transcript" . "lisp-transcript")
    ("checkpoint" . "lisp-checkpoint")
    ("source-outline" . "lisp-source-outline")
    ("source-form" . "lisp-source-form"))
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
                        "description" "Eval session key (session, transcript)."))
  "lisp-inspect 的联合参数：只要求 op，其余由被合并工具自己校验。")

(defun %lisp-inspect-definition (definitions)
  "Build LISP-INSPECT over the definitions it replaces.

Only the merged 16 enter the table: a caller names an op, the op maps to the
original tool, and that tool's own EXECUTE runs with the same JSON arguments
(extra keys such as OP are ignored by the target's reader)."
  (let ((table (make-hash-table :test #'equal)))
    (dolist (definition definitions)
      (let ((name (nth-value 0 (eikonal.harness.util.json:json-object-field
                                definition "name"))))
        (when (member name +lisp-inspect-merged-tools+ :test #'equal)
          (setf (gethash name table) definition))))
    (%editor-tool
     "lisp-inspect"
     "Read-only live-image introspection in one call. op selects the query:
describe(name,package), apropos(pattern,package,limit), find-definition(name,package),
methods(name,package), slots(name,package), who-references(name,package), state(),
system(system), image-status(), inspect(target,kind), debug-report(), session(session),
transcript(session), checkpoint(), source-outline(path), source-form(path,index|name).
Use this instead of reading source when the answer is live image state; it is
read-only and needs no approval."
     +lisp-inspect-parameter-spec+
     (lambda (args exec)
       (let* ((op (%editor-arg args "op"))
              (tool-name (cdr (assoc op +lisp-inspect-ops+ :test #'string-equal)))
              (definition (and tool-name (gethash tool-name table))))
         (unless definition
           (error "lisp-inspect: unknown op ~s (one of ~{~a~^, ~})"
                  op (mapcar #'car +lisp-inspect-ops+)))
         (funcall (nth-value 0 (eikonal.harness.util.json:json-object-field
                                definition "execute"))
                  args exec))))))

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
          (let* ((definitions (append (register-editor-tools ctx)
                                      (if (fboundp 'register-devtools)
                                          (funcall 'register-devtools ctx)
                                          '())))
                 ;; 合并只在有编辑器桥时成立：headless 下 register-editor-tools 本来
                 ;; 就返回空表，不能凭空注册一个没有 op 的 lisp-inspect。
                 (definitions (if (chat:editor-bridge-active-p)
                                  (cons (%lisp-inspect-definition definitions)
                                        (remove-if
                                         (lambda (definition)
                                           (member (nth-value
                                                    0 (eikonal.harness.util.json:json-object-field
                                                       definition "name"))
                                                   +lisp-inspect-merged-tools+
                                                   :test #'equal))
                                         definitions))
                                  definitions)))
            (dolist (definition definitions)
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
                          name condition))))))
          (when (chat:editor-bridge-active-p)
            ;; 注册符号而不是函数对象：钩子存的是回调本身，重新 --load 只换符号的
            ;; 函数定义；传 #'%EDITOR-COMMAND-GATE 会让活树一直调用旧对象。
            (eikonal.harness.native.host:context-on ctx 'tools/pre-execute '%editor-command-gate :prepend t)))
      (error (condition)
        (warn "编辑器工具没注册上（聊天照常）：~a" condition)))
    (nreverse registered)))

