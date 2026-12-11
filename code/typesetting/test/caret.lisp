;;; 光标格的性质测试：随机文档上的左右互逆/纵向单调/几何可算。
;;;
;;; 不依赖 GUI：只建 document + layout，用 CARET-CELL-* 走全部缝隙。fixture
;;; 探针（check-caret-escape 等）覆盖具体布局；这里覆盖「任意文档形状」，防止
;;; 新入口绕过中心函数后 fixture 仍然全绿。
(in-package #:eikonal.typesetting.tests)

(def-suite :typesetting/caret :in :typesetting)
(in-suite :typesetting/caret)

(defvar *caret-seed* 0)

(defun caret-random (n)
  "Deterministic LCG so a failing case is reproducible."
  (setf *caret-seed* (mod (+ (* *caret-seed* 1103515245) 12345) 2147483648))
  (mod *caret-seed* n))

(defun random-word ()
  (let ((words '("a" "bc" "line one" "the quick brown fox" "x y z" "")))
    (nth (caret-random (length words)) words)))

(defun random-inline-nodes (count)
  (loop repeat count
        collect (case (caret-random 5)
                  (0 (eikonal.document:make-text-run (random-word)))
                  (1 (eikonal.document:make-line-break))
                  (2 (eikonal.document:make-inline-object (list :random (caret-random 10))))
                  (3 (eikonal.document:make-text-run "word"))
                  (t (eikonal.document:make-text-run (random-word))))))

(defun random-table ()
  (let* ((columns (1+ (caret-random 3)))
         (rows (1+ (caret-random 3)))
         (row-nodes
           (loop repeat rows
                 collect (eikonal.document:make-block
                          :table-row
                          (loop repeat columns
                                collect (eikonal.document:make-block
                                         :table-cell
                                         (list (eikonal.document:make-text-run
                                                (random-word)))))))))
    (eikonal.document:make-block :table row-nodes)))

(defun random-top-node (depth)
  (case (caret-random 7)
    (0 (eikonal.document:make-text-run (random-word)))
    (1 (eikonal.document:make-line-break))
    (2 (eikonal.document:make-inline-object (list :random)))
    ((3 4) (if (plusp depth)
               (eikonal.document:make-block
                (if (zerop (caret-random 2)) :quote :card)
                (random-inline-nodes (1+ (caret-random 4))))
               (eikonal.document:make-text-run "blockless")))
    (5 (if (plusp depth) (random-table)
           (eikonal.document:make-text-run "t")))
    (t (eikonal.document:make-text-run "tail"))))

(defun random-document (seed)
  (let ((*caret-seed* seed))
    (eikonal.document:make-simple-document
     :nodes (loop repeat (+ 5 (caret-random 10))
                  collect (random-top-node 2)))))

(defun cell-y (layout cell)
  (nth-value 1 (caret-cell-geometry layout cell)))

(defun check-vertical-property (layout cell direction)
  (loop with current = cell
        with y = (cell-y layout current)
        for step below 20
        for next = (caret-cell-vertical layout current direction)
        while next
        for next-y = (cell-y layout next)
        do (is (if (eq direction :up)
                   (< next-y (- y +caret-cell-y-tolerance+))
                   (> next-y (+ y +caret-cell-y-tolerance+))))
           (is (not (caret-cell= current next)))
        (setf current next y next-y)))

(test caret-cell-properties-on-random-documents
  (dotimes (index 6)
    (let* ((document (random-document (+ 1 (* 17 index))))
           (layout (typeset-document document (make-fixed-metrics) :width 180)))
      ;; 从文档起点按右键走一遍（和用户实际能到达的格一致，避免把块路径/
      ;; 空容器的原始缝隙当成光标格）。
      (loop with cell = (caret-cell layout
                                    (eikonal.document:make-document-position 0 0)
                                    nil)
            repeat 200
            while cell
            do (is (not (null cell)))
               (multiple-value-bind (x y) (caret-cell-geometry layout cell)
                 (unless (and (numberp x) (numberp y))
                   (format t "~&@@@ NOGEOM cell=~s/~s side=~s~%"
                           (eikonal.document:document-position-path
                            (caret-cell-position cell))
                           (eikonal.document:document-position-offset
                            (caret-cell-position cell))
                           (caret-cell-side cell)))
                 (is (and (numberp x) (numberp y))))
               (let ((next (caret-cell-next layout cell)))
                 (when next
                   (let ((prev (caret-cell-prev layout next)))
                     (unless (caret-cell= cell prev)
                       (format t "~&@@@ PROP cell=~s/~s next=~s/~s prev=~s/~s rawprev=~s~%"
                               (eikonal.document:document-position-path
                                (caret-cell-position cell))
                               (eikonal.document:document-position-offset
                                (caret-cell-position cell))
                               (eikonal.document:document-position-path
                                (caret-cell-position next))
                               (eikonal.document:document-position-offset
                                (caret-cell-position next))
                               (eikonal.document:document-position-path
                                (caret-cell-position prev))
                               (eikonal.document:document-position-offset
                                (caret-cell-position prev))
                               (let ((raw (eikonal.document:document-gap-prev
                                           document (caret-cell-position next))))
                                 (format t "rawprev=~s/~s canon=~s/" 
                                         (eikonal.document:document-position-path raw)
                                         (eikonal.document:document-position-offset raw)
                                         (eikonal.document:document-position-path
                                          (eikonal.document:document-position-canonical
                                           document raw)))
                                 (list (eikonal.document:document-position-path raw)
                                       (eikonal.document:document-position-offset raw)))))
                     (is (caret-cell= cell prev)))))
               (check-vertical-property layout cell :up)
               (check-vertical-property layout cell :down)
               (setf cell (caret-cell-next layout cell))))))
