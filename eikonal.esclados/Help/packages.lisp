(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.esclados.help 
  (:use #:common-lisp)
  (:local-nicknames (#:cmd #:eikonal.esclados.command.processor)
                    (#:tbl #:eikonal.esclados.command.table.manipulation)
                    (#:mini #:eikonal.esclados.minibuffer)
                    (#:utils #:eikonal.esclados.utils)
                    (#:frame #:eikonal.esclados.frame))
  (:export
   #:help-table))
