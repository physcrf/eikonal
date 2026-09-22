(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.esclados.help (:nicknames #:esclados-help)
  (:use #:common-lisp)
  (:local-nicknames (#:cmd #:esclados-command-processor)
                    (#:tbl #:esclados-command-table-manipulation)
                    (#:mini #:esclados-minibuffer)
                    (#:utils #:esclados-utils)
                    (#:frame #:esclados-frame))
  (:export
   #:help-table))
