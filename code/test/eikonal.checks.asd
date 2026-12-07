;;;; eikonal.checks --- 4 条核心数据完整性检查（GT1，2026-11-30）。
;;;;
;;;; 门禁拆掉后，唯一的自动安全网是 `dev/checks/` 里的 4 条断言：
;;;; document model / transaction / paths / api-surface。这个系统把「跑它们」
;;;; 做成 ASDF 可调用的形态；`make test`（eikonal.test）与
;;;; `asdf:test-system "eikonal.editor"` 共用 `eikonal.checks:run-dev-checks`。
;;;;
;;;; 检查文件本身仍是脚本：`sbcl --non-interactive --load dev/checks/check-*.lisp`
;;;; 可以单独跑，由 `cl-user::*check-runner-active*` 让它们不要自己 QUIT。
(defsystem "eikonal.checks"
  :version "1.0.0"
  :license "BSD"
  :description "Run the four core eikonal data-integrity checks in-process"
  :depends-on ("eikonal.base"
               "eikonal.document"
               "eikonal.api"
               "eikonal.editor.api")
  :components ((:file "checks"))
  :perform (test-op (operation component)
             (declare (ignore operation component))
             (unless (uiop:symbol-call :eikonal.checks :run-dev-checks)
               (error "eikonal core checks failed"))))
