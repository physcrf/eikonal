(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))
(load (merge-pathnames "support.lisp" *load-truename*))

(check "正文留白默认值是正数"
       (plusp (eikonal.editor.base::ui-body-padding)))
(check "实时行高默认值是正数"
       (plusp (eikonal.editor.base::ui-ai-line-height)))
(check "分隔条默认值 >= 6"
       (>= (eikonal.editor.base::ui-panel-separator-width) 6))

(check "with-appearance 覆盖正文留白"
       (eikonal.appearance:with-appearance '(:body-padding 41)
         (= 41 (eikonal.editor.base::ui-body-padding))))
(check "with-appearance 覆盖实时行高"
       (eikonal.appearance:with-appearance '(:ai-line-height 53)
         (= 53 (eikonal.editor.base::ui-ai-line-height))))
(check "with-appearance 覆盖分隔条"
       (eikonal.appearance:with-appearance '(:panel-separator-width 13)
         (= 13 (eikonal.editor.base::ui-panel-separator-width))))
(check "退出覆盖后恢复默认"
       (let ((before (eikonal.editor.base::ui-body-padding)))
         (eikonal.appearance:with-appearance '(:body-padding 99)
           (eikonal.editor.base::ui-body-padding))
         (= before (eikonal.editor.base::ui-body-padding))))

(check "五个试点设置都注册了"
       (every (lambda (name) (eikonal.appearance:find-setting name))
              '(:bottom-bar-height :ai-line-height :panel-separator-width
                :body-padding :line-leading)))

(report-audit :label "外观设置试点")
