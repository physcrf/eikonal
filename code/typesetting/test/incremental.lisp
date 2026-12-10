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
    ;; 在文末追加一段：前两段的节点与段首下标都没变，第二段应命中缓存。
    (eikonal.document:document-insert
     document
     (eikonal.document:make-document-position 4 0)
     (list (eikonal.document:make-text-run "c")))
    (let* ((second (typeset-document document metrics :width 200))
           (second-lines (layout-lines second))
           (second-box-after (first (line-box-boxes (aref second-lines 1)))))
      (is (not (eq first second)))
      (is (> (layout-version second) (layout-version first)))
      (is (eq second-box second-box-after)))))

(test paragraph-cache-tracks-base-index
  (let* ((document (eikonal.document:make-text-document
                    (format nil "a~%b~%")))
         (metrics (make-fixed-metrics))
         (first (typeset-document document metrics :width 200)))
    (declare (ignore first))
    ;; 在文首插一个节点：第二段内容不变，但它在 document 里的下标整体后移。
    (eikonal.document:document-insert
     document
     (eikonal.document:make-document-position 0 0)
     (list (eikonal.document:make-text-run "X")))
    (let* ((second (typeset-document document metrics :width 200))
           (line-b (find-if (lambda (line)
                              (some (lambda (box)
                                      (and (text-box-p box)
                                           (string= "b" (text-box-string box))))
                                    (line-box-boxes line)))
                            (layout-lines second))))
      (is (not (null line-b)))
      (is (= 3 (line-box-node-first line-b)))
      ;; 第二行 y=18；命中用内容行索引，x=1 落在这一行里。
      (is (= 3 (nth-value 0 (test-position-at second 1 20)))))))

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

(test inline-object-edit-invalidates-its-paragraph
  (let* ((document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.document:make-text-run "a")
                                 (eikonal.document:make-line-break)
                                 (eikonal.document:make-inline-object 42)
                                 (eikonal.document:make-line-break)
                                 (eikonal.document:make-text-run "b"))))
         (metrics (make-fixed-metrics))
         (first (typeset-document document metrics :width 200))
         (first-lines (layout-lines first))
         (text-a (first (line-box-boxes (aref first-lines 0))))
         (object-box (first (line-box-boxes (aref first-lines 1))))
         (text-b (first (line-box-boxes (aref first-lines 2)))))
    (is (= 3 (length first-lines)))
    ;; 模拟公式原地重排：节点对象与节点列表都不变，只有 object-edit epoch 前进。
    (eikonal.document:with-document-transaction (document)
      (eikonal.document:note-document-object-edit
       document (lambda () nil) (lambda () nil) :key (list :object)))
    (let* ((second (typeset-document document metrics :width 200))
           (second-lines (layout-lines second)))
      (is (not (eq first second)))
      (is (eq text-a (first (line-box-boxes (aref second-lines 0)))))
      (is (not (eq object-box
                   (first (line-box-boxes (aref second-lines 1))))))
      (is (eq text-b (first (line-box-boxes (aref second-lines 2))))))))

(test inline-object-edit-invalidates-only-its-paragraph
  (let* ((document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.document:make-text-run "a")
                                 (eikonal.document:make-line-break)
                                 (eikonal.document:make-inline-object 42)
                                 (eikonal.document:make-line-break)
                                 (eikonal.document:make-inline-object 43)
                                 (eikonal.document:make-line-break)
                                 (eikonal.document:make-text-run "b"))))
         (metrics (make-fixed-metrics))
         (first (typeset-document document metrics :width 200))
         (first-lines (layout-lines first))
         (text-a (first (line-box-boxes (aref first-lines 0))))
         (object-42 (first (line-box-boxes (aref first-lines 1))))
         (object-43 (first (line-box-boxes (aref first-lines 2))))
         (text-b (first (line-box-boxes (aref first-lines 3)))))
    (is (= 4 (length first-lines)))
    ;; 只点名下标 2 的那个对象：另一个对象段与正文段必须复用。
    (eikonal.document:with-document-transaction (document)
      (eikonal.document:note-document-object-edit
       document (lambda () nil) (lambda () nil)
       :key (list :object-42) :node-index 2))
    (let* ((second (typeset-document document metrics :width 200))
           (second-lines (layout-lines second)))
      (is (eq text-a (first (line-box-boxes (aref second-lines 0)))))
      (is (not (eq object-42
                   (first (line-box-boxes (aref second-lines 1))))))
      (is (eq object-43 (first (line-box-boxes (aref second-lines 2)))))
      (is (eq text-b (first (line-box-boxes (aref second-lines 3))))))))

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
