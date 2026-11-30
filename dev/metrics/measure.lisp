;;; MEASURE --- one machine-readable set of LD1 metrics (LD1.0/LD1.6).
;;;
;;;   sbcl --non-interactive --disable-debugger --load dev/metrics/measure.lisp
;;;
;;; Headless, in-process: warm startup (quickload), model key p95, full-page
;;; layout p95, alloc/key and GC count on a 200-line text document.  Not a gate:
;;; numbers are machine-dependent; baseline.sexp records date/commit/machine.
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defparameter *start* (get-internal-real-time))
(defparameter *gc-count* 0)
#+sbcl
(pushnew (lambda () (incf *gc-count*)) sb-ext:*after-gc-hooks*)

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(defparameter *startup-warm-ms*
  (round (* 1000 (- (get-internal-real-time) *start*)
            (/ 1 internal-time-units-per-second))))

(defparameter *lines* 200)
(defparameter *text*
  (with-output-to-string (out)
    (dotimes (i *lines*)
      (format out "~d The quick brown fox jumps over the lazy dog.~%" (1+ i)))))
(defparameter *document* (eikonal.base:make-text-buffer-from-string *text*))
(defparameter *session* (eikonal.base:make-buffer-document-session *document*))
(defparameter *metrics* (eikonal.typesetting:make-fixed-metrics))

(defun ms (start)
  (round (* 1000 (- (get-internal-real-time) start)
            (/ 1 internal-time-units-per-second))))

(defun percentile (values p)
  (let* ((sorted (sort (copy-list values) #'<))
         (index (min (1- (length sorted))
                     (max 0 (floor (* p (length sorted)))))))
    (nth index sorted)))

(defun median (values) (percentile values 0.5))

(defun end-position ()
  (eikonal.document:document-end-position *document*))

(defun insert-char (char)
  (let ((position (end-position)))
    (eikonal.base:session-edit
     *session* :insert-text
     :range (eikonal.document:make-document-range position position)
     :nodes (list (eikonal.document:make-text-run (string char))))))

(defun layout-ms ()
  (let ((start (get-internal-real-time)))
    (eikonal.typesetting:typeset-document *document* *metrics* :width 800)
    (ms start)))

;; Warm the line index, layout cache and session path before measuring.
(insert-char #\x)
(layout-ms)

(let ((key-times '())
      (layout-times '())
      (alloc-start (sb-ext:get-bytes-consed))
      (gc-start *gc-count*))
  (dotimes (i 60)
    (let ((start (get-internal-real-time)))
      (insert-char (code-char (+ 97 (mod i 26))))
      (push (ms start) key-times))
    (push (layout-ms) layout-times))
  (let* ((samples (length key-times))
         (alloc (round (/ (- (sb-ext:get-bytes-consed) alloc-start) samples)))
         (gcs (- *gc-count* gc-start))
         (result
           (list :format 1
                 :date (format nil "~4,'0d-~2,'0d-~2,'0d"
                               (nth-value 5 (decode-universal-time (get-universal-time)))
                               (nth-value 4 (decode-universal-time (get-universal-time)))
                               (nth-value 3 (decode-universal-time (get-universal-time))))
                 :commit (or (uiop:getenv "EIKONAL_METRICS_COMMIT") "unknown")
                 :machine (list :host (or (uiop:getenv "EIKONAL_METRICS_HOST")
                                       (uiop:getenv "HOSTNAME")
                                       "localhost")
                                :type (machine-type)
                                :os (software-type))
                 :lisp (format nil "~a ~a" (lisp-implementation-type)
                               (lisp-implementation-version))
                 :metrics
                 (list :startup (list :warm-ms *startup-warm-ms*)
                       :keys (list :samples samples
                                   :p50-ms (median key-times)
                                   :p95-ms (percentile key-times 0.95)
                                   :alloc-bytes-per-key alloc
                                   :gc-count gcs)
                       :layout (list :samples samples
                                     :p50-ms (median layout-times)
                                     :p95-ms (percentile layout-times 0.95)
                                     :document-lines *lines*)
                       :debug-report (list :max-bytes 8192)))))
    (let ((*print-pretty* t))
      (prin1 result)
      (terpri))
    (let ((out (uiop:getenv "EIKONAL_METRICS_OUT")))
      (when (and out (plusp (length out)))
        (with-open-file (stream out :direction :output :if-exists :supersede
                                     :external-format :utf-8)
          (let ((*print-pretty* t))
            (prin1 result stream)
            (terpri stream)))))))
