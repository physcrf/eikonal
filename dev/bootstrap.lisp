;;; BOOTSTRAP --- idempotent entry point for the shared dev prelude.
;;;
;;; The body lives in BOOTSTRAP-BODY.LISP so a grouped audit image can load many
;;; audit scripts without rescanning/registering the workspace every time.  The
;;; first load does the full work and sets *EIKONAL-BOOTSTRAP-LOADED*; later
;;; loads from the same image are cheap no-ops.
(cl:in-package #:cl-user)

(unless (and (boundp '*eikonal-bootstrap-loaded*)
             *eikonal-bootstrap-loaded*)
  (load (merge-pathnames "bootstrap-body.lisp" *load-truename*)))
