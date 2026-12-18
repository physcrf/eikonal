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

(defun calligraphic-cmsy-slot (name)
  "The cmsy10 slot of the \\mathcal capital NAME (cal-A .. cal-Z), else NIL.

TeX sets \\mathcal{A} with cmsy10's calligraphic 'A', so its width, height and
depth are that slot's metrics.  Borrowing the plain cmr letter instead gives a
different box (cal-I was 0.361em where cmsy's I is 0.545em), and the glyph
itself is drawn from the cmsy10 outline anyway (see SCRIPT-CAPITAL-GLYPH-NAME
in EIKONAL.MATH.TYPESETTING)."
  (and (= (length name) 5)
       (string= name "cal-" :end1 4 :end2 4)
       (let ((letter (char name 4)))
         (and (upper-case-p letter)
              (+ 65 (- (char-code letter) (char-code #\A)))))))

(declaim (special *cmmib-metrics* *cmbx-metrics*))

(defun %bold-name-parts (name)
  "A b-* Unicode fallback name -> (values base style), or NIL.
STYLE is :bold for b-*, :upright for b-up-*."
  (cond
    ((and (>= (length name) 5) (string= "b-up-" name :end2 5))
     (values (subseq name 5) :upright))
    ((and (>= (length name) 2) (string= "b-" name :end2 2))
     (values (subseq name 2) :bold))
    (t (values nil nil))))

(defun %bold-fallback-target (name)
  "The metric font and code for a b-* Unicode fallback, or NIL.
\\(\\bm\\) uses the bold math italic face for letters and lowercase Greek and
the bold upright face for uppercase Greek, just as LaTeX's bm package does."
  (multiple-value-bind (base style) (%bold-name-parts name)
    (when base
      (let* ((base-entry (assoc base *symbols* :test #'string=))
             (family (and base-entry (fourth base-entry)))
             (code (and base-entry (fifth base-entry)))
             (single-letter (and (= (length base) 1) (alpha-char-p (char base 0))))
             (single-digit (and (= (length base) 1) (digit-char-p (char base 0)))))
        (when (or base-entry single-letter single-digit)
          (cond
            ((eq style :upright)
             (cond
               ((and base-entry (eq family 0)) (values :cmbx code))
               ((and single-letter (not (and base-entry (eq family 1))))
                (values :cmbx (char-code (char base 0))))
               ((and single-digit) (values :cmbx (char-code (char base 0))))))
            ((eq style :bold)
             (cond
               ((and base-entry (eq family 1)) (values :cmmib code))
               ((and base-entry (eq family 0)) (values :cmbx code))
               ((and single-letter) (values :cmmib (char-code (char base 0))))
               ((and single-digit) (values :cmbx (char-code (char base 0))))))))))))

(defparameter *bold-unicode-targets*
  (let ((table (make-hash-table)))
    (loop for (name unicode) in *symbols-unicode*
          do (multiple-value-bind (metric-font code)
                 (%bold-fallback-target name)
               (when metric-font
                 (setf (gethash unicode table)
                       (cons metric-font code)))))
    table)
  "Unicode b-* fallback -> (METRIC-FONT . CODE), for the CM bold outlines.

The same target that supplies the CMMIB/CMBX box metrics is what the renderer
now uses to pick the CMMIB/CMBX outline at that code; a b-* name with no
target keeps the Latin Modern Math text fallback."
)

(defun bold-fallback-metrics (name size-code)
  "Width/height/depth/italic for a b-* Unicode fallback, or NIL.
These are the real CMMIB/CMBX TFM dimensions.  The glyphs themselves use the
CMMIB/CMBX outlines when BOLD-UNICODE-TARGETS has a target; otherwise they
stay on the Latin Modern Math Unicode fallback."
  (multiple-value-bind (font code) (%bold-fallback-target name)
    (when font
      (let* ((table (ecase font
                      (:cmmib *cmmib-metrics*)
                      (:cmbx *cmbx-metrics*)))
             (entries (cdr (assoc size-code table))))
        (cdr (assoc code entries))))))

(defun ams-unicode-metrics (unicode size-code)
  "The MSAM/MSBM (WIDTH HEIGHT DEPTH ITALIC) for UNICODE at SIZE-CODE, or NIL.

The AMS targets are keyed by Unicode because the generated TeXmacs fallback
table already maps the symbol names to those codepoints.  The target's own
font and TFM code select the real AMS dimensions; the renderer draws the
matching outline after looking up the same target in CM-GLYPH-NAME."
  (let* ((target (gethash unicode *ams-unicode-targets*))
         (font (first target))
         (code (second target))
         (entries (and target (gethash (cons font size-code) *ams-metrics*))))
    (cdr (and entries (assoc code entries)))))

(defun install-unicode-glyphs (&optional (fonts (cm-fonts)))
  "Give the cmr fonts of FONTS an entry for every drawable Unicode fallback, so
that FETCH finds it and the engine typesets the character.  Existing codes are
never replaced.  Returns FONTS.

Every design size is covered: the cmr fonts sit in slots 0/4/8 (text, script,
scriptscript) with their cmsy at 2/6/10.  Installing only the text design left
the script sizes without those codes, so a Unicode fallback glyph inside a
subscript or superscript (the C of \\mathcal{T}_{\\mathcal{C}}, the contour of
\\oint_{\\mathcal{C}}) found no metric, FETCH failed, the noad built no box at
all and the subscript vanished from the formula."
  (loop for size-code from 0 to 2
        for cmr-slot = (* 4 size-code)
        for cmsy-slot = (+ 2 (* 4 size-code))
        for cmr = (and (< cmr-slot (length fonts)) (aref fonts cmr-slot))
        for cmsy = (and (< cmsy-slot (length fonts)) (aref fonts cmsy-slot))
        when cmr
          do (let ((scale (let ((design (eikonal.math.typesetting::math-font-design-size cmr)))
                            (if (plusp design) (/ (float design 1.0d0) 655360.0d0) 1.0d0))))
               (loop for (name unicode source font) in *symbols-unicode*
                     unless (eikonal.math.typesetting::math-font-char-exists-p cmr unicode)
                       do (let* ((slot (and cmsy (calligraphic-cmsy-slot name)))
                                 (metric-font (if (and slot
                                                       (eikonal.math.typesetting::math-font-char-exists-p cmsy slot))
                                                  cmsy cmr))
                                 (code (cond ((eq metric-font cmsy) slot)
                                             (source (char-code source))))
                                 (bold (bold-fallback-metrics name size-code))
                                 (ams (ams-unicode-metrics unicode size-code)))
                            (setf (gethash unicode (eikonal.math.typesetting::math-font-chars cmr))
                                  (cond
                                    (bold
                                     (list (first bold) (second bold)
                                           (third bold) (fourth bold)))
                                    (ams
                                     (list (first ams) (second ams)
                                           (third ams) (fourth ams)))
                                    ((and code
                                          (eikonal.math.typesetting::math-font-char-exists-p metric-font code))
                                     (list (eikonal.math.typesetting:math-font-char-width metric-font code)
                                           (eikonal.math.typesetting:math-font-char-height metric-font code)
                                           (eikonal.math.typesetting:math-font-char-depth metric-font code)
                                           (eikonal.math.typesetting:math-font-char-italic metric-font code)))
                                    (t
                                     (list (round (* +unicode-fallback-width+ scale))
                                           (round (* +unicode-fallback-height+ scale))
                                           0 0))))))
               ;; AMS glyphs that are not named in TeXmacs' fallback table
               ;; still need a cmr entry (for example a raw U+211D in a formula).
               (maphash (lambda (unicode target)
                          (declare (ignore target))
                          (destructuring-bind (width height depth italic)
                              (or (ams-unicode-metrics unicode size-code)
                                  (list nil nil nil nil))
                            (when width
                              (setf (gethash unicode
                                             (eikonal.math.typesetting::math-font-chars cmr))
                                    (list width height depth italic)))))
                        *ams-unicode-targets*)))
  fonts)
