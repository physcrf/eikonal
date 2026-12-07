;;; IN1.0 探针：行索引按 DOCUMENT-EDIT-EPOCH 惰性重建。
;;;
;;;   sbcl --non-interactive --load dev/probes/in1-line-index-epoch.lisp
;;;
;;; 不再依赖 TEXT-DOCUMENT-EDIT 里的 :before/:after 手工失效；查询时发现 epoch
;;; 变了就重扫。这里覆盖 insert/undo/redo/批量 replace/swap-node 五条会移动节点的
;;; 路径，逐次用「同一时刻重建一次」的结果做对照。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.buffer-storage" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun line-snapshot (document)
  "The observable line structure: count, each line's text and its column count."
  (loop for line below (eikonal.buffer:text-document-line-count document)
        collect (list (eikonal.buffer:text-document-line-text document line)
                      (eikonal.buffer:text-document-line-column
                       document
                       (eikonal.buffer:text-document-position
                        document line (length (eikonal.buffer:text-document-line-text
                                               document line)))))))

(defun fresh-lines (document)
  "Rebuild by clearing the cache; the answer the epoch path must match."
  (eikonal.buffer::%invalidate-line-index document)
  (line-snapshot document))

(defun edits (document)
  "A description of every edit path followed by the expected line structure."
  (let ((expected (line-snapshot document)))
    (check "初始行结构" (equal (fresh-lines document) expected))
    document))

(let ((document (eikonal.buffer:make-text-document-from-string (format nil "a~%bc~%c"))))
  (edits document)
  ;; 1. 单行插入：增量更新记录 epoch，查询不重建也只读正确值。
  (eikonal.document:document-insert
   document (eikonal.document:make-document-position 2 1)
   (list (eikonal.document:make-text-run "X")))
  (check "单行插入后行文本"
         (equal "bXc" (eikonal.buffer:text-document-line-text document 1)))
  (check "单行插入后行结构与冷重建一致"
         (equal (line-snapshot document) (fresh-lines document)))
  ;; 2. undo：低层 splice 之后 epoch 必须前进，索引不能留旧行。
  (eikonal.document:document-undo document)
  (check "undo 后行文本回到 bc"
         (equal "bc" (eikonal.buffer:text-document-line-text document 1)))
  (check "undo 后行结构与冷重建一致"
         (equal (line-snapshot document) (fresh-lines document)))
  ;; 3. redo。
  (eikonal.document:document-redo document)
  (check "redo 后行结构与冷重建一致"
         (equal (line-snapshot document) (fresh-lines document)))
  ;; 4. 批量 replace：整篇换成更多行。
  (eikonal.document:document-replace
   document
   (eikonal.document:make-document-range
    (eikonal.document:make-document-position 0 0)
    (eikonal.document:document-end-position document))
   (eikonal.buffer::buffer-text-nodes (format nil "one~%two~%three~%four")))
  (check "批量 replace 后行数是 4"
         (= 4 (eikonal.buffer:text-document-line-count document)))
  (check "批量 replace 后行结构与冷重建一致"
         (equal (line-snapshot document) (fresh-lines document)))
  ;; 5. swap-node：把第一行换成 text-run，行结构改变；epoch 由 RECORD-EDIT 推进。
  (eikonal.document:document-swap-node
   document 0 (eikonal.document:make-text-run "ONE"))
  (check "swap-node 后行文本是 ONE"
         (equal "ONE" (eikonal.buffer:text-document-line-text document 0)))
  (check "swap-node 后行结构与冷重建一致"
         (equal (line-snapshot document) (fresh-lines document))))

(format t "~&@@@ IN1 行索引：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
