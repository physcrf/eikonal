;;;; svg-regression.lisp — SVG structure of representative formulas

(in-package :eikonal.math.typesetting.tests)

(in-suite :typesetting/svg)

(defun svg-for (tree) (render-to-svg (typeset-tree tree)))

(test svg-well-formed
  (dolist (tree (list (tree-char 1 120)
                      (make-superscript-tree (tree-char 1 120) (tree-char 0 50))
                      (make-fraction-tree (tree-char 0 49) (tree-char 0 50))
                      (make-radical-tree (tree-char 1 120))))
    (is (svg-well-formed-p (svg-for tree)))))

(test svg-has-prolog-and-viewbox
  (let ((svg (svg-for (tree-char 1 120))))
    (is (search "<?xml" svg))
    (is (search "viewBox" svg))
    (is (search "http://www.w3.org/2000/svg" svg))))

(test svg-viewbox-is-padded
  "The viewBox is padded so glyph overshoot (LM ink vs CM/TFM box) is not
clipped; the min-x is therefore negative rather than 0."
  (let ((svg (render-to-svg (typeset-tree (tree-char 1 120)))))
    (is (search "viewBox=\"-" svg))))

(test svg-char-has-one-text-no-rect
  (let ((counts (svg-element-counts (svg-for (tree-char 1 120)))))
    (is (= 1 (cdr (assoc :text counts))))
    (is (= 0 (cdr (assoc :rect counts))))))

(test svg-superscript-has-two-text
  (let ((counts (svg-element-counts
                 (svg-for (make-superscript-tree (tree-char 1 120)
                                                 (tree-char 0 50))))))
    (is (= 2 (cdr (assoc :text counts))))))

(test svg-fraction-has-one-rect
  (let ((counts (svg-element-counts
                 (svg-for (make-fraction-tree (tree-char 0 49)
                                              (tree-char 0 50))))))
    (is (= 2 (cdr (assoc :text counts))))
    (is (= 1 (cdr (assoc :rect counts))))))

(test svg-radical-has-one-rect
  (let ((counts (svg-element-counts (svg-for (make-radical-tree (tree-char 1 120))))))
    ;; the radical sign is a MATH-table variant, drawn as an outline path
    (is (= 1 (cdr (assoc :text counts))))
    (is (= 1 (cdr (assoc :path counts))))
    (is (= 1 (cdr (assoc :rect counts))))))

(test svg-element-counts-scale-with-content
  (let ((small (svg-element-counts (svg-for (tree-char 1 120))))
        (big (svg-element-counts
              (svg-for (make-fraction-tree (tree-char 0 49)
                                           (tree-char 0 50))))))
    (is (< (cdr (assoc :text small)) (cdr (assoc :text big))))))

(test text-renderer-dump-mentions-char-and-rule
  (let ((dump (render-to-string
               (typeset-tree (make-fraction-tree (tree-char 0 49)
                                                 (tree-char 0 50))))))
    (is (search "CHAR" dump))
    (is (search "RULE" dump))))

(test svg-tilde-accent-uses-the-high-tilde
  "cmr slot 126 (\tilde) must render as U+02DC, not the low U+007E."
  (let ((svg (render-to-svg
              (typeset-tree (make-accent-tree (mc 0 126) (tree-char 1 120))))))
    (is (search (string (code-char #x02DC)) svg))
    (is (not (search (string (code-char #x007E)) svg)))))

(test svg-math-letters-are-italic
  "cmmi letters render as Mathematical Italic (e.g. x -> U+1D465)."
  (let* ((svg (render-to-svg (typeset-tree (tree-char 1 120))))
         (glyph (string (code-char #x1D465))))
    (is (search glyph svg))
    (is (search (concatenate 'string ">" glyph "<") svg))))

(test svg-script-math-letters-are-optically-stretched
  "CM's 7pt math fonts are separate designs whose advances are ~13-18% wider
than cmmi10 scaled down; Latin Modern Math has one design, so we stretch the
glyph horizontally to the TFM advance. x^y puts y at script size."
  (let ((svg (render-to-svg
              (typeset-tree (make-superscript-tree (tree-char 1 120)
                                                   (tree-char 1 121))))))
    (is (search "scale(1.18" svg))))
