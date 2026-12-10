;;;; 行索引：与 layout-lines 的 y 顺序一致，视口范围覆盖相交行。
(in-package #:eikonal.typesetting.tests)

(def-suite :typesetting/line-index :in :typesetting)

(in-suite :typesetting/line-index)

(test line-index-matches-layout-lines
  (let* ((document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.document:make-text-run "one")
                                 (eikonal.document:make-line-break)
                                 (eikonal.document:make-text-run "two")
                                 (eikonal.document:make-line-break)
                                 (eikonal.document:make-text-run "three"))))
         (layout (typeset-document document (make-fixed-metrics) :width 200))
         (index (layout-page-line-index layout)))
    (is (= 3 (line-index-count index)))
    (loop for line across (layout-lines layout)
          for i from 0
          do (is (= (line-box-y line) (line-index-y-at index i)))
             (is (eq line (line-index-line index i)))
             (is (eq line (line-index-line-at-y index (line-box-y line)))))
    (is (eq index (layout-page-line-index layout)))))

(test line-index-range-covers-intersecting-lines
  (let* ((index (make-line-index
                 (vector (make-line-box :y 0.0 :height 10.0)
                         (make-line-box :y 10.0 :height 10.0)
                         (make-line-box :y 20.0 :height 10.0))))
         (range (multiple-value-list
                 (line-index-range-in-y index 5.0 21.0))))
    (is (equal '(0 3) range)))
  (let* ((index (make-line-index
                 (vector (make-line-box :y 0.0 :height 10.0)
                         (make-line-box :y 10.0 :height 10.0))))
         (range (multiple-value-list
                 (line-index-range-in-y index 10.0 20.0))))
    (is (equal '(1 2) range))))

(test line-index-100k-build-and-query
  (let* ((count 100000)
         (lines (make-array count)))
    (dotimes (i count)
      (setf (aref lines i) (make-line-box :y (* i 10.0) :height 10.0)))
    (let ((index (make-line-index lines)))
      (is (= count (line-index-count index)))
      (is (= (* count 10.0) (line-index-height index)))
      (is (= 999990.0 (line-box-y
                       (line-index-line-at-y index (* 99999 10.0))))))))
