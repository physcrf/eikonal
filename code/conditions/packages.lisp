;;; EIKONAL.CONDITIONS: the bottom of the system graph.
;;;
;;; It holds the project-wide condition roots and the "noted error" policy
;;; (visibility without unwinding).  It must not depend on any other eikonal
;;; system: document/page/base all inherit from EIKONAL.ERROR, so a dependency
;;; in either direction would close a cycle.
(cl:defpackage #:eikonal.conditions
  (:use #:common-lisp)
  (:export
   ;; Condition roots (PB1 phase C; EIKONAL.ERROR was the only one until LD1+).
   #:eikonal.error
   #:eikonal-bug
   #:eikonal-user-error
   #:eikonal-environment-error
   ;; Noted-error policy: report once per site instead of unwinding.
   #:with-noted-errors
   #:note-error-once
   #:noted-error-context-string
   #:clear-noted-errors
   #:noted-error-count
   #:noted-error-last
   #:noted-error-summary
   ;; B9 error inbox: bounded history of swallowed errors (backtrace included).
   #:error-inbox
   #:error-inbox-count
   #:clear-error-inbox
   #:*error-inbox-limit*
   #:strict-mode-p))
