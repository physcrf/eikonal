;;;; Shared test bootstrap: find the eikonal checkout without hardcoding it.
;;;;
;;;; Every check-*.lisp used to load the sibling eikonal bootstrap.  Set
;;;; EIKONAL_ROOT to run the suite against another checkout layout; the default
;;;; is this checkout (math tests now live under eikonal/code/math/tests).

(defparameter *math-tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))

(defparameter *eikonal-checkout*
  (let ((configured (uiop:getenv "EIKONAL_ROOT")))
    (if (and configured (plusp (length configured)))
        (uiop:ensure-directory-pathname configured)
        (merge-pathnames "../../../" *math-tests-directory*))))

(load (merge-pathnames "dev/bootstrap.lisp" *eikonal-checkout*))

;;; Every check script needs the @@@ harness; load it from the same checkout.
;;;
;;; GT1（2026-11-30）把 `dev/audits/audit-support.lisp` 下沉成 `dev/checks/support.lisp`
;;; （CHECK 记账 + `@@@` 报告 + 汇总，没有门禁编排）。先找新路径，旧 checkout 才退回
;;; 老路径：以前这里只认 `dev/audits/`，在这个 checkout 里连一条检查都跑不起来。
(let ((support (merge-pathnames "dev/checks/support.lisp" *eikonal-checkout*)))
  (load (if (probe-file support)
            support
            (merge-pathnames "dev/audits/audit-support.lisp" *eikonal-checkout*))))
