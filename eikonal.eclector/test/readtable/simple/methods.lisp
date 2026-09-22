(cl:in-package #:eikonal.eclector.readtable.simple.test)

(in-suite :eclector.readtable.simple)

(test readtablep.smoke
  "Smoke test for the method on the READTABLEP protocol function."
  (is-false (eikonal.eclector.readtable:readtablep 1))
  (is-true (eikonal.eclector.readtable:readtablep
            (make-instance 'eikonal.eclector.readtable.simple:readtable))))
