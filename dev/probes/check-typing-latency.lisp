;;; D8：200k 行文档的「键入延迟」基准（headless），补回 2026-11-30 手动测过的数字。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-typing-latency.lisp
;;;   make typing-latency
;;;
;;; 测的不是整篇重排：是 document 编辑 + 行索引 + 光标路径的一次「敲一个字符」。
;;; 判据取宽松上限（每次 ≤50ms）；真实窗口里的 p95 仍属 D8 的窗口验收。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.base" :silent t)
  (ql:quickload "eikonal.buffer-storage" :silent t))

(defparameter *lines* 200000)
(defun build-text ()
  (with-output-to-string (out)
    (dotimes (index *lines*)
      (format out "line ~6,'0d: ~a~%" index
              (make-string 32 :initial-element (code-char (+ 97 (mod index 26))))))))

(defun ms-since (start)
  (round (* 1000 (/ (- (get-internal-real-time) start)
                    internal-time-units-per-second))))

(let* ((text (build-text))
       (make-start (get-internal-real-time))
       (buffer (eikonal.buffer:make-text-buffer-from-string text))
       (make-ms (ms-since make-start))
       (document buffer)
       (line 100000))
  (format t "~&text ~d chars, build ~dms~%" (length text) make-ms)
  (let ((position-start (get-internal-real-time)))
    (eikonal.buffer:text-document-position document line 0)
    (format t "~&line-position(line ~d) ~dms~%" line (ms-since position-start)))
  (let* ((start (get-internal-real-time))
         (strokes 20)
         (line-index line)
         (column 0))
    (dotimes (stroke strokes)
      (let* ((position (eikonal.buffer:text-document-position document
                                                              line-index column))
             (cursor (eikonal.buffer:make-document-cursor document position)))
        (multiple-value-bind (next-position next-line next-column)
            (eikonal.buffer:insert-nodes-at-cursor
             buffer cursor (list (eikonal.document:make-text-run "x")))
          (declare (ignore next-position))
          (setf line-index next-line
                column next-column))))
    (let ((ms (ms-since start)))
      (format t "~&typing: ~d strokes in ~dms (~,2f ms/stroke)~%"
              strokes ms (/ ms strokes))
      (assert (<= (/ ms strokes) 50)
              () "键入太慢：~,2f ms/stroke" (/ ms strokes))))
  (let ((line-count (eikonal.buffer:text-document-line-count document)))
    (format t "~&lines after typing: ~d~%" line-count)
    (assert (= (1+ *lines*) line-count))))
(format t "~&@@@ D8-TYPING-LATENCY-OK~%")
