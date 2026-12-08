;;; TM1.3：字体族进入外观设置协议。
;;;
;;; 放在 CJK-FONT 之前：安装函数在加载时就要读这些值，不能等 APPEARANCE-UI。
(cl:in-package #:eikonal.editor.base)

(eikonal.appearance:defsetting :body-font-family nil
  :type (or null string) :scope :layout :doc "正文 fontconfig 族名")

(eikonal.appearance:defsetting :body-font-metrics :monospace
  :type (member :monospace :proportional) :scope :layout
  :doc "正文字的度量档：等宽还是比例（决定行距与阅读版心）")

(eikonal.appearance:defsetting :chat-font-family nil
  :type (or null string) :scope :layout :doc "聊天正文 fontconfig 族名")

(eikonal.appearance:defsetting :chat-font-metrics :monospace
  :type (member :monospace :proportional) :scope :layout
  :doc "聊天族的度量档：等宽还是比例（决定行距）")

(eikonal.appearance:defsetting :chat-code-font-family nil
  :type (or null string) :scope :layout
  :doc "聊天里代码块/行内代码的 fontconfig 族名")

(eikonal.appearance:defsetting :ui-font-family "Inter"
  :type (or null string) :scope :layout :doc "界面文字 fontconfig 族名")

(eikonal.appearance:defsetting :prose-font-family "Noto Sans CJK SC"
  :type (or null string) :scope :layout
  :doc "文档/帮助等阅读面的比例字体族名；聊天转录未设 :CHAT 族时也用它")

(defun ui-body-font-family ()
  (eikonal.appearance:app-value-resolved :body-font-family nil :phase :layout))

(defun ui-body-font-metrics ()
  (eikonal.appearance:app-value-resolved :body-font-metrics nil :phase :layout))

(defun ui-chat-font-family ()
  (eikonal.appearance:app-value-resolved :chat-font-family nil :phase :layout))

(defun ui-chat-font-metrics ()
  (eikonal.appearance:app-value-resolved :chat-font-metrics nil :phase :layout))

(defun ui-chat-code-font-family ()
  (eikonal.appearance:app-value-resolved :chat-code-font-family nil :phase :layout))

(defun ui-ui-font-family ()
  (eikonal.appearance:app-value-resolved :ui-font-family nil :phase :layout))

(defun ui-prose-font-family ()
  (eikonal.appearance:app-value-resolved :prose-font-family nil :phase :layout))
