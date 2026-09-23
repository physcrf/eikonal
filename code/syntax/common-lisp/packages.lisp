;;; eikonal.syntax.common.lisp 的包定义：导出 Common Lisp 模式的视图、
;;; 缩进与填充段落等公开接口。
(cl:defpackage #:eikonal.syntax.common.lisp
  (:use
   #:common-lisp)

  (:shadow
   #:package-name #:symbol-name)

  (:local-nicknames
   (#:edit     #:eikonal.text.editing)
   (#:edit.exp #:eikonal.text.editing.expression)
   (#:ip       #:eikonal.incrementalist)

   (#:base     #:eikonal.base))

  (:export
   #:line-length
   #:item
   #:common-lisp-view
   #:set-common-lisp-mode
   #:view

   #:indent-line

   #:fill-paragraph

   #:print-wad-tree
   #:first-top-level-wad))
