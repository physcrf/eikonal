(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.cluffer.standard.buffer (:nicknames #:cluffer-standard-buffer)
  (:use #:common-lisp)

  (:local-nicknames
   (#:bt #:clump-binary-tree))

  (:export #:buffer))
