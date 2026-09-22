(cl:in-package #:eikonal.trucler.native.sbcl)

(defmethod eikonal.trucler:describe-block
    ((client client) (env null) (name symbol))
  (eikonal.trucler:describe-block client *null-lexical-environment* name))

(defmethod eikonal.trucler:describe-block
    ((client client) (env sb-kernel:lexenv) (name symbol))
  (let ((entry (assoc name (sb-c::lexenv-blocks env))))
    (if entry
        (make-instance 'block-description
          :name name
          :identity (cdr entry))
        nil)))
