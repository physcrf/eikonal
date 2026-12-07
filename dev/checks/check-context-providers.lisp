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

(report-audit :label "编辑器 context provider")
