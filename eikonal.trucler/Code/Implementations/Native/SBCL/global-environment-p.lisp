(cl:in-package #:eikonal.trucler.native.sbcl)

(defmethod eikonal.trucler:global-environment-p
    ((client client) (env sb-kernel:lexenv))
  (sb-c::null-lexenv-p env))
