;;; check-live-probe-smoke.lisp --- the smallest GUI-free live probe.
;;;
;;; LIVE-PROBE: ok
;;;
;;; `lisp-source {op:"repair-attempt", live:true}' loads a dev probe into the
;;; agent's own image instead of starting a cold child.  That is only safe for
;;; probes that do not create a frame, touch SDL, or assume a cold load order;
;;; this file is the capability smoke test for the runner (not a user bug):
;;; it prints one passing line and nothing else.
;;;
;;; Manual:
;;;   sbcl --non-interactive --load dev/probes/check-live-probe-smoke.lisp
(cl:in-package #:cl-user)

(format t "~&@@@ 通过 live-probe-smoke~%")
