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
;;;; eikonal/dev/tools/generate-cm-metrics.py) has every glyph, and
;;;; INSTALL-CM-METRICS adds only the codes the engine does not already have:
;;;; wherever the engine has data, its numbers still win.  Every formula this
;;;; extension builds uses (CM-FONTS), one shared patched font vector.
;;;;
;;;; The fonts are shared: a formula's box and the glyphs the draw path emits
;;;; must come from the same vector.  :CHAR nodes carry no width/height/depth in
;;;; the box, so DRAW-TEX-BOX resolves them through FORMULA-BOX-WIDTH/-HEIGHT/
;;;; -DEPTH, which ask the same font vector; any draw path for a patched formula
;;;; therefore has to use (CM-FONTS), not (MAKE-DEFAULT-FONTS).

(cl:in-package #:eikonal.math)

(defun install-cm-metrics (&optional (fonts (tex:make-default-fonts)))
  "Add what the TFMs have and FONTS does not, in place.  Returns FONTS.

Three tables, because a character's TFM entry is three things: its metrics, the
next larger design of the same glyph (NEXTLARGER), and, for the extensible
ones, the pieces it is assembled from.  The engine's own tables stop after the
parentheses -- cmex 0 -> 16 -> 18 -- so a \\left[ around a two-row matrix had no
18pt bracket to grow into and stayed at 12pt, and \\left| could not be built
out of bar pieces at all; the real chains are the ones the TFMs declare.

Where the engine already has data the engine's numbers still win and the links
are merged over its own, which for the parentheses and the big operators are the
same numbers anyway (cmex 0 -> 16 -> 18 is what cmex10.tfm says)."
  (loop for (slot . entries) in *cm-metrics*
        for font = (and (< slot (length fonts)) (aref fonts slot))
        when font
          do (loop for (code width height depth italic) in entries
                   unless (eikonal.math.typesetting::math-font-char-exists-p font code)
                     do (setf (gethash code (eikonal.math.typesetting::math-font-chars font))
                              (list width height depth italic))))
  (loop for (slot . links) in *cm-larger-variants*
        for font = (and (< slot (length fonts)) (aref fonts slot))
        when font
          do (loop for (code . larger) in links
                   do (eikonal.math.typesetting::math-font-set-larger-variant
                       font code larger)))
  (loop for (slot code top mid bottom repeat) in *cm-extensible*
        for font = (and (< slot (length fonts)) (aref fonts slot))
        when font
          do (eikonal.math.typesetting::math-font-set-extensible-parts
              font code top mid bottom repeat))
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
