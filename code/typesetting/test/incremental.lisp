;;; 增量排版：段落复用、失效、随机编辑后与从零逐盒相等。
(in-package #:eikonal.typesetting.tests)

(def-suite :typesetting/incremental :in :typesetting)

(in-suite :typesetting/incremental)

(defun cache-key-set (layout)
  "LAYOUT 的段落缓存键集合；用来断言「未改段落仍命中」而不是盒子 EQ。"
  (let ((cache (layout-paragraph-cache layout)))
    (and cache (loop for key being the hash-keys of cache collect key))))

(defun box-signature (box)
  "盒的内容/放置指纹：克隆后内容与几何相同、对象身份不同。"
  (list (box-x box) (box-width box)
        (and (text-box-p box) (text-box-string box))))

(test unchanged-paragraph-reuse
  (let* ((document (eikonal.document:make-text-document
                    (format nil "a~%b~%")))
         (metrics (make-fixed-metrics))
         (first (typeset-document document metrics :width 200))
         (first-lines (layout-lines first))
         (second-box (first (line-box-boxes (aref first-lines 1)))))
    (let ((old-signature (box-signature second-box))
          (old-keys (cache-key-set first)))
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
        ;; 2026-12-11 起 %CLONE-LINE 拷贝盒（不再共享同一个盒对象）：
        ;; 未改段落的内容/几何必须相同，但对象身份不同；旧版面不得被重排改写。
        (is (equal old-signature (box-signature second-box-after)))
        (is (not (eq second-box second-box-after)))
        (is (equal old-signature (box-signature second-box)))
        ;; 缓存层面仍要证明「未改段落命中」：a 与 b 的键都在新缓存里。
        (is (= 2 (length (intersection old-keys (cache-key-set second)
                                       :test #'equal))))))))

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
    (let ((old-a (box-signature text-a))
          (old-b (box-signature text-b)))
      ;; 模拟公式原地重排：节点对象与节点列表都不变，只有 object-edit epoch 前进。
      (eikonal.document:with-document-transaction (document)
        (eikonal.document:note-document-object-edit
         document (lambda () nil) (lambda () nil) :key (list :object)))
      (let* ((second (typeset-document document metrics :width 200))
             (second-lines (layout-lines second))
             (new-a (first (line-box-boxes (aref second-lines 0))))
             (new-object (first (line-box-boxes (aref second-lines 1))))
             (new-b (first (line-box-boxes (aref second-lines 2)))))
        (is (not (eq first second)))
        ;; 未改的文本段命中缓存：内容/几何相同；盒是克隆，旧版面不被改写。
        (is (equal old-a (box-signature new-a)))
        (is (equal old-b (box-signature new-b)))
        (is (equal old-a (box-signature text-a)))
        (is (equal old-b (box-signature text-b)))
        ;; 被点名的对象段必须换盒。
        (is (not (eq object-box new-object)))
        (is (= 2 (length (intersection (cache-key-set first)
                                       (cache-key-set second)
                                       :test #'equal))))))))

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
    (let ((old-a (box-signature text-a))
          (old-43 (box-signature object-43))
          (old-b (box-signature text-b)))
      ;; 只点名下标 2 的那个对象：另一个对象段与正文段必须复用。
      (eikonal.document:with-document-transaction (document)
        (eikonal.document:note-document-object-edit
         document (lambda () nil) (lambda () nil)
         :key (list :object-42) :node-index 2))
      (let* ((second (typeset-document document metrics :width 200))
             (second-lines (layout-lines second))
             (new-a (first (line-box-boxes (aref second-lines 0))))
             (new-42 (first (line-box-boxes (aref second-lines 1))))
             (new-43 (first (line-box-boxes (aref second-lines 2))))
             (new-b (first (line-box-boxes (aref second-lines 3)))))
        ;; 未改的三段：内容/几何相同、旧版面未被改写。
        (is (equal old-a (box-signature new-a)))
        (is (equal old-43 (box-signature new-43)))
        (is (equal old-b (box-signature new-b)))
        (is (equal old-a (box-signature text-a)))
        (is (equal old-43 (box-signature object-43)))
        (is (equal old-b (box-signature text-b)))
        ;; 被点名的对象段换盒。
        (is (not (eq object-42 new-42)))
        ;; 缓存层面：其余三段仍命中。
        (is (= 3 (length (intersection (cache-key-set first)
                                       (cache-key-set second)
                                       :test #'equal))))))))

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
