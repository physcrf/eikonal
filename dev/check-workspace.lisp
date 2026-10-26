;;; check-workspace.lisp --- the sibling-checkout integration gate
;;;
;;;   sbcl --non-interactive --load dev/check-workspace.lisp
;;;
;;; Run by `dev/check-all.sh --workspace`, not by the default gate.  It loads
;;; the whole generated eikonal.harness umbrella (186 headless systems) and the
;;; host umbrella (22 process-side systems), then checks the split the editor
;;; relies on:
;;;
;;;   * the core umbrella names no `/tests` system and loads no suite;
;;;   * the host umbrella loads the process driver, while the editor image
;;;     checked by dev/check-structure.lisp does not.
;;;
;;; A failure here is a workspace/harness failure, not an eikonal regression.
;;; That distinction is the point of keeping this file separate.
(cl:in-package #:cl-user)
(load (merge-pathnames "bootstrap.lisp" *load-truename*))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun loaded-p (name)
  (let ((system (asdf:find-system name nil)))
    (and system (asdf:component-loaded-p system))))

(defun suite-names ()
  '("eikonal.harness.sdk.protocol/tests"
    "eikonal.harness.subagent.subagent-spawn-in-process/tests"
    "eikonal.harness.subagent.subagent-fork-in-process/tests"
    "eikonal.harness.subagent.tool-subagent-control/tests"
    "eikonal.harness.subagent.tool-subagent/tests"
    "eikonal.harness.subagent.subagent-codex/tests"
    "eikonal.harness.subagent.subagent-acp/tests"))

;;; ---------------------------------------------------------------------------
;;; 1. The core umbrella: names only, no suites.
;;; ---------------------------------------------------------------------------

(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.harness"))

(let ((dependencies (asdf:system-depends-on (asdf:find-system "eikonal.harness"))))
  (check "core umbrella names no /tests system"
         (notany (lambda (name) (search "/tests" (string name))) dependencies)
         (length dependencies))
  (check "core umbrella is non-empty" (plusp (length dependencies))))
(dolist (name (suite-names))
  (check (format nil "core umbrella did not load ~a" name)
         (not (loaded-p name))))

;;; ---------------------------------------------------------------------------
;;; 2. The optional host layer.
;;; ---------------------------------------------------------------------------

(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.harness.host"))
(check "host umbrella loads the process host"
       (loaded-p "eikonal.harness.boot.minimal-driver"))

(format t "~&@@@ 检查 ~d 项，失败 ~d 项~%" *checks* *failures*)
(if (zerop *failures*)
    (format t "~&@@@ WORKSPACE-OK~%")
    (progn (format t "~&@@@ WORKSPACE-FAILED~%") (uiop:quit 1)))
(uiop:quit 0)
