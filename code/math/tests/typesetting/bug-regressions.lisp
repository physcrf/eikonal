;;;; bug-regressions.lisp — named regressions for the TeX port

(in-package :eikonal.math.typesetting.tests)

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
    ;; All three are CM glyph outlines now: ( x ).
    (is (>= (cdr (assoc :glyph (svg-element-counts svg))) 3))))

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

(test B9-fraction-superscript-is-kept
  "A superscript attached to a fraction survives mlist_to_hlist.  The fraction
branch used to jump to CHECK-DIMENSIONS past MAKE-SCRIPTS, so `{1\\over2}^2`
silently rendered as `{1\\over2}`.  pdftex ${1\\over2}^2$ in display style:
W 778970, H 999321, D 449545 sp."
  (let ((box (typeset-tree
              (make-superscript-tree
               (make-fraction-tree (tree-char 0 49) (tree-char 0 50))
               (tree-char 0 50)))))
    (is (= 778970 (n-width box)))
    (is (= 999321 (n-height box)))
    (is (= 449545 (n-depth box)))))

(test B10-delimited-superscript-is-kept
  "A superscript on a \\left...\\right group attaches to the whole fence, as
TeX's inner_noad does.  Attaching it to the left_noad dropped it.  pdftex
$\\left(x\\right)^2$ in display style: W 1178285, H 625142, D 163840 sp."
  (let ((box (typeset-tree
              (make-superscript-tree
               (make-delimited-tree (tree-char 0 40)
                                    (tree-char 1 120)
                                    (tree-char 0 41))
               (tree-char 0 50)))))
    (is (= 1178285 (n-width box)))
    (is (= 625142 (n-height box)))
    (is (= 163840 (n-depth box)))))

(test B11-nested-fence-in-scripts
  "Fences inside one and two levels of scripts use the script/scriptscript
delimiter variants instead of crashing on an out-of-range font slot.  pdftex
$x^{y^{\\left(x\\right)}}$: W 1336744, H 714127, D 0; adding another script
level: W 1607308, H 846363, D 0."
  (let* ((f (make-delimited-tree (tree-char 0 40)
                                 (tree-char 1 120)
                                 (tree-char 0 41)))
         (x (tree-char 1 120))
         (y (tree-char 1 121))
         (z (tree-char 1 122))
         (two (typeset-tree-cm
               (make-superscript-tree x (make-superscript-tree y f))))
         (three (typeset-tree-cm
                 (make-superscript-tree
                  x (make-superscript-tree y (make-superscript-tree z f))))))
    (is (= 1336744 (n-width two)))
    (is (= 714127 (n-height two)))
    (is (= 0 (n-depth two)))
    (is (= 1607308 (n-width three)))
    (is (= 846363 (n-height three)))
    (is (= 0 (n-depth three)))))

(test B12-delimiter-centering-at-script-sizes
  "var_delimiter centers on the axis of the *current size*.  It passed the size
code to MATH-FONT-STYLE-PARAM, which read it as a style and used the text-size
axis, so every script/scriptscript delimiter sat 0.75–1.25pt too high.
pdftex \\scriptstyle\\left(x\\right): W 706790, H 344064, D 114688;
\\scriptscriptstyle: W 614405, H 245760, D 81920."
  (flet ((fence (style)
           (typeset-tree (make-delimited-tree (tree-char 0 40)
                                              (tree-char 1 120)
                                              (tree-char 0 41))
                         style)))
    (let ((script (fence script-style))
          (scriptscript (fence script-script-style)))
      (is (= 706790 (n-width script)))
      (is (= 344064 (n-height script)))
      (is (= 114688 (n-depth script)))
      (is (= 614405 (n-width scriptscript)))
      (is (= 245760 (n-height scriptscript)))
      (is (= 81920 (n-depth scriptscript))))))

(test B13-invalid-font-slot-is-an-error
  "Family and size code are checked before indexing the font vector; a bad size
code used to aref past the 16-slot vector."
  ;; Family 4 现在是数字专用 family（合法）；越界用 family 5。
  (signals error (math-font-for (fonts-default) 5 0))
  (signals error (math-font-for (fonts-default) 0 3)))

(test B14-scripted-fence-group
  "A script saved on the right noad of \\left...\\right belongs to the whole
group: pass 2 packs the left delimiter, content and right delimiter into one
box and makes the script on it.  Without this, the application's
(SUP (FENCE :PAREN X) 2) rendered as (FENCE :PAREN X).  pdftex
$\\left(x\\right)^2$ display: W 1178285, H 625142, D 163840."
  (let* ((left (left-noad (make-delimiter 0 40 3 0)))
         (x (char-noad 1 120))
         (right (right-noad (make-delimiter 0 41 3 1))))
    (setf (n-supscr right) (mfield (mseq (char-noad 0 50))))
    (let ((box (typeset-mlist (nl left x right))))
      (is (= 1178285 (n-width box)))
      (is (= 625142 (n-height box)))
      (is (= 163840 (n-depth box))))))

(test B15-svg-draws-extension-nodes
  "The SVG renderer used to drop :cancel-line and :wide-char, and skipped the
width of :placeholder (so later glyphs shifted left).  The CLIM renderer handles
all three; this keeps the test/example SVG output in step."
  (let* ((font (math-font-for (fonts-default) 0 0))
         (box (hpack
               (nl (cancel-line-node 100000 200000 0)
                   (wide-char-node font 65 150000 300000 0)
                   (placeholder-node)
                   (char-noad 0 66))
               0 +additional+))
         (svg (render-to-svg box)))
    (is (search "<line" svg))
    (is (svg-well-formed-p svg))
    (is (plusp (+ (count-substring "<text" svg)
                  (count-substring "<path" svg))))))

(test B16-nested-scripts-share-one-noad
  "a_k^b with an editor path must stack the scripts, not put b after k.

ATTACH-SCRIPT wraps a base in an ord noad so the base keeps its own source
path.  With a non-NIL path, the subscript wraps the accent, then the
superscript wraps that wrapper; pass 1 typesets \"accent + k\" first and attaches
the superscript to its right, so k and b sit side by side (user 2026-11-30
reported \\hat{a}_k^{dag}).  The wrapper must take over the scripts already on
the base, leaving one noad with both slots for MAKE-SCRIPTS to vpack."
  (let* ((formula (eikonal.math:make-math-formula
                   (eikonal.math:seq
                    (eikonal.math:var "x")
                    (eikonal.math:sup
                     (eikonal.math:sub
                      (eikonal.math:accent :hat (eikonal.math:var "b"))
                      (eikonal.math:var "k"))
                     (eikonal.math:var "dagger")))))
         (cells (eikonal.math:formula-sub-boxes formula))
         (k (cdr (assoc '(1 0 1) cells :test #'equal)))
         (dagger (cdr (assoc '(1 1) cells :test #'equal))))
    (is (not (null k)))
    (is (not (null dagger)))
    (when (and k dagger)
      (is (= (eikonal.typesetting:box-x k)
             (eikonal.typesetting:box-x dagger))))))
