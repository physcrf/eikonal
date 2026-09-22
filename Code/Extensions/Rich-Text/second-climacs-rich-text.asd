;;;; Rich text as Lisp objects.
;;;;
;;;; The framework keeps attributes beside the buffer (decorations) so that the
;;;; editing commands never have to know how text looks.  This extension is the
;;;; object side of that: MAKE-RICH-TEXT returns an object holding a string and
;;;; its attributes, and inserting it puts the characters in the buffer with a
;;;; decoration over exactly them, plus a presentation over the same span -- so
;;;; the text stays editable and still reads as one object a command can point
;;;; at.
;;;;
;;;;   (insert-document buffer
;;;;     (list "plain, " (make-rich-text "bold and red" :text-style ... :ink ...)))
;;;;
;;;; A document is a sequence of objects: strings, rich text, formulas from
;;;; second-climacs-math, anything else with an INSERT-DOCUMENT-OBJECT method.

(defsystem "second-climacs-rich-text"
  :depends-on ("second-climacs-clim-base")
  :serial t
  :components ((:file "packages")
               (:file "rich-text")))
