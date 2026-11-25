;;; 审计：G5 的 harness 侧 editor-present 工具已登记（不启动窗口/模型）。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(let ((tools (eikonal.chat.harness::%editor-tool-group-4)))
  (flet ((field (tool key)
           (loop for (name value) on tool by #'cddr
                 when (string= name key)
                   return value)))
    (let ((tool (find "editor-present" tools
                      :key (lambda (item) (field item "name"))
                      :test #'string=)))
      (check "editor-present 在编辑器工具组里" (not (null tool)) (length tools))
      (check "editor-present 有 path 参数"
             (and tool
                  (search "path" (format nil "~s" (field tool "parameters"))))
             (and tool (field tool "parameters"))))))

(report-audit :label "harness editor-present")
(unless (eq :ok (report-audit :label "harness editor-present"))
  (uiop:quit 1))
(format t "~&@@@ HARNESS-PRESENT-OK~%")
(finish-output)
