;;;; formulas-extended.lisp -- deeper formula gallery
;;;;
;;;; Where a test pins an exact (width height depth) triple it is the value
;;;; real TeX produces for the same source (checked with
;;;; \number\wd/\ht/\dp of \hbox{$\displaystyle ...$}); those exact triples
;;;; live in snapshots.lisp.  The tests here assert structure and TeX rules:
;;;; spacing classes, style-dependent parameters, growing delimiters, script
;;;; size degradation.

(in-package :eikonal.math.typesetting.tests)

(in-suite :typesetting/formulas)

(test formula-integral-definite
  "\\int_0^1 x^2 dx: \\int is \\nolimits, so 0 and 1 are side scripts; the
following Ord gets exactly one thin space (op->ord = 3mu, tex.web math_spacing
L15064), and the integral keeps its own height."
  (let* ((bare (typeset-mlist (mseq (mop 3 82 :limits :nolimits))))
         (box (typeset-mlist
               (mseq (mop 3 82 :limits :nolimits
                          :sup (mseq (mchr 0 49))
                          :sub (mseq (mchr 0 48)))
                     (math-tree-to-mlist (make-superscript-tree (tree-char 1 120)
                                                                (tree-char 0 50)))
                     (mchr 1 100)
                     (mchr 1 120))))
         (glues (collect-nodes box :glue)))
    (is (= 1 (length glues)) "op->ord is the only inter-atom space")
    (is (= (* 3 (cur-mu-at display-style)) (glue-width (n-glue (first glues)))))
    (is (> (n-width box) (n-width bare)))
    (is (> (n-height box) (n-height bare)))
    (is (svg-well-formed-p (render-to-svg box)))))

(test formula-continued-fraction
  "1/(1/(1/2)): every \\over adds a rule; the depth and width grow with the
nesting while the top line stays put (its height is \\num1 + h(1))."
  (let ((c1 (typeset-tree (make-fraction-tree (tree-char 0 49) (tree-char 0 50))))
        (c2 (typeset-tree (make-fraction-tree
                           (tree-char 0 49)
                           (make-fraction-tree (tree-char 0 49) (tree-char 0 50)))))
        (c3 (typeset-tree (make-fraction-tree
                           (tree-char 0 49)
                           (make-fraction-tree
                            (tree-char 0 49)
                            (make-fraction-tree (tree-char 0 49) (tree-char 0 50)))))))
    (is (= 1 (count-nodes c1 :rule)))
    (is (= 2 (count-nodes c2 :rule)))
    (is (= 3 (count-nodes c3 :rule)))
    (is (< (n-depth c1) (n-depth c2) (n-depth c3)))
    (is (< (n-width c1) (n-width c2) (n-width c3)))
    (is (= (n-height c1) (n-height c2) (n-height c3))
        "the numerator line is fixed by \\num1")
    (is (svg-well-formed-p (render-to-svg c3)))))

(test formula-nested-radical
  "\\sqrt{\\sqrt{\\sqrt x}}: one rule per radical, each level taller and wider
(the sign grows along the cmex variant chain)."
  (let ((r1 (typeset-tree (make-radical-tree (tree-char 1 120))))
        (r2 (typeset-tree (make-radical-tree (make-radical-tree (tree-char 1 120)))))
        (r3 (typeset-tree (make-radical-tree
                           (make-radical-tree (make-radical-tree (tree-char 1 120)))))))
    (is (= 1 (count-nodes r1 :rule)))
    (is (= 3 (count-nodes r3 :rule)))
    (is (< (n-height r1) (n-height r2) (n-height r3)))
    (is (< (n-width r1) (n-width r2) (n-width r3)))
    (is (svg-well-formed-p (render-to-svg r3)))))

(test formula-radical-degree
  "\\sqrt[3]{x}: the degree is attached as a superscript, so the box is wider
and taller than the bare radical.  Plain TeX's \\sqrt takes no degree, so this
is an engine extension with no TeX reference geometry."
  (let ((plain (typeset-tree (make-radical-tree (tree-char 1 120))))
        (indexed (typeset-tree (make-radical-tree (tree-char 1 120) (tree-char 0 51)))))
    (is (> (n-width indexed) (n-width plain)))
    (is (> (n-height indexed) (n-height plain)))
    (is (= 1 (count-nodes indexed :rule)))))

