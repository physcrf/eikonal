;;; COMPARE --- baseline vs latest metrics; >10% regression exits 1 (LD1.6).
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defun read-metrics (path)
  (with-open-file (in path :external-format :utf-8)
    (read in)))

(defun metric (report path)
  (let ((node (getf report :metrics)))
    (dolist (key (butlast path))
      (setf node (getf node key)))
    (getf node (first (last path)))))

(let* ((directory (uiop:pathname-directory-pathname *load-truename*))
       (baseline (read-metrics (merge-pathnames "baseline.sexp" directory)))
       (latest (read-metrics (merge-pathnames "latest.sexp" directory)))
       (specs '(("startup warm ms" (:startup :warm-ms) :time)
                ("key p95 ms" (:keys :p95-ms) :time)
                ("alloc/key bytes" (:keys :alloc-bytes-per-key) :alloc)
                ("layout p95 ms" (:layout :p95-ms) :time)))
       (regressions 0))
  (format t "~&~a -> ~a~%" (getf baseline :commit) (getf latest :commit))
  (format t "~&~32a ~10a ~10a ~8a~%" "metric" "baseline" "latest" "delta")
  (dolist (spec specs)
    (let* ((label (first spec))
           (path (second spec))
           (kind (third spec))
           (before (metric baseline path))
           (after (metric latest path))
           (delta (and before (plusp before)
                       (/ (* 100.0 (- after before)) before)))
           (regression
             (and delta
                  (> delta 10)
                  (ecase kind
                    (:time (> (- after before) 1))
                    (:alloc (> (- after before) 1000))))))
      (when regression (incf regressions))
      (format t "~&~32a ~10a ~10a ~7,1f%~@[  REGRESSION~]~%"
              label before after (or delta 0) regression)))
  (format t "~&@@@ METRICS-COMPARE ~a~%"
          (if (zerop regressions) "OK" "REGRESSION"))
  (uiop:quit (if (zerop regressions) 0 1)))
