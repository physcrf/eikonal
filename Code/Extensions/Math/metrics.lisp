;;;; metrics.lisp -- fill in the Computer Modern metrics the engine lacks.
;;;;
;;;; The typesetting engine carries real CM metrics, but only for the glyphs its
;;;; own tests use: its cmsy10 table stops at codes 0-18, 49, 112 and 126, so
;;;; most of the symbols a formula needs -- <= is cmsy 20, in is cmsy 50, -> is
;;;; cmsy 33 -- have no metrics at all, and the engine typesets *nothing* for
;;;; them (fetch fails, the noad contributes no box).  The same is true of the
;;;; cmr accent slots (the macron of \bar is cmr 22, absent from the engine's
;;;; table) and of a few cmmi letters.
;;;;
;;;; CM-METRICS.LISP (generated from the real TFMs by
;;;; Second-Climacs/dev/tools/generate-cm-metrics.py) has every glyph, and
;;;; INSTALL-CM-METRICS adds only the codes the engine does not already have:
;;;; wherever the engine has data, its numbers still win.  Every formula this
;;;; extension builds uses (CM-FONTS), one shared patched font vector.
;;;;
;;;; The fonts are shared, so the draw side has to be happy with a formula whose
;;;; box was measured with the same vector -- which is the case here, because
;;;; DRAW-TEX-BOX reads the sizes out of the box, not out of the font.

(cl:in-package #:second-climacs-math)

(defun install-cm-metrics (&optional (fonts (tex:make-default-fonts)))
  "Add the TFM metrics FONTS is missing, in place.  Returns FONTS."
  (loop for (slot . entries) in *cm-metrics*
        for font = (and (< slot (length fonts)) (aref fonts slot))
        when font
          do (loop for (code width height depth italic) in entries
                   unless (eikonal.typesetting::math-font-char-exists-p font code)
                     do (setf (gethash code (eikonal.typesetting::math-font-chars font))
                              (list width height depth italic))))
  fonts)

(defparameter *cm-fonts* nil
  "The shared font vector with the real CM metrics filled in, or NIL before the
first call to CM-FONTS.")

(defun cm-fonts ()
  "The font vector every formula is typeset with.  Built once and shared: the
fonts are read-only after the two installers have run, and re-reading the TFM
tables per formula would be wasteful."
  (or *cm-fonts*
      (setf *cm-fonts* (install-unicode-glyphs (install-cm-metrics)))))
