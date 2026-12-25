;;; tree document 的纯文本索引（EL1 P3 的前置片）：不拼整篇字符串地做
;;; 设计理由见 documentation/document-contract.md；文中的 FM/UC/DE/EL 等前缀是历史任务标识，不用于定位设计理由。
;;; flat offset ↔ document position 与局部文本窗口。
;;;
;;; 现有 GUI 的 `DOCUMENT-SURFACE-FLAT-POSITION` 已经按节点累加 `NODE-PLAIN-TEXT`
;;; 长度，但词移动/搜索仍要 `DOCUMENT-PLAIN-TEXT` 整篇串；20MB 页每次按键都复制
;;; 一份。这里给 tree document 建一次「叶子 + 起点」索引：
;;;
;;;   * 叶子 = text-run / line-break（以及任何 `NODE-PLAIN-TEXT` 非空的节点）；
;;;   * 每个节点（含块）的起点偏移进 hash，flat offset 是 O(1) 查表；
;;;   * flat → position 用叶子 end 偏移二分；
;;;   * `TREE-DOCUMENT-TEXT-RANGE` 只复制请求的那一段，供词边界/搜索用局部窗口。
;;;
;;; 索引是派生数据，按 `DOCUMENT-REVISION` + `DOCUMENT-EDIT-EPOCH` 失效；不是第二份
;;; 内容真相。两个计数都要看：命令事务里节点已经变了，revision 要到提交才动，只按
;;; revision 失效会让同一命令内的后续读取拿到旧长度（UC1.1）。
(cl:in-package #:eikonal.file-io)

(defstruct (tree-text-index (:constructor %make-tree-text-index))
  "一个 revision 的纯文本索引。LEAVES 是 ((path length text) ...) 向量，
ENDS 是对应 end 偏移（升序），STARTS 是 node -> 起始偏移。"
  (revision 0)
  (epoch 0)
  (total 0)
  (leaves #())
  (ends #())
  (starts (make-hash-table :test #'eq)))

(defun %text-index-paths (path index)
  (concatenate 'vector path (vector index)))

(defun %build-tree-text-index (document)
  (let ((leaves '())
        (starts (make-hash-table :test #'eq))
        (offset 0))
    (labels ((walk (node path)
               (setf (gethash node starts) offset)
               (case (doc:node-kind node)
                 (:text
                  (let ((text (doc:node-text node)))
                    (when (plusp (length text))
                      (push (list path (length text) text) leaves)
                      (incf offset (length text)))))
                 (:line-break
                  (push (list path 1 (string #\Newline)) leaves)
                  (incf offset))
                 (:block
                  (loop for child in (doc:node-children node)
                        for index from 0
                        do (walk child (%text-index-paths path index))))
                 (t
                  ;; 行内对象/占位等的纯文本由 DOCUMENT-OBJECT-PLAIN-TEXT 提供
                  ;; （BLOCK 的 NODE-PLAIN-TEXT 已经是子节点拼接）。
                  (let ((text (doc:node-plain-text node)))
                    (when (plusp (length text))
                      (push (list path (length text) text :other) leaves)
                      (incf offset (length text))))))))
      (loop for node in (doc:document-nodes document)
            for index from 0
            do (walk node (vector index))))
    (let* ((leaves (coerce (nreverse leaves) 'vector))
           (ends (make-array (length leaves)))
           (running 0))
      (loop for leaf across leaves
            for index from 0
            do (incf running (second leaf))
               (setf (aref ends index) running))
      (%make-tree-text-index :revision (doc:document-revision document)
                             :epoch (doc:document-edit-epoch document)
                             :total offset :leaves leaves :ends ends
                             :starts starts))))

(defun tree-document-text-index (document)
  "DOCUMENT 当前的 TEXT-INDEX；revision 变了就重建。"
  (let ((cache (%tree-document-text-index document)))
    (if (and cache
             (eql (tree-text-index-revision cache)
                  (doc:document-revision document))
             (eql (tree-text-index-epoch cache)
                  (doc:document-edit-epoch document)))
        cache
        (setf (%tree-document-text-index document)
              (%build-tree-text-index document)))))

(defun tree-document-text-length (document)
  "DOCUMENT 的纯文本长度（与 `DOCUMENT-PLAIN-TEXT` 同口径），O(1)（首次建索引）。"
  (tree-text-index-total (tree-document-text-index document)))

(defun tree-document-flat-offset (document position)
  "POSITION 在整篇纯文本里的字符偏移；按索引查节点起点，不拼整篇串。"
  (let* ((path (doc:document-position-path position))
         (index (tree-document-text-index document))
         (starts (tree-text-index-starts index))
         (count (doc:document-node-count document)))
    (let ((node (cond
                  ((and (= (length path) 1) (= (aref path 0) count))
                   nil)
                  (t (doc:document-node-at-path document path)))))
      (cond
        (node
         (+ (or (gethash node starts) 0)
            (doc:document-position-offset position)))
        ((and (= (length path) 1) (= (aref path 0) count))
         (tree-text-index-total index))
        (t
         ;; 块尾 gap 的写法（路径末段 = 子节点数）不是节点：取最深祖先的末尾。
         (loop for depth from (1- (length path)) downto 1
               for ancestor = (doc:document-node-at-path
                               document (subseq path 0 depth))
               when ancestor
                 do (return (+ (or (gethash ancestor starts) 0)
                               (length (doc:node-plain-text ancestor))))
               finally (return (tree-text-index-total index))))))))

(defun tree-document-position-from-flat (document offset)
  "字符偏移 OFFSET → document 位置（越界给末尾）；叶子 end 偏移二分。

落在一个 text-run 内部给 `(path . offset)`；落在 line-break 起始给它的路径；
文档末尾给 `DOCUMENT-END-POSITION` 的规范写法。"
  (let* ((index (tree-document-text-index document))
         (total (tree-text-index-total index))
         (offset (max 0 (min offset total))))
    (if (or (>= offset total) (zerop (length (tree-text-index-leaves index))))
        (return-from tree-document-position-from-flat
          (doc:make-document-position (doc:document-node-count document) 0))
        (let* ((ends (tree-text-index-ends index))
               (leaves (tree-text-index-leaves index))
               (low 0)
               (high (1- (length ends))))
          (loop while (< low high)
                for middle = (floor (+ low high) 2)
                do (if (> (aref ends middle) offset)
                       (setf high middle)
                       (setf low (1+ middle))))
          (let* ((leaf (aref leaves low))
                 (start (- (aref ends low) (second leaf)))
                 (path (first leaf))
                 (within (- offset start)))
            (if (eq (fourth leaf) :other)
                (if (zerop within)
                    (doc:make-document-position-path path 0)
                    ;; 与旧算法一致：行内对象的纯文本里没有 document 位置，偏移落在
                    ;; 它内部就答「对象之后」的起点（再往后没有叶子就是页末）。
                    (let ((next (1+ low)))
                      (if (< next (length leaves))
                          (doc:make-document-position-path
                           (first (aref leaves next)) 0)
                          (doc:make-document-position
                           (doc:document-node-count document) 0))))
                (doc:make-document-position-path path within)))))))

(defun tree-document-line-count (document)
  "逻辑行数（换行数 + 1；空文档算 1 行）。按 64K 窗口数，不拼整篇串。"
  (let* ((total (tree-document-text-length document))
         (chunk 65536)
         (count 1))
    (loop for start from 0 below total by chunk
          for end = (min total (+ start chunk))
          for text = (tree-document-text-range document start end)
          do (loop for index below (length text)
                   when (char= (char text index) #\Newline)
                     do (incf count)))
    count))

(defun tree-document-line-at-offset (document offset)
  "字符偏移 OFFSET 所在的 0 起逻辑行号（行首是 0）。"
  (let* ((total (tree-document-text-length document))
         (offset (max 0 (min offset total)))
         (chunk 65536)
         (line 0))
    (loop for start from 0 below offset by chunk
          for end = (min offset (+ start chunk))
          for text = (tree-document-text-range document start end)
          do (loop for index below (length text)
                   when (char= (char text index) #\Newline)
                     do (incf line)))
    line))

(defun tree-document-line-start-offset (document line)
  "0 起第 LINE 行的字符偏移；越界给文档末尾。"
  (let* ((total (tree-document-text-length document))
         (line (max 0 line))
         (chunk 65536))
    (if (zerop line)
        0
        (let ((seen 0))
          (loop for start from 0 below total by chunk
                for end = (min total (+ start chunk))
                for text = (tree-document-text-range document start end)
                do (loop for index below (length text)
                         when (char= (char text index) #\Newline)
                           do (incf seen)
                              (when (= seen line)
                                (return-from tree-document-line-start-offset
                                  (+ start index 1)))))
          total))))

(defun tree-document-text-range (document start end)
  "DOCUMENT 纯文本的 [START,END) 片段；只复制这一段（词边界/搜索的局部窗口）。"
  (let* ((index (tree-document-text-index document))
         (total (tree-text-index-total index))
         (start (max 0 (min start total)))
         (end (max start (min end total)))
         (leaves (tree-text-index-leaves index))
         (ends (tree-text-index-ends index)))
    (if (= start end)
        ""
        (with-output-to-string (out)
          (let* ((low 0)
                 (high (1- (length ends))))
            (loop while (< low high)
                  for middle = (floor (+ low high) 2)
                  do (if (> (aref ends middle) start)
                         (setf high middle)
                         (setf low (1+ middle))))
            (loop for i from low below (length leaves)
                  for leaf = (aref leaves i)
                  for leaf-end = (aref ends i)
                  for leaf-start = (- leaf-end (second leaf))
                  while (< leaf-start end)
                  do (let* ((length (second leaf))
                            (text (third leaf))
                            (from (max 0 (- start leaf-start)))
                            (to (min length (- end leaf-start))))
                       (when (< from to)
                         (write-string text out :start from :end to)))))))))
