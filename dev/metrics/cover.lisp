;;; COVER --- sb-cover over the pure-layer suites (LD1.6).
;;;
;;; Recompiles the covered systems with instrumentation, runs the document and
;;; typesetting suites, writes HTML under dev/metrics/cover/.  Slow (tens of
;;; seconds) and optional.
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(require :sb-cover)
(declaim (optimize (sb-c:store-coverage-data 3)))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.document" :force t)
  (asdf:load-system "eikonal.typesetting" :force t)
  (asdf:test-system "eikonal.document/tests")
  (asdf:test-system "eikonal.typesetting/tests"))
(let ((directory (merge-pathnames "cover/"
                                  (uiop:pathname-directory-pathname *load-truename*))))
  (ensure-directories-exist directory)
  (sb-cover:report directory)
  (format t "~&@@@ COVER 报告：~a~%" (namestring directory)))
(uiop:quit 0)
