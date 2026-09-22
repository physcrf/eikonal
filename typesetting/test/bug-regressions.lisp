;;;; bug-regressions.lisp — named regressions for the TeX port

(in-package :eikonal.typesetting.tests)

(in-suite :typesetting/bug-regressions)

(test B1-leading-bin-becomes-ord
  "A binary operator with no left operand is converted to Ord (tex.web
  <Do first-pass processing>), so no medium space precedes it."
  (let* ((box (typeset-mlist (nl (bin-noad (make-math-char-field (mc 0 45)))
                                 (char-noad 0 66)))))
    (is (= 0 (length (collect-nodes box :glue))))))

(test B2-spacing-is-inserted
  "The single-pass spacing bug is gone: ord bin ord now yields the two
  medium-space glue nodes (ord->bin and bin->ord)."
  (let ((box (typeset-mlist (nl (char-noad 0 65)
                                (bin-noad (make-math-char-field (mc 0 43)))
                                (char-noad 0 66)))))
    (is (= 2 (length (collect-nodes box :glue))))))

(test B3-superscript-adds-script-space
  "The superscript box width includes \\scriptspace."
  (let* ((box (typeset-tree (make-superscript-tree (tree-char 1 120)
                                                   (tree-char 0 50))))
         (sup (nth-child box 1))
         (f (math-font-for (fonts-default) 0 (math-style-size-code script-style))))
    ;; display-style scripts use script size (cmr7 -> family 0 size 1).
    (declare (ignore f))
    (is (>= (n-width sup) +script-space+))))

(test B4-nested-superscripts-nest
  "x^{y^2} typesets without error and is taller than x^y."
  (let ((flat (typeset-tree (make-superscript-tree (tree-char 1 120)
                                                   (tree-char 1 121))))
        (nested (typeset-tree (make-superscript-tree
                               (tree-char 1 120)
                               (make-superscript-tree (tree-char 1 121)
                                                      (tree-char 0 50))))))
    (is (>= (n-height nested) (n-height flat)))))

(test B5-italic-correction-kept-without-subscript
  "A lone Ord char keeps its italic correction (added as a kern)."
  (let* ((f (math-font-for (fonts-default) 1 0))
         (box (typeset-tree (tree-char 1 120))))
    (is (= (n-width box) (+ (char-width-of f 120) (char-italic-of f 120))))))

(test B6-left-right-produces-two-delimiters
  "\\left( x \\right) yields a left_noad and a right_noad, both surviving
  into the output as delimiter boxes."
  (let* ((tree (make-delimited-tree (tree-char 0 40)
                                    (tree-char 1 120)
                                    (tree-char 0 41)))
         (box (typeset-tree tree))
         (svg (render-to-svg box)))
    (is (>= (cdr (assoc :text (svg-element-counts svg))) 3))))

(test B7-null-delimiter-sides
  "\\left. x \\right): the null side still contributes nulldelimiterspace."
  (let* ((tree (make-delimited-tree nil (tree-char 1 120) (tree-char 0 41)))
         (box (typeset-tree tree)))
    (is (> (n-width box) (n-width (typeset-tree (tree-char 1 120)))))))

(test B8-script-size-does-not-leak
  "A nested mlist_to_hlist call (the superscript box) set the global cur_size
and left it at script size, so every atom after the exponent was typeset too
small.  x^2+y is the minimal case: the + and y must be text size, which real
TeX confirms as W=1814373 H=566233 D=127431 (the depth is cmmi10 y's 127431,
not cmmi7's 89201)."
  (let ((box (typeset-mlist
              (nl (math-tree-to-mlist
                   (make-superscript-tree (tree-char 1 120) (tree-char 0 50)))
                  (bin-noad (make-math-char-field (mc 0 43)))
                  (char-noad 1 121)))))
    (is (= 1814373 (n-width box)))
    (is (= 566233 (n-height box)))
    (is (= 127431 (n-depth box)))))
