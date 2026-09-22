(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.cluffer.emacs (:nicknames #:cluffer-emacs)
  (:use #:common-lisp)
  (:export #:forward-item
	   #:backward-item
	   #:item-before-cursor
	   #:item-after-cursor
	   #:insert-item
	   #:delete-item
	   #:erase-item))
