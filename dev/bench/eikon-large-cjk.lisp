;;; EL1-CJK：40MB 中文多段/单段的载入与守卫基线（手动跑，不进 quick/full 门禁）。
;;;
;;;   sbcl --dynamic-space-size 1024 --non-interactive \
;;;     --load dev/bench/eikon-large-cjk.lisp
;;;
;;; 形状：
;;;   :paragraphs 1,400 段 × 10,000 中文字，约 42MB；测载入、惰性盒、首排、RSS。
;;;   :single     约 13.9M 中文字，约 42MB；期望 CJK 单段守卫拒绝（不排版、不 OOM）。
;;; 数字打印成 `@@@ EIKON-LARGE-CJK ...` 行。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf asdf:*compile-file-warnings-behaviour* :ignore
      asdf:*compile-file-failure-behaviour* :ignore)
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.eikon" :silent t))

(defparameter *directory*
  (merge-pathnames "_eikon-large-cjk-bench/" (uiop:temporary-directory)))
(ensure-directories-exist *directory*)

(defun probe-path (name) (merge-pathnames name *directory*))
(defun ms (start)
  (/ (* 1000.0 (- (get-internal-real-time) start))
     internal-time-units-per-second))
(defun rss-mb ()
  (ignore-errors
    (with-open-file (in "/proc/self/status")
      (loop for line = (read-line in nil nil)
            while line
            when (search "VmRSS:" line)
              do (return (/ (parse-integer line :junk-allowed t :start 6) 1024.0))))))

(defun write-multi (path paragraphs chars)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create :external-format :utf-8)
    (format out ";;; eikonal-version: 1~%;;; eikonal-requires: ~%")
    (format out "(eikonal.base:document~%")
    (let ((text (make-string chars :initial-element #\中)))
      (dotimes (i paragraphs)
        (declare (ignore i))
        (format out "  ~s~%  :line~%" text)))
    (format out ")~%"))
  path)

(defun write-single (path chars)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create :external-format :utf-8)
    (format out ";;; eikonal-version: 1~%;;; eikonal-requires: ~%")
    (format out "(eikonal.base:document~%  ~s)~%"
            (make-string chars :initial-element #\中)))
  path)

(defun report-cjk (&rest fields)
  (format t "~&@@@ EIKON-LARGE-CJK ~{~a~^ ~}~%"
          (loop for (key value) on fields by #'cddr
                collect (format nil "~(~a~)=~a" key value)))
  (finish-output))

;;; 多段：可编辑路径
(let* ((path (write-multi (probe-path "40m-cjk-paragraphs.eikon") 1400 10000))
       (start (get-internal-real-time))
       (document (eikonal.eikon:eikon-document-load path))
       (load-ms (ms start))
       (metrics (eikonal.typesetting:make-fixed-metrics))
       (layout-start (get-internal-real-time))
       (layout (eikonal.typesetting:typeset-document document metrics :width 800))
       (layout-ms (ms layout-start)))
  (report-cjk :shape :paragraphs :size-mb 42
          :nodes (length (eikonal.document:document-nodes document))
          :load-ms (round load-ms)
          :layout-ms (round layout-ms)
          :lazy (eikonal.typesetting::layout-%lazy-boxes-p layout)
          :lines (length (eikonal.typesetting:layout-lines layout))
          :rss-mb (round (or (rss-mb) 0))))

;;; 单段：守卫必须拒绝，不能进入排版
(let* ((path (write-single (probe-path "40m-cjk-single.eikon") 13900000))
       (start (get-internal-real-time))
       (condition
         (handler-case
             (progn (eikonal.eikon:eikon-document-load path) nil)
           (eikonal.file-io:document-too-complex (condition) condition)
           (error (condition) condition))))
  (report-cjk :shape :single :size-mb 42
          :result (if condition (type-of condition) :loaded)
          :cjk (and (typep condition 'eikonal.file-io:document-too-complex)
                    (eikonal.file-io:document-too-complex-max-cjk condition))
          :limit (and (typep condition 'eikonal.file-io:document-too-complex)
                      (eikonal.file-io:document-too-complex-limit-cjk condition))
          :elapsed-ms (round (ms start))
          :rss-mb (round (or (rss-mb) 0))))

(format t "~&@@@ EIKON-LARGE-CJK-DONE dir=~a~%" *directory*)
(finish-output)
(uiop:quit 0)
