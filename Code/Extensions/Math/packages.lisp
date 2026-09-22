(cl:defpackage #:eikonal.math (:nicknames #:second-climacs-math)
  (:use
   #:common-lisp)

  (:local-nicknames
   (#:clim-base #:second-climacs-clim-base)
   (#:tex       #:typesetting))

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
   #:draw-tex-box
   ;; 对象 API：公式直接从 Lisp 表达式建，不经过任何标记文本
   #:make-math-formula
   #:math
   #:math-formula-box
   ;; 引擎那套 CM 字体（补过度量、加过 Unicode 退化），外面量字形要用
   #:cm-fonts
   ;; 往后解析器如果回来（读某个外部格式），它的入口也在这里导出。
   ))

