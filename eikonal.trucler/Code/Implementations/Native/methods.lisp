(cl:in-package #:eikonal.trucler.native)

(defmethod eikonal.trucler:global-environment
    ((client client) (env null))
  nil)

(defmethod eikonal.trucler:global-environment-p
    ((client client) (env null))
  t)
