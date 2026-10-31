;;;; 查询：选区按字符截断、对象盒带回节点下标。
(in-package #:eikonal.typesetting.tests)

(def-suite :typesetting/query :in :typesetting)

(in-suite :typesetting/query)

(test selection-clips-inside-text-box
  (let* ((document (eikonal.document:make-text-document "hello"))
         (layout (typeset-document document (make-fixed-metrics) :width 200))
         (range (eikonal.document:make-document-range
                 (eikonal.document:make-document-position 0 1)
                 (eikonal.document:make-document-position 0 3)))
         (rects (layout-selection-rects layout range)))
    (is (= 1 (length rects)))
    ;; 固定度量 8px/字符：选 "el" 是 16px，不是整个 "hello" 的 40px。
    (is (= 16.0 (third (first rects))))))

(test object-box-carries-node-index
  (let* ((document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.document:make-text-run "a")
                                 (eikonal.document:make-inline-object 42)
                                 (eikonal.document:make-text-run "b"))))
         (layout (typeset-document document (make-fixed-metrics) :width 100))
         (boxes (layout-boxes-in layout 0 100))
         (object-box (find-if (lambda (box) (not (text-box-p box))) boxes)))
    (is (not (null object-box)))
    (is (= 1 (nth-value 0 (layout-position-at
                          layout (+ (box-x object-box) 1) 1))))))
