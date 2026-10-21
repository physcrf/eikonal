;;; 包 EIKONAL.RICH-TEXT 的定义：local nickname 指向 clim.base 与 base，
;;; 导出富文本对象 RICH-TEXT 及其构造、访问与插入函数。
(cl:defpackage #:eikonal.rich-text
  (:use
   #:common-lisp)

  (:local-nicknames
   (#:clim-base #:eikonal.editor.base)
   (#:base      #:eikonal.base))

  (:export
   #:rich-text
   #:make-rich-text
   #:rich-text-text
   #:rich-text-attributes
   #:refresh-rich-text-decorations
   #:refresh-rich-text-in-frame
   #:rich-text-at-point
   #:insert-rich-text))
