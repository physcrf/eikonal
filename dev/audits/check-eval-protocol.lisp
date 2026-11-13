;;; check-eval-protocol.lisp --- EP1 A0: structured eval entry.
;;;
;;;   sbcl --non-interactive --load dev/audits/check-eval-protocol.lisp
;;;
;;; No frame: the worker path must work headless.  The :frame/:child cases are
;;; checked as refusals in A0 (child lands in RP1 A1).
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defun eval* (string &rest keys)
  (apply #'eikonal.editor.base:eval-string string keys))

(defun result-plist (result)
  (eikonal.editor.base:eval-result-plist result))

(defun status (result)
  (eikonal.editor.base:eval-result-status result))

(defun image-generation (result)
  (getf (eikonal.editor.base:eval-result-image result) :generation))

(check "eval ok"
       (let ((row (result-plist (eval* "(+ 1 2)"))))
         (and (eq (getf row :status) :ok)
              (equal (getf row :printed) "3")
              (equal (getf row :values) '("3"))
              (eq (getf row :source) :tool))))

(check "eval binds the requested package"
       (let ((row (result-plist (eval* "(package-name *package*)"
                                   :package (find-package :cl-user)))))
         (and (eq (getf row :status) :ok)
              (equal (getf row :printed) "\"COMMON-LISP-USER\""))))

(check "eval multiple values"
       (let ((row (result-plist (eval* "(values 1 2)"))))
         (and (eq (getf row :status) :ok)
              (equal (getf row :values) '("1" "2")))))

(check "eval stdout is separated"
       (let ((row (result-plist (eval* "(progn (write-string \"hello\") 7)"))))
         (and (eq (getf row :status) :ok)
              (equal (getf row :output) "hello")
              (equal (getf row :printed) "7"))))

(check "eval error has condition and restarts"
       (let* ((result (eval* "(error \"boom\")"))
              (row (result-plist result))
              (frames (getf row :backtrace)))
         (and (eq (getf row :status) :failed)
              (getf row :condition)
              (string= (getf (getf row :condition) :code) "EVAL_FAILED")
              (plusp (length (getf row :restarts)))
              (find :abort (getf row :restarts) :key (lambda (entry) (getf entry :name)))
              (listp frames)
              (plusp (length frames))
              (eql 0 (getf (first frames) :index))
              (stringp (getf (first frames) :function))
              (plusp (length (getf (first frames) :function))))))

(check "restart :retry resumes instead of unwinding"
       (let ((row (result-plist
                   (eval* "(restart-case (error \"boom\") (retry () :retried))"
                          :restart :retry))))
         (and (eq (getf row :status) :ok)
              (search ":RETRIED" (getf row :printed)))))

(check "restart is not invoked without the request"
       (let ((row (result-plist
                   (eval* "(restart-case (error \"boom\") (retry () :retried))"))))
         (and (eq (getf row :status) :failed)
              (find :retry (getf row :restarts)
                    :key (lambda (entry) (getf entry :name))))))

(check "unknown restart name leaves the failure intact"
       (let ((row (result-plist
                   (eval* "(restart-case (error \"boom\") (retry () :retried))"
                          :restart :no-such-restart))))
         (eq (getf row :status) :failed)))

(check "workspace child honors restart"
       (let ((row (result-plist
                   (eval* "(restart-case (error \"boom\") (retry () :child-retried))"
                          :thread :child :profile :workspace :restart :retry))))
         (and (eq (getf row :status) :ok)
              (search ":CHILD-RETRIED" (getf row :printed)))))

(check "core child honors restart"
       (let ((row (result-plist
                   (eval* "(restart-case (error \"boom\") (retry () :core-retried))"
                          :thread :child :profile :core :restart :retry))))
         (and (eq (getf row :status) :ok)
              (search ":CORE-RETRIED" (getf row :printed)))))

(check "incomplete form is a failed result, not a reader escape"
       (let ((row (result-plist (eval* "(+ 1"))))
         (and (eq (getf row :status) :failed)
              (string= (getf (getf row :condition) :code) "INCOMPLETE_FORM"))))

(check "trailing form is refused"
       (let ((row (result-plist (eval* "1 2"))))
         (and (eq (getf row :status) :failed)
              (string= (getf (getf row :condition) :code) "EVAL_READ_ERROR"))))

(check "child eval runs in a bare child image"
       (let ((row (result-plist (eval* "(+ 1 2)"
                                   :thread :child :profile :core))))
         (and (eq (getf row :status) :ok)
              (equal (getf row :printed) "3")
              (eq (getf (getf row :image) :profile) :core))))

(check "child workspace sees the editor packages"
       (let ((row (result-plist (eval* "(find-package :eikonal.editor.base)"
                                   :thread :child :profile :workspace))))
         (and (eq (getf row :status) :ok)
              (search "EIKONAL.EDITOR.BASE" (getf row :printed)))))

(check "child workspace reads package-qualified forms"
       (let ((row (result-plist
                   (eval* "(eikonal.editor.base:eval-form '(+ 1 2))"
                          :thread :child :profile :workspace))))
         (and (eq (getf row :status) :ok)
              (search "EVAL-RESULT" (getf row :printed)))))

(check "child error keeps condition in the parent result"
       (let ((row (result-plist (eval* "(error \"boom\")"
                                   :thread :child :profile :core))))
         (and (eq (getf row :status) :failed)
              (getf (getf row :condition) :code))))

(check "core child error carries frames and restarts"
       (let* ((row (result-plist (eval* "(error \"core boom\")"
                                    :thread :child :profile :core)))
              (frames (getf row :backtrace)))
         (and (eq (getf row :status) :failed)
              (listp frames)
              (plusp (length frames))
              (stringp (getf (first frames) :function))
              (find :abort (getf row :restarts)
                    :key (lambda (entry) (getf entry :name))))))

(check "run-test returns structured FiveAM results"
       (let ((row (eikonal.editor.base::run-test
                   "eikonal.document/tests"
                   :suite "DOCUMENT"
                   :package "EIKONAL.DOCUMENT.TESTS")))
         (and (eq (getf row :status) :ok)
              (plusp (getf row :tests))
              (zerop (getf row :failures)))))

(check "run-test discovers suites when SUITE is omitted"
       (let ((row (eikonal.editor.base::run-test
                   "eikonal.document/tests")))
         (and (eq (getf row :status) :ok)
              (plusp (getf row :tests))
              (zerop (getf row :failures))
              (search "auto:" (getf row :suite))
              (plusp (length (getf row :suites))))))

(check "run-test stamps are unique within one second"
       (let ((a (eikonal.editor.base::%test-stamp "eikonal.document/tests"))
             (b (eikonal.editor.base::%test-stamp "eikonal.document/tests")))
         (and (stringp a) (stringp b) (not (string= a b)))))

(check "*Lisp* result buffer is read-only output"
       (progn
         (eikonal.editor.base::present-eval-text "read-only probe")
         (let ((buffer eikonal.editor.base::*eval-result-buffer*))
           (and buffer (eikonal.base:buffer-read-only-p buffer)))))

(check "frame eval without a frame is denied"
       (let ((row (result-plist (eval* "(+ 1 2)" :thread :frame))))
         (and (eq (getf row :status) :failed)
              (string= (getf (getf row :condition) :code) "EVAL_DENIED"))))

(check "result carries image identity"
       (let* ((result (eval* "(+ 1 2)"))
              (image (eikonal.editor.base:eval-result-image result)))
         (and (integerp (getf image :generation))
              (eq (getf image :profile) :live))))

(check "batch keeps per-form results"
       (let* ((result (eikonal.editor.base:eval-batch (list '(+ 1 2) '(+ 3 4))))
              (row (result-plist result)))
         (and (eq (getf row :status) :ok)
              (= 2 (length (getf row :batch)))
              (eq (getf (first (getf row :batch)) :status) :ok))))

(check "batch stops reporting success when one form fails"
       (let* ((result (eikonal.editor.base:eval-batch (list '(+ 1 2) '(error "x"))))
              (row (result-plist result)))
         (and (eq (getf row :status) :failed)
              (= 2 (length (getf row :batch))))))

(check "read-eval nil blocks #. before eval"
       (let ((row (result-plist (eval* "#.(+ 1 2)"))))
         (and (eq (getf row :status) :failed))))

(check "platform :lisp-eval returns the structured plist"
       (let ((eikonal.editor.base::*platform-runtime-write-enabled* t))
         (let ((row (eikonal.editor.base::platform-query
                     :lisp-eval '(:form "(+ 1 2)"))))
           (and (eq (getf row :status) :ok)
                (equal (getf row :printed) "3")
                (getf row :image)))))

(check "platform :image-status reports core freshness"
       (let ((row (eikonal.editor.base::platform-query :image-status '())))
         (and (getf row :core)
              (member :stale row)
              (getf row :current-source-hash))))

(check "platform :eval-child honors the package argument"
       (let ((row (eikonal.editor.base::platform-query
                   :eval-child
                   (list :form "*package*"
                         :package "EIKONAL.BASE"
                         :timeout 60))))
         (and (eq (getf row :status) :ok)
              (search "EIKONAL.BASE" (getf row :printed)))))

(check "platform :eval-child is isolated"
       (let ((row (eikonal.editor.base::platform-query
                   :eval-child '(:form "(+ 1 2)" :profile "core"))))
         (and (eq (getf row :status) :ok)
              (equal (getf row :printed) "3")
              (eq (getf (getf row :image) :profile) :core))))

(check "platform :eval is the same path"
       (let ((eikonal.editor.base::*platform-runtime-write-enabled* t))
         (let ((row (eikonal.editor.base::platform-query
                     :eval '(:form "(+ 3 4)"))))
           (and (eq (getf row :status) :ok)
                (equal (getf row :printed) "7")))))

(unless (report-audit :label "eval protocol check")
  (uiop:quit 1))
(format t "~&@@@ EVAL-PROTOCOL-OK~%")
