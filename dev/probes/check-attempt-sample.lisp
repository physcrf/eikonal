;;; check-attempt-sample.lisp --- EM4 live repair-attempt smoke fixture.
;;;
;;; LIVE-PROBE: ok
;;;
;;; The fixture workspace defines ATTEMPT-SAMPLE returning 1; repair-attempt
;;; patches it to 2, loads the form, and runs this probe in the same image.
;;; It is a capability probe, not a user bug.
(cl:in-package #:cl-user)

(format t "~&@@@ ~:[失败~;通过~] attempt-sample returns 2~%"
        (and (fboundp 'attempt-sample)
             (eql 2 (attempt-sample))))
