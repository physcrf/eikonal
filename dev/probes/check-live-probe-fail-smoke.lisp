;;; check-live-probe-fail-smoke.lisp --- a marked live probe that must fail.
;;;
;;; LIVE-PROBE: fail
;;;
;;; Used only by check-repair-attempt.lisp to exercise the rollback path: the
;;; runner must see `@@@ 失败' and judge the probe red.  Not a user bug.
(cl:in-package #:cl-user)

(format t "~&@@@ 失败 live-probe-fail-smoke (deliberate)~%")
