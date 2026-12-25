;;;; mlist.lisp — TeX's math typesetting: mlist_to_hlist and its helpers
;;;;
;;;; A literal port of tex.web §726 (mlist_to_hlist) and the math construction
;;;; procedures of §727-§736:
;;;;   clean_box (L14173)         fetch (L14196)
;;;;   make_over (L14434)         make_under (L14442)
;;;;   make_vcenter (L14455)      make_radical (L14476)
;;;;   make_math_accent (L14498)  make_fraction (L14583)
;;;;   make_op (L14679)           make_ord (L14759)
;;;;   make_scripts (L14884)      make_left_right (L15018)
;;;; plus the two-pass driver and the 8x8 inter-element spacing table.
;;;;
;;;; tex.web keeps cur_style / cur_size / cur_mu / cur_f / cur_c / cur_i in
;;;; globals; we mirror them with special variables so the recursion through
;;;; clean_box reads exactly like the original.

(in-package :eikonal.math.typesetting)

;;; ---------------------------------------------------------------------------
;;; tex.web globals (cur_style, cur_size, cur_mu, cur_f, cur_c, cur_i)
;;; ---------------------------------------------------------------------------

(defvar *fonts* nil "The math-font vector in effect (tex.web font vectors).")
(defvar *cur-style* text-style "tex.web cur_style.")
(defvar *cur-size* text-size "tex.web cur_size: 0=text, 1=script, 2=scriptscript.")
(defvar *cur-mu* 65536 "tex.web cur_mu: width of 1mu in sp at *cur-size*.")
(defvar *cur-f* nil "tex.web cur_f: font of the last fetch.")
(defvar *cur-c* 0 "tex.web cur_c: character code of the last fetch.")
(defvar *cur-i* nil "tex.web cur_i: true when the last fetch found the char.")

(defparameter +inf-penalty+ 10000)
(defparameter +bin-op-penalty+ 700 "plain TeX \\binoppenalty.")
(defparameter +rel-penalty+ 500 "plain TeX \\relpenalty.")

(defun cur-param (key)
  (math-font-style-param *fonts* key *cur-style*))
(defun cur-param-at (key size-code)
  (math-font-param-at-size *fonts* key size-code))
(defun cur-drt () (cur-param +param-default-rule-thickness+))
(defun cur-axis () (cur-param +param-axis-height+))
(defun cur-x-height () (cur-param +param-x-height+))

(defun set-up-cur-size ()
  "tex.web <Set up the values of cur_size and cur_mu, based on cur_style>."
  (setf *cur-size* (math-style-size-code *cur-style*))
  ;; tex.web: cur_mu := x_over_n(math_quad(cur_size),18); math_quad is
  ;; mathsy(6). Our parameter table keeps quad in family 0 (cmr fd6 = cmsy fd6).
  ;; x_over_n truncates toward zero, so 655361/18 gives 36408 (not 36409):
  ;; using round() made every mu of spacing 1sp too wide.
  (let ((quad (math-font-param-at-size *fonts* +param-quad+ *cur-size*)))
    (setf *cur-mu* (if (plusp quad) (floor quad 18) (floor 655361 18)))))

(defun hpack-natural (list) (hpack list 0 +additional+))
(defun vpack-natural (list) (vpack list 0 +additional+))

;;; ---------------------------------------------------------------------------
;;; fetch (tex.web L14196)
;;; ---------------------------------------------------------------------------

(defun fetch (a)
  "Unpack the math-char A: set *cur-f*/*cur-c*/*cur-i* (tex.web fetch)."
  (let* ((f (math-font-for *fonts* (mc-family a) *cur-size*))
         (c (mc-code a)))
    (setf *cur-f* f *cur-c* c
          *cur-i* (and f (char-exists-of f c) t))
    *cur-i*))

(defun font-space-nonzero (font)
  "tex.web space(f): the font's fontdimen 2. Our math fonts leave it at 0."
  (plusp (math-font-param font :space)))

;;; ---------------------------------------------------------------------------
;;; clean_box (tex.web L14173)
;;; ---------------------------------------------------------------------------

(defun simplify-trivial-box (x)
  "tex.web <Simplify a trivial box>: drop an unneeded italic-correction kern."
  (let ((q (n-list x)))
    (when (char-node-p q)
      (let ((r (n-link q)))
        (when (and r (null (n-link r)) (not (char-node-p r)) (eq (n-type r) :kern))
          (setf (n-link q) nil)))))
  x)

