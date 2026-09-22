(cl:in-package #:eikonal.trucler.native.sbcl)

(defmethod eikonal.trucler:describe-declarations
    ((client client) (env null))
  (eikonal.trucler:describe-declarations client *null-lexical-environment*))

(defmethod eikonal.trucler:describe-declarations
    ((client client) (env sb-kernel:lexenv))
  (make-instance 'declarations-description
    :declarations (copy-list sb-int:*recognized-declarations*)))
