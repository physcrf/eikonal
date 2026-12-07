(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.chat.harness"))
(load (merge-pathnames "support.lisp" *load-truename*))

(check "current-buffer provider 已注册"
       (not (null (eikonal.harness.native.context-provider:context-provider-find
                   :current-buffer))))

(check "buffer-file provider 已注册"
       (not (null (eikonal.harness.native.context-provider:context-provider-find
                   :buffer-file))))

(check "buffer-name provider 已注册"
       (not (null (eikonal.harness.native.context-provider:context-provider-find
                   :buffer-name))))

(check "diagnostics provider 已注册"
       (not (null (eikonal.harness.native.context-provider:context-provider-find
                   :diagnostics))))

(check "project-root provider 已注册"
       (not (null (eikonal.harness.native.context-provider:context-provider-find
                   :project-root))))

(check "repl-history provider 已注册"
       (not (null (eikonal.harness.native.context-provider:context-provider-find
                   :repl-history))))

(check "major-mode provider 已注册"
       (not (null (eikonal.harness.native.context-provider:context-provider-find
                   :major-mode))))

(check "editor-context prompt section installer 已定义"
       (fboundp 'eikonal.chat.harness::install-editor-context-section))

(check "没有编辑器窗口时 current-buffer 返回 NIL"
       (null (funcall
              (eikonal.harness.native.context-provider:context-provider-collect
               (eikonal.harness.native.context-provider:context-provider-find
                :current-buffer))
              nil)))

(defclass check-fake-agent ()
  ((ctx :initarg :ctx :reader check-fake-agent-ctx)))

(defmethod eikonal.harness.native.agent:agent-ctx ((agent check-fake-agent))
  (check-fake-agent-ctx agent))

(check "install-editor-context-section 能注册 scoped 段"
       (let* ((ctx (eikonal.harness.native.host:make-context))
              (registry (eikonal.harness.native.system-prompt:make-system-prompt
                         :context ctx)))
         (eikonal.harness.native.host:context-provide
          ctx eikonal.harness.native.system-prompt:+system-prompt-service-name+ registry)
         (not (null (eikonal.chat.harness::install-editor-context-section
                     (make-instance 'check-fake-agent :ctx ctx))))))

(check "context-sections 收集到 project-root"
       (member :project-root
               (mapcar #'eikonal.harness.native.context-provider:context-section-name
                       (eikonal.harness.native.context-provider:context-sections nil))))

(check "assembled prompt 含 editor context"
       (let* ((ctx (eikonal.harness.native.host:make-context))
              (registry (eikonal.harness.native.system-prompt:make-system-prompt
                         :context ctx)))
         (eikonal.harness.native.host:context-provide
          ctx eikonal.harness.native.system-prompt:+system-prompt-service-name+ registry)
         (eikonal.chat.harness::install-editor-context-section
          (make-instance 'check-fake-agent :ctx ctx))
         (search "## project-root"
                 (eikonal.harness.native.system-prompt:render-prompt
                  (eikonal.harness.native.system-prompt:system-prompt-assemble
                   registry ctx)))))

(report-audit :label "编辑器 context provider")
