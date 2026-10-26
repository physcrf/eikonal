;;; 定义 eikonal.editor.fundamental-view 包并导出 fundamental-view、invalidate-layout
;;; 等纯文本 view 的对外接口。
(cl:defpackage #:eikonal.editor.fundamental-view
  (:use
   #:common-lisp)

  (:local-nicknames
   (#:edit               #:eikonal.text.editing)
   (#:base               #:eikonal.base)
   (#:fundamental-syntax #:eikonal.syntax.fundamental)
   (#:clim-base          #:eikonal.editor.base)
   (#:theme              #:eikonal.theme))

  (:export
   #:fundamental-view
   #:display-lines
   ;; Tell the view that its record of "which rows are on the screen" is void:
   ;; the next replay draws all of the visible rows again.  Whoever puts a view
   ;; on a pane must call it - the view is long-lived (one per buffer, switching
   ;; tabs only re-attaches it), so what it remembers is the screen it was shown
   ;; on LAST time, not the one it is being shown on now (see ATTACH-VIEW).
   #:forget-painted-state
   ;; 纯文本视图的命令表。一个模式通常 :INHERIT-FROM 它，这样基本的编辑键仍然有效
   ;; （见 BASE:DEFINE-MODE 与 COMMAND-TABLE.LISP）。
   #:fundamental-table
   ;; Measure the lines again after their text style changed (see the layout
   ;; engine in VIEW.LISP).  An extension that hands lines different fonts or
   ;; sizes calls this with the first line it changed.
   #:invalidate-layout
   #:text-style-function))
