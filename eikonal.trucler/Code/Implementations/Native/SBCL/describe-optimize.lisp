(cl:in-package #:eikonal.trucler.native.sbcl)

(defmethod eikonal.trucler:describe-optimize
    ((client client) (env null))
  (eikonal.trucler:describe-optimize client *null-lexical-environment*))

(defmethod eikonal.trucler:describe-optimize
    ((client client) (env sb-kernel:lexenv))
  (let ((policy (or (sb-c::lexenv-%policy env)
                    sb-c::*policy*)))
    (make-instance 'optimize-description
      :speed (sb-c::policy-quality policy 'speed)
      :compilation-speed (sb-c::policy-quality policy 'compilation-speed)
      :debug (sb-c::policy-quality policy 'debug)
      :space (sb-c::policy-quality policy 'space)
      :safety (sb-c::policy-quality policy 'safety))))
