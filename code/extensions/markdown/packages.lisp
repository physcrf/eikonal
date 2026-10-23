;;; eikonal.markdown：以插件形式提供的 Markdown 主模式。
;;;
;;; 这个包只通过 `EIKONAL.API` 与 CLIM 的公开绘图类型拿东西，不碰编辑器内部符号；
;;; 它是“语言支持 = 插件”的第一个样例。
(cl:defpackage #:eikonal.markdown
  (:use #:common-lisp #:eikonal.api)
  (:local-nicknames
   (#:clim #:eikonal.clim))
  (:export
   #:markdown-mode
   #:markdown-table
   #:markdown-syntax-view
   #:markdown-line-kind
   #:markdown-line-text-style))
