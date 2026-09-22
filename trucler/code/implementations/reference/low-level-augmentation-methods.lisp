(cl:in-package #:eikonal.trucler.reference)

(defmethod eikonal.trucler:augment-with-variable-description
    ((client client) (environment environment) (variable-description eikonal.trucler:variable-description))
  (eikonal.trucler:quasi-clone environment
		       :variable-description
		       (cons variable-description
			     (variable-description environment))))

(defmethod eikonal.trucler:augment-with-function-description
    ((client client) (environment environment) (function-description eikonal.trucler:function-description))
  (eikonal.trucler:quasi-clone environment
		       :function-description
		       (cons function-description
			     (function-description environment))))

(defmethod eikonal.trucler:augment-with-block-description
    ((client client) (environment environment) (block-description eikonal.trucler:block-description))
  (eikonal.trucler:quasi-clone environment
		       :block-description
		       (cons block-description
			     (block-description environment))))

(defmethod eikonal.trucler:augment-with-tag-description
    ((client client) (environment environment) (tag-description eikonal.trucler:tag-description))
  (eikonal.trucler:quasi-clone environment
		       :tag-description
		       (cons tag-description
			     (tag-description environment))))

(defmethod eikonal.trucler:augment-with-optimize-description
    ((client client) (environment environment) (optimize-description eikonal.trucler:optimize-description))
  (eikonal.trucler:quasi-clone environment
		       :optimize-description
                       optimize-description))
