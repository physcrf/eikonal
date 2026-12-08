;;; 一份可直接放进 ~/.eikonal.d/themes/ 的外观主题示例（TM1.5）。
;;;
;;; 用户目录里的那份仍是真源；这里只是仓库内的参考快照。face 与 setting 可分开叠加：
;;; 只写要改的项，其余回落到 defface / defsetting 默认值。
(cl:in-package #:eikonal.theme)

(deftheme eikonal-default "eikonal 默认外观参考：浅色 face + 设置。" :kind :color)

(custom-theme-set-faces
 'eikonal-default
 '(default ((t (:foreground "#1f2328" :background "#ffffff"))))
 '(cursor ((t (:foreground "#ffffff" :background "#4778ff"))))
 '(region ((t (:foreground "#1f2328" :background "#cfe2ff"))))
 '(link ((t (:foreground "#0550ae" :underline t))))
 '(chat-code ((t (:foreground "#1f2328" :background "#f3f3f3"))))
 '(chat-code-border ((t (:foreground "#e0e0e0"))))
 '(chat-table-header ((t (:background "#f2f2f2")))))

;; 外观设置（code/appearance/）：字体族/字号/行距/标题倍率/底栏与组件段。
(custom-theme-set-settings
 'eikonal-default
 '(:body-font-family nil)
 '(:body-font-metrics :monospace)
 '(:chat-font-family nil)
 '(:chat-font-metrics :monospace)
 '(:chat-code-font-family nil)
 '(:ui-font-family "Inter")
 '(:body-font-size 18)
 '(:ui-font-size 14)
 '(:line-leading 0.32)
 '(:heading-scale 1.0)
 '(:bottom-bar-height 32)
 '(:ai-line-height 26)
 '(:panel-separator-width 8)
 '(:body-padding 22)
 '(:info-bar-segments (:mode :cursor :minor :errors :path)))

(provide-theme 'eikonal-default)
