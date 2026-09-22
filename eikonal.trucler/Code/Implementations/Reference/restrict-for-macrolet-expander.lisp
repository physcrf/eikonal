(cl:in-package #:eikonal.trucler.reference)

(defmethod eikonal.trucler:restrict-for-macrolet-expander
    ((client client) (environment environment))
  (eikonal.trucler:quasi-clone environment :restricted-p t))
