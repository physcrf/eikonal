;;;; Extensions
;;;;
;;;; The core editor (EIKONAL.CLIM) is language-neutral: it ships the
;;;; fundamental view and the generic editing command tables, and it depends on
;;;; no syntax analyzer.  Everything language-specific is an extension that
;;;; enters here.
;;;;
;;;; Adding an extension means:
;;;;
;;;;   1. write it as its own ASDF system, somewhere under CODE/, that brings
;;;;      its own view or object classes along;
;;;;   2. list the system in the :DEPENDS-ON below - if you want it loaded by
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
;;;;   (asdf:load-system "eikonal.clim")        ; the core editor
;;;;   (asdf:load-system "eikonal.extensions")  ; plus what I asked for
;;;;   (eikonal.clim.base:climacs)

(defsystem "eikonal.extensions"
  ;; The default list is deliberately EMPTY right now: the Common Lisp language
  ;; support that used to be here (analyzer, CL view, indentation) was removed
  ;; from the tree, and what remains under CODE/EXTENSIONS - MATH and RICH-TEXT
  ;; - is "only if you want it" display support that stays out of the way
  ;; ((asdf:load-system "eikonal.math") loads it explicitly).  Add a language
  ;; system back here when there is one again.
  :depends-on ())
