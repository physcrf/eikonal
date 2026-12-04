;;; 自 HARNESS.LISP 拆出：原生顺序 workflow 工具。
;;; 文件头、档位与装树入口见 HARNESS-BACKEND.LISP。
(cl:in-package #:eikonal.chat.harness)

;;; ---------------------------------------------------------------------------
;;; 原生 workflow：把一串 subagent 步骤按顺序跑完
;;; ---------------------------------------------------------------------------
;;; 原生 workflow：一串 subagent 步骤按顺序跑
;;; ---------------------------------------------------------------------------
;;;
;;; dsh 的 workflow 是「一段脚本 + 一个脚本运行时」，port 里没有那套 engine/tool（见上一节）。
;;; 但 eikonal 可以按自己的方式补上**同一种能力**：模型给一串 step，每个 step 是一次 fresh
;;; subagent 调用，前一步的文本可以自动交给下一步。它是顺序 workflow，不是 JS script 运行时，
;;; 也不假装支持 dsh 的 parallel()/pipeline 语义；名字仍叫 `workflow'，描述里把边界说清楚。
;;;
;;; 步骤由 `subagent-runtime-start'（spawn provider）执行；前台等待用 tool-subagent 的
;;; SETTLE-FOREGROUND-RUN —— 那是它给自己的工具用的同一个收尾函数（导出面只有 start，没有
;;; 等待/释放这一半）。

(defparameter +workflow-max-steps+ 8
  "一次 workflow 最多几步。够做一段小流程，又不至于让模型在一个工具调用里跑几十步。")

(defun %workflow-step-value (step)
  "读一个 step 对象里的 prompt/label/use_previous，返回 plist。"
  (let ((prompt (eikonal.harness.util.json:json-object-field step "prompt"))
        (label (eikonal.harness.util.json:json-object-field step "label")))
    (multiple-value-bind (use-previous present)
        (eikonal.harness.util.json:json-object-field step "use_previous")
      (unless (and (stringp prompt) (plusp (length prompt)))
        (error "workflow: each step needs a non-empty \"prompt\" string"))
      (list :prompt prompt
            :label (and (stringp label) (plusp (length label)) label)
            ;; 成员缺席时默认为真；显式 JSON false 必须保持 false，所以这里读
            ;; 「有没有这个键」而不是键的值。
            :use-previous (if present (and use-previous t) t)))))

(defun %workflow-output-text (value)
  "从 SUBAGENT 前台收尾交回的 `(\"output\" blocks)' 里取文本块。"
  (let ((blocks (loop for (key value) on value by #'cddr
                      when (equal key "output") return value)))
    (if (null blocks)
        ""
        (with-output-to-string (out)
          (loop for block across (coerce blocks 'vector)
                for type = (getf block :type)
                when (or (eq type :text)
                         (and (stringp type) (string= "text" type)))
                  do (write-string (or (getf block :text) "") out))))))

(defun run-workflow (arguments exec)
  "执行一个顺序 workflow；返回给模型的文本。"
  (let* ((raw (eikonal.harness.util.json:json-object-field arguments "steps"))
         (steps (and raw (coerce raw 'list)))
         (name (eikonal.harness.util.json:json-object-field arguments "name"))
         (parent (eikonal.harness.native.tools:execution-agent exec))
         (runtime (and parent
                       (let ((agent-ctx
                               (ignore-errors
                                 (eikonal.harness.native.agent:agent-ctx parent))))
                         (and agent-ctx
                              ;; 工具在 Agent 的 scoped context 里跑，它自己的查找
                              ;; 只解析声明过的 inject 列表；subagent runtime 是
                              ;; Host 服务，所以从根上下文读（与 tool-subagent 的
                              ;; %CONTEXT-GET-OPTIONAL 同一个约定）。
                              (eikonal.harness.native.host:context-get
                               (eikonal.harness.native.host:context-root agent-ctx)
                               eikonal.harness.native.subagent:+subagents-service-name+
                               :strict nil))))))
    (unless parent
      (error "workflow: no calling agent"))
    (unless runtime
      (error "workflow: the subagent runtime is not available"))
    (unless (and steps (<= 1 (length steps) +workflow-max-steps+))
      (error "workflow: \"steps\" must contain between 1 and ~d steps"
             +workflow-max-steps+))
    (let ((previous "")
          (results '()))
      (loop for raw-step in steps
            for index from 1
            do (let* ((step (%workflow-step-value raw-step))
                      (prompt (getf step :prompt))
                      (use-previous (getf step :use-previous))
                      (label (or (getf step :label)
                                 (format nil "workflow step ~d" index)))
                      (full-prompt
                        (if (and use-previous (plusp (length previous)))
                            (format nil "~a~%~%Previous step result:~%~a"
                                    prompt previous)
                            prompt))
                      (run (eikonal.harness.native.subagent:subagent-runtime-start
                            runtime "spawn"
                            (list :label label
                                  :prompt (vector (list :type :text
                                                        :text full-prompt))
                                  :parent parent
                                  :signal (eikonal.harness.native.tools:execution-signal exec))))
                      (value (eikonal.harness.native.tool-subagent:settle-foreground-run
                              run))
                      (text (%workflow-output-text value)))
                 (push (list :label label :text text) results)
                 (setf previous text)))
      (with-output-to-string (out)
        (format out "Workflow~@[ \"~a\"~] completed (~d step~:p).~%"
                (and (stringp name) (plusp (length name)) name)
                (length steps))
        (loop for result in (nreverse results)
              for index from 1
              do (format out "~%Step ~d (~a):~%~a~%"
                         index (getf result :label) (getf result :text)))))))

(defun %install-workflow-tool (ctx)
  "在 CTX 上注册 `workflow' 工具，返回它的 disposer；缺 tool runtime/subagent 就给 NIL。"
  (let ((tools (eikonal.harness.native.host:context-get
                ctx eikonal.harness.native.tools:+tool-runtime-service-name+
                :strict nil))
        (subagents (eikonal.harness.native.host:context-get
                    ctx eikonal.harness.native.subagent:+subagents-service-name+
                    :strict nil)))
    (when (and tools subagents)
      (eikonal.harness.native.tools:tool-runtime-register
       tools ctx
       (eikonal.harness.native.tools:define-tool
        (list :name "workflow"
              :description
              (concatenate
               'string
               "Run a short sequential workflow: each step delegates to a fresh subagent, "
               "and the previous step's text is passed to the next step unless the step sets "
               "use_previous to false. Use this for a linear chain whose steps build on each "
               "other; for work that fans out across many independent pieces (parallel steps, "
               "pipelined items, per-agent structured output), use workflow-plan instead.")
              :parameters
              (list "steps"
                    (list "type" "array" "required" t
                          "description" "Ordered workflow steps (1-8; checked at execution)."
                          "items"
                          (list "type" "object"
                                "additionalProperties" nil
                                "properties"
                                (list "prompt"
                                      (list "type" "string" "required" t
                                            "description" "The step's standalone task prompt.")
                                      "label"
                                      (list "type" "string"
                                            "description" "Optional short label for the step.")
                                      "use_previous"
                                      (list "type" "boolean"
                                            "description"
                                            "Append the previous step's text to this prompt. Defaults to true."))))
                    "name"
                    (list "type" "string"
                          "description" "Optional workflow name."))
              :output (list :schema
                            (list "type" "object"
                                  "additionalProperties" nil
                                  "properties"
                                  (list "text" (list "type" "string" "required" t)))
                            :render (lambda (arguments value)
                                      (declare (ignore arguments))
                                      (vector (list :type :text
                                                    :text (or (nth-value
                                                               0
                                                               (eikonal.harness.util.json:json-object-field
                                                                value "text"))
                                                              "")))))
              :execute (lambda (arguments exec)
                         (list "text" (run-workflow arguments exec)))))))))

