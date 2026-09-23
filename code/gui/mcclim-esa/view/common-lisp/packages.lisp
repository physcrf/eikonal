;;; 定义 eikonal.clim.view.common.lisp 包及其依赖系统的 local nickname 表。
(cl:defpackage #:eikonal.clim.view.common.lisp
  (:use
   #:common-lisp)

  (:local-nicknames
   (#:ip          #:eikonal.incrementalist)
   (#:edit        #:eikonal.text.editing)
   (#:edit.exp    #:eikonal.text.editing.expression)
   (#:edit.search #:eikonal.text.editing.search)
   (#:tbl         #:eikonal.esclados.command.table.manipulation)
   (#:frame       #:eikonal.esclados.frame)

   (#:base        #:eikonal.base)
   (#:cl-syntax   #:eikonal.syntax.common.lisp)
   (#:clim-base   #:eikonal.clim.base)))
