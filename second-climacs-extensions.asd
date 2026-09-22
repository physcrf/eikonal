;;;; Extensions
;;;;
;;;; The core editor (SECOND-CLIMACS-CLIM) is language-neutral: it ships the
;;;; fundamental view and the generic editing command tables, and it depends on
;;;; no syntax analyzer.  Everything language-specific is an extension that
;;;; enters here.
;;;;
;;;; Adding an extension means:
;;;;
;;;;   1. write it as its own ASDF system, somewhere under CODE/;
;;;;   2. make it register itself when it is loaded, typically by mapping file
;;;;      extensions to a view class:
;;;;          (setf (base:view-class "lisp") 'my-view)
;;;;      (SECOND-CLIMACS-SYNTAX-COMMON-LISP does this for "lisp" and "asd"; its
;;;;      GUI side is SECOND-CLIMACS-CLIM-COMMON-LISP-VIEW.)
;;;;   3. list the system in the :DEPENDS-ON below - if you want it loaded by
;;;;      default.  A system that is not listed is still buildable on its own:
;;;;          (asdf:load-system "my-extension")
;;;;      which is how a display extension that only some users want - the
;;;;      formulas in CODE/EXTENSIONS/MATH, say - stays out of the way.
;;;;
;;;; Loading this system is therefore the single opt-in step that turns the
;;;; core editor into "the editor with the extensions I asked for".  The core
;;;; never loads it on its own, and the extensions themselves depend only on
;;;; the core base - not on the application system - so that a language
;;;; extension never drags the GUI in by itself.
;;;;
;;;;   (asdf:load-system "second-climacs-clim")        ; the core editor
;;;;   (asdf:load-system "second-climacs-extensions")  ; plus what I asked for
;;;;   (second-climacs-clim-base:climacs)

(defsystem "second-climacs-extensions"
  ;; What is listed here is what gets loaded by default.  Right now that is one
  ;; thing: Common Lisp support.  The math extension is deliberately not here -
  ;; it is an example of what the rich-text framework can carry, not something
  ;; the editor should pull in on its own (load it with
  ;; (asdf:load-system "second-climacs-math") when you want it).
  :depends-on ("second-climacs-clim-common-lisp-view"))