(defun finish-clean-box (q)
  (let ((x (cond ((or (null q) (char-node-p q)) (hpack-natural q))
                 ((and (null (n-link q))
                       (member (n-type q) '(:hlist :vlist))
                       (zerop (n-shift q)))
                  q)
                 (t (hpack-natural q)))))
    (simplify-trivial-box x)))

(defun clean-box (p s)
  "tex.web clean_box: put the math field P into a box using style S.

A field that carries an editor source path (see TYPESET-ARG-FIELD and
NOAD-FIELD in the formula layer) stamps that path onto the box it produces.
This is what makes a fraction's numerator, a script, an accent's nucleus or a
limit answer FORMULA-SOURCE-BOX at exactly the path the editor navigates to;
before this, those container boxes were only found by a second, form
annotator that could not see into a sequence root.  An inner box may carry a
deeper source of its own; only the argument box gets the argument path."
  (let ((box (case (field-type p)
               (:empty (simplify-trivial-box (new-hlist)))
               ((:math-char :math-text-char)
                (let ((n (new-noad :ord)))
                  (setf (n-nucleus n) p)
                  ;; Also tag the temporary noad: the mlist pass copies its
                  ;; source onto the CHAR node, so a single-character argument
                  ;; (accent nucleus, limit, script) has a glyph-level box and
                  ;; the caret lands on the glyph, not on an outer rebox.
                  (when (field-source p)
                    (setf (n-source n) (field-source p)))
                  (finish-clean-box (mlist-to-hlist n s *fonts*))))
               (:sub-box (finish-clean-box (field-value p)))
               (:sub-mlist
                (finish-clean-box (mlist-to-hlist (field-value p) s *fonts*)))
               (t (simplify-trivial-box (new-hlist))))))
    ;; Keep a deeper source the inner box already carries (a TEXT leaf inside a
    ;; STYLE/COLOR wrapper, an accent nucleus whose glyph is its own cell).  The
    ;; argument path still gets a box: FORMULA-SYNTHESIZE-SOURCE-BOX unions the
    ;; descendant boxes, so the cell and the leaf are both addressable instead
    ;; of the wrapper overwriting (and losing) the leaf path.
    (when (and (field-source p) (null (n-source box)))
      (setf (n-source box) (field-source p)))
    box))

;;; ---------------------------------------------------------------------------
;;; make_over / make_under / make_vcenter (tex.web L14434-14455)
;;; ---------------------------------------------------------------------------

(defun make-over (q)
  (setf (n-nucleus q)
        (make-sub-box-field
         (overbar (clean-box (n-nucleus q) (math-style-cramped *cur-style*))
                  (* 3 (cur-drt)) (cur-drt)))))

(defun make-under (q)
  (let* ((x (clean-box (n-nucleus q) *cur-style*))
         (p (new-kern (* 3 (cur-drt)))))
    (setf (n-link x) p)
    (setf (n-link p) (fraction-rule (cur-drt)))
    (let ((y (vpack-natural x)))
      (let ((delta (+ (n-height y) (n-depth y) (cur-drt))))
        (setf (n-height y) (n-height x)
              (n-depth y) (- delta (n-height x)))
        (setf (n-nucleus q) (make-sub-box-field y))))))

(defun make-vcenter (q)
  (let* ((v (field-value (n-nucleus q)))
         (delta (+ (n-height v) (n-depth v))))
    (setf (n-height v) (+ (cur-axis) (tex-half delta))
          (n-depth v) (- delta (n-height v)))))

;;; ---------------------------------------------------------------------------
;;; Diagonal cancel line (engine extension)
;;; ---------------------------------------------------------------------------

(defun make-cancel (q)
  "Overlay a diagonal line on the nucleus of Q, keeping its box size."
  (let* ((x (clean-box (n-nucleus q) *cur-style*))
         (line (cancel-line-node (n-width x) (n-height x) (n-depth x)))
         (h (new-hlist)))
    (setf (n-list h) (nl x (new-kern (- (n-width x))) line)
          (n-width h) (n-width x)
          (n-height h) (n-height x)
          (n-depth h) (n-depth x))
    (setf (n-new-hlist q) h)))

;;; ---------------------------------------------------------------------------
;;; Wide accent glyph (engine extension)
;;; ---------------------------------------------------------------------------

(defun make-wide (q)
  "Stretch the accent glyph in Q to the width of its nucleus."
  (let* ((x (clean-box (n-nucleus q) *cur-style*))
         (accent (n-accent-chr q))
         (font (and accent (math-font-for *fonts* (mc-family accent) *cur-size*)))
         (code (and accent (mc-code accent)))
         (width (max 1 (n-width x)))
         (glyph (and font code (char-exists-of font code)
                     (wide-char-node font code width
                                     (char-height-of font code)
                                     (char-depth-of font code))))
         (box (and glyph
                   (let ((h (new-hlist)))
                     (setf (n-list h) glyph
                           (n-width h) width
                           (n-height h) (n-height glyph)
                           (n-depth h) (n-depth glyph))
                     h))))
    (if box
        (let ((tmp (stack-noad (make-sub-box-field x)
                               :supscr (make-sub-box-field box))))
          (make-op tmp)
          (setf (n-new-hlist q) (n-new-hlist tmp)))
        (setf (n-new-hlist q) x))))

;;; ---------------------------------------------------------------------------
;;; Boxed frame (engine extension)
;;; ---------------------------------------------------------------------------

(defun make-boxed (q)
  "Put a rule frame around the nucleus of Q."
  (let* ((x (clean-box (n-nucleus q) *cur-style*))
         (thickness (max 1 (cur-drt)))
         (pad (max 1 (* 2 (cur-drt))))
         (w (+ (n-width x) (* 2 pad)))
         (h (+ (n-height x) pad))
         (d (+ (n-depth x) pad))
         (left (new-rule h d))
         (right (new-rule h d))
         (middle (hpack (nl left (new-kern pad) x (new-kern pad) right)
                        w +exactly+))
         (top (new-rule thickness 0))
         (bottom (new-rule thickness 0)))
    (setf (n-width top) w (n-width bottom) w)
    (let ((v (vpack-natural (nl top middle bottom))))
      (setf (n-height v) (+ (n-height middle) thickness)
            (n-depth v) (+ (n-depth middle) thickness))
      (setf (n-new-hlist q) v))))

;;; ---------------------------------------------------------------------------
;;; Overbrace / underbrace (engine extension)
;;; ---------------------------------------------------------------------------

(defun brace-piece (font code)
  (and font (char-exists-of font code)
       (char-box font code)))

(defun make-brace (q under)
  "Build a horizontal brace from the CMEX end/extension pieces, then stack it
above or below the content."
  (let* ((x (clean-box (n-nucleus q) *cur-style*))
         (w (max 1 (n-width x)))
         (font (math-font-for *fonts* 3 *cur-size*))
         (left (or (brace-piece font (if under 124 122)) (new-hlist)))
         (right (or (brace-piece font (if under 125 123)) (new-hlist)))
         (mid (or (brace-piece font 126) (new-hlist)))
         (parts (list left))
         (total (n-width left)))
    (loop while (< total w)
          do (push mid parts) (incf total (n-width mid)))
    (push right parts)
    (let* ((b (rebox (hpack-natural (apply #'nl (nreverse parts))) w))
           (tmp (stack-noad (make-sub-box-field x)
                            :supscr (and (not under) (make-sub-box-field b))
                            :subscr (and under (make-sub-box-field b)))))
      (make-op tmp)
      (setf (n-new-hlist q) (n-new-hlist tmp)))))

;;; ---------------------------------------------------------------------------
;;; Left scripts (engine extension)
;;; ---------------------------------------------------------------------------

(defun make-prescript (q)
  "Attach left scripts to the base in Q; LSUP/LSUB/LSCRIPTS use this layout."
  (let* ((y (clean-box (n-nucleus q) *cur-style*))
         (sup-p (not (field-empty-p (n-supscr q))))
         (sub-p (not (field-empty-p (n-subscr q))))
         (s (and sup-p (clean-box (n-supscr q)
                                  (math-style-sup-style *cur-style*))))
         (u (and sub-p (clean-box (n-subscr q)
                                  (math-style-sub-style *cur-style*))))
         (shift-up 0) (shift-down 0) (col nil))
    (when s (incf (n-width s) +script-space+))
    (when u (incf (n-width u) +script-space+))
    (when s
      (setf shift-up (max (- (n-height y) (cur-param +param-sup1+))
                          (+ (n-depth s)
                             (floor (abs (cur-x-height)) 4)))))
    (when u
      (setf shift-down (max (+ (n-depth y) (cur-param +param-sub1+))
                            (- (n-height u)
                               (floor (abs (* (cur-x-height) 4)) 5)))))
    (when (and s u)
      ;; Keep the boxes from overlapping, as in TeX's sub/sup combination.
      (let ((clr (- (* 4 (cur-drt))
                    (- (- shift-up (n-depth s))
                       (- (n-height u) shift-down)))))
        (when (plusp clr)
          (incf shift-down clr))))
    (setf col
          (cond
            ((and s u)
             (let* ((w (max (n-width s) (n-width u)))
                    (box (hpack (nl s (new-kern (- (n-width s))) u)
                                w +exactly+)))
               (setf (n-shift s) (- shift-up)
                     (n-shift u) shift-down)
               (setf (n-width box) w
                     (n-height box) (max 0
                                         (+ (n-height s) shift-up)
                                         (- (n-height u) shift-down))
                     (n-depth box) (max 0
                                        (+ (n-depth u) shift-down)
                                        (- (n-depth s) shift-up)))
               box))
            (s (setf (n-shift s) (- shift-up)) s)
            (u (setf (n-shift u) shift-down) u)))
    (let ((box (hpack-natural (nl col y))))
      (setf (n-width box) (+ (n-width col) (n-width y))
            (n-height box) (max (n-height y) (n-height col))
            (n-depth box) (max (n-depth y) (n-depth col)))
      (setf (n-new-hlist q) box))))

;;; ---------------------------------------------------------------------------
;;; Negation overlay (engine extension)
;;; ---------------------------------------------------------------------------

(defun make-neg (q)
  "Draw a slash over the nucleus of Q, keeping the content's box dimensions."
  (let* ((x (clean-box (n-nucleus q) *cur-style*))
         (w (max 1 (n-width x)))
         (font (math-font-for *fonts* 0 *cur-size*))
         (slash (if (and font (char-exists-of font 47))
                    (char-box font 47)
                    (new-hlist)))
         (shift (floor w 2))
         (p (nl x (new-kern (- shift)) slash)))
    (setf (n-new-hlist q) (hpack p w +exactly+))))

;;; ---------------------------------------------------------------------------
;;; make_radical (tex.web L14476)
;;; ---------------------------------------------------------------------------

(defun make-radical (q)
  (let* ((x (clean-box (n-nucleus q) (math-style-cramped *cur-style*)))
         (drt (cur-drt))
         (x-height (cur-x-height))
         (clr (if (math-style-display-p *cur-style*)
                  (+ drt (floor (abs x-height) 4))
                  (+ drt (floor (abs drt) 4)))))
    (let* ((y (var-delimiter (n-left-delimiter q) *cur-size*
                             (+ (n-height x) (n-depth x) clr drt) *fonts*))
           (delta (- (n-depth y) (+ (n-height x) (n-depth x) clr))))
      (when (plusp delta) (incf clr (tex-half delta)))
      (setf (n-shift y) (- (+ (n-height x) clr)))
      (setf (n-link y) (overbar x clr (n-height y)))
      (setf (n-nucleus q) (make-sub-box-field (hpack-natural y))))))

;;; ---------------------------------------------------------------------------
;;; make_math_accent (tex.web L14498)
;;; ---------------------------------------------------------------------------

(defun skew-kern (font code)
  "The kern from character CODE to the font's skew character (slot 127),
from the TFM lig/kern table, or 0 (tex.web skew_char)."
  (when font
    (let ((entry (assoc (math-font-design-size font) *skew-kerns*)))
      (when entry (cdr (assoc code (cdr entry)))))))

(defparameter *accent-italic-skew* 13107
  "数学斜体（family 1）上帽子/横线的额外右移量，单位 sp（10pt 设计尺寸）。

TeX 用 TFM 的 skew char kern 把帽子推到字身的正上方；我们的 Unicode 数学字体没有
那张表，cmmi 的小写字母连 italic correction 也是 0（tftopl cmmi10：'a' 没有 CHARIC，
' A' 才有 KRN 0.13889 到 skew char）。而**画字**用的 Latin Modern Math 与**盒宽**用的
CM TFM 宽度 side bearing 不同，帽子只按 CM 宽度居中就落到字身左边（用户
2026-11-26 报「bar 的位置偏左」）。0.02 em ≈ 13107 sp 是第一档试探值；0 就是
0.8.0 的行为，想调就改这个数（正数右移）。")

(defun accent-skew (q)
  "tex.web make_math_accent <Compute the amount of skew>: the amount by which
the accent is skewed to the right of the accentee.

顺序：TFM 的 skew kern → 本字的 italic correction → 数学斜体的固定偏置
（*ACCENT-ITALIC-SKEW*）→ 0。前两项是 TeX 自己的规则；第三项补的是“盒宽用 CM
度量、字形用 Latin Modern Math 画”之间的 side bearing 差。"
  (if (field-math-char-p (n-nucleus q))
      (progn
        (fetch (field-value (n-nucleus q)))
        (or (skew-kern *cur-f* *cur-c*)
            (let ((italic (char-italic-of *cur-f* *cur-c*)))
              (and (plusp italic) italic))
            (and (= 1 (mc-family (field-value (n-nucleus q))))
                 *accent-italic-skew*)
            0))
      0))

(defun make-math-accent (q)
  (let ((a (n-accent-chr q)))
    (when (fetch a)
      (let* ((c *cur-c*) (f *cur-f*)
             (s (accent-skew q))          ; tex.web <Compute the amount of skew>
             (x (clean-box (n-nucleus q) (math-style-cramped *cur-style*)))
             (w (n-width x))
             (h (n-height x)))
        ;; <Switch to a larger accent if available and appropriate>
        (loop
          (let ((tag (font-char-tag f c)))
            (unless (eq tag :list) (return))
            (let ((y (font-rem-byte f c)))
              (unless (char-exists-of f y) (return))
              (when (> (char-width-of f y) w) (return))
              (setf c y))))
        (let* ((x-height (font-x-height f *fonts* *cur-size*))
               (delta (if (< h x-height) h x-height)))
          ;; <Swap the subscript and superscript into box x>
          (when (and (or (not (field-empty-p (n-supscr q)))
                         (not (field-empty-p (n-subscr q))))
                     (field-math-char-p (n-nucleus q)))
            (let* ((n (new-noad :ord))
                   ;; Moving the nucleus into a new noad must not drop the
                   ;; argument's editor source: the wrapper field is still the
                   ;; same accent nucleus, so the re-packed box keeps the path.
                   (nucleus (n-nucleus q))
                   (source (field-source nucleus)))
              (setf (n-nucleus n) nucleus
                    (n-supscr n) (n-supscr q)
                    (n-subscr n) (n-subscr q))
              (when source
                (setf (n-source n) source))
              (setf (n-supscr q) (make-empty-field)
                    (n-subscr q) (make-empty-field)
                    (n-nucleus q) (make-sub-mlist-field n))
              (setf (field-source (n-nucleus q)) source)
              (setf x (clean-box (n-nucleus q) *cur-style*))
              (incf delta (- (n-height x) h))
              (setf h (n-height x))))
          (let* ((y (char-box f c)))
            (setf (n-shift y) (+ s (tex-half (- w (n-width y)))))
            (setf (n-width y) 0)
            (let ((p (new-kern (- delta))))
              (setf (n-link p) x)
              (setf (n-link y) p))
            (let ((y (vpack-natural y)))
              (setf (n-width y) (n-width x))
              (when (< (n-height y) h)
                (let ((p (new-kern (- h (n-height y)))))
                  (setf (n-link p) (n-list y))
                  (setf (n-list y) p))
                (setf (n-height y) h))
              (setf (n-nucleus q) (make-sub-box-field y)))))))))

;;; ---------------------------------------------------------------------------
;;; make_fraction (tex.web L14583)
;;; ---------------------------------------------------------------------------

(defun make-fraction (q)
  (let* ((thickness (or (n-thickness q) (cur-drt)))
         (x (clean-box (n-numerator q) (math-style-num-style *cur-style*)))
         (z (clean-box (n-denominator q) (math-style-denom-style *cur-style*)))
         (shift-up 0) (shift-down 0) (clr 0) (delta 0))
    (if (< (n-width x) (n-width z))
        (setf x (rebox x (n-width z)))
        (setf z (rebox z (n-width x))))
    (if (math-style-display-p *cur-style*)
        (setf shift-up (cur-param +param-num1+)
              shift-down (cur-param +param-denom1+))
        (progn
          (setf shift-down (cur-param +param-denom2+))
          (setf shift-up (if (/= thickness 0)
                             (cur-param +param-num2+)
                             (cur-param +param-num3+)))))
    (if (= thickness 0)
        (progn
          (setf clr (* (if (math-style-display-p *cur-style*) 7 3) (cur-drt)))
          (setf delta (tex-half (- clr (- (- shift-up (n-depth x))
                                          (- (n-height z) shift-down)))))
          (when (plusp delta)
            (incf shift-up delta)
            (incf shift-down delta)))
        (progn
          (setf clr (* (if (math-style-display-p *cur-style*) 3 1) thickness))
          (setf delta (tex-half thickness))
          (let ((delta1 (- clr (- (- shift-up (n-depth x))
                                  (+ (cur-axis) delta))))
                (delta2 (- clr (- (- (cur-axis) delta)
                                  (- (n-height z) shift-down)))))
            (when (plusp delta1) (incf shift-up delta1))
            (when (plusp delta2) (incf shift-down delta2)))))
    (let ((v (new-vlist)))
      (setf (n-height v) (+ shift-up (n-height x))
            (n-depth v) (+ (n-depth z) shift-down)
            (n-width v) (n-width x))
      (if (= thickness 0)
          (let ((p (new-kern (- (- shift-up (n-depth x))
                                (- (n-height z) shift-down)))))
            (setf (n-link p) z)
            (setf (n-link x) p))
          (let* ((y (fraction-rule thickness))
                 (p2 (new-kern (- (- (cur-axis) delta)
                                  (- (n-height z) shift-down)))))
            (setf (n-link y) p2)
            (setf (n-link p2) z)
            (let ((p1 (new-kern (- (- shift-up (n-depth x))
                                   (+ (cur-axis) delta)))))
              (setf (n-link p1) y)
              (setf (n-link x) p1))))
      (setf (n-list v) x)
      (let* ((delim-target (if (math-style-display-p *cur-style*)
                               (cur-param +param-delim1+)
                               (cur-param +param-delim2+)))
             (left (var-delimiter (n-left-delimiter q) *cur-size*
                                  delim-target *fonts*))
             (right (var-delimiter (n-right-delimiter q) *cur-size*
                                   delim-target *fonts*)))
        (setf (n-link left) v)
        (setf (n-link v) right)
        (setf (n-new-hlist q) (hpack-natural left))))))

;;; ---------------------------------------------------------------------------
;;; make_op (tex.web L14679)
;;; ---------------------------------------------------------------------------

(defun make-op (q)
  (let ((delta 0))
    (when (and (not (eq (n-subtype q) :nolimits))
               (not (eq (n-subtype q) :limits))
               (math-style-display-p *cur-style*))
      (setf (n-subtype q) :limits))
    (if (field-math-char-p (n-nucleus q))
        (progn
          (fetch (field-value (n-nucleus q)))
          (when (and (math-style-display-p *cur-style*)
                     (eq (font-char-tag *cur-f* *cur-c*) :list))
            (let ((c (font-rem-byte *cur-f* *cur-c*)))
              (when (char-exists-of *cur-f* c)
                (setf *cur-c* c
                      (mc-code (field-value (n-nucleus q))) c))))
          (setf delta (char-italic-of *cur-f* *cur-c*))
          (let ((x (clean-box (n-nucleus q) *cur-style*)))
            (when (and (not (field-empty-p (n-subscr q)))
                       (not (eq (n-subtype q) :limits)))
              (decf (n-width x) delta))
            (setf (n-shift x)
                  (- (tex-half (- (n-height x) (n-depth x))) (cur-axis)))
            (setf (n-nucleus q) (make-sub-box-field x))))
        (setf delta 0))
    ;; TeX's \sum/\max default is \displaylimits: bounds above/below only in
    ;; display style.  In text/script (including a superscript) the same noad
    ;; uses ordinary side scripts; otherwise inline \max_k gets a huge depth.
    (when (and (eq (n-subtype q) :limits)
               (math-style-display-p *cur-style*))
      (make-op-with-limits q delta))
    ;; A :stack noad (overbrace/underbrace, above/below, overset/underset) has
    ;; no math-char nucleus to rebuild in the generic nucleus conversion, and
    ;; MAKE-OP only auto-builds limits in display style.  In text/script style
    ;; it therefore left N-NEW-HLIST nil and the whole cell vanished (a matrix
    ;; cell's overbrace had zero width and no source box; ME1.5, 2026-12-25).
    ;; Build the stack explicitly so the nucleus and its source path survive.
    (when (and (eq (n-type q) :stack)
               (null (n-new-hlist q)))
      (make-op-with-limits q delta))
    delta))

(defun make-op-with-limits (q delta)
  "tex.web <Construct a box with limits above and below it, skewed by delta>."
  (let* ((x (clean-box (n-supscr q) (math-style-sup-style *cur-style*)))
         (y (clean-box (n-nucleus q) *cur-style*))
         (z (clean-box (n-subscr q) (math-style-sub-style *cur-style*)))
         (v (new-vlist)))
    (setf (n-width v) (n-width y))
    (when (> (n-width x) (n-width v)) (setf (n-width v) (n-width x)))
    (when (> (n-width z) (n-width v)) (setf (n-width v) (n-width z)))
    (setf x (rebox x (n-width v))
          y (rebox y (n-width v))
          z (rebox z (n-width v)))
    (setf (n-shift x) (tex-half delta)
          (n-shift z) (- (n-shift x)))
    (setf (n-height v) (n-height y)
          (n-depth v) (n-depth y))
    ;; <Attach the limits to y and adjust height/depth>
    (if (field-empty-p (n-supscr q))
        (setf (n-list v) y)
        (let ((shift-up (max (- (cur-param +param-big-op-spacing3+) (n-depth x))
                             (cur-param +param-big-op-spacing1+))))
          (let ((p (new-kern shift-up)))
            (setf (n-link p) y)
            (setf (n-link x) p))
          (let ((p (new-kern (cur-param +param-big-op-spacing5+))))
            (setf (n-link p) x)
            (setf (n-list v) p))
          (incf (n-height v)
                (+ (cur-param +param-big-op-spacing5+)
                   (n-height x) (n-depth x) shift-up))))
    (if (field-empty-p (n-subscr q))
        nil
        (let ((shift-down (max (- (cur-param +param-big-op-spacing4+)
                                  (n-height z))
                               (cur-param +param-big-op-spacing2+))))
          (let ((p (new-kern shift-down)))
            (setf (n-link y) p)
            (setf (n-link p) z))
          (let ((p (new-kern (cur-param +param-big-op-spacing5+))))
            (setf (n-link z) p))
          (incf (n-depth v)
                (+ (cur-param +param-big-op-spacing5+)
                   (n-height z) (n-depth z) shift-down))))
    (setf (n-new-hlist q) v)))

;;; ---------------------------------------------------------------------------
;;; make_ord (tex.web L14759)
;;; ---------------------------------------------------------------------------

(defun make-ord (q)
  "tex.web make_ord. Our fonts carry no ligature/kern programs, so the only
observable effect is the math_char→math_text_char reclassification (which
suppresses the italic correction for text-font mid-word chars; harmless here
because the math fonts have space=0)."
  (when (and (field-empty-p (n-subscr q))
             (field-empty-p (n-supscr q))
             (field-math-char-p (n-nucleus q)))
    (let ((p (n-link q)))
      (when (and p (member (n-type p) '(:ord :op :bin :rel :open :close :punct))
                 (field-math-char-p (n-nucleus p))
                 (= (mc-family (field-value (n-nucleus p)))
                    (mc-family (field-value (n-nucleus q)))))
        (setf (n-nucleus q)
              (make-math-text-char-field (field-value (n-nucleus q))))))))

;;; ---------------------------------------------------------------------------
;;; make_scripts (tex.web L14884)
;;; ---------------------------------------------------------------------------

(defun make-scripts (q delta)
  (let ((p (n-new-hlist q))
        (shift-up 0) (shift-down 0))
    (if (or (char-node-p p)
            ;; A source-path container (:ord with a :sub-mlist nucleus) is
            ;; transparent for TeX's script shift: when it wraps exactly one
            ;; char noad, treat the base as that char.  Without this, every
            ;; subscripted char inside a sequence (e.g. |00\rangle_c) took the
            ;; box-base branch and added the char depth to the subscript shift.
            (and (eq (field-type (n-nucleus q)) :sub-mlist)
                 (let ((head (field-value (n-nucleus q))))
                   (and head (null (n-link head))
                        (field-math-char-p (n-nucleus head))))))
        (setf shift-up 0 shift-down 0)
        (let* ((z (hpack-natural p))
               (t-size (if (< *cur-style* script-style) script-size
                           script-script-size)))
          (setf shift-up (- (n-height z) (cur-param-at +param-sup-drop+ t-size))
                shift-down (+ (n-depth z) (cur-param-at +param-sub-drop+ t-size)))))
    (let ((x nil))
      (if (field-empty-p (n-supscr q))
          ;; <Construct a subscript box x when there is no superscript>
          (progn
            (setf x (clean-box (n-subscr q)
                               (math-style-sub-style *cur-style*)))
            (incf (n-width x) +script-space+)
            (setf shift-down (max shift-down (cur-param +param-sub1+)))
            (setf shift-down
                  (max shift-down
                       (- (n-height x)
                          (floor (abs (* (cur-x-height) 4)) 5))))
            (setf (n-shift x) shift-down))
          (progn
            ;; <Construct a superscript box x>
            (setf x (clean-box (n-supscr q)
                               (math-style-sup-style *cur-style*)))
            (incf (n-width x) +script-space+)
            (let ((clr (cond ((math-style-cramped-p *cur-style*)
                              (cur-param +param-sup3+))
                             ((math-style-display-p *cur-style*)
                              (cur-param +param-sup1+))
                             (t (cur-param +param-sup2+)))))
              (setf shift-up (max shift-up clr))
              (setf clr (+ (n-depth x)
                           (floor (abs (cur-x-height)) 4)))
              (setf shift-up (max shift-up clr)))
            (if (field-empty-p (n-subscr q))
                (setf (n-shift x) (- shift-up))
                ;; <Construct a sub/superscript combination box x>
                (let* ((y (clean-box (n-subscr q)
                                     (math-style-sub-style *cur-style*))))
                  (incf (n-width y) +script-space+)
                  (setf shift-down (max shift-down (cur-param +param-sub2+)))
                  (let ((clr (- (* 4 (cur-drt))
                                (- (- shift-up (n-depth x))
                                   (- (n-height y) shift-down)))))
                    (when (plusp clr)
                      (incf shift-down clr)
                      (setf clr (- (floor (abs (* (cur-x-height) 4)) 5)
                                   (- shift-up (n-depth x))))
                      (when (plusp clr)
                        (incf shift-up clr)
                        (decf shift-down clr))))
                  (setf (n-shift x) delta)
                  (let ((p (new-kern (- (- shift-up (n-depth x))
                                        (- (n-height y) shift-down)))))
                    (setf (n-link x) p)
                    (setf (n-link p) y))
                  (setf x (vpack-natural x))
                  (setf (n-shift x) shift-down)))))
      (cond ((null (n-new-hlist q)) (setf (n-new-hlist q) x))
            (t (setf (n-link (last-node (n-new-hlist q))) x))))))

;;; ---------------------------------------------------------------------------
;;; make_left_right (tex.web L15018)
;;; ---------------------------------------------------------------------------

(defun align-matrix-cell (box width align)
  "Put BOX in a column of WIDTH according to ALIGN (:LEFT/:CENTER/:RIGHT)."
  (case align
    (:left
     (hpack (nl box (new-glue +ss-glue+)) width +exactly+))
    (:right
     (hpack (nl (new-glue +ss-glue+) box) width +exactly+))
    (t (rebox box width))))

(defun grid-rule-thickness ()
  "Default grid rule thickness: 0.4pt (LaTeX's \\arrayrulewidth) at this size."
  (max 1 (round (cur-param +param-quad+) 25)))

(defun grid-rule-kinds (rules)
  "Expand the ARRAY* :RULES shorthand into the individual rule kinds."
  (case rules
    ((nil :none) '())
    (:rows '(:between-rows))
    (:columns '(:between-columns))
    (:all '(:top :bottom :between-rows :between-columns))
    (t (if (listp rules) rules '()))))

(defun make-grid-vrule (width height depth)
  "A vertical rule of WIDTH spanning HEIGHT/DEPTH (the row's box)."
  (let ((rule (new-rule height depth)))
    (setf (n-width rule) width)
    rule))

(defun make-grid-hrule (width thickness)
  "A horizontal rule of WIDTH and THICKNESS (height), like \\hline."
  (let ((rule (new-rule thickness 0)))
    (setf (n-width rule) width)
    rule))

(defun span-at (spans row column)
  "The COL-SPAN starting at (ROW, COLUMN), or NIL."
  (loop for (r c col-span) in spans
        when (and (= r row) (= c column)) return col-span))

(defun covered-by-span-p (spans row column)
  "True when COLUMN lies inside another cell's column span on ROW."
  (loop for (r c col-span) in spans
        thereis (and (= r row) (< c column) (< column (+ c col-span)))))

(defun span-starts-at-p (spans row column)
  (not (null (span-at spans row column))))

(defun grid-column-lines (col-widths gap rule-width pad hidden-p)
  "X of every internal column boundary, measured from the grid box's left edge.

LAYOUT-GRID lays a row out as [kern pad][cell][kern gap][rule][cell]…[kern pad],
so boundary K sits one pad plus K columns plus K gaps in; the line goes through
the middle of the rule when there is one, else through the middle of the gap.
HIDDEN-P reports a boundary swallowed by a column span (nothing is drawn there)."
  (let ((x pad) (lines nil) (last (1- (length col-widths))))
    (loop for width in col-widths
          for column from 0
          do (incf x width)
             (when (< column last)
               (unless (funcall hidden-p column)
                 (push (if (plusp rule-width)
                           (+ x gap (floor rule-width 2))
                           (+ x (floor gap 2)))
                       lines))
               (incf x (+ gap rule-width))))
    (nreverse lines)))

(defun grid-row-lines (box)
  "Y of every internal row boundary of the grid vlist BOX, down from its top.

Same rule as the columns: the middle of the gap between two rows, which is the
centre of the rule when one is drawn there."
  (let ((y 0) (bands nil))
    (loop for node = (n-list box) then (n-link node)
          while node
          do (case (n-type node)
               (:hlist
                (push (cons y (+ y (n-height node) (n-depth node))) bands)
                (incf y (+ (n-height node) (n-depth node))))
               (:kern (incf y (n-width node)))
               (t (incf y (+ (n-height node) (n-depth node))))))
    (let ((bands (nreverse bands)))
      (loop for (above below) on bands
            while below
            collect (floor (+ (cdr above) (car below)) 2)))))

(defun grid-vertical-extent (items)
  "How far down ITEMS reach from the top of the first one (a vertical list).
A kern's vertical size is its width, a glue's is its natural width."
  (let ((total 0))
    (dolist (item items)
      (incf total
            (case (n-type item)
              (:kern (n-width item))
              (:glue (glue-width (n-glue item)))
              (t (+ (n-height item) (n-depth item))))))
    total))

(defun layout-grid (cell-boxes aligns
                    &key (colsep 0.5) (rowsep 0.5) (rules :none) spans
                      (vertical :pad) (jot 0) baseline-skip
                      strut-height strut-depth)
  "Engine extension (not tex.web): lay out row/cell boxes as a grid.

CELL-BOXES is a list of rows, each a list of already-typeset cell boxes; ALIGNS
is the per-column alignment.  COLSEP/ROWSEP are multiples of a quad (0.5 is the
historical quad/2).  RULES is :NONE/:ROWS/:COLUMNS/:ALL or a list of :TOP
:BOTTOM :HEADER :BETWEEN-ROWS :BETWEEN-COLUMNS; vertical rules sit at column
boundaries, horizontal rules are vlist children between rows.  SPANS is a list
of (ROW COL COL-SPAN) for AT1.4's column spans: the cell at (ROW COL) is widened
to cover COL-SPAN columns, the covered cells in that row are omitted, and the
internal gap/rule is folded into the merged width.  The defaults (colsep 0.5,
rowsep 0.5, :NONE) reproduce the original MAKE-MATRIX geometry exactly.
VERTICAL :BASELINE switches from the historical top/bottom pad to TeX's
interline glue: each row gets a strut, and the gap between rows is
max(baselineskip - depth - height, lineskip) + JOT (JOT in quad units)."
  (let* ((kinds (grid-rule-kinds rules))
         (vertical-p (member :between-columns kinds))
         (between-rows-p (member :between-rows kinds))
         (header-p (member :header kinds))
         (top-p (member :top kinds))
         (bottom-p (member :bottom kinds))
         (spans (sort (copy-list spans) #'< :key #'first))
         (nrows (max (length cell-boxes)
                     (1+ (or (loop for span in spans maximize (first span)) 0))))
         (ncols (max (length aligns)
                     (or (reduce #'max cell-boxes :key #'length
                                 :initial-value 0)
                         0)
                     (or (loop for span in spans
                               maximize (+ (second span) (third span)))
                         0)))
         (rule-width (grid-rule-thickness))
         (gap (max 0 (round (* (cur-param +param-quad+) colsep))))
         (row-gap (max 0 (round (* (cur-param +param-quad+) rowsep))))
         (baseline-p (member vertical '(:baseline :cases)))
         (baseline-skip (and baseline-p
                            (round (* (cur-param +param-quad+)
                                      (or baseline-skip 1.2)))))
         (line-skip (and baseline-p
                         (round (* (cur-param +param-quad+) 0.1))))
         (strut-height (and baseline-p
                            (round (* (cur-param +param-quad+)
                                      (or strut-height
                                          (if (eq vertical :cases) 1.02 0.85))))))
         (strut-depth (and baseline-p
                           (round (* (cur-param +param-quad+)
                                     (or strut-depth
                                         (if (eq vertical :cases) 0.42 0.35))))))
         (jot-width (and baseline-p
                         (round (* (cur-param +param-quad+) jot))))
         (vertical-pad (if baseline-p 0 (floor gap 2)))
         (side-pad (if baseline-p 0 (floor gap 2)))
         (col-widths (loop for column below ncols
                           collect (let ((width 0))
                                     (loop for row in cell-boxes
                                           for r from 0
                                           do (let ((cell (nth column row)))
                                                (unless (and cell
                                                             (span-starts-at-p spans r column))
                                                  (when cell
                                                    (setf width (max width
                                                                     (n-width cell)))))))
                                     width)))
         (merged-width
           (lambda (column col-span)
             (+ (loop for c from column below (min ncols (+ column col-span))
                      sum (nth c col-widths))
                (* gap (max 0 (1- col-span)))
                (if vertical-p (* rule-width (max 0 (1- col-span))) 0)))))
    ;; Widen the spanned columns so a merged cell never overlaps its neighbours.
    (dolist (span spans)
      (destructuring-bind (row column col-span) span
        (declare (ignore row))
        (let* ((cell (nth column (nth row cell-boxes)))
               (last-column (min (1- ncols) (+ column col-span -1)))
               (available (funcall merged-width column col-span)))
          (when (and cell (> (n-width cell) available))
            (incf (nth last-column col-widths)
                  (- (n-width cell) available))))))
    (let* ((pad (floor gap 2))
           (total-width (+ (reduce #'+ col-widths :initial-value 0)
                           (* gap (max 0 (1- ncols)))
                           (if vertical-p (* rule-width (max 0 (1- ncols))) 0)
                           side-pad side-pad))
           (row-boxes
             (loop for row in cell-boxes
                   for r from 0
                   collect
                   (let ((segments nil))
                     ;; Group the row into emitted segments: a normal/covered cell
                     ;; is one column wide, a spanning cell is several columns
                     ;; whose internal gap and rule disappear into the merge.
                     (loop with column = 0
                           while (< column ncols)
                           do (cond
                                ((covered-by-span-p spans r column)
                                 (incf column))
                                ((span-at spans r column)
                                 (let ((col-span (span-at spans r column)))
                                   (push (align-matrix-cell
                                          (or (nth column row) (new-hlist))
                                          (funcall merged-width column col-span)
                                          (or (nth column aligns) :center))
                                         segments)
                                   (incf column col-span)))
                                (t
                                 (push (align-matrix-cell
                                        (or (nth column row) (new-hlist))
                                        (nth column col-widths)
                                        (or (nth column aligns) :center))
                                       segments)
                                 (incf column))))
                     (setf segments (nreverse segments))
                     (let* ((height (reduce #'max segments :key #'n-height
                                            :initial-value 0))
                            (depth (reduce #'max segments :key #'n-depth
                                           :initial-value 0))
                            (height (if baseline-p
                                        (max height strut-height)
                                        height))
                            (depth (if baseline-p
                                       (max depth strut-depth)
                                       depth))
                            ;; A vertical rule covers the row plus the air the pad
                            ;; kerns leave, so it reaches the frame.
                            (rule-span (+ pad height depth pad))
                            (items (and (plusp side-pad)
                                        (list (new-kern side-pad)))))
                       (loop for cell in segments
                             for index from 0
                             do (when (plusp index)
                                  (when (plusp gap)
                                    (setf items (nconc items
                                                       (list (new-kern gap)))))
                                  (when vertical-p
                                    (setf items
                                          (nconc items
                                                 (list (make-grid-vrule
                                                        rule-width pad rule-span))))))
                                (setf items (nconc items (list cell))))
                       (when (plusp side-pad)
                         (setf items (nconc items (list (new-kern side-pad)))))
                       (let ((row-box (hpack-natural (apply #'nl items))))
                         (when baseline-p
                           (setf (n-height row-box) height
                                 (n-depth row-box) depth))
                         row-box)))))
           (thickness (grid-rule-thickness))
           (items nil))
      (when top-p
        (setf items (nconc items (list (make-grid-hrule total-width thickness)))))
      (loop for row-box in row-boxes
            for index from 0
            do (setf items (nconc items (list row-box)))
               (when (< index (1- nrows))
                 (let ((row-kern
                         (if baseline-p
                             (let* ((next (nth (1+ index) row-boxes))
                                    (natural (- baseline-skip
                                                (n-depth row-box)
                                                (n-height next))))
                               (+ (if (>= natural 0)
                                      natural
                                      line-skip)
                                  jot-width))
                             row-gap)))
                   (when (plusp row-kern)
                     (setf items (nconc items (list (new-kern row-kern))))))
                 (when (or between-rows-p (and header-p (zerop index)))
                   (setf items
                         (nconc items
                                (list (make-grid-hrule total-width thickness)))))))
      (when bottom-p
        (setf items (nconc items (list (make-grid-hrule total-width thickness)))))
      (let* ((content-total (grid-vertical-extent items))
             (content-height (n-height (first items)))
             (box (vpack-natural
                   (apply #'nl
                          (cons (new-kern vertical-pad)
                                (append items (list (new-kern vertical-pad))))))))
        ;; In the historical :PAD mode the half-colsep air lives *inside* the box:
        ;; a kern before the first row and one after the last.  In :BASELINE mode
        ;; the strut and interline glue own the vertical extent, so those outer
        ;; kerns are zero.  Height and depth are set by hand because a vlist that
        ;; starts with a kern reports height 0, and a vpack's own depth is its last
        ;; item's depth, which stops short once kerns sit between the rows.
        (setf (n-height box) (+ content-height vertical-pad)
              (n-depth box) (+ (- content-total content-height) vertical-pad))
        ;; The editor's grid overlay reads its lines from here (FORMULA-GRID-BOXES):
        ;; the layout is the only place that knows where a boundary really is.
        (setf (n-grid box)
              (list :column-lines
                    (grid-column-lines
                      col-widths gap (if vertical-p rule-width 0) side-pad
                     ;; 被跨列格吞掉的边界不是边界（那一行里没有线）。
                     (lambda (column)
                       (some (lambda (span)
                               (destructuring-bind (r c col-span) span
                                 (declare (ignore r))
                                 (and (<= c column) (< column (+ c col-span -1)))))
                             spans)))
                    :row-lines (grid-row-lines box)
                    :pad side-pad))
        box))))

(defun make-matrix (q)
  "Engine extension (not tex.web): lay out row/cell mlists as a grid.
The grid geometry (column widths, spacing, rules, the air above and below) lives
in LAYOUT-GRID; this method only handles the math-specific parts: cell style and
\\vcenter -- the shift that puts the grid on the math axis."
  (let* ((cell-style (if (eq (n-matrix-cell-style q) :inline)
                         text-style
                         *cur-style*))
         (cell-boxes
           (mapcar (lambda (row)
                     (mapcar (lambda (cell)
                               (hpack-natural
                                (mlist-to-hlist cell cell-style *fonts*)))
                             row))
                   (n-list q)))
        (box (layout-grid cell-boxes (n-matrix-align q)
                           :colsep (n-matrix-colsep q)
                           :rowsep (n-matrix-rowsep q)
                           :rules (n-matrix-rules q)
                           :vertical (n-matrix-vertical q)
                           :jot (n-matrix-jot q)
                           :baseline-skip (n-matrix-baseline-skip q)
                           :strut-height (n-matrix-strut-height q)
                           :strut-depth (n-matrix-strut-depth q)
                           :spans (n-matrix-spans q))))
    ;; plain TeX typesets \matrix as \vcenter{...}: the grid sits on the math axis
    ;; through a shift_amount, NOT by rewriting its height/depth.  Rewriting them
    ;; (the old code) left the rows outside the box -- a vpack's reference point is
    ;; its last row, so "axis-centred" numbers describe a box the rows do not fill,
    ;; and the nested cases of (6) poked 3pt above their frame while the frame sat
    ;; 5pt too low (user 2026-12-05).  In the historical :PAD mode the air above
    ;; the first row and below the last is LAYOUT-GRID's pad kerns, inside the box,
    ;; so \left/\right still grows the fences for it.  :BASELINE uses row struts and
    ;; TeX interline glue instead.
    (setf (n-shift box)
          (- (tex-half (- (n-height box) (n-depth box))) (cur-axis)))
    (setf (n-new-hlist q) box)))

(defun make-left-right (q style max-d max-h)
  "Construct a \\left/\\right delimiter of the required size; return the
spacing type (4 for \\left, 5 for \\right)."
  (let* ((cur-size (math-style-size-code style))
         (delta2 (+ max-d (math-font-param-at-size *fonts*
                                                   +param-axis-height+
                                                   cur-size)))
         (delta1 (- (+ max-h max-d) delta2)))
    (when (> delta2 delta1) (setf delta1 delta2))
    (let ((delta (* (floor delta1 500) +delimiter-factor+)))
      (setf delta2 (- (+ delta1 delta1) +delimiter-shortfall+))
      (when (< delta delta2) (setf delta delta2))
      (setf (n-new-hlist q)
            (var-delimiter (case (n-type q)
                             (:left (n-left-delimiter q))
                             (:right (n-right-delimiter q))
                             (:mid (n-left-delimiter q)))
                           cur-size delta *fonts*))
      (case (n-type q) (:left 4) (:right 5) (:mid 0)))))

(defun fixed-delimiter-maxima (info)
  "Return (max-h . max-d) for a fixed-size delimiter INFO.

T keeps the old natural-size fixed delimiter.  A number is a
multiple of TeX's \\big@size, which is 1.2 times the current math font size
(the MathstrutBox height+depth of the current style)."
  (cond
    ((eq info t) (cons 0 0))
    ((numberp info)
     (let* ((font (math-font-for *fonts* 0 *cur-size*))
            (size (and font (math-font-size font)))
            (target (and size
                         (plusp size)
                         (round (* size 6/5 info)))))
       (if target
           ;; \big@size 的 vbox 是用 \vcenter 放在数学轴上的：高度和深度
           ;; 的总和是 target，但高度比深度大 2*axis（TeXbook 的
           ;; \vcenter to 12pt 得到 h=8.5,d=3.5，而不是 6/6）。
           (let ((half (floor target 2))
                 (axis (cur-axis)))
             (cons (+ half axis) (- half axis)))
           (cons 0 0))))
    (t (cons 0 0))))

;;; ---------------------------------------------------------------------------
;;; Source wrappers around accents
;;; ---------------------------------------------------------------------------

(defun accent-script-target (q)
  "The accent/char noad under an ORD source-wrapper chain, or NIL.
The editor's source wrapper is an ORD noad around a one-noad sub-mlist.  Its
scripts sit outside the atom: an accent then misses MAKE-MATH-ACCENT's script
swap, and a char/wrapper base loses the char-node script metrics.  The formula
tree (and its click paths) stays intact: the mlist pass only moves the script
fields onto the inner atom before typesetting."
  (cond
    ((eq (n-type q) :accent) q)
    ;; An ordinary char base is the other script-swap target: a source wrapper
    ;; around `|`/`x` must not make the superscript see a tall hlist base and
    ;; switch the script digit to text size.
    ((and (eq (n-type q) :ord)
          (field-math-char-p (n-nucleus q)))
     q)
    ((and (eq (n-type q) :ord)
          (eq (field-type (n-nucleus q)) :sub-mlist))
     (let ((inner (field-value (n-nucleus q))))
       (when (and inner (null (n-link inner)))
         (accent-script-target inner))))
    (t nil)))

(defun absorb-accent-scripts (q)
  "Move Q's script fields onto the accent noad under it, if any."
  (let ((target (accent-script-target q)))
    ;; When the source wrapper and the inner atom are different editor cells,
    ;; moving the script inward makes the inner cell's box cover the script
    ;; too (FORMULA-SOURCE-BOX then returns the base+script box for the atom,
    ;; and click/caret hit the script).  Keep the source hierarchy intact;
    ;; the wrapper still attaches the scripts through MAKE-SCRIPTS.
    (when (and target (not (eq target q))
               (or (null (n-source q))
                   (null (n-source target))
                   (equal (n-source q) (n-source target))))
      (when (and (not (field-empty-p (n-supscr q)))
                 (field-empty-p (n-supscr target)))
        (setf (n-supscr target) (n-supscr q)
              (n-supscr q) (make-empty-field)))
      (when (and (not (field-empty-p (n-subscr q)))
                 (field-empty-p (n-subscr target)))
        (setf (n-subscr target) (n-subscr q)
              (n-subscr q) (make-empty-field))))))

;;; ---------------------------------------------------------------------------
;;; mlist_to_hlist (tex.web L14279)
;;; ---------------------------------------------------------------------------

(defun mlist-to-hlist (mlist style fonts &optional (penalties nil))
  "tex.web mlist_to_hlist: convert MLIST to an hlist node list. STYLE is the
initial math style; FONTS is the math-font vector. Returns the hlist head."
  ;; Bind *cur-size* / *cur-mu* too: set-up-cur-size mutates them, and TeX
  ;; restores cur_style/cur_size after every recursive mlist_to_hlist
  ;; (tex.web clean_box L14190, sub_mlist L14851). Without the binding a
  ;; nested (script-size) call would leak its size into the caller.
  (let ((*fonts* fonts) (*cur-style* style)
        (*cur-size* text-size) (*cur-mu* 65536))
    (set-up-cur-size)
    (let ((result (mlist-to-hlist-body mlist penalties)))
      result)))

(defun mlist-to-hlist-body (mlist penalties)
  (let ((q mlist) (r nil) (r-type :op)
        (initial-style *cur-style*))
    ;; ---------------------------------------------------------------- pass 1
    (loop while q do
      (let ((delta 0))
        (absorb-accent-scripts q)
        (tagbody
         reswitch
          (case (n-type q)
            (:bin
             (when (member r-type '(:bin :op :rel :open :punct :left))
               (setf (n-type q) :ord)
               (go reswitch)))
            ((:rel :close :punct :right)
             (when (eq r-type :bin) (setf (n-type r) :ord))
             (when (eq (n-type q) :right) (go done-with-noad)))
            ((:left :mid) (go done-with-noad))
            (:fraction (make-fraction q) (go check-scripts))
            (:op
             (setf delta (make-op q))
             ;; MAKE-OP only builds above/below limits in display style.  In
             ;; text/script the still-:limits noad must fall through to
             ;; CHECK-SCRIPTS so its side scripts are actually attached.
             (when (and (eq (n-subtype q) :limits)
                        (math-style-display-p *cur-style*))
               (go check-dimensions)))
            (:ord (make-ord q))
            (:stack (setf delta (make-op q)) (go check-dimensions))
            (:neg (make-neg q) (go check-scripts))
            (:prescript (make-prescript q) (go check-dimensions))
            (:styled
             (setf (n-new-hlist q) (clean-box (n-nucleus q) (n-subtype q)))
             (go check-scripts))
            (:boxed (make-boxed q) (go check-scripts))
            (:wide (make-wide q) (go check-scripts))
            (:cancel (make-cancel q) (go check-scripts))
            (:color
             (let ((box (clean-box (n-nucleus q) *cur-style*)))
               (setf (n-ink box) (n-ink q)
                     (n-new-hlist q) box))
             (go check-scripts))
            (:phantom
             (let ((box (clean-box (n-nucleus q) *cur-style*)))
               ;; \hphantom keeps the width and discards height/depth (the
               ;; vertical dimensions are smashed, as LaTeX's \hphantom does).
               (setf (n-ink box) :phantom
                     (n-height box) 0
                     (n-depth box) 0
                     (n-new-hlist q) box))
             (go check-scripts))
            (:vphantom
             (let ((box (clean-box (n-nucleus q) *cur-style*)))
               ;; \vphantom keeps height/depth, discards width (invisible).
               (setf (n-ink box) :phantom
                     (n-width box) 0
                     (n-new-hlist q) box))
             (go check-scripts))
            (:smash
             (let ((box (clean-box (n-nucleus q) *cur-style*)))
               ;; \smash keeps width and ink, discards height/depth.
               (setf (n-height box) 0
                     (n-depth box) 0
                     (n-new-hlist q) box))
             (go check-scripts))
            (:overbrace (make-brace q nil) (go check-scripts))
            (:underbrace (make-brace q t) (go check-scripts))
            (:inner
             (setf (n-new-hlist q) (clean-box (n-nucleus q) *cur-style*))
             (go check-scripts))
            (:open nil)
            (:radical (make-radical q))
            (:over (make-over q))
            (:under (make-under q))
            (:accent (make-math-accent q))
            (:vcenter (make-vcenter q))
            (:matrix (make-matrix q) (go check-scripts))
            (:style
             (setf *cur-style* (n-subtype q))
             (set-up-cur-size)
             (go done-with-node))
            ((:rule :placeholder)
             (go done-with-node))
            ((:penalty :glue :kern :insert :mark :adjust :whatsit :disc)
             (go done-with-node))
            (t (error "mlist_to_hlist: unexpected node type ~S" (n-type q))))
          ;; <Convert nucleus(q) to an hlist and attach the sub/superscripts>
          (case (field-type (n-nucleus q))
            ((:math-char :math-text-char)
             (fetch (field-value (n-nucleus q)))
             (if *cur-i*
                 (let ((p (new-char *cur-f* *cur-c*)))
                   (setf (n-host-text p) (n-host-text q))
                   (setf delta (char-italic-of *cur-f* *cur-c*))
                   (when (and (eq (field-type (n-nucleus q)) :math-text-char)
                              (font-space-nonzero *cur-f*))
                     (setf delta 0))
                   (if (n-smash q)
                       (let ((box (char-box *cur-f* *cur-c*)))
                         (when (and (n-host-text q) (n-list box))
                           (setf (n-host-text (n-list box)) t))
                         (setf (n-height box) 0
                               (n-depth box) 0
                               delta 0
                               (n-new-hlist q) box))
                       (progn
                         (when (and (field-empty-p (n-subscr q)) (/= delta 0))
                           (setf (n-link p) (new-kern delta))
                           (setf delta 0))
                         (setf (n-new-hlist q) p))))
                 (setf (n-new-hlist q) nil)))
            (:empty (setf (n-new-hlist q) nil))
            (:sub-box (setf (n-new-hlist q) (field-value (n-nucleus q))))
            (:sub-mlist
             (setf (n-new-hlist q)
                   (hpack-natural (mlist-to-hlist (field-value (n-nucleus q))
                                                  *cur-style* *fonts*)))))
         check-scripts
          (when (and (field-empty-p (n-subscr q))
                     (field-empty-p (n-supscr q)))
            (go check-dimensions))
          (make-scripts q delta)
         check-dimensions
          ;; 尺寸留在 noad 上：`\left...\right` 的定界符在 pass 2 里按**自己这一组**
          ;; 的最大高度/深度定大小（见 %FENCE-GROUP-MAXIMA），要用到它。
          (let ((z (hpack-natural (n-new-hlist q))))
            (setf (n-height q) (n-height z)
                  (n-depth q) (n-depth z)))
         done-with-noad
          (setf r q r-type (n-type r))
          (go done-with-node)
         done-with-node
          (setf q (n-link q)))))
    ;; <Convert a final bin_noad to an ord_noad>
    (when (eq r-type :bin) (setf (n-type r) :ord))
    ;; ---------------------------------------------------------------- pass 2
    (mlist-second-pass mlist penalties initial-style)))

;;; ---------------------------------------------------------------------------
;;; Second pass: remove noads, insert spacing/penalties, build left/right
;;; ---------------------------------------------------------------------------

(defun append-output (tail node)
  "Link NODE after sentinel TAIL; return the new tail. NODE's own link is
cleared (tex.web: link(p):=q; p:=q; link(p):=null)."
  (setf (n-link tail) node)
  node)

(defun fence-scripts-p (noad)
  "True when the right noad of a \\left...\\right group carries scripts."
  (or (not (field-empty-p (n-supscr noad)))
      (not (field-empty-p (n-subscr noad)))))

(defun script-fence-group (begin end q)
  "Pack BEGIN..END (the left delimiter, content and right delimiter) into one
box and make Q's sub/superscripts on it; return the box.

TeX's \\left scanner builds an inner_noad, so a script after \\right attaches
to the whole group.  This engine keeps left_noad ... right_noad; without this
step the script saved on the right noad was never used and `(a+b)^2` rendered
as `(a+b)`."
  (setf (n-link end) nil)
  (let ((box (hpack-natural begin)))
    (let ((wrapper (inner-noad (make-empty-field))))
      (setf (n-new-hlist wrapper) box
            (n-supscr wrapper) (n-supscr q)
            (n-subscr wrapper) (n-subscr q))
      (make-scripts wrapper 0)
      (n-new-hlist wrapper))))

(defun %fence-group-maxima (left)
  "LEFT（`:LEFT` noad）到它配对的那个 `:RIGHT` 之间的最大高度与深度。

tex.web 的 mlist_to_hlist 是按「`\\left` 到 `\\right` 之间」的内容给每对定界符定
大小的，不是按整条 mlist：`(x) + a/b` 的圆括号只围住 x，不跟着分式长高。以前这里
用的是整条 mlist 的最大值，同一公式里任何一处更高的东西都会把每一对定界符一起
撑成生长定界符（CM 的生长定界符笔画细），于是只有小字形的那条公式看上去括号更粗
（用户 2026-12-04 报「(5) 的方括号比 (3,4) 的粗」）。

嵌套的组按自己的边界算：它们自己的定界符 noad 没有尺寸，组里更高的内容仍然算进
外层（内容本来就都在这一段里），所以外层不会被算小。"
  (loop with q = (n-link left)
        with depth = 1
        with max-h = 0
        with max-d = 0
        while q
        do (case (n-type q)
             (:left (incf depth))
             (:right
              (decf depth)
              (when (zerop depth)
                (return (values max-h max-d)))))
           (unless (member (n-type q) '(:left :mid :right))
             (setf max-h (max max-h (n-height q))
                   max-d (max max-d (n-depth q))))
           (setf q (n-link q))
        ;; 没有配对的 `\right`（输入到一半的公式里就有 `(LDELIM "(")`）：按这一路
        ;; 已经量到的最大高度/深度算，别把 NIL 交给 MAKE-LEFT-RIGHT。
        finally (return (values max-h max-d))))

(defun mlist-second-pass (mlist penalties initial-style)
  (let ((head (new-hlist))           ; tex.web temp_head
        (tail nil)
        (q mlist)
        (r-type -1)                  ; -1 = no preceding noad (tex.web r_type:=0)
        (style initial-style)
        ;; Output tail just before each open \left, innermost first; a \right
        ;; with scripts wraps everything back to its \left into one inner box.
        (left-tails '())
        ;; 每一层打开的 \left 那一组自己的 (max-h . max-d)，最内层在前。
        (fence-maxes '()))
    (setf tail head)
    (let ((*cur-style* style) (*cur-size* text-size) (*cur-mu* 65536))
      (set-up-cur-size)
      (loop while q do
        (cond
          ((eq (n-type q) :style)
           (setf *cur-style* (n-subtype q))
           (set-up-cur-size)
           (setf q (n-link q)))
          ((not (noad-p q))
           (let ((next (n-link q)))
             (setf tail (append-output tail q))
             (setf (n-link tail) nil)
             (setf q next)))
          (t
           (let ((noad-class 0) (pen +inf-penalty+))
             (case (n-type q)
               ((:op :open :close :punct :inner) (setf noad-class (noad-type-index q)))
               (:bin (setf noad-class 2 pen +bin-op-penalty+))
               (:rel (setf noad-class 3 pen +rel-penalty+))
               ((:ord :vcenter :over :under :radical :fraction :accent :matrix) nil)
               ((:left :right :mid)
                ;; 这一对定界符按自己那一段内容的最高/最深定大小；`:MID` 属于当前
                ;; 这一组，用同一对数字。
                 (let* ((info (n-info q))
                        (fixed (not (eql info 0)))
                        (fixed-maxima (and fixed
                                           (fixed-delimiter-maxima info)))
                        ;; 固定尺寸定界符：T 是最小字形，数字是 \big@size 倍数；
                        ;; 不按内容高度长高，分组栈照常压/弹，保证配对不错位。
                        (maxima
                          (case (n-type q)
                            (:left
                             (multiple-value-bind (group-h group-d)
                                 (%fence-group-maxima q)
                               (let ((m (if fixed-maxima fixed-maxima
                                            (cons group-h group-d))))
                                 (push m fence-maxes)
                                 m)))
                            (:right
                             (let ((top (pop fence-maxes)))
                               (if fixed-maxima fixed-maxima
                                   (or top (cons 0 0)))))
                            (t (if fixed-maxima fixed-maxima
                                   (or (first fence-maxes) (cons 0 0)))))))
                  (setf noad-class
                        (make-left-right q style (cdr maxima) (car maxima)))))
               (t (setf noad-class 0)))
             ;; <Append inter-element spacing based on r_type and t>
             (when (>= r-type 0)
               (let ((code (aref *math-spacing-codes* r-type noad-class)))
                 (multiple-value-bind (mu stretch shrink)
                     (spacing-code->glue-mu code *cur-style*)
                   (when (plusp mu)
                     (let ((g (make-glue-spec (* mu *cur-mu*)
                                              (* stretch *cur-mu*)
                                              (* shrink *cur-mu*))))
                       (setf tail (append-output tail (new-glue g))))))))
             (when (eq (n-type q) :left)
               (push tail left-tails))
             ;; <Append any new_hlist entries for q, and penalties>
             (let ((nh (n-new-hlist q)))
               (when nh
                 (when (n-source q)
                   (setf (n-source nh) (n-source q)))
                 (setf (n-link tail) nh)
                 (setf tail (last-node nh))
                 (setf (n-link tail) nil)))
             (when (eq (n-type q) :right)
               (let ((left-tail (pop left-tails)))
                 (when (and left-tail (fence-scripts-p q))
                   (let ((begin (n-link left-tail)))
                     (when begin
                       (let ((box (script-fence-group begin tail q)))
                         (setf (n-link left-tail) box
                               tail (last-node box))))))))
             (when (and penalties (n-link q) (< pen +inf-penalty+))
               (let ((next-type (n-type (n-link q))))
                 (unless (or (eq next-type :penalty) (eq next-type :rel))
                   (setf tail (append-output tail (new-penalty pen))))))
             (setf r-type noad-class)
             (setf q (n-link q)))))))
    (n-link head)))

;;; ---------------------------------------------------------------------------
;;; Public entry points
;;; ---------------------------------------------------------------------------

(defun mlist-to-box (mlist style fonts &optional (penalties nil))
  "Convert MLIST to a single hlist box (hpack the mlist_to_hlist result)."
  (hpack-natural (mlist-to-hlist mlist style fonts penalties)))
