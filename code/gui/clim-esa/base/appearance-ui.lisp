;;; TM1.2 试点：把几个界面尺寸/间距接到外观设置协议。
;;;
;;; 默认值在加载时按当时的 *UI-SCALE* / *FONT-SIZE* 算出，之后由主题/user 覆盖；
;;; 读取点是运行时调用（不是 defparameter 快照），所以改设置后下一次布局/绘制生效。
(cl:in-package #:eikonal.editor.base)

(eikonal.appearance:defsetting :bottom-bar-height
    (round (* 1.8 *font-size*))
  :type (integer 8 200) :scope :layout :doc "底栏高度")

(eikonal.appearance:defsetting :ai-line-height
    (round (* 1.55 *font-size*))
  :type (integer 8 200) :scope :layout :doc "聊天实时行高度")

(eikonal.appearance:defsetting :panel-separator-width
    (max 6 (design-px base:+space-2+))
  :type (integer 0 40) :scope :layout :doc "面板分隔条宽度")

(eikonal.appearance:defsetting :body-padding
    (round (* 22 *ui-scale*))
  :type (integer 0 200) :scope :layout :doc "正文左右留白")

(eikonal.appearance:defsetting :body-font-size
    +base-font-size+
  :type (integer 8 200) :scope :layout :doc "正文字号")

(eikonal.appearance:defsetting :ui-font-size
    *ui-font-size*
  :type (integer 8 200) :scope :layout :doc "界面字号")

(eikonal.appearance:defsetting :heading-scale 1.0
  :type (real 0.5 3.0) :scope :layout :doc "标题字号整体倍率")

(eikonal.appearance:defsetting :info-bar-segments
    '(:mode :cursor :minor :errors :path)
  :type list :scope :draw :doc "底栏显示的段（:mode/:cursor/:minor/:errors/:path）")

(eikonal.appearance:defsetting :ai-status-segments
    '(:identity :mode :action :live :permission
      :plan :goal :todos :subagents :jobs)
  :type list :scope :draw :doc "AI 顶栏显示的段")

(eikonal.appearance:defsetting :line-leading
    0.32
  :type (real 0.0 2.0) :scope :layout :doc "正文行距比例")

(eikonal.appearance:defsetting :prose-line-leading
    0.45
  :type (real 0.0 2.0) :scope :layout :doc "比例字体正文的行距比例")

(eikonal.appearance:defsetting :prose-paragraph-gap
    0.75
  :type (real 0.0 3.0) :scope :layout :doc "比例字体正文的段间距（字号倍数）")

(eikonal.appearance:defsetting :measure-doc-em
    36
  :type (integer 0 200) :scope :layout :doc "阅读面版心宽（em）；0 表示不封顶")

(defun ui-bottom-bar-height ()
  (eikonal.appearance:app-value-resolved :bottom-bar-height nil :phase :layout))

(defun ui-ai-line-height ()
  (eikonal.appearance:app-value-resolved :ai-line-height nil :phase :layout))

(defun ui-panel-separator-width ()
  (eikonal.appearance:app-value-resolved :panel-separator-width nil :phase :layout))

(defun ui-body-padding ()
  (eikonal.appearance:app-value-resolved :body-padding nil :phase :layout))

(defun ui-body-font-size ()
  (eikonal.appearance:app-value-resolved :body-font-size nil :phase :layout))

(defun ui-ui-font-size ()
  (eikonal.appearance:app-value-resolved :ui-font-size nil :phase :layout))

(defun ui-ai-status-segments ()
  (eikonal.appearance:app-value-resolved :ai-status-segments nil :phase :draw))

(defun ui-info-bar-segments ()
  (eikonal.appearance:app-value-resolved :info-bar-segments nil :phase :draw))

(defun ui-heading-scale ()
  (eikonal.appearance:app-value-resolved :heading-scale nil :phase :layout))

(defun ui-line-leading ()
  (eikonal.appearance:app-value-resolved :line-leading nil :phase :layout))

(defun ui-prose-line-leading ()
  (eikonal.appearance:app-value-resolved :prose-line-leading nil :phase :layout))

(defun ui-prose-paragraph-gap ()
  (eikonal.appearance:app-value-resolved :prose-paragraph-gap nil :phase :layout))

(defun ui-measure-doc-em ()
  (eikonal.appearance:app-value-resolved :measure-doc-em nil :phase :layout))

;; 主题文件的 :settings 通过 theme 包的 hook 进入 :theme 层；字体族变化要重装 face。
(defun refresh-font-appearance ()
  "按当前外观设置重装 face/profile；字体函数尚未加载时什么都不做。"
  (when (fboundp 'install-body-font) (install-body-font))
  (when (fboundp 'install-chat-font) (install-chat-font))
  (when (fboundp 'install-ui-font) (install-ui-font))
  (when (fboundp 'install-font-profiles) (install-font-profiles))
  (when (fboundp 'apply-body-font-size)
    (unless (= *font-size* (ui-body-font-size))
      (apply-body-font-size (ui-body-font-size))))
  (when (fboundp 'set-ui-font-size)
    (unless (= *ui-font-size* (ui-ui-font-size))
      (set-ui-font-size (ui-ui-font-size)))))

(setf eikonal.theme:*theme-setting-hook*
      #'eikonal.appearance:set-theme-appearance)
(setf eikonal.appearance:*appearance-apply-hook* #'refresh-font-appearance)
