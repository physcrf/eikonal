;;; Minimal loadable extension used by dev/probes/check-self-modification.lisp.
(cl:defpackage #:eikonal.se1.sample
  (:use #:common-lisp)
  (:export #:hello #:se1-sample-command))
(cl:in-package #:eikonal.se1.sample)

(defun hello ()
  "Hello from the SE1 sample extension."
  "se1-sample-hello")

(defun se1-sample-command ()
  "A human-facing command entry for the sample capability."
  :ok)
