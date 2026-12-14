;;;; snapshots.lisp — exact (width height depth) geometry snapshots
;;;;
;;;; Values are in sp and are the direct output of TeX's hpack/vpackage on the
;;;; box tree produced by mlist_to_hlist. They pin the whole pipeline.

(in-package :eikonal.math.typesetting.tests)

(in-suite :typesetting/snapshots)

(defparameter *snapshot-formulas*
  `((:char-x             . ,(lambda () (typeset-tree (tree-char 1 120))))
    (:superscript       . ,(lambda () (typeset-tree
                                        (make-superscript-tree (tree-char 1 120)
                                                               (tree-char 0 50)))))
    (:subscript         . ,(lambda () (typeset-tree
                                       (make-subscript-tree (tree-char 1 120)
                                                            (tree-char 0 50)))))
    (:both-scripts      . ,(lambda () (typeset-tree
                                       (make-subscript-tree
                                        (make-superscript-tree (tree-char 1 120)
                                                               (tree-char 0 50))
                                        (tree-char 0 49)))))
    (:fraction          . ,(lambda () (typeset-tree
                                       (make-fraction-tree (tree-char 0 49)
                                                           (tree-char 0 50)))))
    (:nested-fraction   . ,(lambda () (typeset-tree
                                       (make-fraction-tree
                                        (make-fraction-tree (tree-char 0 49)
                                                            (tree-char 0 50))
                                        (tree-char 0 51)))))
    (:radical           . ,(lambda () (typeset-tree (make-radical-tree (tree-char 1 120)))))
    (:frac-sqrt         . ,(lambda () (typeset-tree
                                       (make-fraction-tree
                                        (make-radical-tree (tree-char 1 120))
                                        (tree-char 0 50)))))
    (:nested-superscript . ,(lambda () (typeset-tree
                                        (make-superscript-tree
                                         (tree-char 1 120)
                                         (make-superscript-tree (tree-char 1 121)
                                                                (tree-char 0 50))))))
    (:overline          . ,(lambda () (typeset-tree (make-over-tree (tree-char 1 120)))))
    (:under-rule        . ,(lambda () (typeset-tree (make-under-tree (tree-char 1 120)))))
    ;; \tilde uses cmr10 (family 0) char 126 (tenrm ~), not the cmsy tilde.
    (:accent            . ,(lambda () (typeset-tree
                                       (make-accent-tree (mc 0 126) (tree-char 1 120)))))
    (:delimited         . ,(lambda () (typeset-tree
                                       (make-delimited-tree (tree-char 0 40)
                                                            (tree-char 1 120)
                                                            (tree-char 0 41)))))
    (:binomial          . ,(lambda () (typeset-tree
                                       (make-binomial-tree (tree-char 1 110)
                                                           (tree-char 1 107)))))
    (:matrix-2x2        . ,(lambda () (typeset-tree
                                       (make-matrix-tree
                                        (list (list (tree-char 1 97) (tree-char 1 98))
                                              (list (tree-char 1 99) (tree-char 1 100)))))))
    (:spacing-ord-bin-ord . ,(lambda ()
                               (typeset-mlist
                                (nl (char-noad 1 97)
                                    (bin-noad (make-math-char-field (mc 2 0)))
                                    (char-noad 1 98)))))))

(defparameter *expected-geometry*
  '((:char-x 374556 282168 0)
    (:superscript 668559 566233 0)
    (:subscript 668559 282168 98303)
    (:both-scripts 668559 566233 162016)
    (:fraction 484967 865699 449545)
    (:nested-fraction 575807 1035257 449545)
    (:radical 920691 556461 125111)
    (:frac-sqrt 1077977 967822 449545)
    (:nested-superscript 945347 679538 0)
    (:overline 374556 413233 0)
    (:under-rule 374556 282168 131065)
    (:accent 374556 437688 0)
    (:delimited 884282 491520 163840)
    (:binomial 1358210 950279 622600)
    ;; height/depth are split around the math axis since MAKE-MATRIX centers
    ;; the grid like plain TeX's \vcenter (the total is unchanged: 1237902).
    ;; 2026-11-29: the matrix box gets 1/4 quad of air above and below
    ;; (MAKE-MATRIX), so its fences reach LaTeX's height.
    ;; 2026-12-05: each cell also owns half a colsep of padding on its outer
    ;; side (LAYOUT-GRID, LaTeX's \arraycolsep), so the width grew by one gap:
    ;; 1015202 + 327680.  The grid overlay's frame rides on that padding.
    (:matrix-2x2 1342882 946631 618951)
    ;; ord->bin->ord: two medium spaces (4mu each). 1mu = 36408sp (tex.web
    ;; x_over_n(655361,18) truncates), giving a-b = 1428664 exactly as TeX.
    (:spacing-ord-bin-ord 1428664 455111 54613)))

(test geometry-snapshots
  (dolist (pair *snapshot-formulas*)
    (let* ((name (car pair))
           (box (funcall (cdr pair)))
           (expected (cdr (assoc name *expected-geometry*))))
      (is (equal (list (n-width box) (n-height box) (n-depth box)) expected)
          "~A: got ~A expected ~A"
          name (list (n-width box) (n-height box) (n-depth box)) expected))))

;;; ---------------------------------------------------------------------------
;;; Extended gallery.  Every triple below is what real TeX produces for the
;;; same source, read back with \number\wd/\ht/\dp of
;;; \hbox{$\displaystyle <source>$} using pdftex and plain TeX.
;;; ---------------------------------------------------------------------------

(defparameter *extended-snapshot-formulas*
  `((:continued-fraction . ,(lambda ()
                              (typeset-tree
                               (make-fraction-tree
                                (tree-char 0 49)
                                (make-fraction-tree
                                 (tree-char 0 49)
                                 (make-fraction-tree (tree-char 0 49) (tree-char 0 50)))))))
    (:nested-radical . ,(lambda ()
                          (typeset-tree
                           (make-radical-tree
                            (make-radical-tree (make-radical-tree (tree-char 1 120)))))))
    (:accent-hat . ,(lambda ()
                      (typeset-tree (make-accent-tree (mc 0 94) (tree-char 1 120)))))
    (:accent-dot . ,(lambda ()
                      (typeset-tree (make-accent-tree (mc 0 95) (tree-char 1 120)))))
    (:superscripts-deep . ,(lambda ()
                             (typeset-tree
                              (make-superscript-tree
                               (tree-char 1 120)
                               (make-superscript-tree
                                (tree-char 1 121)
                                (make-superscript-tree (tree-char 1 122) (tree-char 0 50)))))))
    (:b-squared-minus-4ac . ,(lambda ()
                               (typeset-mlist
                                (mseq (math-tree-to-mlist
                                       (make-superscript-tree (tree-char 1 98) (tree-char 0 50)))
                                      (mbin 2 0) (mchr 0 52) (mchr 1 97) (mchr 1 99)))))
    (:sqrt-compound . ,(lambda ()
                         (typeset-mlist
                          (mseq (mradical
                                 (mseq (math-tree-to-mlist
                                        (make-superscript-tree (tree-char 1 98) (tree-char 0 50)))
                                       (mbin 2 0) (mchr 0 52) (mchr 1 97) (mchr 1 99)))))))
    ;; \int_0^1 x^2 dx  (sub/sup are side scripts: \int is \nolimits)
    (:integral . ,(lambda ()
                    (typeset-mlist
                     (mseq (mop 3 82 :limits :nolimits
                                :sup (mseq (mchr 0 49)) :sub (mseq (mchr 0 48)))
                           (math-tree-to-mlist
                            (make-superscript-tree (tree-char 1 120) (tree-char 0 50)))
                           (mchr 1 100) (mchr 1 120)))))
    ;; \left(1\over2\right) with TeX's delcode (small cmr10, large cmex10)
    (:left-fraction . ,(lambda ()
                         (typeset-tree
                          (make-delimited-tree
                           (tree-char 0 40)
                           (make-fraction-tree (tree-char 0 49) (tree-char 0 50))
                           (tree-char 0 41)))))
    ;; \left({{1\over2}\over{3\over4}}\right)
    (:left-fraction-nested . ,(lambda ()
                                (typeset-tree
                                 (make-delimited-tree
                                  (tree-char 0 40)
                                  (make-fraction-tree
                                   (make-fraction-tree (tree-char 0 49) (tree-char 0 50))
                                   (make-fraction-tree (tree-char 0 51) (tree-char 0 52)))
                                  (tree-char 0 41)))))
    ;; \sum_{i=1}^n {1\over i^2}
    (:sum-fraction . ,(lambda ()
                        (typeset-mlist
                         (mseq (mop 3 88
                                    :sup (mseq (mchr 1 110))
                                    :sub (mseq (mchr 1 105) (mrel 0 61) (mchr 0 49)))
                               (mfrac (mseq (mchr 0 49))
                                      (mseq (math-tree-to-mlist
                                             (make-superscript-tree (tree-char 1 105)
                                                                    (tree-char 0 50)))))))))
    ;; x={-b\pm\sqrt{b^2-4ac}\over2a}
    (:quadratic . ,(lambda ()
                     (typeset-mlist
                      (mseq (mchr 1 120) (mrel 0 61)
                            (mfrac (mseq (mbin 2 0) (mchr 1 98) (mbin 2 6)
                                         (mradical
                                          (mseq (math-tree-to-mlist
                                                 (make-superscript-tree (tree-char 1 98)
                                                                        (tree-char 0 50)))
                                                (mbin 2 0) (mchr 0 52) (mchr 1 97) (mchr 1 99))))
                                   (mseq (mchr 0 50) (mchr 1 97)))))))))

