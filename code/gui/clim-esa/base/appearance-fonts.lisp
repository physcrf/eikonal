;;; TM1.3：字体族进入外观设置协议。
;;;
;;; 放在 CJK-FONT 之前：安装函数在加载时就要读这些值，不能等 APPEARANCE-UI。
(cl:in-package #:eikonal.editor.base)

(eikonal.appearance:defsetting :body-font-family nil
  :type (or null string) :scope :layout :doc "正文 fontconfig 族名")

(eikonal.appearance:defsetting :chat-font-family nil
  :type (or null string) :scope :layout :doc "聊天 fontconfig 族名")

(eikonal.appearance:defsetting :ui-font-family "Inter"
  :type (or null string) :scope :layout :doc "界面文字 fontconfig 族名")

(defun ui-body-font-family ()
  (eikonal.appearance:app-value-resolved :body-font-family nil :phase :layout))

(defun ui-chat-font-family ()
  (eikonal.appearance:app-value-resolved :chat-font-family nil :phase :layout))

(defun ui-ui-font-family ()
  (eikonal.appearance:app-value-resolved :ui-font-family nil :phase :layout))
