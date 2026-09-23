;;; eikonal.buffer.compilation 的包定义：使用 Clostrum、trucler 与
;;; 增量分析器，目前不导出任何符号。
(cl:defpackage #:eikonal.buffer.compilation
  (:use
   #:common-lisp)

  (:local-nicknames
   (#:ip  #:eikonal.incrementalist)
   (#:clo #:clostrum)
   (#:tru #:eikonal.trucler))

  (:export))
