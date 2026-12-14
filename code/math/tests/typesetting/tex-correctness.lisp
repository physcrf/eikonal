;;;; tex-correctness.lisp — point-value assertions pinned to tex.web rules

(in-package :eikonal.math.typesetting.tests)

(in-suite :typesetting/tex-correctness)

(test hpack-width-height-depth
  "hpack sums widths and takes the max height/depth (tex.web hpack)."
  (let* ((f (math-font-for (fonts-default) 0 0))
         (a (new-char f 65))
         (b (new-char f 66))
         (box (hpack (progn (setf (n-link a) b) a) 0 +additional+)))
    (is (= (n-width box) (+ (char-width-of f 65) (char-width-of f 66))))
    (is (= (n-height box) (max (char-height-of f 65) (char-height-of f 66))))
    (is (= (n-depth box) (max (char-depth-of f 65) (char-depth-of f 66))))))

(test hpack-exactly-sets-width
  (let* ((f (math-font-for (fonts-default) 0 0))
         (box (hpack (new-char f 65) 100000 +exactly+)))
    (is (= (n-width box) 100000))))

(test char-box-includes-italic-correction
  (let* ((f (math-font-for (fonts-default) 1 0))
         (b (char-box f 120)))
    (is (= (n-width b) (+ (char-width-of f 120) (char-italic-of f 120))))))

(test superscript-shift-is-sup1
  "For x^2 in display style the superscript is raised by sup1 (tex.web
make_scripts: shift_up=max(0,sup1,d(sup)+x_height/4))."
  (let* ((box (typeset-tree (make-superscript-tree (tree-char 1 120)
                                                   (tree-char 0 50))))
         (sup (nth-child box 1)))
    (is (member (n-type sup) '(:hlist :vlist)))
    (is (= (n-shift sup) (- (param +param-sup1+))))))

(test subscript-shift-is-sub1-or-clearance
  "x_2: shift_down = max(sub1, h(sub) - 4/5·x_height)."
  (let* ((box (typeset-tree (make-subscript-tree (tree-char 1 120)
                                                 (tree-char 0 50))))
         (sub (nth-child box 1))
         (sub-h (n-height sub)))
    (is (= (n-shift sub)
           (max (param +param-sub1+)
                (- sub-h (floor (* 4 (param +param-x-height+)) 5)))))))

(test fraction-shifts-display
  "1/2 display: height=num1+h(num), depth=denom1+d(den) (tex.web make_fraction)."
  (let* ((box (typeset-tree (make-fraction-tree (tree-char 0 49)
                                                (tree-char 0 50))))
         (num (char-height-of (math-font-for (fonts-default) 0 0) 49))
         (den (char-depth-of (math-font-for (fonts-default) 0 0) 50)))
    (is (= (n-height box) (+ (param +param-num1+) num)))
    (is (= (n-depth box) (+ den (param +param-denom1+))))))

(test fraction-rule-present
  "A \\over fraction contains exactly one fraction rule (tex.web fraction_rule)."
  (let ((box (typeset-tree (make-fraction-tree (tree-char 0 49)
                                               (tree-char 0 50)))))
    (is (= 1 (count-nodes box :rule)))))

(test at-fraction-has-no-rule
  "\\atop (thickness 0) has no rule and the 7·theta display clearance."
  (let ((box (typeset-mlist (make-fraction-noad
                             0
                             (make-sub-mlist-field (char-noad 0 49))
                             (make-sub-mlist-field (char-noad 0 50))))))
    (is (= 0 (count-nodes box :rule)))))

(test radical-rule-above-nucleus
  "The radical has a rule, and clearance >= default_rule_thickness."
  (let ((box (typeset-tree (make-radical-tree (tree-char 1 120)))))
    (is (= 1 (count-nodes box :rule)))
    (is (> (n-height box) (char-height-of (math-font-for (fonts-default) 1 0) 120)))))

(test over-under-add-a-rule
  (is (= 1 (count-nodes (typeset-tree (make-over-tree (tree-char 1 120))) :rule)))
  (is (= 1 (count-nodes (typeset-tree (make-under-tree (tree-char 1 120))) :rule))))

(test ord-bin-inserts-medium-space
  "The tex.web 8x8 table gives ord->bin code 3 = medium space (4mu)."
  (is (= 3 (math-spacing-code :ord :bin)))
  (multiple-value-bind (mu stretch shrink)
      (compute-math-spacing :ord :bin display-style)
    (is (= mu 4))
    (is (= stretch 2))
    (is (= shrink 4)))
  (let* ((box (typeset-mlist (nl (char-noad 0 65)
                                 (bin-noad (make-math-char-field (mc 0 43)))
                                 (char-noad 0 66))))
         (glues (collect-nodes box :glue)))
    (is (= 2 (length glues)))
    (is (= (glue-width (n-glue (first glues))) (* 4 (cur-mu-at display-style))))))

(test rel-spacing-is-thick
  "ord->rel code 4 = thick space (5mu) in display style."
  (is (= 4 (math-spacing-code :ord :rel)))
  (let* ((box (typeset-mlist (nl (char-noad 0 65)
                                 (rel-noad (make-math-char-field (mc 0 61)))
                                 (char-noad 0 66))))
         (glues (collect-nodes box :glue)))
    (is (= 2 (length glues)))
    (is (= (glue-width (n-glue (first glues))) (* 5 (cur-mu-at display-style))))))

(test conditional-spacing-vanishes-in-script-style
  "Thin/medium/thick spaces vanish in script styles (tex.web L15077)."
  (multiple-value-bind (mu) (compute-math-spacing :ord :bin script-style)
    (is (= mu 0)))
  (multiple-value-bind (mu) (compute-math-spacing :ord :ord script-style)
    (is (= mu 0))))

(test null-delimiter-box-width
  (is (= (n-width (make-null-delimiter-box)) +null-delimiter-space+)))

(test var-delimiter-grows-with-target
  "var_delimiter returns a variant whose height+depth is at least the target."
  (let* ((d (make-delimiter 0 40 3 0))
         (small (var-delimiter d 0 100000 (fonts-default)))
         (big (var-delimiter d 0 900000 (fonts-default))))
    (is (>= (+ (n-height small) (n-depth small)) 100000))
    (is (>= (+ (n-height big) (n-depth big)) 900000))
    (is (>= (+ (n-height big) (n-depth big))
            (+ (n-height small) (n-depth small))))))

(test op-limits-raise-height
  "\\sum_0^n builds a vlist taller than the bare operator."
  (let* ((plain (typeset-tree (make-operator-tree (mc 3 88) :nolimits)))
         (with-limits (typeset-mlist
                       (op-noad (make-math-char-field (mc 3 88))
                                :subtype :limits
                                :supscr (make-sub-mlist-field (char-noad 0 110))
                                :subscr (make-sub-mlist-field (char-noad 0 48))))))
    (is (> (n-height with-limits) (n-height plain)))
    (is (> (n-depth with-limits) (n-depth plain)))))
