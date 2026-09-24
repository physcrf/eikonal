;;; 公式作为缓冲区里的行内对象：布局通过 INLINE-OBJECT-METRICS / DRAW-INLINE-OBJECT
;;; 询问尺寸与画法，两者都由排版引擎 eikonal.typesetting 产出的 TeX box 回答。
(cl:in-package #:eikonal.math)

;;; A formula as an inline object.
;;;
;;; The buffer holds one item - this object - where the formula is.  The layout
;;; asks it how much room it needs (INLINE-OBJECT-METRICS) and how to draw
;;; itself (DRAW-INLINE-OBJECT), exactly like an image.
;;;
;;; Both answers come from eikonal.typesetting: TYPESET-MATH-TREE turns a math tree into
;;; a TeX box whose width/height/depth are exact (the library's snapshot tests
;;; compare them against real TeX), and DRAW-TEX-BOX walks that box with CLIM
;;; instead of emitting SVG - hlist children left to right, vlist children
;;; stacked, rules as filled rectangles, characters as text.
;;;
;;; Coordinates: TeX measures in scaled points (1pt = 65536sp) with y up; CLIM
;;; measures in pixels with y down.  SCALE is pixels per scaled point, so a
;;; formula typeset at 10pt is (round (* 10 65536 scale)) pixels tall.  When a
;;; caller does not give one, the formula follows the stream it is drawn on (see
;;; FORMULA-SCALE-FOR-STREAM), so it comes out as large as the text around it; a
;;; caller that wants a fixed size passes SCALE and keeps it.

(defclass formula ()
  ((%box :initarg :box :reader formula-box
         :documentation "The TeX box TYPESET-MATH-TREE produced.")
   (%scale :initarg :scale :initform nil :reader formula-scale
           :documentation "Pixels per scaled point, or NIL to follow the text
size of the stream the formula is drawn on (see FORMULA-EFFECTIVE-SCALE).")
   (%ink :initarg :ink :initform nil :reader formula-ink
         :documentation "The ink to draw in, or NIL for the stream's own.  A
TeXmacs formula can be wrapped in <with|color|red|...>, and that is the one
setting a display can honour.")
   (%source :initarg :source :initform nil :reader formula-expression
            :documentation "What the formula was made from: a math tree, or
the TeXmacs markup string TEXMACS.LISP read it from, so that the formula can be
re-typeset later.")))

(defparameter +default-formula-scale+ 1/32768
  "Pixels per scaled point when neither the formula nor a stream says.  A
formula typeset at 10pt is then 20 pixels tall.  Formulas normally follow the
text size of the stream they are drawn on (FORMULA-SCALE-FOR-STREAM); this is
only the fallback for callers that have no stream, such as PRINT-OBJECT.")

(defmethod print-object ((object formula) stream)
  (print-unreadable-object (object stream :type t)
    (multiple-value-bind (width ascent descent)
        (formula-size object)
      (format stream "~,1fx~,1f (+~,1f -~,1f)"
              width (+ ascent descent) ascent descent))))

(defun make-formula-from-box (box &key scale source ink)
  "A formula that draws BOX (a TeX box from the typesetting engine) at SCALE
pixels per scaled point, in INK when one is given.  Without SCALE the formula
follows the text size of the stream it is drawn on."
  (make-instance 'formula :box box :scale scale :source source :ink ink))

(defun formula-scale-for-stream (stream)
  "The scale that draws a formula at the size of STREAM's own text.

The engine's design size is 10pt = 655360 scaled points and DRAW-CHAR asks CLIM
for a font of SCALE * <that> units, so a stream whose text style has size S
wants SCALE = S/655360: the formula then comes out exactly as large as the text
around it.  Streams that do not answer for their text style get the default."
  (let ((size (ignore-errors
                (eikonal.clim:text-style-size (eikonal.clim:medium-text-style stream)))))
    (if (numberp size) (/ size 655360) +default-formula-scale+)))

(defun formula-effective-scale (formula &optional stream)
  "The scale to measure and draw FORMULA with: the one its caller gave it when
there is one, otherwise STREAM's text size, otherwise +DEFAULT-FORMULA-SCALE+."
  (or (formula-scale formula)
      (and stream (formula-scale-for-stream stream))
      +default-formula-scale+))

(defun make-formula (math-tree &key scale
                                    (environment nil))
  "A formula for MATH-TREE (see the TYPESETTING constructors such as
TREE-CHAR / MAKE-SUPERSCRIPT-TREE / MAKE-FRACTION-TREE), drawn at SCALE pixels
per scaled point - or, without SCALE, at the text size of the stream it is drawn
on."
  (make-formula-from-box (tex:typeset-math-tree
                          math-tree
                          (or environment (tex:make-env :fonts (cm-fonts))))
                         :scale scale
                         :source math-tree))

(defun formula-size (formula &optional stream)
  "The formula's box as (values width ascent descent) in pixels.  Pass STREAM
when the formula follows the stream's text size, so that the numbers are the
ones the layout will use."
  (let* ((box (formula-box formula))
         (scale (formula-effective-scale formula stream)))
    (values (* scale (tex:n-width box))
            (* scale (tex:n-height box))
            (* scale (tex:n-depth box)))))

;;; The inline object protocol.

(defmethod clim-base:inline-object-p ((object formula)) t)

(defmethod clim-base:inline-object-metrics ((object formula) stream)
  (formula-size object stream))

;;; ---------------------------------------------------------------------------
;;; Presenting a formula
;;; ---------------------------------------------------------------------------
;;; A formula is a Lisp object that sits in the buffer like a character, and it
;;; reaches the screen as a CLIM presentation: the view presents it (see
;;; PRESENT-INLINE-OBJECT in the framework), a command can point at it, and
;;; PRESENT can put one into any CLIM stream -- at the cursor, which is where
;;; PRESENT draws.

;; EVAL-WHEN so that the type is registered while this file is
;; *compiled*: a presentation method specialises on it, and the
;; compiler otherwise warns that it cannot find the type.
(eval-when (:compile-toplevel :load-toplevel :execute)
  (eikonal.clim:define-presentation-type math-formula ()
  :inherit-from t))

(defmethod clim-base:inline-object-presentation-type ((object formula))
  'math-formula)

;;; PRESENT is CLIM's presentation method (defined with DEFINE-PRESENTATION-
;;; METHOD, not DEFMETHOD): (eikonal.clim:present formula 'math-formula :stream s)
;;; draws it at the stream's cursor and steps over it, the way PRESENT works for
;;; any object.
(eikonal.clim:define-presentation-method eikonal.clim:present
    ((object formula) (type math-formula) stream view &key)
  (declare (ignore view))
  (multiple-value-bind (width ascent descent)
      (clim-base:inline-object-metrics object stream)
    (declare (ignore descent))
    (multiple-value-bind (x y) (eikonal.clim:stream-cursor-position stream)
      (clim-base:draw-inline-object object stream x (+ y ascent) ascent)
      (eikonal.clim:stream-increment-cursor-position stream width 0))))

(defmethod clim-base:draw-inline-object ((object formula) stream x y ascent)
  "Draw the formula with its left edge at X and its baseline at Y.  ASCENT is
the ascent we reported, so the box's top edge is at (- Y ASCENT); we only use it
to check ourselves in debug builds."
  (declare (ignore ascent))
  (let ((ink (formula-ink object))
        (scale (formula-effective-scale object stream)))
    (if ink
        (eikonal.clim:with-drawing-options (stream :ink ink)
          (draw-tex-box stream (formula-box object) x y scale))
        (draw-tex-box stream (formula-box object) x y scale))))

;;; Walking the box.

;;; Drawing a character needs a Unicode codepoint, but a TeX box only carries
;;; the font and the font's slot.  The symbol table (SYMBOLS.LISP) knows
;;; the codepoint of every TeXmacs symbol, so the table below turns the pairs
;;; the formulas actually use back into characters; for everything else the
;;; typesetting library's own CM preview mapping is the fallback.  Slots that
;;; TeX does not put in a font (the big integral signs of cmex, say) are listed
;;; by hand.

(defparameter *ink-boxes*
  (let ((table (make-hash-table)))
    (loop for (code top bottom) in *glyph-ink-box*
          do (setf (gethash code table) (list top bottom)))
    table)
  "Unicode codepoint -> (top bottom) of the glyph's ink, in 1/1000 em, for the
designs that are drawn scaled to fill a TeX box (see SYMBOLS-UNICODE.LISP,
where the numbers come from the display fonts' glyf tables).")

(defparameter *glyph-family* (make-hash-table :test #'equal)
  "(\"cmr\" . slot) -> the text family to draw a fallback glyph with, when the
default serif does not have it (see UNICODE.LISP).")

(defparameter *glyph-unicode*
  (let ((table (make-hash-table :test #'equal)))
    ;; cmr and cmmi carry ASCII where ASCII says it is; the cmmi letters are
    ;; the slanted math variables, which DRAW-CHAR asks CLIM to slant.
    (loop for code from 32 below 127
          do (setf (gethash (cons "cmr" code) table) code)
             (setf (gethash (cons "cmmi" code) table) code))
    (loop for (name unicode class family code) in *symbols*
          for font = (aref #("cmr" "cmmi" "cmsy" "cmex") family)
          do (setf (gethash (cons font code) table) unicode))
    ;; Symbols CM has no glyph for are drawn as their Unicode character out of
    ;; the text font (code = codepoint, see UNICODE.LISP).
    (loop for (name unicode source) in *symbols-unicode*
          do (setf (gethash (cons "cmr" unicode) table) unicode)
             ;; and some of them need the second font: the families are
             ;; remembered per glyph.
             (when (and (fourth (assoc name *symbols-unicode* :test #'string=))
                        *fallback-font-available-p*)
               (setf (gethash (cons "cmr" unicode) *glyph-family*)
                     +fallback-family+)))
    ;; The big operators of cmex: LaTeX's \sum, \prod, \int, \oint and the
    ;; n-ary ones.  Most come from the symbol table above (TeXmacs spells them
    ;; <big-sum>, <big-cap>, ...); the two integrals have no TeXmacs symbol
    ;; name, so they are listed here.
    (setf (gethash (cons "cmex" 82) table) #x222B)   ; \int
    (setf (gethash (cons "cmex" 72) table) #x222E)   ; \oint
    table)
  "(\"family\" . slot) -> Unicode codepoint, for the glyphs formulas draw.")

(defun glyph-unicode (font code)
  "The Unicode codepoint to draw for CODE of FONT."
  (or (gethash (cons (tex:math-font-name font) code) *glyph-unicode*)
      (eikonal.typesetting::cm-glyph-code font code)
      code))

(defun cmmi-letter-p (font character)
  "True when FONT is the math italic font and CHARACTER is a letter: TeX's
math variables are slanted, its digits and punctuation are not."
  (and (equal (tex:math-font-name font) "cmmi")
       (alpha-char-p character)))

(defun rule-width (rule box)
  (if (tex:is-running (tex:n-width rule)) (tex:n-width box) (tex:n-width rule)))

(defun rule-height (rule box)
  (if (tex:is-running (tex:n-height rule)) (tex:n-height box) (tex:n-height rule)))

(defun rule-depth (rule box)
  (if (tex:is-running (tex:n-depth rule)) (tex:n-depth box) (tex:n-depth rule)))

(defun draw-rule (stream x baseline width height depth)
  "A rule sits on the baseline: HEIGHT above it, DEPTH below it.  The ink is
the stream's, so that a formula drawn in a colour draws its rules in it too."
  (eikonal.clim:draw-rectangle* stream
                        x (- baseline height)
                        (+ x width) (+ baseline depth)
                        :filled t))

(defparameter *draw-trace* nil
  "When true, DRAW-CHAR prints the size and the baseline it picks for a glyph
that is drawn scaled.  Bound from the REPL when a glyph does not look right.")

(defun draw-char (stream x baseline font code scale)
  "One glyph, positioned by TeX's metrics: the x comes from the caller (the
widths of the characters before it) and the size from the font's current size,
which is how script and scriptscript styles come out smaller.

The character drawn is the Unicode one the font's code maps to (GLYPH-UNICODE);
the width used for layout stays TeX's, so the layout is exact even where our
glyph does not match Computer Modern.

The size comes from the character's own metric box: a cmex delimiter variant
(cmex 16 is 18pt tall while the font's design size is 10pt) and a display-size
big operator carry their size in their metrics, and the text font we draw with
has one design.  A glyph drawn that way is *mapped onto its TeX box*: its ink
box, measured from the display font at generation time (*INK-BOXES*, see
SYMBOLS-UNICODE.LISP), is scaled to fill the box and its top is put at the box's
top.  TeX's own shift_amount has already placed the box, so this is what makes a
radical's hook meet its overbar and a \left( end where the matrix does -- an
em-based guess put the radical's hook above the bar, because a radical's ink
sits at the top of its box while a DejaVu paren's sits near the middle."
  (let* ((design (tex:math-font-size font))
         (height (tex:char-height-of font code))
         (depth (tex:char-depth-of font code))
         (extent (max design (+ height depth)))
         (character (code-char (glyph-unicode font code))))
    (when character
      (let* ((family (or (gethash (cons (tex:math-font-name font) code)
                                  *glyph-family*)
                         :serif))
             (slope (if (cmmi-letter-p font character) :italic :roman))
             ;; Not only the glyphs we *scale*: a radical's TeX box hangs
             ;; below the reference point (a cmex or cmsy radical has height
             ;; 0.4pt and depth 9.6pt) while a text font's radical is drawn
             ;; around the baseline, so the box has to be filled in either
             ;; case.  Ordinary letters have no entry here and keep the plain
             ;; baseline placement.
             (ink (gethash (char-code character) *ink-boxes*))
             (size (if ink
                       ;; the ink fills the box: (top - bottom) is in 1/1000 em
                       (max 1 (round (* scale (+ height depth) 1000
                                        (/ 1 (- (first ink) (second ink))))))
                       (max 1 (round (* scale extent)))))
             (style (eikonal.clim:make-text-style family slope size)))
        (let ((y (if ink
                     ;; box top, then down by the ink's own top
                     (+ (- baseline (* scale height))
                        (floor (* (first ink) size) 1000))
                     baseline)))
          (when *draw-trace*
            (format t "~&@@@DRAW font=~a code=~a char=~s size=~a y=~a ink=~s ~
scale=~s h=~a d=~a extent=~a design=~a style=~a~%"
                    (tex:math-font-name font) code character size y ink scale
                    height depth extent design style))
          (eikonal.clim:with-drawing-options (stream :text-style style)
            (eikonal.clim:draw-text* stream (string character) x y)))))))

(defun draw-hlist (stream box x baseline scale)
  (let ((offset 0))
    (loop for node = (tex:n-list box) then (tex:n-link node)
          while node
          do (case (tex:n-type node)
               (:char
                (let ((font (tex:n-font node))
                      (code (tex:n-character node)))
                  (draw-char stream (+ x (* offset scale)) baseline font code scale)
                  (incf offset (tex:char-width-of font code))))
               (:glue
                (incf offset (tex:glue-width-in-box (tex:n-glue node) box)))
               (:kern
                (incf offset (tex:n-width node)))
               (:rule
                (let ((width (rule-width node box))
                      (height (rule-height node box))
                      (depth (rule-depth node box)))
                  (draw-rule stream (+ x (* offset scale)) baseline
                             (* width scale) (* height scale) (* depth scale))
                  (incf offset width)))
               ((:hlist :vlist)
                ;; A sub-box is shifted down by its shift (TeX's y is up, CLIM's
                ;; is down, so the sign is the other way round from the SVG
                ;; renderer, which works in TeX coordinates).
                (draw-tex-box stream node
                              (+ x (* offset scale))
                              (+ baseline (* (tex:n-shift node) scale))
                              scale)
                (incf offset (tex:n-width node)))))))

(defun draw-vlist (stream box x baseline scale)
  "The vlist's reference point is the last child's baseline, so we start at the
top edge, which is HEIGHT above it, and walk down."
  (let ((cursor (- baseline (* (tex:n-height box) scale))))
    (loop for node = (tex:n-list box) then (tex:n-link node)
          while node
          do (case (tex:n-type node)
               (:kern
                (incf cursor (* (tex:n-width node) scale)))
               (:glue
                (incf cursor (* (tex:glue-width-in-box (tex:n-glue node) box)
                                scale)))
               (:rule
                (let ((width (rule-width node box))
                      (height (rule-height node box))
                      (depth (rule-depth node box)))
                  (eikonal.clim:draw-rectangle* stream
                                        (+ x (* (tex:n-shift node) scale)) cursor
                                        (+ x (* (tex:n-shift node) scale)
                                           (* width scale))
                                        (+ cursor (* (+ height depth) scale))
                                        :filled t)
                  (incf cursor (* (+ height depth) scale))))
               ((:hlist :vlist)
                (draw-tex-box stream node
                              (+ x (* (tex:n-shift node) scale))
                              (+ cursor (* (tex:n-height node) scale))
                              scale)
                (incf cursor (* (+ (tex:n-height node) (tex:n-depth node))
                                scale)))))))

(defun draw-tex-box (stream box x baseline scale)
  "Draw BOX with its reference point at (X, BASELINE), in pixels."
  (case (tex:n-type box)
    (:hlist (draw-hlist stream box x baseline scale))
    (:vlist (draw-vlist stream box x baseline scale))
    (t nil)))
