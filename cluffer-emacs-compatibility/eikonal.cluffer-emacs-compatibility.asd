(cl:in-package #:asdf-user)

(defsystem "eikonal.cluffer-emacs-compatibility"
  :description "Library for Emacs compatibility of a Cluffer editor buffer."
  :author "Robert Strandh <robert.strandh@gmail.com>"
  :license "FreeBSD, see file LICENSE.text"
  :depends-on (:acclimation
	       :eikonal.cluffer)
  :serial t
  :components
  ((:file "packages")
   (:file "emacs-compatibility")))
