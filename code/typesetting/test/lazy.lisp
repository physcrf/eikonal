;;;; EL1 P1 惰性盒：大文档只留行几何，盒按需恢复并受 LRU 限制。
(in-package #:eikonal.typesetting.tests)

(def-suite :typesetting/lazy :in :typesetting)

(in-suite :typesetting/lazy)

(defun lazy-document ()
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-text-run "p0")
                (eikonal.document:make-line-break)
                (eikonal.document:make-text-run "p1")
                (eikonal.document:make-line-break)
                (eikonal.document:make-text-run "p2")
                (eikonal.document:make-line-break)
                (eikonal.document:make-text-run "p3"))))

(test lazy-boxes-start-empty-and-ensure-by-query
  (let* ((*lazy-boxes-threshold* 0)
         (*lazy-boxes-cache-capacity* 2)
         (layout (typeset-document (lazy-document) (make-fixed-metrics) :width 200))
         (lines (layout-lines layout)))
    (is (= 4 (length lines)))
    (loop for line across lines
          do (is (null (line-box-boxes line))))
    (let ((boxes (layout-boxes-in layout 0 10)))
      (is (plusp (length boxes)))
      (is (not (null (line-box-boxes (aref lines 0))))))
    (is (null (line-box-boxes (aref lines 3))))))

(test lazy-boxes-caret-ensures-its-line
  (let* ((*lazy-boxes-threshold* 0)
         (layout (typeset-document (lazy-document) (make-fixed-metrics) :width 200))
         (caret (multiple-value-list
                 (layout-caret layout
                               (eikonal.document:make-document-position 2 0)))))
    (is (not (null (first caret))))
    (is (= 2 (line-box-node-first
              (layout-line-at-y layout (second caret)))))))

(test lazy-boxes-lru-evicts-oldest-paragraph
  (let* ((*lazy-boxes-threshold* 0)
         (*lazy-boxes-cache-capacity* 2)
         (layout (typeset-document (lazy-document) (make-fixed-metrics) :width 200))
         (lines (layout-lines layout)))
    (ensure-line-boxes layout (aref lines 0))
    (ensure-line-boxes layout (aref lines 1))
    (ensure-line-boxes layout (aref lines 2))
    ;; 容量 2：最早恢复的第 0 行被逐出，第 2 行保留。
    (is (null (line-box-boxes (aref lines 0))))
    (is (not (null (line-box-boxes (aref lines 2)))))))