(test formula-delimiters-grow-with-content
  "\\left(x\\right) vs \\left(1\\over2\\right): var_delimiter picks a taller
variant for the fraction.  A short fence keeps the cmr text glyphs; a tall one
switches to the cmex variant outlines."
  (let* ((short (typeset-tree (make-delimited-tree (tree-char 0 40)
                                                   (tree-char 1 120)
                                                   (tree-char 0 41))))
         (tall (typeset-tree (make-delimited-tree
                              (tree-char 0 40)
                              (make-fraction-tree (tree-char 0 49) (tree-char 0 50))
                              (tree-char 0 41))))
         (short-counts (svg-element-counts (render-to-svg short)))
         (tall-counts (svg-element-counts (render-to-svg tall))))
    (is (> (n-height tall) (n-height short)))
    (is (> (n-width tall) (n-width short)))
    (is (>= (cdr (assoc :glyph short-counts)) 3) "small fence uses cmr glyphs")
    (is (>= (cdr (assoc :design tall-counts)) 2) "both fences grew to cmex variants")
    (is (= 1 (count-nodes tall :rule)))))

(test formula-left-right-delcodes
  "\\left( x \\right) uses plain TeX's \\delcode for ( : a small cmr10 glyph
with a large cmex10 char 0, so the fence *can* grow.  \\left. produces the null
delimiter, whose box is \\nulldelimiterspace wide."
  (let ((null-side (typeset-tree (make-delimited-tree nil (tree-char 1 120)
                                                      (tree-char 0 41))))
        (x (typeset-tree (tree-char 1 120))))
    (is (> (n-width null-side) (n-width x)))
    (is (svg-well-formed-p (render-to-svg null-side)))))

(test formula-accents
  "\\hat x, \\dot x and \\tilde x: each accent sits above x (taller box) and
adds no width.  Codes are plain TeX's \\mathaccent\"705E / \"705F / \"707E."
  (let ((x (typeset-tree (tree-char 1 120)))
        (hat (typeset-tree (make-accent-tree (mc 0 94) (tree-char 1 120))))
        (dot (typeset-tree (make-accent-tree (mc 0 95) (tree-char 1 120))))
        (tilde (typeset-tree (make-accent-tree (mc 0 126) (tree-char 1 120)))))
    (dolist (box (list hat dot tilde))
      (is (> (n-height box) (n-height x)))
      (is (= (n-width box) (n-width x)))
      (is (= 2 (cdr (assoc :glyph (svg-element-counts (render-to-svg box)))))))
    (is (> (n-height hat) (n-height dot)) "a hat is taller than a dot")))

(test formula-script-size-does-not-leak
  "x^2+y: the + and y after the exponent use the *text* size, not the script
size used for the 2; y keeps its italic correction (tex.web appends it after a
trailing Ord char).  Formula-level check of the size restore in mlist_to_hlist."
  (let* ((x2 (typeset-tree (make-superscript-tree (tree-char 1 120) (tree-char 0 50))))
         (box (typeset-mlist
               (mseq (math-tree-to-mlist (make-superscript-tree (tree-char 1 120)
                                                                (tree-char 0 50)))
                     (mbin 0 43)
                     (mchr 1 121))))
         (ft (math-font-for (fonts-default) 0 0))
         (fi (math-font-for (fonts-default) 1 0)))
    (is (= (n-width box)
           (+ (n-width x2)
              (* 4 (cur-mu-at display-style))     ; ord->bin medium
              (char-width-of ft 43)               ; + at text size
              (* 4 (cur-mu-at display-style))     ; bin->ord medium
              (char-width-of fi 121)              ; y at text size
              (char-italic-of fi 121))))))

(test formula-scripts-degrade
  "x^{y^{z^2}}: nested scripts drop to script and scriptscript size, so each
level is taller and wider than the previous one."
  (let ((s1 (typeset-tree (make-superscript-tree (tree-char 1 120) (tree-char 1 121))))
        (s2 (typeset-tree (make-superscript-tree
                           (tree-char 1 120)
                           (make-superscript-tree (tree-char 1 121) (tree-char 1 122)))))
        (s3 (typeset-tree (make-superscript-tree
                           (tree-char 1 120)
                           (make-superscript-tree
                            (tree-char 1 121)
                            (make-superscript-tree (tree-char 1 122) (tree-char 0 50)))))))
    (is (< (n-width s1) (n-width s2) (n-width s3)))
    (is (< (n-height s1) (n-height s2) (n-height s3)))
    (is (= 4 (cdr (assoc :glyph (svg-element-counts (render-to-svg s3))))))))

(test formula-style-conditional-spacing
  "a-b in display style gets the two medium spaces; in script style the whole
spacing table vanishes (tex.web L15077), so the box is narrower and glue-free."
  (let ((display (typeset-mlist (mseq (mchr 1 97) (mbin 2 0) (mchr 1 98))))
        (script (typeset-mlist (mseq (mchr 1 97) (mbin 2 0) (mchr 1 98))
                               script-style)))
    (is (= 2 (length (collect-nodes display :glue))))
    (is (= 0 (length (collect-nodes script :glue))))
    (is (> (n-width display) (n-width script)))))

