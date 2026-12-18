;;; Measure eikonal formula boxes for the MF2 metrics report.
;;;
;;;   sbcl --non-interactive \
;;;     --load dev/tools/math-baseline/measure-formulas.lisp
;;;
;;; The probe stream uses the same 26pt application text style as
;;; export-formulas.lisp.  Formulas carry their 10pt CM design and the
;;; x-height scale; compare.py maps the box metrics to the 10pt LaTeX
;;; baseline with the ref-x box-width ratio.
(cl:in-package #:cl-user)

(defparameter *here* (uiop:pathname-directory-pathname *load-truename*))
(defparameter *eikonal* (uiop:pathname-parent-directory-pathname
                         (uiop:pathname-parent-directory-pathname
                          (uiop:pathname-parent-directory-pathname *here*))))
(defparameter *out* (merge-pathnames "output/" *here*))
(defparameter *size* 26)

(load (merge-pathnames "dev/bootstrap.lisp" *eikonal*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.math"))
(ensure-directories-exist *out*)

(defclass probe-stream () ())
(defmethod eikonal.clim:medium-text-style ((stream probe-stream))
  (declare (ignore stream))
  (eikonal.clim:make-text-style :prose :roman *size*))

(defun read-forms (path)
  (when (probe-file path)
    (with-open-file (in path)
      (read in))))

(let* ((forms (append (read-forms (merge-pathnames "formulas.sexp" *out*))
                      (read-forms (merge-pathnames "references.sexp" *out*))))
       (stream (make-instance 'probe-stream))
       (ok 0)
       (failed 0))
  (with-open-file (out (merge-pathnames "eikonal-metrics.tsv" *out*)
                       :direction :output :if-exists :supersede)
    (dolist (entry forms)
      (destructuring-bind (name style formula) entry
        (handler-case
            (let ((box (eikonal.math:make-math-formula
                        (eikonal.math:latex-string->node formula)
                        :style style)))
              (multiple-value-bind (width ascent descent)
                  (eikonal.math:formula-size box stream)
                (format out "~a~c~,6f~c~,6f~c~,6f~%"
                        name #\Tab width #\Tab ascent #\Tab descent)
                (incf ok)))
          (error (condition)
            (incf failed)
            (format t "~&FAILED ~a: ~a~%" name condition))))))
  (format t "~&@@@ MATH-BASELINE-MEASURE ok=~d failed=~d -> ~a~%"
          ok failed (merge-pathnames "eikonal-metrics.tsv" *out*))
  (uiop:quit (if (zerop failed) 0 1)))
