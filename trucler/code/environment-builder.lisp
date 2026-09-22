(cl:in-package #:eikonal.trucler)

(defgeneric make-environment-builder
    (client environment))

(defgeneric finalize-environment-builder
    (client environment-builder))
