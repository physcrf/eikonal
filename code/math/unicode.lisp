;;;; unicode.lisp -- symbols Computer Modern has no glyph for.
;;;;
;;;; TeXmacs spells blackboard bold <bbb-R>, and its own fonts have the glyph;
;;;; Computer Modern does not, so the typesetting engine cannot typeset it and
;;;; the symbol would come out as its own name ("bbb-R") on the screen.
;;;;
;;;; The display stack's text font has the character -- CLIM's fontconfig
;;;; extension maps (:serif :roman) to DejaVuSerif.ttf -- so SYMBOLS-UNICODE.LISP
;;;; (generated) lists every TeXmacs symbol name whose codepoint that font can
;;;; actually draw, and INSTALL-UNICODE-GLYPHS gives the engine's cmr font an
;;;; entry for it.  The metrics are borrowed, not invented from nothing: a
;;;; letter variant (bbb-R) is exactly as wide as the plain letter, and anything
;;;; else gets a neutral half-em.  TeX has no metric for these glyphs either
;;;; (they are not in CM), so an approximation is all there is; what matters is
;;;; that the character is drawn and that the line is laid out sensibly.
;;;;
;;;; Names the font cannot draw (Fraktur and script letters, whose codepoints
;;;; live in a part of the Mathematical Alphanumeric block DejaVu Serif does not
;;;; have) are deliberately left out: drawing them would only produce .notdef
;;;; boxes, which are worse than the plain name.

(cl:in-package #:eikonal.math)

(defconstant +unicode-fallback-width+ (floor 655360 2)
  "Half an em in scaled points: the width of a symbol whose cmr equivalent we
cannot even name a letter for.")

(defconstant +unicode-fallback-height+ 455111
  "The cap height of cmr10, for the same case.")

;;; ---------------------------------------------------------------------------
;;; The second font
;;; ---------------------------------------------------------------------------
;;; DejaVu Serif -- what CLIM maps (:serif :roman) to -- has the letterlike
;;; symbols and the double-struck letters, but not the bulk of the Mathematical
;;; Alphanumeric block: no Fraktur (U+1D504...), no script (U+1D49C...), no bold
;;; math letters (U+1D400...), and no AMS symbols such as \Bumpeq (U+224E).
;;;
;;; FreeSerif has them, and CLIM offers it as the :FREE-SERIF family when the
;;; font is installed (extensions/fonts/fontconfig.lisp builds that entry with
;;; fc-match).  The generated table asks for :free-serif on the glyphs only that
;;; font has -- 483 of TeXmacs' 1400 math symbols, on top of the 344 Computer
;;; Modern and DejaVu Serif cover.
;;;
;;; This file only *asks* CLIM whether the family is there: on a machine
;;; without FreeSerif it is not, and those symbols keep the plain-name fallback,
;;; because drawing a .notdef box would be worse.

(defconstant +fallback-family+ :free-serif)

(defun fallback-font-available-p ()
  "Whether CLIM's truetype layer has a :FREE-SERIF family.  CLIM builds it
from FreeSerif when the font is installed; all this does is look.  FreeSerif
is an OpenType/CFF face on most systems, so the entry lives in
*FREETYPE-FAMILIES/FACES* (the FreeType table) rather than in the zpb-ttf
*FAMILIES/FACES*, and both tables are checked."
  (let ((package (find-package "EIKONAL.CLIM.TRUETYPE")))
    (when package
      (flet ((has-family (name)
               (let ((symbol (find-symbol name package)))
                 (and symbol (boundp symbol)
                      (assoc (list +fallback-family+ :roman)
                             (symbol-value symbol) :test #'equal)
                      t))))
        (or (has-family "*FAMILIES/FACES*")
            (has-family "*FREETYPE-FAMILIES/FACES*"))))))

(defparameter *fallback-font-available-p* (fallback-font-available-p)
  "Whether :FREE-SERIF is offered, so that the generated table's :free-serif
entries may be used.")
(defvar *symbols-unicode-by-name*
  (let ((table (make-hash-table :test #'equal)))
    (dolist (entry *symbols-unicode*) (setf (gethash (first entry) table) entry))
    table)
  "Exact-name index of *SYMBOLS-UNICODE* (MI1 M4).")

(defvar *symbols-unicode-by-folded-name*
  (let ((table (make-hash-table :test #'equal)))
    (dolist (entry *symbols-unicode*)
      (let ((key (string-downcase (first entry))))
        (unless (gethash key table) (setf (gethash key table) entry))))
    table)
  "Case-insensitive index of *SYMBOLS-UNICODE*; the first table entry wins,
exactly like the ASSOC :TEST STRING-EQUAL it replaces.")

(defun unicode-fallback (name)
  "The (values unicode source-letter font) TEXMACS-UNICODE has for NAME, else
NIL.  FONT is the text family to draw the glyph with: NIL for the default
serif, :FREE-SERIF for the ones only the second font has (NIL when that family
is not available, which turns the symbol back into its name)."
  (let ((entry (or (gethash name *symbols-unicode-by-name*)
                   (gethash (string-downcase name)
                            *symbols-unicode-by-folded-name*))))
    (when entry
      (destructuring-bind (name unicode source font) entry
        (declare (ignore name))
        (values unicode source font)))))

(defun install-unicode-glyphs (&optional (fonts (cm-fonts)))
  "Give the cmr font of FONTS an entry for every drawable Unicode fallback, so
that FETCH finds it and the engine typesets the character.  Existing codes are
never replaced.  Returns FONTS."
  (let ((cmr (and fonts (< 0 (length fonts)) (aref fonts 0))))
    (when cmr
      (loop for (name unicode source font) in *symbols-unicode*
            unless (eikonal.math.typesetting::math-font-char-exists-p cmr unicode)
              do (setf (gethash unicode (eikonal.math.typesetting::math-font-chars cmr))
                       (if source
                           (let ((code (char-code source)))
                             (list (eikonal.math.typesetting:math-font-char-width cmr code)
                                   (eikonal.math.typesetting:math-font-char-height cmr code)
                                   (eikonal.math.typesetting:math-font-char-depth cmr code)
                                   (eikonal.math.typesetting:math-font-char-italic cmr code)))
                           (list +unicode-fallback-width+
                                 +unicode-fallback-height+ 0 0))))))
  fonts)
