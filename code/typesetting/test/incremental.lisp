;;; 增量排版：段落复用、失效、随机编辑后与从零逐盒相等。
(in-package #:eikonal.typesetting.tests)

(def-suite :typesetting/incremental :in :typesetting)

(in-suite :typesetting/incremental)

(test unchanged-paragraph-reuse
  (let* ((document (eikonal.document:make-text-document
                    (format nil "a~%b~%")))
         (metrics (make-fixed-metrics))
         (first (typeset-document document metrics :width 200))
         (first-lines (layout-lines first))
         (second-box (first (line-box-boxes (aref first-lines 1)))))
    ;; 在第一个 text-run 的末尾插一个 run，只改第一段。
    (eikonal.document:document-insert
     document
     (eikonal.document:make-document-position 1 0)
     (list (eikonal.document:make-text-run "X")))
    (let* ((second (typeset-document document metrics :width 200))
           (second-lines (layout-lines second))
           (second-box-after (first (line-box-boxes (aref second-lines 1)))))
      (is (not (eq first second)))
      (is (> (layout-version second) (layout-version first)))
      (is (eq second-box second-box-after)))))

(test invalidate-clears-paragraphs
  (let* ((document (eikonal.document:make-text-document "abc"))
         (metrics (make-fixed-metrics))
         (layout (typeset-document document metrics :width 200)))
    (is (plusp (hash-table-count (layout-paragraph-cache layout))))
    (layout-invalidate layout)
    (is (zerop (hash-table-count (layout-paragraph-cache layout))))
    (is (= 2 (layout-version layout)))))

(defun layout-signature (layout)
  (loop for line across (layout-lines layout)
        collect (list (line-box-y line)
                      (box-width line)
                      (box-height line)
                      (loop for box in (line-box-boxes line)
                            collect (list (box-x box)
                                          (box-width box)
                                          (if (text-box-p box)
                                              (text-box-string box)
                                              (type-of box)))))))

(test random-edits-match-fresh
  (let* ((text (with-output-to-string (out)
                 (loop for i below 20
                       do (format out "line ~d~%" i))))
         (document (eikonal.document:make-text-document text))
         (metrics (make-fixed-metrics))
         (incremental (typeset-document document metrics :width 200)))
    (dotimes (step 20)
      (let ((node-index (mod (* 7 (1+ step)) (eikonal.document:document-node-count
                                             document))))
        (eikonal.document:document-insert
         document
         (eikonal.document:make-document-position node-index 0)
         (list (eikonal.document:make-text-run "X"))))
      (setf incremental (typeset-document document metrics :width 200))
      (layout-cache-clear)
      (let ((fresh (typeset-document document metrics :width 200)))
        (is (equal (layout-signature incremental)
                   (layout-signature fresh)))
        (setf incremental fresh)))))
