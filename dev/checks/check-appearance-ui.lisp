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

(check "底栏高默认值是正数"
       (plusp (eikonal.editor.base::ui-bottom-bar-height)))
(check "with-appearance 覆盖底栏高"
       (eikonal.appearance:with-appearance '(:bottom-bar-height 61)
         (= 61 (eikonal.editor.base::ui-bottom-bar-height))))
(check "五个试点设置都注册了"
       (every (lambda (name) (eikonal.appearance:find-setting name))
              '(:bottom-bar-height :ai-line-height :panel-separator-width
                :body-padding :line-leading)))

;;; 主题文件 settings -> enable-theme -> :theme 层 -> 运行时读取点
(let* ((theme-name 'tm1-probe)
       (theme (eikonal.theme::register-theme theme-name "TM1 probe"))
       (before (eikonal.editor.base::ui-body-padding)))
  (declare (ignore theme))
  (eikonal.theme:disable-theme theme-name)
  (eikonal.theme:custom-theme-set-settings
   theme-name '(:body-padding 77) '(:ai-line-height 88) '(:line-leading 1.9)
              '(:bottom-bar-height 66))
  (eikonal.theme:enable-theme theme-name)
  (check "启用主题后正文留白生效"
         (= 77 (eikonal.editor.base::ui-body-padding)))
  (check "启用主题后 AI 行高生效"
         (= 88 (eikonal.editor.base::ui-ai-line-height)))
  (check "启用主题后行距生效"
         (= 1.9 (eikonal.editor.base::ui-line-leading)))
  (check "启用主题后底栏高生效"
         (= 66 (eikonal.editor.base::ui-bottom-bar-height)))
  (eikonal.theme:disable-theme theme-name)
  (check "停用主题后正文留白恢复"
         (= before (eikonal.editor.base::ui-body-padding)))
  (check "停用主题后行距恢复默认"
         (= 0.32 (eikonal.editor.base::ui-line-leading))))

(report-audit :label "外观设置试点")
