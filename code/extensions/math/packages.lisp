;;; 包 EIKONAL.MATH 的定义：`(:use #:common-lisp)`，local nickname 指向 clim.base、
;;; base 与 typesetting，并导出 formula 对象 API 与排版引擎的 CM 字体。
(cl:defpackage #:eikonal.math
  (:use
   #:common-lisp)

  (:local-nicknames
   (#:clim-base #:eikonal.editor.base)
   ;; 对象怎么写进 .eik 看 MAKE-LOAD-FORM，值的分流在 eikonal.base 里
   ;; （见 MATH-OBJECTS.LISP 末尾那个方法）。
   (#:base      #:eikonal.base)
   (#:tex       #:eikonal.typesetting))

  (:export
   ;; A formula as an inline object.
   #:formula
   #:make-formula
   #:make-formula-from-box
   #:formula-box
   #:formula-scale
   #:formula-scale-for-stream
   #:formula-ink
   #:formula-size
   #:formula-expression
   #:retypeset-formula
   #:formula-at-point
   #:draw-tex-box
   ;; 对象 API：公式直接从 Lisp 表达式建，不经过任何标记文本
   #:make-math-formula
   #:math
   #:math-formula-box
   ;; 引擎那套 CM 字体（补过度量、加过 Unicode 退化），外面量字形要用
   #:cm-fonts
   ;; 往后解析器如果回来（读某个外部格式），它的入口也在这里导出。
   ))

