;;; 包 EIKONAL.RICH-TEXT：一个字符串加属性组成的行内对象。编辑器侧符号来自
;;; EIKONAL.API；CLUFFER 是缓冲区数据结构。
(cl:defpackage #:eikonal.rich-text
  (:use
   #:common-lisp)

  (:local-nicknames
   ;; 只通过 eikonal.api 使用编辑器；Cluffer 是缓冲区数据结构，直接依赖。
   (#:api #:eikonal.api))

  (:export
   #:rich-text
   #:make-rich-text
   #:rich-text-text
   #:rich-text-attributes
   #:refresh-rich-text-decorations
   #:refresh-rich-text-in-frame
   #:rich-text-at-point
   #:insert-rich-text))