(defparameter *extended-expected-geometry*
  '((:continued-fraction 694866 865699 902258)
    (:nested-radical 2231413 1164403 434689)
    (:accent-hat 374556 455111 0)
    (:accent-dot 374556 437688 0)
    (:superscripts-deep 1215911 811774 0)
    (:b-squared-minus-4ac 2333959 566233 54613)
    (:sqrt-compound 2989320 696093 116559)
    (:integral 2442809 1025647 597113)
    (:left-fraction 1449807 950279 622600)
    (:left-fraction-nested 1540647 1035257 707577)
    (:sum-fraction 1732926 1082257 838772)
    (:quadratic 5877716 1041915 449545)))

;;; Fold the extended gallery into the tables the test iterates over.
(setf *snapshot-formulas* (append *snapshot-formulas* *extended-snapshot-formulas*)
      *expected-geometry* (append *expected-geometry* *extended-expected-geometry*))

;;; ---------------------------------------------------------------------------
;;; Greek gallery.  \Gamma..\Omega come from the roman font (family 0, OT1
;;; slots 0-10); \alpha..\omega and the variants from cmmi (family 1).  All
;;; triples are again what real TeX prints for the same source.
;;; ---------------------------------------------------------------------------

(defparameter *greek-snapshot-formulas*
  `((:greek-capital-gamma . ,(lambda () (typeset-tree (tree-char 0 0))))
    (:greek-alpha . ,(lambda () (typeset-tree (tree-char 1 11))))
    (:greek-alpha-plus-beta . ,(lambda ()
                                 (typeset-mlist
                                  (mseq (mchr 1 11) (mbin 0 43) (mchr 1 12)))))
    (:greek-alpha-squared . ,(lambda ()
                               (typeset-tree
                                (make-superscript-tree (tree-char 1 11) (tree-char 0 50)))))
    (:greek-sqrt-alpha . ,(lambda ()
                            (typeset-tree (make-radical-tree (tree-char 1 11)))))
    (:greek-pi-over-two . ,(lambda ()
                             (typeset-tree
                              (make-fraction-tree (tree-char 1 25) (tree-char 0 50)))))
    ;; \Gamma({n\over2})
    (:greek-gamma-function . ,(lambda ()
                                (typeset-mlist
                                 (mseq (mchr 0 0)
                                       (open-noad (make-math-char-field (mc 0 40)))
                                       (mfrac (mseq (mchr 1 110)) (mseq (mchr 0 50)))
                                       (close-noad (make-math-char-field (mc 0 41)))))))
    ;; \sum_i \alpha_i
    (:greek-sum-alpha . ,(lambda ()
                           (typeset-mlist
                            (mseq (mop 3 88 :sub (mseq (mchr 1 105)))
                                  (math-tree-to-mlist
                                   (make-subscript-tree (tree-char 1 11) (tree-char 1 105)))))))
    ;; e^{i\pi}+1=0
    (:greek-euler-pi . ,(lambda ()
                          (let ((e (math-tree-to-mlist (tree-char 1 101))))
                            (setf (n-supscr e)
                                  (make-sub-mlist-field (mseq (mchr 1 105) (mchr 1 25))))
                            (typeset-mlist (mseq e (mbin 0 43) (mchr 0 49)
                                                 (mrel 0 61) (mchr 0 48))))))))

(defparameter *greek-expected-geometry*
  '((:greek-capital-gamma 409601 447828 0)
    (:greek-alpha 421661 282168 0)
    (:greek-alpha-plus-beta 1627927 455111 127431)
    (:greek-alpha-squared 715664 566233 0)
    (:greek-sqrt-alpha 967796 556461 125111)
    (:greek-pi-over-two 554372 725524 449545)
    (:greek-gamma-function 1469983 725524 449545)
    (:greek-sum-alpha 1693280 688132 838772)
    (:greek-euler-pi 3176426 574151 54613)))

(setf *snapshot-formulas* (append *snapshot-formulas* *greek-snapshot-formulas*)
      *expected-geometry* (append *expected-geometry* *greek-expected-geometry*))
