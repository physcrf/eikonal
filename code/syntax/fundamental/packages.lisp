;;; eikonal.syntax.fundamental 的包定义：导出基础语法分析器/视图协议
;;; （analyzer、view，以及 prefix/suffix、scavenge 等接口）。
(cl:defpackage #:eikonal.syntax.fundamental
  (:use
   #:common-lisp)

  (:local-nicknames
   (#:base #:eikonal.base))

  (:shadow
   #:list-length)

  (:export
   #:analyzer
   #:view
   #:make-mode-analyzer
   #:list-length
   #:contents
   #:prefix
   #:suffix
   #:push-to-prefix
   #:pop-from-prefix
   #:push-to-suffix
   #:pop-from-suffix
   #:prefix-to-suffix
   #:suffix-to-prefix
   #:adjust-prefix-and-suffix
   #:scavenge))
