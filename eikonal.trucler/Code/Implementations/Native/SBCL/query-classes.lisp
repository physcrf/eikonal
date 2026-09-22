(cl:in-package #:eikonal.trucler.native.sbcl)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Mixin classes.

(defclass always-bound-mixin ()
  ((%always-bound
    :initarg :always-bound
    :initform nil
    :reader always-bound
    :type boolean)))

(defclass deprecated-mixin ()
  ((%deprecated
    :initarg :deprecated
    :initform '()
    :reader deprecated)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; VARIABLE-DESCRIPTION classes.

(defclass lexical-variable-description
    (eikonal.trucler:lexical-variable-description
     always-bound-mixin
     deprecated-mixin)
  ())

(defclass local-special-variable-description
    (eikonal.trucler:local-special-variable-description
     always-bound-mixin
     deprecated-mixin)
  ())

(defclass global-special-variable-description
    (eikonal.trucler:global-special-variable-description
     always-bound-mixin
     deprecated-mixin)
  ())

(defclass constant-variable-description
    (eikonal.trucler:constant-variable-description
     always-bound-mixin
     deprecated-mixin)
  ())

(defclass local-symbol-macro-description
    (eikonal.trucler:local-symbol-macro-description
     always-bound-mixin
     deprecated-mixin)
  ())

(defclass global-symbol-macro-description
    (eikonal.trucler:global-symbol-macro-description
     always-bound-mixin
     deprecated-mixin)
  ())

(defclass global-variable-description
    (eikonal.trucler:authentic-variable-description
     always-bound-mixin
     deprecated-mixin)
  ())

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; FUNCTION-DESCRIPTION classes.

(defclass local-function-description
    (eikonal.trucler:local-function-description
     deprecated-mixin)
  ())

(defclass global-function-description
    (eikonal.trucler:global-function-description
     deprecated-mixin)
  ())

(defclass generic-function-description
    (eikonal.trucler:generic-function-description
     deprecated-mixin)
  ())

(defclass local-macro-description
    (eikonal.trucler:local-macro-description
     deprecated-mixin)
  ())

(defclass global-macro-description
    (eikonal.trucler:global-macro-description
     deprecated-mixin)
  ())

(defclass special-operator-description
    (eikonal.trucler:special-operator-description
     deprecated-mixin)
  ())

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Other description classes.

(defclass block-description
    (eikonal.trucler:block-description)
  ())

(defclass tag-description
    (eikonal.trucler:tag-description)
  ())

(defclass optimize-description
    (eikonal.trucler:optimize-description)
  ())

(defclass declarations-description
    (eikonal.trucler:declarations-description)
  ())
