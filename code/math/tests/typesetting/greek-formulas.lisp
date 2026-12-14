;;;; greek-formulas.lisp -- formulas built out of Greek letters
;;;;
;;;; The alphabet itself is covered by greek-letters.lisp; this file covers
;;;; the formulas you actually write with it: trigonometry, the discriminant,
;;;; the golden ratio, binomial sums, standard deviation, the Gamma integral,
;;;; a wave function and the Basel problem.
;;;;
;;;; Every (width height depth) triple is what real TeX prints for the same
;;;; source (\number\wd/\ht/\dp of \hbox{$\displaystyle <formula>$}), so a
;;;; mismatch means the pipeline drifted from tex.web.

(in-package :eikonal.math.typesetting.tests)

(in-suite :typesetting/greek)

(defun roman-op (name &key (limits :nolimits) sup sub)
  "Shorthand for the fixtures helper (kept local to keep the formulas short)."
  (mrm-operator name :limits limits :sup sup :sub sub))

(test formula-sin-squared-plus-cos-squared
  "\\sin^2\\theta+\\cos^2\\theta=1: the function names are upright roman
operators with a side superscript; theta is the italic variable."
  (let* ((box (typeset-mlist
               (mseq (roman-op "sin" :sup (mseq (mchr 0 50)))
                     (mchr 1 18)
                     (mbin 0 43)
                     (roman-op "cos" :sup (mseq (mchr 0 50)))
                     (mchr 1 18)
                     (mrel 0 61)
                     (mchr 0 49))))
         (svg (render-to-svg box)))
    (is (= 5142744 (n-width box)))
    (is (= 571310 (n-height box)))
    (is (= 54613 (n-depth box)))
    ;; the operators are roman: plain "s" not U+1D460 (italic s)
    (is (search ">s<" svg) "sin is set upright")
    (is (not (search (string (code-char #x1D460)) svg)) "no italic s")
    (is (search (string (code-char #x1D703)) svg) "theta is italic")
    (is (svg-well-formed-p svg))))

(test formula-euler-trig
  "\\cos\\theta+i\\sin\\theta=e^{i\\theta}: Euler's formula, with i and theta
both italic and e raised to a two-letter script."
  (let* ((box (typeset-mlist
               (mseq (roman-op "cos")
                     (mchr 1 18)
                     (mbin 0 43)
                     (mchr 1 105)
                     (roman-op "sin")
                     (mchr 1 18)
                     (mrel 0 61)
                     (msup (tree-char 1 101) (mseq (mchr 1 105) (mchr 1 18))))))
         (svg (render-to-svg box)))
    (is (= 5349137 (n-width box)))
    (is (= 589170 (n-height box)))
    (is (= 54613 (n-depth box)))
    (is (search (string (code-char #x1D456)) svg) "i is italic")
    (is (= 14 (cdr (assoc :text (svg-element-counts svg))))
        "c o s theta + i s i n theta = e i theta = 14 glyph runs")))

(test formula-discriminant
  "\\Delta=\\beta^2-4\\alpha\\gamma: an upright capital Delta from the roman
font on the left, italic Greek coefficients on the right."
  (let* ((box (typeset-mlist
               (mseq (mchr 0 1)
                     (mrel 0 61)
                     (msup (tree-char 1 12) (mseq (mchr 0 50)))
                     (mbin 2 0)
                     (mchr 0 52)
                     (mchr 1 11)
                     (mchr 1 13))))
         (svg (render-to-svg box)))
    (is (= 4045260 (n-width box)))
    (is (= 566233 (n-height box)))
    (is (= 127431 (n-depth box)))
    (is (search (string (code-char #x0394)) svg) "Delta is upright")
    (is (not (search (string (code-char #x1D6E5)) svg)) "not the italic Delta")
    (is (search (string (code-char #x1D6FD)) svg) "beta is italic")))

(test formula-golden-ratio
  "\\varphi=(1+\\sqrt{5})/2: a fraction whose numerator holds a radical."
  (let* ((box (typeset-mlist
               (mseq (mchr 1 39)
                     (mrel 0 61)
                     (mfrac (mseq (mchr 0 49) (mbin 0 43) (mradical (mseq (mchr 0 53))))
                            (mseq (mchr 0 50))))))
         (svg (render-to-svg box)))
    (is (= 3462294 (n-width box)))
    (is (= 1037910 (n-height box)))
    (is (= 449545 (n-depth box)))
    (is (= 2 (count-nodes box :rule)) "fraction rule + radical rule")
    (is (= 1 (cdr (assoc :path (svg-element-counts svg)))) "one radical outline")
    (is (search (string (code-char #x03C6)) svg) "varphi is the Greek phi")))

(test formula-binomial-greek
  "\\sum_{k=0}^{n}{n\\choose k}\\alpha^k\\beta^{n-k}: a binomial sum whose
scripts are themselves Greek atoms with their own scripts."
  (let* ((box (typeset-mlist
               (mseq (mop 3 88 :sup (mseq (mchr 1 110))
                               :sub (mseq (mchr 1 107) (mrel 0 61) (mchr 0 48)))
                     (math-tree-to-mlist (make-binomial-tree (tree-char 1 110)
                                                              (tree-char 1 107)))
                     (msup (tree-char 1 11) (mseq (mchr 1 107)))
                     (msup (tree-char 1 12) (mseq (mchr 1 110) (mbin 2 0) (mchr 1 107))))))
         (svg (render-to-svg box)))
    (is (= 4626069 (n-width box)))
    (is (= 1082257 (n-height box)))
    (is (= 853791 (n-depth box)))
    (is (= 0 (count-nodes box :rule)) "\\choose is an \\atop: no rule")
    (is (>= (cdr (assoc :path (svg-element-counts svg))) 2) "two big parentheses")))

(test formula-standard-deviation
  "\\sigma=\\sqrt{{1\\over n}\\sum_{i=1}^{n}(x_i-\\mu)^2}: sigma, mu and a
subscripted x inside a radical that covers the whole sum."
  (let* ((box (typeset-mlist
               (mseq (mchr 1 27)
                     (mrel 0 61)
                     (mradical
                      (mseq (mfrac (mseq (mchr 0 49)) (mseq (mchr 1 110)))
                            (mop 3 88 :sup (mseq (mchr 1 110))
                                    :sub (mseq (mchr 1 105) (mrel 0 61) (mchr 0 49)))
                            (mopen-paren)
                            (msub (tree-char 1 120) (mseq (mchr 1 105)))
                            (mbin 2 0)
                            (mchr 1 22)
                            (mnoad-sup (mclose-paren) (mseq (mchr 0 50))))))))
         (svg (render-to-svg box)))
    (is (= 6162433 (n-width box)))
    (is (= 1389099 (n-height box)))
    (is (= 996433 (n-depth box)))
    (is (= 2 (count-nodes box :rule)) "fraction rule + radical rule")
    (is (svg-well-formed-p svg))))

(test formula-gamma-integral
  "\\Gamma(z)=\\int_0^\\infty t^{z-1}e^{-t}\\,dt: an upright capital Gamma,
an integral with side limits and infinity, and negative exponents."
  (let* ((box (typeset-mlist
               (mseq (mchr 0 0)
                     (mopen-paren) (mchr 1 122) (mclose-paren)
                     (mrel 0 61)
                     (mop 3 82 :limits :nolimits
                             :sub (mseq (mchr 0 48))
                             :sup (mseq (mchr 2 49)))
                     (msup (tree-char 1 116) (mseq (mchr 1 122) (mbin 2 0) (mchr 0 49)))
                     (msup (tree-char 1 101) (mseq (mbin 2 0) (mchr 1 116)))
                     (mchr 1 100)
                     (mchr 1 116))))
         (svg (render-to-svg box)))
    (is (= 6179276 (n-width box)))
    (is (= 927525 (n-height box)))
    (is (= 597113 (n-depth box)))
    (is (search (string (code-char #x221E)) svg) "infinity is U+221E")
    (is (svg-well-formed-p svg))))

(test formula-wave
  "\\psi(x)=A\\sin(kx+\\varphi): the wave function keeps the function name
upright while psi, A, k, x and varphi are italic."
  (let* ((box (typeset-mlist
               (mseq (mchr 1 32)
                     (mopen-paren) (mchr 1 120) (mclose-paren)
                     (mrel 0 61)
                     (mchr 1 65)
                     (roman-op "sin")
                     (mopen-paren) (mchr 1 107) (mchr 1 120) (mbin 0 43)
                     (mchr 1 39) (mclose-paren))))
         (svg (render-to-svg box)))
    (is (= 6089681 (n-width box)))
    (is (= 491520 (n-height box)))
    (is (= 163840 (n-depth box)))
    (is (search (string (code-char #x1D713)) svg) "psi is italic")
    (is (search (string (code-char #x1D434)) svg) "A is math italic (U+1D434)")))

(test formula-omega-frequency
  "\\omega=\\sqrt{k\\over m}: a radical whose radicand is itself a fraction."
  (let* ((box (typeset-mlist
               (mseq (mchr 1 33)
                     (mrel 0 61)
                     (mradical (mseq (mfrac (mseq (mchr 1 107))
                                            (mseq (mchr 1 109))))))))
         (svg (render-to-svg box)))
    (is (= 2693312 (n-width box)))
    (is (= 1098598 (n-height box)))
    (is (= 500494 (n-depth box)))
    (is (= 2 (count-nodes box :rule)) "fraction rule + radical rule")
    (is (= 1 (cdr (assoc :path (svg-element-counts svg)))))))

(test formula-pi-squared-sixth
  "\\sum_{n=1}^{\\infty}{1\\over n^2}={\\pi^2\\over6}: the Basel problem --
display limits under the sum and pi squared over 6."
  (let* ((box (typeset-mlist
               (mseq (mop 3 88 :sup (mseq (mchr 2 49))
                               :sub (mseq (mchr 1 110) (mrel 0 61) (mchr 0 49)))
                     (mfrac (mseq (mchr 0 49))
                            (mseq (msup (tree-char 1 110) (mseq (mchr 0 50)))))
                     (mrel 0 61)
                     (mfrac (mseq (msup (tree-char 1 25) (mseq (mchr 0 50))))
                            (mseq (mchr 0 54))))))
         (svg (render-to-svg box)))
    (is (= 3663585 (n-width box)))
    (is (= 1082257 (n-height box)))
    (is (= 830854 (n-depth box)))
    (is (= 2 (count-nodes box :rule)) "two fraction rules")
    (is (search (string (code-char #x1D70B)) svg) "pi is italic")
    (is (svg-well-formed-p svg))))

(test formula-greek-operators-stay-upright
  "The \\mathop{\\rm sin} convention: function names use the roman glyphs
(U+0073 etc.) while the same letters as variables stay math italic; capital
Greek from the roman font is upright, but the italic capitals are reachable."
  (let* ((sin-box (typeset-mlist (mseq (roman-op "sin"))))
         (var-box (typeset-tree (tree-char 1 115)))
         (upper (typeset-tree (tree-char 0 0)))
         (italic-upper (typeset-tree (tree-char 1 0))))
    (is (search ">s<" (render-to-svg sin-box)) "operator s is roman")
    (is (search (string (code-char #x1D460)) (render-to-svg var-box))
        "variable s is math italic")
    (is (search (string (code-char #x0393)) (render-to-svg upper)))
    (is (search (string (code-char #x1D6E4)) (render-to-svg italic-upper)))
    (is (/= (n-width upper) (n-width italic-upper)))))
