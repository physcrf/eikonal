;;;; packages.lisp — test package, suite hierarchy and entry point

(defpackage :eikonal.math.typesetting.tests 
  (:use :cl :eikonal.math.typesetting :fiveam)
  (:export #:run-typesetting-tests
           #:fonts-default #:param #:mc #:tree-char #:char-noad #:env-default
           #:typeset-tree #:typeset-mlist #:cur-mu-at
           #:find-child #:find-node #:nth-child #:collect-nodes
           #:count-nodes #:child-shift #:box-width #:box-h #:box-d
           #:svg-element-counts #:svg-well-formed-p #:count-substring))

(in-package :eikonal.math.typesetting.tests)

(def-suite :typesetting :description "eikonal.math.typesetting: TeX-faithful math typesetting")

(def-suite :typesetting/invariants :in :typesetting)
(def-suite :typesetting/tex-correctness :in :typesetting)
(def-suite :typesetting/snapshots :in :typesetting)
(def-suite :typesetting/svg :in :typesetting)
(def-suite :typesetting/formulas :in :typesetting)
(def-suite :typesetting/greek :in :typesetting)
(def-suite :typesetting/bug-regressions :in :typesetting)

(defun run-typesetting-tests ()
  "Run the whole :typesetting suite; return T iff everything passed."
  (let ((results (5am:run :typesetting)))
    (5am:explain! results)
    (5am:results-status results)))
