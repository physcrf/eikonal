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

(defclass formula (api:math-formula-object)
  ((%box :initarg :box :accessor formula-box
         :documentation "The TeX box TYPESET-MATH-TREE produced.")
   (%scale :initarg :scale :initform nil :reader formula-scale
           :documentation "Pixels per scaled point, or NIL to follow the text
size of the stream the formula is drawn on (see FORMULA-EFFECTIVE-SCALE).")
   (%ink :initarg :ink :initform nil :reader formula-ink
         :documentation "The ink to draw in, or NIL for the stream's own.  A
TeXmacs formula can be wrapped in <with|color|red|...>, and that is the one
setting a display can honour.")
   (%source :initarg :source :initform nil :accessor formula-expression
            :documentation "What the formula was made from: a math tree, or
the TeXmacs markup string TEXMACS.LISP read it from, so that the formula can be
re-typeset later.")
   (%style :initarg :style :initform nil :accessor formula-style
           :documentation "TeX math style at creation (display/text/...); NIL
means the caller did not choose one.")
   (%editor-active :initarg :editor-active :initform nil
                   :accessor formula-editor-active-p
                   :documentation "True while the structural formula editor
owns this object.  P3 state; it does not change the typeset box.")
   (%editor-path :initarg :editor-path :initform nil
                 :accessor formula-editor-path
                 :documentation "Path to the focused subexpression: NIL is the
whole formula; (0) is its first argument; (0 1) is the second argument of that
first argument.")
   (%editor-typing :initform "" :accessor formula-editor-typing
                   :documentation "Characters typed at the focused atom since
it became focused; a word or number accumulates here, and a Backspace shortens
it.  The path guards it: moving the focus starts a new run.")
   (%editor-typing-path :initform nil :accessor formula-editor-typing-path
                        :documentation "The path %EDITOR-TYPING belongs to.")
   (%editor-undo :initform '() :accessor formula-editor-undo-stack
                 :documentation "Expressions before the structural editor's
in-place edits, newest first; C-_ inside the formula restores one.")
   (%editor-redo :initform '() :accessor formula-editor-redo-stack
                 :documentation "Expressions undone from the structural editor,
newest first; C-? re-applies one.")))

(defun formula-editor-ink ()
  "Focus frame for the structural formula editor, from the theme's `formula' face."
  (or (api:theme-face-ink :formula :foreground nil)
      (eikonal.clim:make-rgb-color 0.28 0.47 1.00)))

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

(defun formula-style-keyword (style)
  "Normalise STYLE to :DISPLAY or :INLINE (accepting the engine's integers too)."
  (cond ((member style '(:display :inline :text) :test #'eq)
         (if (eq style :display) :display :inline))
        ((eql style tex:display-style) :display)
        ((eql style tex:text-style) :inline)
        (t :display)))

(defun formula-style-tex (style)
  (if (eq (formula-style-keyword style) :display)
      tex:display-style
      tex:text-style))

(defun make-formula-from-box (box &key scale source ink style)
  "A formula that draws BOX (a TeX box from the typesetting engine) at SCALE
pixels per scaled point, in INK when one is given.  Without SCALE the formula
follows the text size of the stream it is drawn on.  STYLE records the math
style the box was typeset with (NIL means the caller did not choose one)."
  (make-instance 'formula :box box :scale scale :source source :ink ink
                          :style (formula-style-keyword style)))

(defun retypeset-formula (formula expression)
  "Re-run the math typesetter on EXPRESSION and install the new box.

Only a Lisp math tree (what MAKE-MATH-FORMULA takes) is supported; a formula read
from TeXmacs markup keeps its original source, which this function does not parse.
The object identity is preserved, so a buffer item keeps its place.
"
  (let ((box (math-formula-box expression
                               :style (formula-style-tex (formula-style formula)))))
    (setf (formula-box formula) box
          (formula-expression formula) expression)
    formula))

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
  (let ((environment (or environment (tex:make-env :fonts (cm-fonts)))))
    (make-formula-from-box (tex:typeset-math-tree math-tree environment)
                           :scale scale
                           :source math-tree
                           :style (formula-style-keyword
                                   (tex:env-math-style environment)))))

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

(defmethod api:inline-object-p ((object formula)) t)

(defmethod api:inline-object-metrics ((object formula) stream)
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

(defmethod api:inline-object-presentation-type ((object formula))
  'math-formula)

;;; PRESENT is CLIM's presentation method (defined with DEFINE-PRESENTATION-
;;; METHOD, not DEFMETHOD): (eikonal.clim:present formula 'math-formula :stream s)
;;; draws it at the stream's cursor and steps over it, the way PRESENT works for
;;; any object.
(eikonal.clim:define-presentation-method eikonal.clim:present
    ((object formula) (type math-formula) stream view &key)
  (declare (ignore view))
  (multiple-value-bind (width ascent descent)
      (api:inline-object-metrics object stream)
    (declare (ignore descent))
    (multiple-value-bind (x y) (eikonal.clim:stream-cursor-position stream)
      (api:draw-inline-object object stream x (+ y ascent) ascent)
      (eikonal.clim:stream-increment-cursor-position stream width 0))))

(defun formula-caret-position (formula path)
  "Approximate cell position for PATH, as (values x-fraction y-fraction).

This is the fallback for a form whose source box is not tagged (a TeXmacs markup
string, or a structure the annotator does not know): fractions put the numerator
at 0.25 and the denominator at 0.75, scripts put the base at 0.3 and the script
at 0.75, linear forms divide the width evenly.  When FORMULA-SOURCE-BOX finds the
path, DRAW-INLINE-OBJECT uses the real box instead."
  (if (null path)
      (values 0.5 0.5)
      (let* ((parent (butlast path))
             (index (first (last path)))
             (expression (formula-path-value (formula-expression formula) parent))
             (head (and (consp expression)
                        (string-downcase (princ-to-string (first expression)))))
             (count (formula-child-count expression)))
        (cond
          ((member head '("frac" "/") :test #'string=)
           (values 0.5 (if (zerop index) 0.25 0.75)))
          ((member head '("sqrt") :test #'string=)
           (values 0.5 0.5))
          ((member head '("sup" "^") :test #'string=)
           (values (if (zerop index) 0.3 0.75) (if (zerop index) 0.5 0.3)))
          ((member head '("sub" "_") :test #'string=)
           (values (if (zerop index) 0.3 0.75) (if (zerop index) 0.5 0.7)))
          ((and (plusp count) (< -1 index count))
           (values (/ (+ index 0.5) count) 0.5))
          (t (values 0.5 0.5))))))

(declaim (ftype (function (&optional t) t) formula-at-point))

(defun formula-editor-visible-p (formula &optional buffer)
  "True when FORMULA's structural cursor belongs to the view drawing BUFFER.

FORMULA-EDITOR-ACTIVE-P is a property of the object, not of a window.  The same
object can be drawn by a preview, a help/document window or another tab; only
the view that owns the structural editor should show the cursor.  A click on a
formula focuses it without moving the text cursor, so the structural editor
remembers its own target (see ACTIVATE-STRUCTURE-FORMULA in STRUCTURE.LISP).

BUFFER is the drawing view's buffer (the caller gets it from the stream's view);
NIL means the stream is not an editor view, so no structural cursor is drawn
there.  The buffer comparison keeps a second tab from lighting a cursor on an
object it merely happens to display."
  (and (formula-editor-active-p formula)
       (or (and (boundp '*active-structure-formula*)
                (eq formula *active-structure-formula*)
                (and buffer
                     (or (not (boundp '*active-structure-buffer*))
                         (null *active-structure-buffer*)
                         (eq *active-structure-buffer* buffer))))
           ;; Entering the editor with C-c C-e (or an audit) may not have set the
           ;; remembered target yet; the object at point is still the one the
           ;; editor owns for this view.
           (and buffer
                (eq formula (ignore-errors (formula-at-point buffer)))))))

(defmethod api:draw-inline-object ((object formula) stream x y ascent)
  "Draw the formula with its left edge at X and its baseline at Y.  ASCENT is
the ascent we reported; the structural editor draws its focus frame from it."
  (declare (ignore ascent))
  (let ((ink (formula-ink object))
        (scale (formula-effective-scale object stream)))
    (if ink
        (eikonal.clim:with-drawing-options (stream :ink ink)
          (draw-tex-box stream (formula-box object) x y scale))
        (draw-tex-box stream (formula-box object) x y scale))
    (when (formula-editor-visible-p
           object
           (ignore-errors
             (api:view-buffer (eikonal.clim:stream-default-view stream))))
      (multiple-value-bind (width ascent-here descent)
          (formula-size object stream)
        (eikonal.clim:draw-rectangle*
         stream (- x 2) (- y ascent-here 2) (+ x width 2) (+ y descent 2)
         :filled nil :ink (formula-editor-ink))
        (multiple-value-bind (source-box sx sy)
            (formula-source-box (formula-box object) (formula-editor-path object))
          (if source-box
              (let* ((cell-x (+ x (* sx scale)))
                     (cell-top (- (+ y (* sy scale))
                                  (* (tex:n-height source-box) scale)))
                     (cell-bottom (+ (+ y (* sy scale))
                                     (* (tex:n-depth source-box) scale))))
                (eikonal.clim:draw-line* stream cell-x cell-top cell-x cell-bottom
                                         :ink (formula-editor-ink)))
              (multiple-value-bind (fx fy)
                  (formula-caret-position object (formula-editor-path object))
                (let* ((caret-x (+ x (* width fx)))
                       (top (- y ascent-here))
                       (caret-y (+ top (* (+ ascent-here descent) fy))))
                  (eikonal.clim:draw-line* stream caret-x (- caret-y 4)
                                           caret-x (+ caret-y 4)
                                           :ink (formula-editor-ink))))))))))

;;; ---------------------------------------------------------------------------
;;; Source-to-box lookup for the structural editor
;;; ---------------------------------------------------------------------------

(defun first-vlist (box)
  "The first :VLIST box in BOX (including BOX itself), or NIL."
  (when box
    (case (tex:n-type box)
      (:vlist box)
      (:hlist
       (loop for node = (tex:n-list box) then (tex:n-link node)
             while node
             thereis (and (member (tex:n-type node) '(:hlist :vlist))
                          (first-vlist node)))))))

(defun formula-box-children (box)
  "The direct children of an hlist/vlist."
  (and (member (tex:n-type box) '(:hlist :vlist))
       (loop for node = (tex:n-list box) then (tex:n-link node)
             while node
             collect node)))

(defun annotate-formula-source-boxes (box expression path)
  "Tag the boxes that correspond to the direct arguments of EXPRESSION."
  (when (consp expression)
    (let* ((head (string-downcase (princ-to-string (first expression))))
           (arguments (rest expression)))
      (cond
        ((member head '("frac" "/") :test #'string=)
         (let* ((v (first-vlist box))
                (boxes (and v
                            (remove-if-not
                             (lambda (node)
                               (member (tex:n-type node) '(:hlist :vlist)))
                             (formula-box-children v)))))
           (when (first boxes)
             (setf (tex:n-source (first boxes)) (append path '(0)))
             (annotate-formula-source-boxes (first boxes) (first arguments)
                                            (append path '(0))))
           (when (second boxes)
             (setf (tex:n-source (second boxes)) (append path '(1)))
             (annotate-formula-source-boxes (second boxes) (second arguments)
                                            (append path '(1))))))
        ((member head '("sup" "^" "sub" "_") :test #'string=)
         (let ((nodes (formula-box-children box)))
           (when (first nodes)
             (setf (tex:n-source (first nodes)) (append path '(0)))
             (annotate-formula-source-boxes (first nodes) (first arguments)
                                            (append path '(0))))
           (when (second nodes)
             (setf (tex:n-source (second nodes)) (append path '(1)))
             (annotate-formula-source-boxes (second nodes) (second arguments)
                                            (append path '(1))))))
        ((string= head "sqrt")
         ;; The radical's box is an hlist whose content vlist is nested inside it.
         (let ((content (first-vlist box)))
           (when content
             (setf (tex:n-source content) (append path '(0)))
             (annotate-formula-source-boxes content (first arguments)
                                            (append path '(0))))))
        ((or (string= head "list")
             (and (member head '("+" "-" "*" "/") :test #'string=)
                  (= (length arguments) 2)))
         (let* ((nodes (formula-box-children box))
                (leaves (remove-if-not
                         (lambda (node)
                           (member (tex:n-type node) '(:char :hlist :vlist)))
                         nodes)))
           (when (and leaves (first arguments))
             (setf (tex:n-source (first leaves)) (append path '(0))))
           (when (and (second leaves) (second arguments))
             (setf (tex:n-source (second leaves)) (append path '(1))))))
        ((member head '("matrix" "array") :test #'string=)
         (let* ((v (first-vlist box))
                (rows (and v
                           (remove-if-not
                            (lambda (node) (eq (tex:n-type node) :hlist))
                            (formula-box-children v))))
                (offset (if (string= head "array") 1 0)))
           (loop for row-box in rows
                 for r from 0
                 for row-expression in (nthcdr offset arguments)
                 do (let ((cells (remove-if-not
                                  (lambda (node)
                                    (member (tex:n-type node) '(:hlist :vlist)))
                                  (formula-box-children row-box))))
                      (loop for cell-box in cells
                            for c from 0
                            for cell-expression in (rest row-expression)
                            do (setf (tex:n-source cell-box)
                                     (append path (list (+ offset r) c)))
                               (annotate-formula-source-boxes
                                cell-box cell-expression
                                (append path (list (+ offset r) c))))))))
        ((string= head "fence")
         (let ((nodes (formula-box-children box)))
           ;; left delimiter, content, [mid...], right delimiter
           (when (second nodes)
             (setf (tex:n-source (second nodes)) (append path '(1)))
             (annotate-formula-source-boxes (second nodes) (second arguments)
                                            (append path '(1)))))))))
  box)

(defun formula-box-width (box)
  "Width of BOX in TeX units.  A :CHAR keeps its width in the font, not in the
node slot, so the traversal must ask the font."
  (case (tex:n-type box)
    (:char (tex:char-width-of (tex:n-font box) (tex:n-character box)))
    (t (tex:n-width box))))

(defun formula-box-height (box)
  "Height of BOX in TeX units, asking the font for a :CHAR."
  (case (tex:n-type box)
    (:char (tex:char-height-of (tex:n-font box) (tex:n-character box)))
    (t (tex:n-height box))))

(defun formula-box-depth (box)
  "Depth of BOX in TeX units, asking the font for a :CHAR."
  (case (tex:n-type box)
    (:char (tex:char-depth-of (tex:n-font box) (tex:n-character box)))
    (t (tex:n-depth box))))

(defun formula-source-box (box source &optional (x 0) (baseline 0))
  "Find the box/char in BOX tagged with SOURCE; return (values node x baseline).
X and BASELINE are relative to BOX's left edge and reference point.

The walk follows the same geometry as DRAW-TEX-BOX: an hlist advances X and a
vlist advances downward from its top edge.  A child box's SHIFT is perpendicular
to its list -- vertical in an hlist, horizontal in a vlist -- which is why the
two branches subtract or add it in different places."
  (when (equal (tex:n-source box) source)
    (return-from formula-source-box (values box x baseline)))
  (case (tex:n-type box)
    (:hlist
     (let ((offset 0))
       (loop for node = (tex:n-list box) then (tex:n-link node)
             while node
             do (when (equal (tex:n-source node) source)
                  (return-from formula-source-box
                    (values node (+ x offset)
                            (if (member (tex:n-type node) '(:hlist :vlist))
                                (- baseline (tex:n-shift node))
                                baseline))))
                (case (tex:n-type node)
                  (:char (incf offset (formula-box-width node)))
                  (:wide-char (incf offset (tex:n-width node)))
                  (:glue (incf offset (tex:glue-width-in-box (tex:n-glue node) box)))
                  (:kern (incf offset (tex:n-width node)))
                  (:rule (incf offset (rule-width node box)))
                  ((:hlist :vlist)
                   (multiple-value-bind (found bx by)
                       (formula-source-box node source
                                           (+ x offset)
                                           (- baseline (tex:n-shift node)))
                     (when found (return-from formula-source-box
                                   (values found bx by))))
                   (incf offset (tex:n-width node)))
                  (:placeholder (incf offset (tex:n-width node)))))))
    (:vlist
     ;; The vlist's reference point is the LAST child's baseline; walk top-down
     ;; from the top edge, exactly like RENDER-VLIST.
     (let ((cursor (+ baseline (tex:n-height box))))
       (loop for node = (tex:n-list box) then (tex:n-link node)
             while node
             do (when (equal (tex:n-source node) source)
                  (return-from formula-source-box
                    (values node
                            (+ x (tex:n-shift node))
                            (- cursor (tex:n-height node)))))
                (case (tex:n-type node)
                  (:glue (decf cursor (tex:glue-width-in-box (tex:n-glue node) box)))
                  (:kern (decf cursor (tex:n-width node)))
                  (:rule (decf cursor (+ (rule-height node box) (rule-depth node box))))
                  ((:hlist :vlist)
                   (multiple-value-bind (found bx by)
                       (formula-source-box node source
                                           (+ x (tex:n-shift node))
                                           (- cursor (tex:n-height node)))
                     (when found (return-from formula-source-box
                                   (values found bx by))))
                   (decf cursor (+ (tex:n-height node) (tex:n-depth node))))
                  (:placeholder
                   (decf cursor (+ (tex:n-height node) (tex:n-depth node))))))))
    (:char
     (when (equal (tex:n-source box) source)
       (values box x baseline)))))

(defun formula-source-paths (box)
  "Every expression path tagged in BOX, as a list; the root is not tagged."
  (let ((paths '()))
    (labels ((walk (node)
               (when (consp (tex:n-source node))
                 (pushnew (tex:n-source node) paths :test #'equal))
               (when (member (tex:n-type node) '(:hlist :vlist))
                 (loop for child = (tex:n-list node) then (tex:n-link child)
                       while child do (walk child)))))
      (walk box))
    paths))

(defun formula-path-at-position (formula x y &optional stream)
  "The deepest expression path under the pixel (X, Y) in FORMULA, or NIL.

X is pixels from the formula's left edge and Y pixels down from its top, which
is what a presentation's bounding rectangle and a pointer position give.  The
position is matched against every source-tagged box; the longest matching path
wins, so clicking the `b' of `(frac (+ a b) c)' focuses `(0 1)', not `(0)'.
A point inside the formula that no tagged box covers is the root (NIL).
"
  (let* ((box (formula-box formula))
         (scale (formula-effective-scale formula stream))
         (ascent (* scale (tex:n-height box)))
         (y-up (- ascent y))
         (best nil)
         (best-depth -1))
    (dolist (path (formula-source-paths box) best)
      (multiple-value-bind (node bx by)
          (formula-source-box box path)
        (when node
          (let* ((left (* scale bx))
                 (right (* scale (+ bx (formula-box-width node))))
                 (bottom (* scale (- by (formula-box-height node))))
                 (top (* scale (+ by (formula-box-depth node)))))
            (when (and (<= left x) (< x right)
                       (<= bottom y-up) (<= y-up top)
                       (> (length path) best-depth))
              (setf best path
                    best-depth (length path)))))))
    best))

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

(defparameter *ink-boxes-by-code* (make-hash-table :test #'equal)
  "(\"family\" . slot) -> (top bottom), for a glyph whose scaling depends on the
font *slot* rather than on the character.  U+2192 is the awkward one: it is both
\\vec (cmr 23) and \\to (cmsy 33).  \\vec is an accent and has to be *scaled into
its TeX box* -- an accent's box is a small mark's box while the display font's
arrow is a wide glyph at mid-height, so drawn plain it lands ON the letter
instead of above it.  \\to is a relation, drawn at its own size like any other
symbol, and scaling it into a relation's box shrank it to a few pixels -- the
arrow simply vanished.  One table keyed by codepoint cannot say both, so the
accent's numbers live here, under its slot.

The two numbers are picked for the result rather than copied from the glyph:
SIZE comes from the ink's height (TOP - BOTTOM) and the y from TOP, so TOP = 250
keeps the arrow's ink top at the box's top, and BOTTOM = -750 (a difference of a
whole em) makes it small enough that its stroke is thin -- with -250 the arrow
came out twice as big and too heavy.")
(setf (gethash (cons "cmr" 23) *ink-boxes-by-code*) '(250 -750))

(defparameter *glyph-family* (make-hash-table :test #'equal)
  "(\"cmr\" . slot) -> the text family to draw a fallback glyph with, when the
default serif does not have it (see UNICODE.LISP).")

(defun cmex-larger-chain (code)
  "CODE and, following cmex10's NEXTLARGER links, every larger design of the
same glyph.  A big operator grows along this chain in display style, and the box
then carries the *grown* slot (\\sum is 80, its display design 88; \\bigcup is
83, its display design 91), so every slot has to answer with the same shape."
  (let ((links (cdr (assoc 3 *cm-larger-variants*))))
    (loop for slot = code then (cdr (assoc slot links))
          while slot
          collect slot)))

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
    ;; The cmr accent slots ((accent NAME x), see MATH-OBJECTS.LISP): plain.tex's
    ;; \mathaccent codes 18..23 and 92/94/95/126.  They are NOT ASCII -- drawing
    ;; them by their code asks the text font for a control character (a .notdef
    ;; box), and the ones that happen to land inside 32..126 come out as the
    ;; ASCII character that shares the code (a backslash for \ddot, an
    ;; underscore for \dot), which only looks right for \hat and \tilde by
    ;; accident.  Map them to the spacing modifier marks the text font has.
    (setf (gethash (cons "cmr" 18) table) #x0060)    ; \grave `
    (setf (gethash (cons "cmr" 19) table) #x00B4)    ; \acute ´
    (setf (gethash (cons "cmr" 20) table) #x02C7)    ; \check ˇ
    (setf (gethash (cons "cmr" 21) table) #x02D8)    ; \breve ˘
    (setf (gethash (cons "cmr" 22) table) #x00AF)    ; \bar   ¯
    (setf (gethash (cons "cmr" 23) table) #x2192)    ; \vec   →（U+20D7 那张组合箭头
                                                     ; DejaVu 与 FreeSerif 都没有，画出来是空框）
    (setf (gethash (cons "cmr" 92) table) #x00A8)    ; \ddot  ¨
    (setf (gethash (cons "cmr" 94) table) #x02C6)    ; \hat   ˆ
    (setf (gethash (cons "cmr" 95) table) #x02D9)    ; \dot   ˙
    (setf (gethash (cons "cmr" 126) table) #x02DC)   ; \tilde ˜
    ;; The big operators of cmex: LaTeX's \sum, \prod, \int, \oint and the
    ;; n-ary ones.  Most come from the symbol table above (TeXmacs spells them
    ;; <big-sum>, <big-cap>, ...); the two integrals have no TeXmacs symbol
    ;; name, so they are listed here.  Each base slot stands for its whole
    ;; NEXTLARGER chain: in display style the box carries the *grown* slot, and
    ;; those are not in *SYMBOLS* at all.  Without this the lookup fell through
    ;; to the typesetting renderer's *CMEX-GLYPH-UNICODE*, whose 88..95 entries
    ;; assume one shape per slot -- it drew \bigcup as an integral (91) and
    ;; \bigcap as a summation (92), and the slots it did not list (73 \oint,
    ;; 75 \odot, 77 \oplus, 79 \otimes, 97 \coprod) came out as the ASCII
    ;; character with that code ('I', 'K', 'M', 'O', 'a').
    (loop for (name unicode class family code) in *symbols*
          when (= family 3)
            do (dolist (slot (cmex-larger-chain code))
                 (setf (gethash (cons "cmex" slot) table) unicode)))
    (dolist (base '((82 . #x222B) (72 . #x222E)))   ; \int, \oint
      (dolist (slot (cmex-larger-chain (car base)))
        (setf (gethash (cons "cmex" slot) table) (cdr base))))
    table)
  "(\"family\" . slot) -> Unicode codepoint, for the glyphs formulas draw.")

(defun glyph-unicode (font code)
  "The Unicode codepoint to draw for CODE of FONT."
  (or (gethash (cons (tex:math-font-name font) code) *glyph-unicode*)
      (eikonal.typesetting::cm-glyph-code font code)
      code))

(defun glyph-ink-box (font code character)
  "The (top bottom) ink box that scales FONT's CODE -- CHARACTER -- into its TeX
box, or NIL when the glyph is drawn at its own size.  A slot-specific entry wins
over the codepoint one, which is what keeps \\vec's arrow small while \\to's
stays a relation (see *INK-BOXES-BY-CODE*)."
  (or (gethash (cons (tex:math-font-name font) code) *ink-boxes-by-code*)
      (gethash character *ink-boxes*)))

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

;;; ---------------------------------------------------------------------------
;;; Fences and grown radicals: Computer Modern's own outlines
;;; ---------------------------------------------------------------------------
;;; A delimiter is the one place where the text font's glyph will not do.  CM
;;; keeps a separate *design* per size, and its tall fences grow in height
;;; without growing in width: the 24pt brace is 7.5pt wide, exactly as wide as
;;; the 10pt one, while the text font's brace drawn at 24pt is twice that.
;;; Scaled into the box it came out too fat and overhung the formula's edge, so
;;; a fence is drawn from its outline instead, mapped onto the TeX box -- the
;;; same thing the SVG renderer does (TYPESETTING/SRC/RENDER.LISP,
;;; SVG-DRAW-GLYPH-PATH), and the same designs Latin Modern Math ships.
;;;
;;; A grown radical is the same story: cmex 112..115 are the 12/18/24/30pt
;;; designs of the surd, and the display font's U+221A scaled into a 24pt box is
;;; a fat hook.  Drawing the design's outline keeps the stroke the width CM
;;; drew it.  The extensible pieces (116..118) are listed too: a radicand too
;;; tall for the largest design is assembled out of them, and they are outlines
;;; for the same reason.
;;;
;;; Only the *grown* cmex designs are listed.  Their sizes are CM's 12/18/24/30
;;; pt -- the NEXTLARGER chain CM-METRICS.LISP installs -- and LM numbers the
;;; same designs .v2/.v4/.v6/.v7, so cmex 2/104/20/34 are the four sizes of the
;;; bracket.  The 10pt designs stay with the text font: there the substitution
;;; is cosmetic and LM's 10pt brace is the *text* brace, not cmsy's -- and the
;;; 10pt surd (cmsy 112) is drawn at its own size anyway, since a small box is
;;; what it was designed for.
(defparameter *cmex-outline-glyph-names*
  '((0 . "parenleft.v2") (16 . "parenleft.v4") (18 . "parenleft.v6")
    (32 . "parenleft.v7")
    (1 . "parenright.v2") (17 . "parenright.v4") (19 . "parenright.v6")
    (33 . "parenright.v7")
    (2 . "bracketleft.v2") (104 . "bracketleft.v4") (20 . "bracketleft.v6")
    (34 . "bracketleft.v7")
    (3 . "bracketright.v2") (105 . "bracketright.v4") (21 . "bracketright.v6")
    (35 . "bracketright.v7")
    (8 . "braceleft.v2") (110 . "braceleft.v4") (26 . "braceleft.v6")
    (9 . "braceright.v2") (111 . "braceright.v4") (27 . "braceright.v6")
    (4 . "uni230A.v2") (106 . "uni230A.v4") (22 . "uni230A.v6")
    (36 . "uni230A.v7")
    (5 . "uni230B.v2") (107 . "uni230B.v4") (23 . "uni230B.v6")
    (37 . "uni230B.v7")
    (6 . "uni2308.v2") (108 . "uni2308.v4") (24 . "uni2308.v6")
    (38 . "uni2308.v7")
    (7 . "uni2309.v2") (109 . "uni2309.v4") (25 . "uni2309.v6")
    (39 . "uni2309.v7")
    (10 . "uni27E8.v2") (68 . "uni27E8.v4") (28 . "uni27E8.v6")
    (42 . "uni27E8.v7")
    (11 . "uni27E9.v2") (69 . "uni27E9.v4") (29 . "uni27E9.v6")
    (43 . "uni27E9.v7")
    ;; radicals: 112..115 = 12/18/24/30pt designs, 116/117/118 the extensible
    ;; pieces (bottom hook, extension, top).
    (112 . "radical.v1") (113 . "radical.v2")
    (114 . "radical.v3") (115 . "radical.v4")
    (116 . "uni23B7") (117 . "radical.ex") (118 . "radical.tp")
    ;; The n-ary operators whose glyph the display font does not have.  Their
    ;; Unicode is in the Supplementary block (U+2A00..) or one DejaVu Serif
    ;; skips (U+22C2/C3, U+222E), so drawn as text they came out as .notdef
    ;; boxes; the second font that does have them is a CFF OpenType file the
    ;; truetype loader cannot read.  Draw the LM design instead, like a fence:
    ;; base slot and its display design (the two links of the NEXTLARGER chain).
    (83 . "uni22C3") (91 . "uni22C3.v1")     ; \bigcup
    (84 . "uni22C2") (92 . "uni22C2.v1")     ; \bigcap
    (74 . "uni2A00") (75 . "uni2A00.v1")     ; \bigodot
    (76 . "uni2A01") (77 . "uni2A01.v1")     ; \bigoplus
    (78 . "uni2A02") (79 . "uni2A02.v1")     ; \bigotimes
    (85 . "uni2A04") (93 . "uni2A04.v1")     ; \biguplus
    (70 . "uni2A06") (71 . "uni2A06.v1")     ; \bigsqcup
    (86 . "uni22C0") (94 . "uni22C0.v1")     ; \bigwedge
    (87 . "uni22C1") (95 . "uni22C1.v1")     ; \bigvee
    (96 . "uni2210") (97 . "uni2210.v1")     ; \coprod
    (72 . "contourintegral") (73 . "contourintegral.v1"))
  "cmex10 slot -> the Latin Modern Math outline to draw that fence, radical or
n-ary operator with.")

(defun outline-number (string)
  "STRING as a number.  The tokenizer above hands over an integer, a decimal or
an exponent, which is what READ-FROM-STRING reads as the obvious number."
  (let ((*read-eval* nil))
    (read-from-string string)))

(defun outline-path-commands (data)
  "The SVG path DATA as ((command . coordinates) ...), in order.

GLYPH-PATHS.LISP uses absolute M, L, H, V, C and Z only, but this reads SVG's
grammar anyway so that a regenerated table with more of it still reads: the
command letters are collected one run of numbers at a time, and the coordinates
are parsed as reals (the generator writes them with FORMAT's ~g)."
  (let ((commands '())
        (index 0)
        (length (length data)))
    (flet ((separator-p (character)
             (member character '(#\Space #\Tab #\Newline #\,))))
      (loop while (< index length) do
        (let ((character (char data index)))
          (cond
            ((separator-p character) (incf index))
            ((alpha-char-p character)
             (push (cons (char-upcase character) nil) commands)
             (incf index))
            (t
             (let ((start index))
               (when (member (char data index) '(#\- #\+)) (incf index))
               (loop while (and (< index length)
                                (or (digit-char-p (char data index))
                                    (char= (char data index) #\.)))
                     do (incf index))
               (when (and (< index length)
                          (member (char data index) '(#\e #\E)))
                 (incf index)
                 (when (and (< index length)
                            (member (char data index) '(#\- #\+)))
                   (incf index))
                 (loop while (and (< index length)
                                  (digit-char-p (char data index)))
                       do (incf index)))
               (push (outline-number (subseq data start index))
                     (cdr (first commands)))))))))
    (dolist (entry commands) (setf (cdr entry) (nreverse (cdr entry))))
    (nreverse commands)))

(defun outline-path-segments (data)
  "DATA as (:move x y), (:line x y), (:cubic x1 y1 x2 y2 x y) and (:close),
in font units with y up."
  (let ((segments '())
        (x 0) (y 0) (start-x 0) (start-y 0))
    (flet ((add (segment) (push segment segments)))
      (dolist (entry (outline-path-commands data))
        (let ((command (car entry))
              (numbers (cdr entry)))
          (case command
            (#\M
             (loop for first = t then nil
                   while numbers
                   do (let ((px (pop numbers)) (py (pop numbers)))
                        (setf x px y py)
                        (if first
                            (progn (setf start-x x start-y y)
                                   (add (list :move x y)))
                            (add (list :line x y))))))
            (#\L
             (loop while numbers
                   do (let ((px (pop numbers)) (py (pop numbers)))
                        (setf x px y py)
                        (add (list :line x y)))))
            (#\H
             (loop while numbers
                   do (setf x (pop numbers))
                      (add (list :line x y))))
            (#\V
             (loop while numbers
                   do (setf y (pop numbers))
                      (add (list :line x y))))
            (#\C
             (loop while numbers
                   do (let ((x1 (pop numbers)) (y1 (pop numbers))
                            (x2 (pop numbers)) (y2 (pop numbers))
                            (px (pop numbers)) (py (pop numbers)))
                        (add (list :cubic x1 y1 x2 y2 px py))
                        (setf x px y py))))
            (#\Z
             (add (list :close))
             (setf x start-x y start-y))
            (t (error "~s is not a path command I know: ~a" command data))))))
    (nreverse segments)))

(defparameter *outline-path-cache* (make-hash-table :test #'equal)
  "Glyph name -> its parsed segments.  The table they come from is read-only.")

(defun outline-segments (name)
  "NAME's segments, parsed once.  The table's entries are dotted -- the path
data is the tail of (name advance (x0 y0 x1 y1) . data) -- so it is CDDDR that
reaches it, not a FOURTH."
  (or (gethash name *outline-path-cache*)
      (setf (gethash name *outline-path-cache*)
            (outline-path-segments
             (cdddr (assoc name eikonal.typesetting::*math-glyph-paths*
                           :test #'string=))))))

(defun outline-distance (x0 y0 x1 y1)
  (sqrt (+ (expt (- x1 x0) 2) (expt (- y1 y0) 2))))

(defun outline-bezier-point (x0 y0 x1 y1 x2 y2 x3 y3 time)
  "De Casteljau at TIME on the cubic through the four control points."
  (let* ((u (- 1 time))
         (a0 (+ (* u x0) (* time x1))) (b0 (+ (* u y0) (* time y1)))
         (a1 (+ (* u x1) (* time x2))) (b1 (+ (* u y1) (* time y2)))
         (a2 (+ (* u x2) (* time x3))) (b2 (+ (* u y2) (* time y3)))
         (c0 (+ (* u a0) (* time a1))) (d0 (+ (* u b0) (* time b1)))
         (c1 (+ (* u a1) (* time a2))) (d1 (+ (* u b1) (* time b2))))
    (values (+ (* u c0) (* time c1)) (+ (* u d0) (* time d1)))))

(defun outline-polygons (segments x y pixel-x pixel-y)
  "SEGMENTS as coordinate lists for DRAW-POLYGON*, one per subpath.

The glyph origin goes to (X, Y) and PIXEL-X / PIXEL-Y are pixels per font unit
horizontally and vertically (CLIM's y grows downwards, the font's upwards).  The
two are equal for a glyph whose advance is CM's width, which is the usual case;
they differ only where LM draws the shape wider than the box CM made for it (the
contour integral).  A cubic is sampled into segments no longer than about 3px on
screen, which keeps a big brace's curves smooth without spending points on a
small one."
  (let ((polygons '())
        (points '())
        (current-x 0) (current-y 0))
    (labels ((emit (unit-x unit-y)
               ;; pushed as one flat stack, so that the reversal below yields
               ;; the (x1 y1 x2 y2 ...) sequence DRAW-POLYGON* wants
               (push (+ x (* unit-x pixel-x)) points)
               (push (- y (* unit-y pixel-y)) points))
             (cubic (x1 y1 x2 y2 x3 y3)
               (let* ((length (+ (outline-distance current-x current-y x1 y1)
                                 (outline-distance x1 y1 x2 y2)
                                 (outline-distance x2 y2 x3 y3)))
                      (finest (min pixel-x pixel-y))
                      (steps (max 4 (min 32 (ceiling (/ length (* 3.0d0 finest)))))))
                 (loop for index from 1 to steps
                       for time = (/ (float index 1.0d0) steps)
                       do (multiple-value-bind (bx by)
                              (outline-bezier-point current-x current-y
                                                    x1 y1 x2 y2 x3 y3 time)
                            (emit bx by))))
               (setf current-x x3 current-y y3)))
      (dolist (segment segments)
        (case (first segment)
          (:move
           (when points
             (push (nreverse points) polygons)
             (setf points '()))
           (setf current-x (second segment)
                 current-y (third segment))
           (emit current-x current-y))
          (:line
           (setf current-x (second segment)
                 current-y (third segment))
           (emit current-x current-y))
          (:cubic
           (cubic (second segment) (third segment)
                  (fourth segment) (fifth segment)
                  (sixth segment) (seventh segment)))
          (:close nil)))
      (when points (push (nreverse points) polygons))
      (nreverse polygons))))

(defun region-xor (region-a region-b)
  "The symmetric difference of two regions: the points in exactly one of them.

This is REGION-EXCLUSIVE-OR, which the geometry package defines but does not
export, so the two differences and the union are spelled out.  It is what an
even-odd fill *means* -- a point is painted when an odd number of contours
enclose it -- and, unlike a hand-written scanline fill, it goes through the
rasterizer, so a glyph's curved edges come out antialiased."
  (eikonal.clim:region-union
   (eikonal.clim:region-difference region-a region-b)
   (eikonal.clim:region-difference region-b region-a)))

(defun cmex-outline-name (font code)
  "The outline to draw FONT's CODE with, or NIL if this glyph has none.

Only cmex is looked at, and that is not a detail: the table is keyed by *cmex*
slot, and slot 105 is the bracket there while it is the letter i in cmr -- the
first version asked any font and drew the i of \\sin as a bracket.  A glyph CM
has no grown design for is left to the text font as well: LM's ladders for the
bars and the slashes do not line up with CM's 12/18/24/30pt (divides.v1 is
12.02pt and slash.v1 is 13.10pt), so there is no size to match them by."
  (and (equal (tex:math-font-name font) "cmex")
       (cdr (assoc code *cmex-outline-glyph-names*))))

(defparameter *draw-trace* nil
  "When true, DRAW-CHAR prints the size and the baseline it picks for a glyph
that is drawn scaled.  Bound from the REPL when a glyph does not look right.
Defined before DRAW-GLYPH-OUTLINE, which reads it - defining it after the
function made the compiler treat it as an undefined variable.")

(defun draw-glyph-outline (stream x baseline font code scale)
  "Draw FONT's CODE as its outline inside the TeX box, or return NIL when this
glyph has no outline (the caller then draws the display font's glyph instead).

The mapping is the SVG renderer's: one font unit is the design size / 1000, the
glyph keeps its own origin, and its ink bottom is brought onto the box's depth
so that TeX's shift_amount finishes the placement.  Latin Modern's advance is
CM's width (bracketleft.v2 is 417 units, cmex 2 is 4.167pt), so nothing has to
be stretched horizontally -- which is the whole point, since stretching is what
went wrong.  Where LM *does* draw the shape wider than the box CM made for it
(the contour integral's advance is 665 units where cmex 72's box is about 4.7pt,
and the 24pt design is wider still), the outline is fitted to the box width
instead, so it cannot overhang the formula's edge."
  (let* ((name (cmex-outline-name font code))
         (entry (and name (assoc name eikonal.typesetting::*math-glyph-paths*
                                 :test #'string=))))
    (when entry
      (let* ((ink-box (third entry))                     ; (x0 y0 x1 y1)
             (ink-bottom (second ink-box))
             (ink-top (fourth ink-box))
             (unit (/ (float (tex:math-font-size font) 1.0d0) 1000.0d0))
             (depth (tex:char-depth-of font code))
             ;; TeX's y grows upwards and its reference point is the baseline
             (origin-y (- baseline (* scale (- (- depth) (* ink-bottom unit)))))
             (pixel-y (* unit scale))
             (box-width (* scale (tex:char-width-of font code)))
             (advance (second entry))
             (pixel-x (if (plusp advance) (/ box-width advance) pixel-y)))
        (when *draw-trace*
          (format t "~&@@@OUTLINE ~a code=~a outline=~a box extent=~a bottom=~a ~
ink top/bottom=~a/~a~%"
                  (tex:math-font-name font) code name
                  (+ (tex:char-height-of font code) depth)
                  (+ baseline (* depth scale))
                  (- origin-y (* ink-top pixel-y))
                  (- origin-y (* ink-bottom pixel-y))))
        (let ((polygons (outline-polygons (outline-segments name)
                                          x origin-y pixel-x pixel-y)))
          ;; A circled operator is not one outline but several: \bigoplus is a
          ;; disc with four arm-shaped holes cut out, \bigodot a ring with the
          ;; dot sitting in the hole.  Drawing the contours one at a time fills
          ;; the holes in -- the black circle the user saw -- and joining them
          ;; into one polygon runs odd-even edges between them, blackening whole
          ;; areas.  What the design means is the *symmetric difference* of the
          ;; contour-bounded regions (a point is painted when an odd number of
          ;; contours enclose it), which REGION-XOR builds out of region algebra
          ;; so that the rasterizer fills it -- with antialiasing, which the old
          ;; hand-written scanline fill did not have.  A single-contour glyph
          ;; (a fence, a radical, a union) goes through DRAW-POLYGON* unchanged.
          (when polygons
            (if (rest polygons)
                (eikonal.clim:draw-design
                 stream
                 (reduce #'region-xor
                         (mapcar #'eikonal.clim:make-polygon* polygons))
                 :filled t)
                (eikonal.clim:draw-polygon* stream (first polygons) :filled t))))
        t))))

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
sits at the top of its box while a DejaVu paren's sits near the middle.

A *fence* or a *grown radical* is the exception: it is drawn from its own
Computer Modern design when there is one, and only the glyphs that have none are
substituted for (see the section above DRAW-GLYPH-OUTLINE)."
  (when (draw-glyph-outline stream x baseline font code scale)
    (return-from draw-char t))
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
             (ink (glyph-ink-box font code (char-code character)))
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
                     baseline))
              ;; Borrowed metrics: TeX laid this glyph out with a width it does
              ;; not have (a letter variant borrows its source letter's, anything
              ;; else gets a neutral half em -- see UNICODE.LISP; a scaled glyph
              ;; keeps the *design's* width, and Computer Modern's tall delimiters
              ;; hardly widen as they grow: the 24pt brace is 5.8pt wide, as wide
              ;; as the 12pt one), while what is drawn here is the display font's
              ;; own glyph, as wide as it is.  Where the two disagree the ink sits
              ;; off to one side of the box: `a≠b` came out with 11px to the left
              ;; of the relation and 7px to the right, and a grown brace stuck out
              ;; of the formula's right edge.  Centre the glyph in the box it was
              ;; laid out in.  Only a glyph drawn from another font needs it -- a
              ;; Computer Modern glyph carries its own metrics -- which is the
              ;; fallback glyphs (code >= #x80) and every glyph scaled into its
              ;; box.
              (x (if (or ink (>= code #x80))
                     (+ x (round (- (* scale (tex:char-width-of font code))
                                    (eikonal.clim:stream-string-width
                                     stream (string character) :text-style style))
                                  2))
                     x)))
          (when *draw-trace*
            (format t "~&@@@DRAW font=~a code=~a char=~s size=~a y=~a ink=~s ~
scale=~s h=~a d=~a extent=~a design=~a style=~a~%"
                    (tex:math-font-name font) code character size y ink scale
                    height depth extent design style))
          (eikonal.clim:with-drawing-options (stream :text-style style)
            (eikonal.clim:draw-text* stream (string character) x y)))))))

(defun draw-box-in-ink (stream box x baseline scale)
  "Draw BOX, honouring an INK attached to the box by a :COLOR noad."
  (let ((ink (tex:n-ink box)))
    (if ink
        (eikonal.clim:with-drawing-options (stream :ink ink)
          (draw-tex-box stream box x baseline scale))
        (draw-tex-box stream box x baseline scale))))

(defun draw-wide-char (stream x baseline font code scale width)
  "Draw a glyph stretched horizontally to WIDTH (a :WIDE-CHAR node)."
  (let* ((natural (max 1 (tex:char-width-of font code)))
         (sx (/ width natural)))
    (eikonal.clim:with-translation (stream x baseline)
      (eikonal.clim:with-scaling (stream sx 1)
        (draw-char stream 0 0 font code scale)))))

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
               (:wide-char
                (draw-wide-char stream (+ x (* offset scale)) baseline
                                (tex:n-font node) (tex:n-character node)
                                scale (tex:n-width node))
                (incf offset (tex:n-width node)))
               (:placeholder
                (eikonal.clim:draw-rectangle*
                 stream (+ x (* offset scale)) (- baseline (* (tex:n-height node) scale))
                 (+ x (* (+ offset (tex:n-width node)) scale))
                 (+ baseline (* (tex:n-depth node) scale))
                 :filled nil :ink (formula-editor-ink))
                (incf offset (tex:n-width node)))
               (:cancel-line
                (eikonal.clim:draw-line*
                 stream
                 (+ x (* offset scale))
                 (+ baseline (* (tex:n-depth node) scale))
                 (+ x (* (+ offset (tex:n-width node)) scale))
                 (- baseline (* (tex:n-height node) scale)))
                (incf offset (tex:n-width node)))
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
                (draw-box-in-ink stream node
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
                (draw-box-in-ink stream node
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
