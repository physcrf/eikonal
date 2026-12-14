;;;; invariants.lisp — always-true properties of the TeX model

(in-package :eikonal.math.typesetting.tests)

(in-suite :typesetting/invariants)

(test hpack-empty-box
  (let ((b (hpack nil 0 +additional+)))
    (is (eq (n-type b) :hlist))
    (is (zerop (n-width b)))
    (is (zerop (n-height b)))
    (is (zerop (n-depth b)))))

(test hpack-accounts-for-shift
  (let* ((inner (hpack nil 0 +additional+))
         (rule (new-rule 100 20))
         (head (nl inner rule))
         (b nil))
    (setf (n-shift inner) 30)
    (setf b (hpack head 0 +additional+))
    (is (= (n-height b) 100))
    (is (= (n-depth b) 30))))

(test hpack-glue-stretch-setting
  (let* ((g (make-glue-spec 0 1000 0))
         (box (hpack (new-glue g) 500 +exactly+)))
    (is (= (n-glue-sign box) +stretching+))
    (is (plusp (n-glue-set box)))))

(test hpack-glue-shrink-setting
  (let* ((g (make-glue-spec 1000 0 200))
         (box (hpack (new-glue g) 500 +exactly+)))
    (is (= (n-glue-sign box) +shrinking+))
    (is (plusp (n-glue-set box)))))

(test vpack-width-is-max-child-width
  (let* ((a (hpack nil 0 +additional+))
         (b (hpack nil 0 +additional+)))
    (setf (n-width a) 100)
    (setf (n-width b) 250)
    (is (= (n-width (vpack (nl a b) 0 +additional+)) 250))))

(test box-node-types
  (is (eq (n-type (new-hlist)) :hlist))
  (is (eq (n-type (new-vlist)) :vlist))
  (is (eq (n-type (new-kern 10)) :kern))
  (is (eq (n-type (fraction-rule 10)) :rule)))

(test noad-predicates
  (is (noad-p (ord-noad (make-empty-field))))
  (is (noad-p (bin-noad (make-empty-field))))
  (is (scripts-allowed-p (ord-noad (make-empty-field))))
  (is (not (scripts-allowed-p (left-noad (null-delimiter))))))

(test noad-type-index-matches-tex-order
  (is (= 0 (noad-type-index (ord-noad (make-empty-field)))))
  (is (= 1 (noad-type-index (op-noad (make-empty-field)))))
  (is (= 2 (noad-type-index (bin-noad (make-empty-field)))))
  (is (= 3 (noad-type-index (rel-noad (make-empty-field)))))
  (is (= 4 (noad-type-index (open-noad (make-empty-field)))))
  (is (= 7 (noad-type-index (inner-noad (make-empty-field))))))

(test field-predicates
  (let ((f (make-math-char-field (mc 1 120))))
    (is (field-math-char-p f))
    (is (not (field-empty-p f)))
    (is (eq (mc-code (field-math-char f)) 120)))
  (is (field-empty-p (make-empty-field)))
  (is (eq (field-type (make-sub-mlist-field nil)) :sub-mlist)))

(test math-style-derivations
  (is (= 4 (math-style-sup-style text-style)))
  (is (= 5 (math-style-sub-style text-style)))
  (is (= 6 (math-style-sup-style script-style)))
  (is (= 7 (math-style-sub-style script-style)))
  (is (= 1 (math-style-cramped display-style))))

(test typeset-produces-a-box
  (let ((b (typeset-tree (tree-char 1 120))))
    (is (member (n-type b) '(:hlist :vlist)))
    (is (>= (n-width b) 0))
    (is (>= (n-height b) 0))))

(test glue-width-in-box-applies-setting
  (let* ((g (make-glue-spec 100 100 0))
         (box (hpack (new-glue g) 200 +exactly+)))
    (is (= 200 (glue-width-in-box g box)))))
