(cl:in-package #:eikonal.trucler.reference)

(defgeneric check-restriction (environment description))

(defmethod check-restriction (environment description)
  description)

(defmethod check-restriction (environment (description eikonal.trucler:local-function-description))
  (if (restricted-p environment)
      (error "Macrolet expander uses local function ~s" (eikonal.trucler:name description))
      description))

(defmethod check-restriction (environment (description eikonal.trucler:lexical-variable-description))
  (if (restricted-p environment)
      (error "Macrolet expander uses lexical variable ~s" (eikonal.trucler:name description))
      description))

(defmethod check-restriction (environment (description eikonal.trucler:block-description))
  (if (restricted-p environment)
      (error "Macrolet expander uses block ~s" (eikonal.trucler:name description))
      description))

(defmethod check-restriction (environment (description eikonal.trucler:tag-description))
  (if (restricted-p environment)
      (error "Macrolet expander uses tag ~s" (eikonal.trucler:name description))
      description))

(defmethod eikonal.trucler:describe-variable ((client client) (environment environment) name)
  (let* ((descriptions (variable-description environment))
         (description (find name descriptions :test #'eq :key #'eikonal.trucler:name)))
    (when (null description)
      (let* ((global-environment (global-environment environment))
             (global-description (eikonal.trucler:describe-variable client global-environment name)))
        (setf description global-description)
        (unless (null global-description)
          ;; Cache the global description locally.
          (reinitialize-instance environment
            :variable-description (cons description descriptions)))))
    (check-restriction environment description)))

(defmethod eikonal.trucler:describe-function ((client client) (environment environment) name)
  (let* ((descriptions (function-description environment))
         (description (find name descriptions :test #'equal :key #'eikonal.trucler:name)))
    (when (null description)
      (let* ((global-environment (global-environment environment))
             (global-description (eikonal.trucler:describe-function client global-environment name)))
        (setf description global-description)
        (unless (null global-description)
          ;; Cache the global description locally.
          (reinitialize-instance environment
            :function-description (cons description descriptions)))))
    (check-restriction environment description)))

(defmethod eikonal.trucler:describe-block ((client client) (environment environment) name)
  (let* ((descriptions (block-description environment))
         (description (find name descriptions :test #'eq :key #'eikonal.trucler:name)))
    description))

(defmethod eikonal.trucler:describe-tag ((client client) (environment environment) tag)
  (let* ((descriptions (tag-description environment))
         (description (find tag descriptions :test #'eql :key #'eikonal.trucler:name)))
    (check-restriction environment description)))

(defmethod eikonal.trucler:describe-optimize ((client client) (environment environment))
  (let* ((description (optimize-description environment)))
    (when (null description)
      (let* ((global-environment (global-environment environment))
             (global-description (eikonal.trucler:describe-optimize client global-environment)))
        (setf description global-description)
        (unless (null global-description)
          ;; Cache the global description locally.
          (reinitialize-instance environment
            :optimize-description description))))
    description))

(defmethod eikonal.trucler:describe-declarations ((client client)
                                          (environment environment))
  (let ((description (declarations-description environment)))
    (if (null description)
        ;; Get from the global environment.
        (eikonal.trucler:describe-declarations client (global-environment environment))
        description)))

(defmethod eikonal.trucler:global-environment
    ((client client) (environment environment))
  (global-environment environment))

(defmethod eikonal.trucler:global-environment-p
    ((client client) (environment environment))
  (and (null (function-description environment))
       (null (variable-description environment))
       (null (block-description environment))
       (null (tag-description environment))
       (null (optimize-description environment))))