(test formula-fraction-style
  "The same \\over is shorter and shallower in text style: tex.web uses
num2/denom2 instead of num1/denom1."
  (let ((display (typeset-tree (make-fraction-tree (tree-char 0 49) (tree-char 0 50))))
        (text (typeset-tree (make-fraction-tree (tree-char 0 49) (tree-char 0 50))
                            text-style)))
    (is (< (n-height text) (n-height display)))
    (is (< (n-depth text) (n-depth display)))
    (is (< (n-width text) (n-width display)))))

(test formula-sum-limits-vs-nolimits
  "\\sum with limits stacks \\sum_{i=1}^n: tall and narrow.  With \\nolimits
the same scripts move to the side: short and wide."
  (let* ((sup (mseq (mchr 1 110)))
         (sub (mseq (mchr 1 105) (mrel 0 61) (mchr 0 49)))
         (limits (typeset-mlist (mseq (mop 3 88 :sup sup :sub sub))))
         (nolimits (typeset-mlist (mseq (mop 3 88 :limits :nolimits
                                            :sup sup :sub sub)))))
    (is (> (n-height limits) (n-height nolimits)))
    (is (< (n-width limits) (n-width nolimits)))
    (is (> (n-depth limits) (n-depth nolimits)))
    (is (svg-well-formed-p (render-to-svg limits)))
    (is (svg-well-formed-p (render-to-svg nolimits)))))

(test formula-punctuation-spacing
  "f(x)=0,: only close->rel and rel->ord insert glue, both thick (5mu); there
is no space before the comma (ord->punct is 0 in tex.web's table)."
  (let* ((box (typeset-mlist
               (mseq (mchr 1 102)
                     (open-noad (make-math-char-field (mc 0 40)))
                     (mchr 1 120)
                     (close-noad (make-math-char-field (mc 0 41)))
                     (mrel 0 61)
                     (mchr 0 48)
                     (punct-noad (make-math-char-field (mc 0 44))))))
         (glues (collect-nodes box :glue)))
    (is (= 2 (length glues)))
    (is (every (lambda (g) (= (* 5 (cur-mu-at display-style))
                              (glue-width (n-glue g))))
               glues))))

(test formula-matrix-3x3
  "A 3x3 matrix keeps all nine cells and is taller and wider than the 2x2 one
(matrix is an engine extension, so there is no TeX reference box)."
  (let ((2x2 (typeset-tree (make-matrix-tree
                            (list (list (tree-char 1 97) (tree-char 1 98))
                                  (list (tree-char 1 99) (tree-char 1 100))))))
        (3x3 (typeset-tree (make-matrix-tree
                            (list (list (tree-char 1 97) (tree-char 1 98) (tree-char 1 99))
                                  (list (tree-char 1 100) (tree-char 1 101) (tree-char 1 102))
                                  (list (tree-char 1 103) (tree-char 1 104) (tree-char 1 105)))))))
    (is (> (n-height 3x3) (n-height 2x2)))
    (is (> (n-width 3x3) (n-width 2x2)))
    (is (= 9 (cdr (assoc :glyph (svg-element-counts (render-to-svg 3x3))))))))

(test formula-binomial-with-fractions
  "\\binom of two \\over's: still an \\atop (no rule of its own) with the two
fixed-size delimiters, but taller than \\binom nk."
  (let ((plain (typeset-tree (make-binomial-tree (tree-char 1 110) (tree-char 1 107))))
        (fracs (typeset-tree (make-binomial-tree
                              (make-fraction-tree (tree-char 0 49) (tree-char 0 50))
                              (make-fraction-tree (tree-char 0 51) (tree-char 0 52))))))
    (is (= 0 (count-nodes plain :rule)))
    (is (= 2 (count-nodes fracs :rule))
        "only the two inner \\over rules; \\atop itself contributes none")
    (is (> (n-height fracs) (n-height plain)))
    (is (>= (cdr (assoc :design (svg-element-counts (render-to-svg fracs)))) 2))))

(test formula-quadratic
  "x = (-b +- \\sqrt{b^2-4ac}) / 2a: the fraction rule and the radical rule,
the small radical drawn from cmsy, and 14 glyphs."
  (let* ((radicand (mseq (math-tree-to-mlist (make-superscript-tree (tree-char 1 98)
                                                                    (tree-char 0 50)))
                         (mbin 2 0) (mchr 0 52) (mchr 1 97) (mchr 1 99)))
         (num (mseq (mbin 2 0) (mchr 1 98) (mbin 2 6) (mradical radicand)))
         (den (mseq (mchr 0 50) (mchr 1 97)))
         (box (typeset-mlist (mseq (mchr 1 120) (mrel 0 61) (mfrac num den))))
         (counts (svg-element-counts (render-to-svg box))))
    (is (= 2 (cdr (assoc :rect counts))) "fraction rule + radical rule")
    (is (= 1 (svg-design-count (render-to-svg box) "cm-cmsy-radical")) "the radical sign")
    (is (= 14 (cdr (assoc :glyph counts))))
    (is (svg-well-formed-p (render-to-svg box)))))
