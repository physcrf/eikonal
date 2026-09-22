(cl:in-package #:eikonal.trucler.native.sbcl)

(defmethod eikonal.trucler:describe-tag
    ((client client) (env null) tag)
  (eikonal.trucler:describe-tag client *null-lexical-environment* tag))

(defmethod eikonal.trucler:describe-tag
    ((client client) (env sb-kernel:lexenv) tag)
  (let ((entry (assoc tag (sb-c::lexenv-tags env))))
    (if entry
        (make-instance 'tag-description
          :name tag
          :identity (cdr entry))
        nil)))
