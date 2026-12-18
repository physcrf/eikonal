;;;; formulas.lisp — multi-atom formulas that exercise the whole pipeline

(in-package :eikonal.math.typesetting.tests)

(in-suite :typesetting/formulas)

;;; Small helpers to compose trees.
(defun t+ () (tree-char 0 43))
(defun t- () (tree-char 0 45))
(defun t= () (tree-char 0 61))
(defun tcomma () (tree-char 0 44))
(defun op-tree (family code) (make-math-char-tree (mc family code)))

(defun bin-n (family code) (bin-noad (make-math-char-field (mc family code))))
(defun rel-n (family code) (rel-noad (make-math-char-field (mc family code))))

(defmacro m (&rest trees)
  "Typeset a sequence of trees as one mlist (spacing applies between them)."
  `(typeset-mlist (nl ,@(mapcar (lambda (tr) `(math-tree-to-mlist ,tr)) trees))))

(test formula-x-plus-y
  (let ((box (typeset-mlist (nl (char-noad 1 120)
                                (bin-n 0 43)
                                (char-noad 1 121)))))
    (is (plusp (n-width box)))
    (is (= 2 (length (collect-nodes box :glue))))))   ; x-bin and bin-y both medium

(test formula-quadratic
  (let ((box (m (tree-char 1 120) (t=)
                (make-fraction-tree (t-)
                                    (make-fraction-tree (tree-char 0 50)
                                                        (tree-char 0 97))))))
    (is (plusp (n-height box)))
    (is (svg-well-formed-p (render-to-svg box)))))

(test formula-euler
  (let ((box (m (make-superscript-tree (tree-char 1 101)
                                       (make-superscript-tree (tree-char 1 105)
                                                              (tree-char 0 112)))
                (t+) (tree-char 0 49)
                (t=) (tree-char 0 48))))
    (is (plusp (n-width box)))
    (is (svg-well-formed-p (render-to-svg box)))))

(test formula-sum-with-limits
  (let* ((op (make-operator-tree (mc 3 88) :limits))
         (sum (make-math-tree :label :superscript
                              :children (list (make-math-tree
                                               :label :subscript
                                               :children (list op (tree-char 0 48)))
                                              (tree-char 1 110))))
         (box (m sum (make-superscript-tree (tree-char 1 120) (tree-char 0 50)))))
    (is (plusp (n-height box)))
    (is (svg-well-formed-p (render-to-svg box)))))

(test formula-binomial
  (let* ((box (typeset-tree (make-binomial-tree (tree-char 1 110)
                                                (tree-char 1 107))))
         (svg (render-to-svg box)))
    (is (svg-well-formed-p svg))
    (is (= 0 (count-nodes box :rule)))          ; \atop: no fraction rule
    (let ((counts (svg-element-counts svg)))
      ;; n and k are text; the two big parentheses are variant outlines
      (is (>= (cdr (assoc :glyph counts)) 2))
      (is (>= (cdr (assoc :design counts)) 2)))))

(test formula-delimited-fraction
  (let* ((inner (make-fraction-tree (tree-char 0 49) (tree-char 0 50)))
         (tree (make-delimited-tree (tree-char 0 40) inner (tree-char 0 41)))
         (box (typeset-tree tree)))
    (is (plusp (n-height box)))
    (is (svg-well-formed-p (render-to-svg box)))))

(test formula-matrix-2x2
  (let* ((tree (make-matrix-tree (list (list (tree-char 1 97) (tree-char 1 98))
                                      (list (tree-char 1 99) (tree-char 1 100)))))
         (box (typeset-tree tree))
         (svg (render-to-svg box)))
    (is (plusp (n-width box)))
    (is (svg-well-formed-p svg))
    (is (= 4 (cdr (assoc :glyph (svg-element-counts svg)))))))
