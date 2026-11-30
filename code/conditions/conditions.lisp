;;; Project-wide condition roots.
;;;
;;; Every condition the editor signals on purpose should inherit from
;;; EIKONAL.ERROR.  That gives callers one predicate for "the editor refused"
;;; and keeps internal programming errors distinguishable from expected
;;; refusals.  The subclasses are a vocabulary, not a mandate: existing
;;; conditions keep their history and can move here when they are touched.
;;;
;;; Why a separate system for four classes: DOCUMENT, PAGE and BASE all signal
;;; (or inherit from) EIKONAL.ERROR, but they are loaded below BASE.  Putting
;;; the root in any of them would make one of the others depend "upwards".  A
;;; zero-dependency system is the smallest thing that breaks that tie.
(cl:in-package #:eikonal.conditions)

(define-condition eikonal.error (error)
  ()
  (:documentation
   "Root of every condition this project signals deliberately.

This is the class to test with `(typep condition 'eikonal.error)` when deciding
whether to show the message to the user or to treat the failure as a bug."))

(define-condition eikonal-bug (eikonal.error)
  ()
  (:documentation
   "The editor reached an inconsistent state; the caller did nothing wrong.

Use for internal invariant violations.  The command boundary treats it as a
bug: it must stay visible (debug report, strict mode), never be degraded to a
silent no-op."))

(define-condition eikonal-user-error (eikonal.error)
  ()
  (:documentation
   "The request was well-formed but not acceptable (bad input, wrong context).

Expected traffic: show the message, let the user try again, do not attach a
backtrace by default."))

(define-condition eikonal-environment-error (eikonal.error)
  ()
  (:documentation
   "The outside world refused: a missing file, permissions, a dead backend.

Expected traffic too, but often retryable; producers should offer a restart
(`:retry`, `:use-value`) when they can name one."))
