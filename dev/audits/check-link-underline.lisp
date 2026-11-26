;;; 审计：链接/显式 underline 属性会被解析成下划线（主题 §5.3 的剩余项）。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(check "链接属性要下划线"
       (eikonal.editor.base::text-attributes-underline-p '(:link "https://x"))
       nil)
(check "显式 :underline t 要下划线"
       (eikonal.editor.base::text-attributes-underline-p '(:underline t))
       nil)
(check "普通文字不下划线"
       (null (eikonal.editor.base::text-attributes-underline-p '(:bold t)))
       nil)
(check "nil 链接不下划线"
       (null (eikonal.editor.base::text-attributes-underline-p '(:link nil)))
       nil)
(check "显式 :underline nil 不下划线"
       (null (eikonal.editor.base::text-attributes-underline-p '(:underline nil)))
       nil)

(check "text-run 链接的墨色走 link face"
       (eikonal.editor.base::theme-color-equal-p
        (eikonal.editor.base::text-attributes-ink '(:link "https://x") (eikonal.editor.base::make-render-context))
        (eikonal.theme:face-ink :link :foreground nil))
       nil)

(report-audit :label "链接下划线")
(unless (eq :ok (report-audit :label "链接下划线"))
  (uiop:quit 1))
(format t "~&@@@ LINK-UNDERLINE-OK~%")
(finish-output)
