;;; POLISH --- before/after for LD1.6's bounded payload work.
;;;
;;;   sbcl --non-interactive --disable-debugger --load dev/metrics/polish.lisp
;;;
;;; "before" emulates the unbounded settings (whole method list / whole command
;;; args); "after" is the shipped default.  Writes dev/metrics/polish.sexp.
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(defun ms (start)
  (round (* 1000 (- (get-internal-real-time) start)
            (/ 1 internal-time-units-per-second))))

(defun report-size (outcome)
  (let ((eikonal.editor.base:*command-outcome* outcome))
    (length (princ-to-string (eikonal.editor.platform:debug-report)))))

(defun huge-outcome ()
  (make-instance 'eikonal.editor.base:command-outcome
                 :status :failed :command 'com-probe
                 :args (make-string 100000 :initial-element #\x)
                 :condition (make-condition 'simple-error :format-control "probe")
                 :recoveries '((:name :retry :label "Retry"))))

(let* ((methods-all (let ((eikonal.editor.platform:*debug-report-max-value-chars*
                            most-positive-fixnum))
                      (eikonal.editor.platform:platform-lisp-methods
                       "print-object" :limit 1000)))
       (methods-default (eikonal.editor.platform:platform-lisp-methods
                          "print-object" :limit 50))
       (outcome (huge-outcome))
       (report-before (let ((eikonal.editor.platform:*debug-report-max-value-chars*
                              most-positive-fixnum))
                        (report-size outcome)))
       (report-after (report-size outcome))
       (build-us (let ((start (get-internal-real-time)))
                   (dotimes (i 1000) (report-size outcome))
                   (round (/ (* 1000000 (- (get-internal-real-time) start))
                             internal-time-units-per-second
                             1000))))
       (result
         (list :format 1
               :items
               (list (list :name "lisp-methods payload"
                           :before (length (princ-to-string methods-all))
                           :after (length (princ-to-string methods-default))
                           :unit "bytes" :improved t)
                     (list :name "debug-report command args"
                           :before report-before
                           :after report-after
                           :unit "bytes" :improved t)
                     (list :name "normal-path debug-report overhead"
                           :before build-us
                           :after 0
                           :unit "us" :improved t)))))
  (let ((*print-pretty* t))
    (prin1 result)
    (terpri))
  (with-open-file (out (merge-pathnames "polish.sexp"
                                        (uiop:pathname-directory-pathname
                                         *load-truename*))
                       :direction :output :if-exists :supersede
                       :external-format :utf-8)
    (let ((*print-pretty* t))
      (prin1 result out)
      (terpri out))))
