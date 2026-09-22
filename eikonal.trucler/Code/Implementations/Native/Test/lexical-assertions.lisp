(in-package #:eikonal.trucler.native.test)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *client* (make-instance 'eikonal.trucler.native:client)))

(declaim (notinline touch))
(defun touch (x)
  (declare (ignore x))
  (values))

(defun boolean= (a b)
  (if (not a)
      (not b)
      (and b t)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Variables

(defmacro assert-lexical-variable
    (name &key (ignore nil) (type t) (dynamic-extent nil) &environment env)
  (let ((description (eikonal.trucler:describe-variable *client* env name)))
    (check-type description eikonal.trucler:lexical-variable-description)
    (with-accessors ((description-name eikonal.trucler:name)
                     (description-ignore eikonal.trucler:ignore)
                     (description-type eikonal.trucler:type)
                     (description-dynamic-extent eikonal.trucler:dynamic-extent))
        description
      (assert (eq description-name name))
      (assert (eq description-ignore ignore))
      (assert (subtypep description-type type))
      (assert (boolean= description-dynamic-extent dynamic-extent))))
  (unless (eq ignore 'cl:ignore)
    `(touch ,name)))

(defmacro assert-local-special-variable
    (name &key (ignore nil) (type t) &environment env)
  (let ((description (eikonal.trucler:describe-variable *client* env name)))
    (check-type description eikonal.trucler:local-special-variable-description)
    (with-accessors ((description-name eikonal.trucler:name)
                     (description-ignore eikonal.trucler:ignore)
                     (description-type eikonal.trucler:type))
        description
      (assert (eq description-name name))
      (assert (eq description-ignore ignore))
      (assert (subtypep description-type type))))
  (unless (eq ignore 'cl:ignore)
    `(touch ,name)))

(defmacro assert-global-special-variable
    (name &key (ignore nil) (type t) &environment env)
  (let ((description (eikonal.trucler:describe-variable *client* env name)))
    (check-type description eikonal.trucler:global-special-variable-description)
    (with-accessors ((description-name eikonal.trucler:name)
                     (description-ignore eikonal.trucler:ignore)
                     (description-type eikonal.trucler:type))
        description
      (assert (eq description-name name))
      (assert (eq description-ignore ignore))
      (assert (subtypep description-type type))))
  (unless (eq ignore 'cl:ignore)
    `(touch ,name)))

(defmacro assert-constant-variable
    (name &key (ignore nil) (value nil value-p) &environment env)
  (let ((description (eikonal.trucler:describe-variable *client* env name)))
    (check-type description eikonal.trucler:constant-variable-description)
    (with-accessors ((description-name eikonal.trucler:name)
                     (description-ignore eikonal.trucler:ignore)
                     (description-value eikonal.trucler:value))
        description
      (assert (eq description-name name))
      (assert (eq description-ignore ignore))
      (when value-p
        (assert (eql description-value value)))))
  (unless (eq ignore 'cl:ignore)
    `(touch ,name)))

(defmacro assert-local-symbol-macro-description
    (name &key (expansion nil expansion-p) &environment env)
  (let ((description (eikonal.trucler:describe-variable *client* env name)))
    (check-type description eikonal.trucler:local-symbol-macro-description)
    (when expansion-p
      (assert (equal expansion (eikonal.trucler:expansion description))))
    `(values)))

(defmacro assert-global-symbol-macro-description
    (name &key (expansion nil expansion-p) &environment env)
  (let ((description (eikonal.trucler:describe-variable *client* env name)))
    (check-type description eikonal.trucler:global-symbol-macro-description)
    (when expansion-p
      (assert (equal expansion (eikonal.trucler:expansion description))))
    `(values)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Functions

(defmacro assert-local-function-description
    (name &environment env)
  (let ((description (eikonal.trucler:describe-function *client* env name)))
    (check-type description eikonal.trucler:local-function-description)
    `(touch #',name)))

(defmacro assert-global-function-description
    (name &environment env)
  (let ((description (eikonal.trucler:describe-function *client* env name)))
    (check-type description eikonal.trucler:global-function-description)
    `(touch #',name)))

(defmacro assert-local-macro-description
    (name &environment env)
  (let ((description (eikonal.trucler:describe-function *client* env name)))
    (check-type description eikonal.trucler:local-macro-description)
    `(values)))

(defmacro assert-global-macro-description
    (name &environment env)
  (let ((description (eikonal.trucler:describe-function *client* env name)))
    (check-type description eikonal.trucler:global-macro-description)
    (assert (functionp (eikonal.trucler:expander description)))
    `(values)))

(defmacro assert-special-operator-description
    (name &environment env)
  (let ((description (eikonal.trucler:describe-function *client* env name)))
    (check-type description eikonal.trucler:special-operator-description)
    (assert (functionp (eikonal.trucler:expander description)))
    `(values)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Miscellaneous

(defmacro assert-block-description
    (name &environment env)
  (let ((description (eikonal.trucler:describe-block *client* env name)))
    (check-type description eikonal.trucler:block-description)
    `(values)))

(defmacro assert-tag-description
    (tag &environment env)
  (let ((description (eikonal.trucler:describe-tag *client* env tag)))
    (check-type description eikonal.trucler:tag-description)
    `(values)))

(defmacro assert-optimize-description
    (&key (speed nil speed-p)
       (compilation-speed nil compilation-speed-p)
       (debug nil debug-p)
       (space nil space-p)
       (safety nil safety-p)
     &environment env)
  (let ((description (eikonal.trucler:describe-optimize *client* env)))
    (check-type description eikonal.trucler:optimize-description)
    (when speed-p
      (assert (= (eikonal.trucler:speed description) speed)))
    (when compilation-speed-p
      (assert (= (eikonal.trucler:compilation-speed description) compilation-speed)))
    (when debug-p
      (assert (= (eikonal.trucler:debug description) debug)))
    (when space-p
      (assert (= (eikonal.trucler:space description) space)))
    (when safety-p
      (assert (= (eikonal.trucler:safety description) safety)))
    `(values)))
