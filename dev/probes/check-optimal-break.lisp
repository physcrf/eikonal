;;; D8 探针：最优断行的 DP 不再随段落增长成立方（%TRIMMED-SLACK 改成 O(1)）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-optimal-break.lisp
;;;
;;; 不是门禁：打印 400/1000 词各一次的墙钟，并确认文字没丢。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.typesetting" :silent t))

(defun words-text (count)
  (format nil "~{~a~^ ~}"
          (loop for index below count
                collect (make-string (+ 3 (mod index 8))
                                     :initial-element (code-char (+ 97 (mod index 26)))))))

(defun text-of-layout (layout)
  (with-output-to-string (out)
    (loop for line across (eikonal.typesetting:layout-lines layout)
          do (dolist (box (eikonal.typesetting:line-box-boxes line))
               (when (eikonal.typesetting:text-box-p box)
                 (write-string (eikonal.typesetting:text-box-string box) out))))))

(dolist (count '(400 1000))
  (let* ((text (words-text count))
         (document (eikonal.document:make-text-document text))
         (metrics (eikonal.typesetting:make-fixed-metrics)))
    (eikonal.typesetting:layout-cache-clear)
    (let* ((start (get-internal-real-time))
           (layout (eikonal.typesetting:typeset-document
                    document metrics :width 300 :line-break :optimal))
           (elapsed-ms (round (* 1000 (/ (- (get-internal-real-time) start)
                                         internal-time-units-per-second)))))
      (format t "~&optimal ~d words: ~d ms, lines=~d~%"
              count elapsed-ms (length (eikonal.typesetting:layout-lines layout)))
      ;; 断行不丢字：去掉空白后与原文一致。
      (assert (string= (remove #\Space text)
                       (remove #\Space (text-of-layout layout)))))))
(format t "~&@@@ D8-OPTIMAL-BREAK-PROBE-OK~%")
