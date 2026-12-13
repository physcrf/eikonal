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
(check "字体族默认值"
       (and (null (eikonal.editor.base::ui-body-font-family))
            (null (eikonal.editor.base::ui-chat-font-family))
            (stringp (eikonal.editor.base::ui-ui-font-family))))
(check "with-appearance 覆盖正文字体族"
       (eikonal.appearance:with-appearance '(:body-font-family "Probe Mono")
         (string= "Probe Mono" (eikonal.editor.base::ui-body-font-family))))
(check "with-appearance 覆盖聊天/界面字体族"
       (eikonal.appearance:with-appearance
           '(:chat-font-family "Probe Chat" :ui-font-family "Probe UI")
         (and (string= "Probe Chat" (eikonal.editor.base::ui-chat-font-family))
              (string= "Probe UI" (eikonal.editor.base::ui-ui-font-family)))))
(let ((body-before eikonal.editor.base::*font-size*)
      (ui-before eikonal.editor.base::*ui-font-size*))
  (check "with-appearance 覆盖正文字号"
         (eikonal.appearance:with-appearance '(:body-font-size 21)
           (= 21 eikonal.editor.base::*font-size*)))
  (check "with-appearance 退出恢复正文字号"
         (= body-before eikonal.editor.base::*font-size*))
  (check "with-appearance 覆盖界面字号"
         (eikonal.appearance:with-appearance '(:ui-font-size 15)
           (= 15 eikonal.editor.base::*ui-font-size*)))
  (check "with-appearance 退出恢复界面字号"
         (= ui-before eikonal.editor.base::*ui-font-size*)))

(check "底栏段默认齐全"
       (equal '(:mode :cursor :minor :errors :path)
              (eikonal.editor.base::ui-info-bar-segments)))
(check "with-appearance 覆盖底栏段"
       (eikonal.appearance:with-appearance '(:info-bar-segments (:path :cursor))
         (equal '(:path :cursor)
                (eikonal.editor.base::ui-info-bar-segments))))
(let ((data (list :identity "A" :mode :standard :self-dev nil
                  :action-space "act" :live-write t :permission :read-only
                  :plan '(:active t) :goal '(:phase :active)
                  :todos (list '(:status :pending)) :subagents 2 :jobs 1)))
  (check "AI 顶栏段默认齐全"
         (and (= 4 (length (eikonal.editor.base::ai-status-left-pieces data nil)))
              (= 5 (length (eikonal.editor.base::ai-status-right-pieces data)))))
  (check "自开发档模式显示「自开发模式」"
         (equal "自开发模式"
                (nth-value 0 (eikonal.editor.base::ai-status-segment-value
                              :mode (list :mode :standard :self-dev t)))))
  (check "自开发档不画动作空间短标签"
         (null (nth-value 0 (eikonal.editor.base::ai-status-segment-value
                             :action (list :action-space "rdev" :self-dev t)))))
  (check "非自开发档仍画动作空间短标签"
         (equal "act"
                (nth-value 0 (eikonal.editor.base::ai-status-segment-value
                              :action (list :action-space "act" :self-dev nil)))))
  (check "live 段不再画"
         (null (nth-value 0 (eikonal.editor.base::ai-status-segment-value
                             :live (list :live-write t)))))
  (check "with-appearance 删 AI 左段"
         (eikonal.appearance:with-appearance
             '(:ai-status-segments (:identity :permission))
           (= 2 (length (eikonal.editor.base::ai-status-left-pieces data nil)))))
  (check "with-appearance 删 AI 右段"
         (eikonal.appearance:with-appearance
             '(:ai-status-segments (:subagents))
           (= 1 (length (eikonal.editor.base::ai-status-right-pieces data))))))

(check "图标几何默认是正数"
       (and (plusp (eikonal.editor.base::ui-status-bar-icon-size))
            (plusp (eikonal.editor.base::ui-ai-status-icon-size))
            (plusp (eikonal.editor.base::ui-ai-status-margin))))
(check "with-appearance 覆盖图标几何"
       (eikonal.appearance:with-appearance
           '(:status-bar-icon-size 30 :ai-status-icon-size 28
             :ai-status-margin 12 :ai-status-icon-gap 5)
         (and (= 30 (eikonal.editor.base::ui-status-bar-icon-size))
              (= 28 (eikonal.editor.base::ui-ai-status-icon-size))
              (= 12 (eikonal.editor.base::ui-ai-status-margin))
              (= 5 (eikonal.editor.base::ui-ai-status-icon-gap)))))
(check "标题倍率默认 1.0"
       (= 1.0 (eikonal.editor.base::ui-heading-scale)))
(check "with-appearance 覆盖标题倍率"
       (eikonal.appearance:with-appearance '(:heading-scale 1.6)
         (= 1.6 (eikonal.editor.base::ui-heading-scale))))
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
              '(:bottom-bar-height 66)
              '(:body-font-family "Probe Mono")
              '(:body-font-size 23) '(:ui-font-size 16)
              '(:heading-scale 1.4)
              '(:info-bar-segments (:path)))
  (eikonal.theme:enable-theme theme-name)
  (check "启用主题后正文留白生效"
         (= 77 (eikonal.editor.base::ui-body-padding)))
  (check "启用主题后 AI 行高生效"
         (= 88 (eikonal.editor.base::ui-ai-line-height)))
  (check "启用主题后行距生效"
         (= 1.9 (eikonal.editor.base::ui-line-leading)))
  (check "启用主题后底栏高生效"
         (= 66 (eikonal.editor.base::ui-bottom-bar-height)))
  (check "启用主题后正文字体族生效"
         (string= "Probe Mono" (eikonal.editor.base::ui-body-font-family)))
  (check "启用主题后正文字号生效"
         (= 23 eikonal.editor.base::*font-size*))
  (check "启用主题后界面字号生效"
         (= 16 eikonal.editor.base::*ui-font-size*))
  (check "启用主题后标题倍率生效"
         (= 1.4 (eikonal.editor.base::ui-heading-scale)))
  (check "启用主题后底栏段生效"
         (equal '(:path) (eikonal.editor.base::ui-info-bar-segments)))
  (eikonal.theme:disable-theme theme-name)
  (check "停用主题后正文留白恢复"
         (= before (eikonal.editor.base::ui-body-padding)))
  (check "停用主题后行距恢复默认"
         (= 0.32 (eikonal.editor.base::ui-line-leading)))
  (check "停用主题后字体族恢复默认"
         (null (eikonal.editor.base::ui-body-font-family)))
  (check "停用主题后标题倍率恢复默认"
         (= 1.0 (eikonal.editor.base::ui-heading-scale)))
  (check "停用主题后底栏段恢复默认"
         (equal '(:mode :cursor :minor :errors :path)
                (eikonal.editor.base::ui-info-bar-segments))))

(report-audit :label "外观设置试点")
