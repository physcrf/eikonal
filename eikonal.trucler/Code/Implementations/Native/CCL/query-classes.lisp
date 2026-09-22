(cl:in-package #:eikonal.trucler.native.ccl)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; VARIABLE-DESCRIPTION classes.

(defclass lexical-variable-description
    (eikonal.trucler:lexical-variable-description)
  ())

(defclass local-special-variable-description
    (eikonal.trucler:local-special-variable-description)
  ())

(defclass global-special-variable-description
    (eikonal.trucler:global-special-variable-description)
  ())

(defclass constant-variable-description
    (eikonal.trucler:constant-variable-description)
  ())

(defclass local-symbol-macro-description
    (eikonal.trucler:local-symbol-macro-description)
  ())

(defclass global-symbol-macro-description
    (eikonal.trucler:global-symbol-macro-description)
  ())

(defclass global-variable-description
    (eikonal.trucler:authentic-variable-description)
  ())

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; FUNCTION-DESCRIPTION classes.

(defclass local-function-description
    (eikonal.trucler:local-function-description)
  ())

(defclass global-function-description
    (eikonal.trucler:global-function-description)
  ())

(defclass generic-function-description
    (eikonal.trucler:generic-function-description)
  ())

(defclass local-macro-description
    (eikonal.trucler:local-macro-description)
  ())

(defclass global-macro-description
    (eikonal.trucler:global-macro-description)
  ())

(defclass special-operator-description
    (eikonal.trucler:special-operator-description)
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
