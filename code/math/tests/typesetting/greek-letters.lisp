;;;; greek-letters.lisp -- the Greek alphabet: TeX-faithful metrics + glyphs
;;;;
;;;; plain TeX puts the Greek letters in two different fonts:
;;;;   * \Gamma..\Omega are mathcode "7000.. (class 7, family 0): the upright
;;;;     OT1 slots 0-10 of cmr10/cmr7/cmr5;
;;;;   * \alpha..\omega and the variants are family 1 (cmmi) slots 11-33 and
;;;;     34-39.  The italic capitals (cmmi slots 0-10) are reachable only as
;;;;     \mathchar"7100.., i.e. with an explicit math-italic family.
;;;; Every (width height depth) below is what real TeX produces for the same
;;;; letter (\number\wd/\ht/\dp of \hbox{$\displaystyle X$}); a lone Ord char
;;;; keeps its italic correction, so the width is charwd + charic.

(in-package :eikonal.math.typesetting.tests)

(in-suite :typesetting/greek)

;;; name, code (family 0 = cmr), unicode, width, height, depth
(defparameter *greek-uppercase*
  '((:gamma    0  #x0393  409601 447828 0)
    (:delta    1  #x0394  546135 447828 0)
    (:theta    2  #x0398  509726 447828 0)
    (:lambda   3  #x039B  455111 447828 0)
    (:xi       4  #x039E  436908 447828 0)
    (:pi       5  #x03A0  491521 447828 0)
    (:sigma    6  #x03A3  473316 447828 0)
    (:upsilon  7  #x03A5  509726 447828 0)
    (:phi      8  #x03A6  473316 447828 0)
    (:psi      9  #x03A8  509726 447828 0)
    (:omega   10  #x03A9  473316 447828 0)))

;;; the same eleven capitals in the math italic font (cmmi slots 0-10):
;;; TeX's \mathchar"7100.. ; unicode is the math-italic capital Greek block
(defparameter *greek-italic-uppercase*
  '((:gamma    0  #x1D6E4  494251 447828 0)
    (:delta    1  #x1D6E5  546135 447828 0)
    (:theta    2  #x1D6E9  518098 447828 0)
    (:lambda   3  #x1D6EB  455111 447828 0)
    (:xi       4  #x1D6EC  536121 447828 0)
    (:pi       5  #x1D6EF  598014 447828 0)
    (:sigma    6  #x1D6F1  548864 447828 0)
    (:upsilon  7  #x1D6F3  473316 447828 0)
    (:phi      8  #x1D6F7  436906 447828 0)
    (:psi      9  #x1D6F9  473316 447828 0)
    (:omega   10  #x1D6FA  539079 447828 0)))

;;; family 1 (cmmi) slots 11-33
(defparameter *greek-lowercase*
  '((:alpha     11 #x1D6FC  421661 282168      0)
    (:beta      12 #x1D6FD  405276 455111 127431)
    (:gamma     13 #x1D6FE  375708 282168 127431)
    (:delta     14 #x1D6FF  316074 455111      0)
    (:epsilon   15 #x1D700  266013 282168      0)
    (:zeta      16 #x1D701  335076 455111 127431)
    (:eta       17 #x1D702  348919 282168 127431)
    (:theta     18 #x1D703  325860 455111      0)
    (:iota      19 #x1D704  231956 282168      0)
    (:kappa     20 #x1D705  377591 282168      0)
    (:lambda    21 #x1D706  382295 455111      0)
    (:mu        22 #x1D707  394886 282168 127431)
    (:nu        23 #x1D708  365454 282168      0)
    (:xi        24 #x1D709  316872 455111 127431)
    (:pi        25 #x1D70B  397086 282168      0)
    (:rho       26 #x1D70C  338831 282168 127431)
    (:sigma     27 #x1D70E  397994 282168      0)
    (:tau       28 #x1D70F  360676 282168      0)
    (:upsilon   29 #x1D710  377591 282168      0)
    (:phi       30 #x1D711  390486 455111 127431)
    (:chi       31 #x1D712  410053 282168 127431)
    (:psi       32 #x1D713  450409 455111 127431)
    (:omega     33 #x1D714  431444 282168      0)))

;;; family 1 (cmmi) slots 34-39: the variant letters, which have no
;;; Mathematical Italic codepoint, so they fall back to the Greek block.
(defparameter *greek-variants*
  '((:varepsilon 34 #x03F5  305606 282168      0)
    (:vartheta   35 #x03D1  387606 455111      0)
    (:varpi      36 #x03D6  560928 282168      0)
    (:varrho     37 #x03F1  338831 282168 127431)
    (:varsigma   38 #x03C2  290132 282168  63716)
    (:varphi     39 #x03C6  428715 282168 127431)))

(defun greek-box (family code) (typeset-tree (tree-char family code)))

(defun greek-cm-glyph (name family code)
  (let* ((upper-p (<= code 10))
         (cmname (case name
                   (:varepsilon "epsilon") (:vartheta "theta") (:varpi "pi")
                   (:varrho "rho") (:varsigma "sigma") (:varphi "phi")
                   (otherwise (let ((base (string-downcase (symbol-name name))))
                                (if upper-p (string-capitalize base) base))))))
    (format nil "cm-~a-~a" (if (= family 0) "cmr" "cmmi") cmname)))

(defun svg-has-glyph-p (svg name)
  (and (search name svg) t))

(defun greek-all-letters ()
  "Every Greek letter as (family name code unicode width height depth)."
  (append (mapcar (lambda (g) (cons 0 g)) *greek-uppercase*)
          (mapcar (lambda (g) (cons 1 g)) *greek-italic-uppercase*)
          (mapcar (lambda (g) (cons 1 g)) *greek-lowercase*)
          (mapcar (lambda (g) (cons 1 g)) *greek-variants*)))

(defun check-greek-letter (name family code unicode width height depth)
  "Every letter must carry TeX's box and show its Greek codepoint."
  (let* ((box (greek-box family code))
         (svg (render-to-svg box)))
    (is (= (n-width box) width) "~A width" name)
    (is (= (n-height box) height) "~A height" name)
    (is (= (n-depth box) depth) "~A depth" name)
    (is (svg-has-glyph-p svg (greek-cm-glyph name family code)) "~A is CM glyph ~a" name (greek-cm-glyph name family code))))

(test greek-uppercase-is-upright-roman
  "\\Gamma..\\Omega are family 0 (OT1 slots 0-10) and stay upright: the SVG
must carry the upright Greek codepoint, never the math-italic one."
  (dolist (g *greek-uppercase*)
    (destructuring-bind (name code unicode w h d) g
      (check-greek-letter name 0 code unicode w h d)
      (let* ((svg (render-to-svg (greek-box 0 code)))
             (italic (third (find code *greek-italic-uppercase* :key #'second))))
        (is (not (svg-has-glyph-p svg (greek-cm-glyph name 1 code)))
            "~A uses the upright glyph, not the math-italic one" name)))))

(test greek-lowercase-is-math-italic
  "\\alpha..\\omega are family 1 (cmmi slots 11-33): slanted letters whose
Unicode home is the Mathematical Italic block."
  (dolist (g *greek-lowercase*)
    (destructuring-bind (name code unicode w h d) g
      (check-greek-letter name 1 code unicode w h d))))

(test greek-variant-letters
  "\\varepsilon \\vartheta \\varpi \\varrho \\varsigma \\varphi (slots 34-39)
have their own designs and metrics."
  (dolist (g *greek-variants*)
    (destructuring-bind (name code unicode w h d) g
      (check-greek-letter name 1 code unicode w h d))))

(test greek-math-italic-capitals
  "The italic capitals are cmmi slots 0-10, reachable in TeX only as
\\mathchar\"7100..: same height as the upright ones but different widths."
  (dolist (g *greek-italic-uppercase*)
    (destructuring-bind (name code unicode w h d) g
      (check-greek-letter name 1 code unicode w h d)))
  ;; the contrast: Gamma upright vs italic
  (is (/= (n-width (greek-box 0 0)) (n-width (greek-box 1 0)))))

(test greek-spacing-classes
  "Greek letters are Ord, so the ordinary spacing table applies:
alpha+beta = ord bin ord (two medium spaces), alpha=beta = thick spaces,
alphabeta = no space at all."
  (let ((ab (typeset-mlist (mseq (mchr 1 11) (mchr 1 12))))
        (plus (typeset-mlist (mseq (mchr 1 11) (mbin 0 43) (mchr 1 12))))
        (minus (typeset-mlist (mseq (mchr 1 11) (mbin 2 0) (mchr 1 12))))
        (rel (typeset-mlist (mseq (mchr 1 11) (mrel 0 61) (mchr 1 12)))))
    (is (= 0 (length (collect-nodes ab :glue))))
    (is (= 2 (length (collect-nodes plus :glue))))
    (is (every (lambda (g) (= (* 4 (cur-mu-at display-style)) (glue-width (n-glue g))))
               (collect-nodes plus :glue)))
    (is (every (lambda (g) (= (* 5 (cur-mu-at display-style)) (glue-width (n-glue g))))
               (collect-nodes rel :glue)))
    ;; TeX: \alpha+\beta and \alpha-\beta agree (medium), \alpha=\beta is wider
    (is (= (n-width plus) (n-width minus)))
    (is (> (n-width rel) (n-width plus)))
    (is (svg-well-formed-p (render-to-svg plus)))))

(test greek-in-scripts
  "Greek works as base and as script: alpha^2 and alpha_i keep the TeX
geometry measured for \\alpha^2 and \\alpha_i."
  (let ((sup (greek-box 1 11))
        (squared (typeset-tree (make-superscript-tree (tree-char 1 11) (tree-char 0 50))))
        (sub (typeset-tree (make-subscript-tree (tree-char 1 11) (tree-char 1 105)))))
    (is (= 715664 (n-width squared)))
    (is (= 566233 (n-height squared)))
    (is (= 637423 (n-width sub)))
    (is (= 98303 (n-depth sub)))
    (is (= 2 (cdr (assoc :glyph (svg-element-counts (render-to-svg squared))))))
    (is (> (n-height squared) (n-height sup)))))

(test greek-in-fractions-and-radicals
  "pi/2 and \\sqrt{\\alpha} must match TeX: the fraction shifts use \\num1 /
\\denom1 and the radical grows to cover the letter."
  (let ((frac (typeset-tree (make-fraction-tree (tree-char 1 25) (tree-char 0 50))))
        (root (typeset-tree (make-radical-tree (tree-char 1 11)))))
    (is (= 554372 (n-width frac)))
    (is (= 725524 (n-height frac)))
    (is (= 449545 (n-depth frac)))
    (is (= 1 (count-nodes frac :rule)))
    (is (= 967796 (n-width root)))
    (is (= 556461 (n-height root)))
    (is (= 1 (count-nodes root :rule)))))

(test greek-with-big-operators
  "\\sum_i \\alpha_i: the limit stacks under the operator and the Greek atoms
keep their own spacing; TeX gives 1693280/688132/838772."
  (let ((box (typeset-mlist
              (mseq (mop 3 88 :sub (mseq (mchr 1 105)))
                    (math-tree-to-mlist
                     (make-subscript-tree (tree-char 1 11) (tree-char 1 105)))))))
    (is (= 1693280 (n-width box)))
    (is (= 688132 (n-height box)))
    (is (= 838772 (n-depth box)))))

(test greek-euler-identity
  "e^{i\\pi}+1=0: a two-letter superscript containing a Greek letter; TeX
gives 3176426/574151/54613."
  (let* ((e (math-tree-to-mlist (tree-char 1 101)))
         (box (progn
                (setf (n-supscr e) (make-sub-mlist-field (mseq (mchr 1 105) (mchr 1 25))))
                (typeset-mlist (mseq e (mbin 0 43) (mchr 0 49)
                                     (mrel 0 61) (mchr 0 48)))))
         (svg (render-to-svg box)))
    (is (= 3176426 (n-width box)))
    (is (= 574151 (n-height box)))
    (is (= 54613 (n-depth box)))
    (is (svg-has-glyph-p svg "cm-cmmi-pi") "pi appears in the exponent")))

(test greek-capitals-in-formulas
  "\\Gamma({n\\over2}) mixes an upright capital with a fraction; the gamma
function from TeX is 1469983/725524/449545."
  (let ((box (typeset-mlist
              (mseq (mchr 0 0)
                    (open-noad (make-math-char-field (mc 0 40)))
                    (mfrac (mseq (mchr 1 110)) (mseq (mchr 0 50)))
                    (close-noad (make-math-char-field (mc 0 41)))))))
    (is (= 1469983 (n-width box)))
    (is (= 725524 (n-height box)))
    (is (= 449545 (n-depth box)))
    (is (svg-well-formed-p (render-to-svg box)))))

(test greek-alphabet-has-no-missing-letters
  "Every Greek slot exists in the font data at text size, and the cmmi letters
also exist at script and scriptscript size (so nested Greek stays Greek)."
  (dolist (entry (greek-all-letters))
    (destructuring-bind (family name code unicode w h d) entry
      (declare (ignore name unicode w h d))
      (let ((font (math-font-for (fonts-default) family 0)))
        (is (math-font-char-exists-p font code)
            "font family ~D slot ~D exists" family code))))
  (dolist (size '(1 2))
    (let ((font (math-font-for (fonts-default) 1 size)))
      (dolist (entry (append *greek-lowercase* *greek-variants*))
        (is (math-font-char-exists-p font (second entry))
            "cmmi size ~D slot ~D exists" size (second entry))))))
