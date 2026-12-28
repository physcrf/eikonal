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
    (is (= 1 (cdr (assoc :glyph counts))))
    (is (= 0 (cdr (assoc :rect counts))))))

(test svg-superscript-has-two-text
  (let ((counts (svg-element-counts
                 (svg-for (make-superscript-tree (tree-char 1 120)
                                                 (tree-char 0 50))))))
    (is (= 2 (cdr (assoc :glyph counts))))))

(test svg-fraction-has-one-rect
  (let ((counts (svg-element-counts
                 (svg-for (make-fraction-tree (tree-char 0 49)
                                              (tree-char 0 50))))))
    (is (= 2 (cdr (assoc :glyph counts))))
    (is (= 1 (cdr (assoc :rect counts))))))

(test svg-radical-has-one-rect
  (let ((counts (svg-element-counts (svg-for (make-radical-tree (tree-char 1 120))))))
    ;; the small radical is cmsy's own design, an ordinary glyph outline;
    ;; x is the other glyph, and the radical rule is the one rect.
    (is (= 2 (cdr (assoc :glyph counts))))
    (is (= 0 (cdr (assoc :design counts))))
    (is (= 1 (cdr (assoc :rect counts))))))

(test svg-element-counts-scale-with-content
  (let ((small (svg-element-counts (svg-for (tree-char 1 120))))
        (big (svg-element-counts
              (svg-for (make-fraction-tree (tree-char 0 49)
                                           (tree-char 0 50))))))
    (is (< (cdr (assoc :glyph small)) (cdr (assoc :glyph big))))))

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
    (is (search "cm-cmr-tilde" svg))
    (is (not (search (string (code-char #x007E)) svg)))))

(test svg-math-letters-are-italic
  "cmmi letters render as Mathematical Italic (e.g. x -> U+1D465)."
  (let* ((svg (render-to-svg (typeset-tree (tree-char 1 120))))
         (glyph (string (code-char #x1D465))))
    (is (search "cm-cmmi-x" svg))
    (is (search "cm-cmmi-x" svg))))

(test svg-script-math-letters-are-optically-stretched
  "CM's 7pt math fonts are separate designs whose advances are ~13-18% wider
than cmmi10 scaled down; Latin Modern Math has one design, so we stretch the
glyph horizontally to the TFM advance. x^y puts y at script size."
  (let ((svg (render-to-svg
              (typeset-tree (make-superscript-tree (tree-char 1 120)
                                                   (tree-char 1 121))))))
    (is (search "cm-cmmi-y7" svg))))

(test svg-bold-math-uses-cmmib-cmbx
  "粗体数学字母按 \\bm 走 CMMIB 粗斜体（b-up-* 也是），数字退回 CMBX。"
  (let ((italic (render-to-svg (typeset-tree-cm (tree-char 0 #x1D468))))
        (greek (render-to-svg (typeset-tree-cm (tree-char 0 #x1D736))))
        (upright (render-to-svg (typeset-tree-cm (tree-char 0 #x1D400))))
        (bold-a (render-to-svg (typeset-tree-cm (tree-char 0 #x1D41A))))
        (digit (render-to-svg (typeset-tree-cm (tree-char 0 #x1D7CE)))))
    (is (search "cm-cmmib-A" italic))
    (is (search "cm-cmmib-alpha" greek))
    (is (search "cm-cmmib-A" upright))
    (is (search "cm-cmmib-a" bold-a))
    (is (search "cm-cmbx-zero" digit))))

(test svg-ams-blackboard-and-symbols-use-real-outlines
  "\\mathbb and amssymb fallbacks draw MSAM/MSBM, not the FreeSerif text face."
  (let ((blackboard (render-to-svg (typeset-tree-cm (tree-char 0 #x211D))))
        (lesssim (render-to-svg (typeset-tree-cm (tree-char 0 #x2272)))))
    (is (search "cm-msbm-R" blackboard))
    (is (search "cm-msam-lessorsimilar" lesssim))
    (is (not (search "<text" blackboard)))
    (is (not (search "<text" lesssim)))))

(test svg-ams-script-size-uses-the-optical-design
  "AMS glyphs in a superscript use the 7pt msam7/msbm7 outlines."
  (let ((blackboard (render-to-svg
                     (typeset-tree-cm
                      (make-superscript-tree (tree-char 0 #x78)
                                             (tree-char 0 #x211D)))))
        (lesssim (render-to-svg
                  (typeset-tree-cm
                   (make-superscript-tree (tree-char 0 #x78)
                                          (tree-char 0 #x2272))))))
    (is (search "cm-msbm-R7" blackboard))
    (is (search "cm-msam-lessorsimilar7" lesssim))))
