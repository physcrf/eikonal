(cl:in-package #:eikonal.trucler.reference)

(defmethod eikonal.trucler:add-lexical-variable
    ((client client) (environment environment) symbol &optional identity)
  (eikonal.trucler:augment-with-variable-description
   client environment
   (make-instance (eikonal.trucler:lexical-variable-description-class client)
     :name symbol
     :identity identity)))

(defmethod eikonal.trucler:add-local-special-variable
    ((client client) (environment environment) symbol)
  (eikonal.trucler:augment-with-variable-description
   client environment
   (make-instance (eikonal.trucler:local-special-variable-description-class client)
     :name symbol)))

(defmethod eikonal.trucler:add-local-symbol-macro
    ((client client) (environment environment) symbol expansion)
  (eikonal.trucler:augment-with-variable-description
   client environment
   (make-instance (eikonal.trucler:local-symbol-macro-description-class client)
     :name symbol
     :expansion expansion)))

(defmethod eikonal.trucler:add-local-function
    ((client client) (environment environment) symbol &optional identity)
  (eikonal.trucler:augment-with-function-description
   client environment
   (make-instance (eikonal.trucler:local-function-description-class client)
     :name symbol
     :identity identity)))

(defmethod eikonal.trucler:add-local-macro
    ((client client) (environment environment) symbol expander)
  (eikonal.trucler:augment-with-function-description
   client environment
   (make-instance (eikonal.trucler:local-macro-description-class client)
     :name symbol
     :expander expander)))

(defmethod eikonal.trucler:add-block
    ((client client) (environment environment) symbol &optional identity)
  (eikonal.trucler:augment-with-block-description
   client environment
   (make-instance (eikonal.trucler:block-description-class client)
     :name symbol
     :identity identity)))

(defmethod eikonal.trucler:add-tag
    ((client client) (environment environment) tag &optional identity)
  (eikonal.trucler:augment-with-tag-description
   client environment
   (make-instance (eikonal.trucler:tag-description-class client)
     :name tag
     :identity identity)))

(defmethod eikonal.trucler:add-variable-type
    ((client client) (environment environment) symbol type)
  (let ((description (eikonal.trucler:describe-variable client environment symbol)))
    (eikonal.trucler:augment-with-variable-description
     client environment
     (eikonal.trucler:merge-type client description type))))

(defmethod eikonal.trucler:add-variable-ignore
    ((client client) (environment environment) symbol ignore)
  (let ((description (eikonal.trucler:describe-variable client environment symbol)))
    (eikonal.trucler:augment-with-variable-description
     client environment
     (eikonal.trucler:merge-ignore client description ignore))))

(defmethod eikonal.trucler:add-variable-dynamic-extent
    ((client client) (environment environment) variable-name)
  (let ((description (eikonal.trucler:describe-variable client environment variable-name)))
    (eikonal.trucler:augment-with-variable-description
     client environment
     (eikonal.trucler:merge-dynamic-extent client description))))

(defmethod eikonal.trucler:add-inline
    ((client client) (environment environment) function-name inline)
  (let ((description (eikonal.trucler:describe-function client environment function-name)))
    (loop while (null description)
          do (restart-case
                 (error 'eikonal.trucler:undefined-function-referred-to-by-inline-declaration
                        :name function-name
                        :origin nil)
               (eikonal.trucler:try-again ()
                 :report "Try to access description of function again"
                 (setf description
                       (eikonal.trucler:describe-function client environment function-name)))
               (eikonal.trucler:ignore-declaration ()
                 :report "Ignore the INLINE or NOTINLINE declaration"
                 (return-from eikonal.trucler:add-inline environment))))
    (eikonal.trucler:augment-with-function-description
     client environment
     (eikonal.trucler:merge-inline client description inline))))

(defmethod eikonal.trucler:add-inline-data
    ((client client) (environment environment) function-name inline-data)
  (let ((description (eikonal.trucler:describe-function client environment function-name)))
    (eikonal.trucler:augment-with-function-description
     client environment
     (eikonal.trucler:merge-inline-data client description inline-data))))

(defmethod eikonal.trucler:add-function-type
    ((client client) (environment environment) function-name type)
  (let ((description (eikonal.trucler:describe-function client environment function-name)))
    (eikonal.trucler:augment-with-function-description
     client environment
     (eikonal.trucler:merge-type client description type))))

(defmethod eikonal.trucler:add-function-ignore
    ((client client) (environment environment) function-name ignore)
  (let ((description (eikonal.trucler:describe-function client environment function-name)))
    (eikonal.trucler:augment-with-function-description
     client environment
     (eikonal.trucler:merge-ignore client description ignore))))

(defmethod eikonal.trucler:add-function-dynamic-extent
    ((client client) (environment environment) function-name)
  (let ((description (eikonal.trucler:describe-function client environment function-name)))
    (eikonal.trucler:augment-with-function-description
     client environment
     (eikonal.trucler:merge-dynamic-extent client description))))

(defmethod eikonal.trucler:add-speed
    ((client client) (environment environment) value)
  (let ((description (eikonal.trucler:describe-optimize client environment)))
    (eikonal.trucler:augment-with-optimize-description
     client environment
     (eikonal.trucler:merge-speed client description value))))

(defmethod eikonal.trucler:add-compilation-speed
    ((client client) (environment environment) value)
  (let ((description (eikonal.trucler:describe-optimize client environment)))
    (eikonal.trucler:augment-with-optimize-description
     client environment
     (eikonal.trucler:merge-compilation-speed client description value))))

(defmethod eikonal.trucler:add-debug
    ((client client) (environment environment) value)
  (let ((description (eikonal.trucler:describe-optimize client environment)))
    (eikonal.trucler:augment-with-optimize-description
     client environment
     (eikonal.trucler:merge-debug client description value))))

(defmethod eikonal.trucler:add-safety
    ((client client) (environment environment) value)
  (let ((description (eikonal.trucler:describe-optimize client environment)))
    (eikonal.trucler:augment-with-optimize-description
     client environment
     (eikonal.trucler:merge-safety client description value))))

(defmethod eikonal.trucler:add-space
    ((client client) (environment environment) value)
  (let ((description (eikonal.trucler:describe-optimize client environment)))
    (eikonal.trucler:augment-with-optimize-description
     client environment
     (eikonal.trucler:merge-space client description value))))
