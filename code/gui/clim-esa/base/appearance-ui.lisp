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

;;; 比例正文的行距：行高来自字体自身的 ascent+descent，本机正文字体 Noto Sans
;;; CJK 算下来已经是 1.45 个字号（18px 字号 = 26px 行高）。原来 0.45 + 0.75 两档
;;; 叠着走，源码里每敲一次回车就是 26 + 12 + 14 = 52px 的基线距（2.9 个字号），
;;; 三行字看上去像三段各带一大块空气（用户 2026-12-08 在 *scratch* 里报「行间距
;;; 实在太大」）。收到 0.15 之后同样的三行是 33px（1.84 个字号），和 TeXmacs 的
;;; par-line-sep = 0.2fn 一个档；段落之间的空气由源码里的空行本身（整整一行）提供，
;;; 不再靠段距叠第二份。
(eikonal.appearance:defsetting :prose-line-leading
    0.15
  :type (real 0.0 2.0) :scope :layout :doc "比例字体正文的行距比例")

;;; 段间距同理：源码里「换段」是空行本身占一整行，再叠 0.75 个字号就成三段空气。
;;; 收到 0.15（≈3px）只当「换段比换行松一点点」的提示，不承担分段的全部责任。
(eikonal.appearance:defsetting :prose-paragraph-gap
    0.15
  :type (real 0.0 3.0) :scope :layout :doc "比例字体正文的段间距（字号倍数）")

;;; 版心封顶：36em 在 18px 字号下只有 648px，1100px 宽的编辑区就要左右各让 210px，
;;; 行首离左边缘很远（用户 2026-12-08 在 *scratch* 里报「离左边缘距离也大」）。
;;; 60em（18px = 1080px）只在很宽的窗格上才收窄：普通窗口里版心偏移为 0，行首就停在
;;; BODY-PADDING 上；大屏上仍然给长文一个上限，不至于一行跨满整块屏幕。
(eikonal.appearance:defsetting :measure-doc-em
    60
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

;;; ---------------------------------------------------------------------------
;;; 单一字体应用路径（TF1.2）
;;; ---------------------------------------------------------------------------

(defvar *apply-font-state-in-progress* nil
  "APPLY-FONT-STATE 正在运行：中间的 install-font-profiles 不要自己整帧重画。

否则一次主题启停会先按旧 text style 画一遍、更新完窗格再画一遍（TF1.5 的
「不整帧重画两次」）。")

(defun apply-font-state ()
  "把当前外观设置应用到字体：face → profile → text style → 窗格 → 一次重画。

TF1.2 的唯一路径：setter、APPLY-APPEARANCE、主题启停、启动都走它。字体函数尚未
加载时（纯层测试）安静跳过。幂等：同一设置组合重复调用不产生新字体实例。"
  (let ((*apply-font-state-in-progress* t))
    (when (fboundp 'install-body-font) (install-body-font))
    (when (fboundp 'install-chat-font) (install-chat-font))
    (when (fboundp 'install-chat-code-font) (install-chat-code-font))
    (when (fboundp 'install-ui-font) (install-ui-font))
    ;; *CHAT-TEXT-STYLE* 必须在 profile/窗格更新之前重算：install-font-profiles
    ;; 结束时可能已经触发一次失效/重画。
    (when (fboundp 'refresh-chat-text-style) (refresh-chat-text-style))
    (when (fboundp 'install-font-profiles) (install-font-profiles))
    (when (fboundp 'apply-body-font-size)
      (unless (= *font-size* (ui-body-font-size))
        (apply-body-font-size (ui-body-font-size))))
    (when (fboundp 'set-ui-font-size)
      (unless (= *ui-font-size* (ui-ui-font-size))
        (set-ui-font-size (ui-ui-font-size)))))
  ;; 窗格更新放最后：只在这里重画一次。
  (when (fboundp 'apply-font-state-to-panes)
    (apply-font-state-to-panes))
  (values))

(defun refresh-font-appearance ()
  "TF1.2 起是 APPLY-FONT-STATE 的别名，保留旧名字给现有调用点/探针。"
  (apply-font-state))

(setf eikonal.theme:*theme-setting-hook*
      #'eikonal.appearance:set-theme-appearance)
(setf eikonal.appearance:*appearance-apply-hook* #'refresh-font-appearance)
