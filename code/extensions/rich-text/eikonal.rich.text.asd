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
;;;; EIKONAL.MATH, anything else with an INSERT-DOCUMENT-OBJECT method.

(defsystem "eikonal.rich.text"
  ;; RICH-TEXT.LISP 直接调 CLUFFER 与 TEXT.EDITING 的接口，两个都显式声明
  ;; （以前靠 EIKONAL.CLIM.BASE 传递，换个加载顺序就会断）；.eik 的编解码泛函数在
  ;; EIKONAL.BASE 里，同样显式声明。它还**直接引用 EIKONAL.CLIM 包**（presentation
  ;; 类型与方法、WITH-DRAWING-OPTIONS、DRAW-TEXT*、TEXT-STYLE-*）—— 那是 McCLIM
  ;; 提供的，也显式声明成 EIKONAL.MCCLIM，别靠 CLIM.BASE 传递。
  :depends-on ("eikonal.clim.base"
               "eikonal.mcclim"
               "eikonal.base"
               "eikonal.cluffer"
               "eikonal.text.editing")
  :serial t
  :components ((:file "packages")
               (:file "rich-text")))
