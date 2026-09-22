(cl:in-package #:eikonal.eclector.readtable.test)

(in-suite :eclector.readtable)

(test set-syntax-from-char.smoke
  "Smoke test for the SET-SYNTAX-FROM-CHAR function."
  (let* ((from eikonal.eclector.reader:*readtable*)
         (to   (eikonal.eclector.readtable:copy-readtable from)))
    (is (eq t (eikonal.eclector.readtable:set-syntax-from-char #\! #\; to from)))))
