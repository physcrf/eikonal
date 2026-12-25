;;;; 基础块（表格、代码块）的纯操作。
;;;;
;;;; 只读写 document 节点与块属性，不依赖 CLIM、surface 或任何格式包；
;;;; GUI 命令层只做 presentation/选区包装，eikonal.eikon 与格式 codec 共用这一套。
(cl:in-package #:eikonal.document)

(defun %plist-without-key (plist key)
  (loop for (name value) on plist by #'cddr
        unless (eq name key)
          append (list name value)))

(defun %plist-set-key (plist key value)
  (list* key value (%plist-without-key plist key)))

(defun table-block-p (node)
  (and (eq (node-kind node) :block)
       (eq (node-block-kind node) :table)))

(defun table-row-block-p (node)
  (and (eq (node-kind node) :block)
       (eq (node-block-kind node) :table-row)))

(defun table-cell-block-p (node)
  (and (eq (node-kind node) :block)
       (eq (node-block-kind node) :table-cell)))

(defun table-block-rows (table)
  "TABLE 的 :TABLE-ROW 子块（保持顺序）。"
  (remove-if-not #'table-row-block-p (node-children table)))

(defun table-header-rows (table)
  "TABLE 的语义表头行数（非负整数）。

`:HEADER-ROWS` 是规范属性；缺省时兼容旧的表级 `:HEADER` 布尔属性
（T 为 1，NIL 为 0），否则默认 1。非法值按 1 解释。"
  (let* ((attributes (node-attributes table))
         (value (getf attributes :header-rows :missing)))
    (cond
      ((not (eq value :missing))
       (if (and (integerp value) (not (minusp value))) value 1))
      ((not (eq (getf attributes :header :missing) :missing))
       (if (getf attributes :header) 1 0))
      (t 1))))

(defun caption-block-p (node)
  "NODE 是不是可编辑题注块（规范 :CAPTION；兼容旧 :FIGURE-CAPTION）。"
  (and (typep node 'block)
       (member (node-block-kind node) '(:caption :figure-caption) :test #'eq)))

(defun block-caption-node (block)
  "BLOCK 的子题注块（:CAPTION / 旧 :FIGURE-CAPTION），没有给 NIL。"
  (and (typep block 'block)
       (find-if #'caption-block-p (node-children block))))

(defun block-caption-text (block)
  "BLOCK 的题注文字（不含生成前缀），没有题注块给 NIL。"
  (let ((caption (block-caption-node block)))
    (and caption (node-rendered-text caption))))

(defun table-row-cells (row)
  "ROW 的 :TABLE-CELL 子块（保持顺序）。"
  (remove-if-not #'table-cell-block-p (node-children row)))

(defun table-column-count (table)
  "TABLE 的列数：各行 :TABLE-CELL 子块数的最大值，至少 1。

列数从行内容现算（列增删后自动跟上），不依赖表块上缓存的分栏属性。"
  (let ((rows (table-block-rows table)))
    (let ((columns (reduce (lambda (max row)
                             (max max (length (table-row-cells row))))
                           rows :initial-value 1)))
      (max 1 columns))))

(defun table-cell-location (document cell)
  "在 DOCUMENT 里找 CELL（一个 :TABLE-CELL 块），返回
\(values TABLE-INDEX ROW-INDEX COLUMN-INDEX TABLE ROW)。

只找顶层表格；找不到给 NIL。"
  (loop for table-index below (document-node-count document)
        for node = (document-node-at document table-index)
        when (table-block-p node)
          do (loop for row in (table-block-rows node)
                   for row-index from 0
                   do (loop for candidate in (table-row-cells row)
                            for column from 0
                            when (eq candidate cell)
                              do (return-from table-cell-location
                                   (values table-index row-index column node row))))
        finally (return nil)))

(defun make-empty-table-cell (&optional (text ""))
  "一个空的 :TABLE-CELL 块；TEXT 给非空时只放一个 text-run。"
  (make-block :table-cell (list (make-text-run text))))

(defun table-rebuild-with-rows (table rows &key aligns header-rows)
  "用 ROWS 重建 TABLE，保留属性并标 `:EDITED`；ALIGNS 给了就替换对齐向量。"
  (let ((attributes (list* :edited t
                           (%plist-without-key (node-attributes table) :edited))))
    (when aligns
      (setf attributes (%plist-set-key attributes :aligns aligns)))
    (when (integerp header-rows)
      (setf attributes (%plist-set-key attributes :header-rows header-rows)))
    (make-block :table rows :attributes attributes)))

(defun table-replace (document table-index new-table)
  "把 DOCUMENT 顶层第 TABLE-INDEX 个表格换成 NEW-TABLE。"
  (document-replace
   document
   (make-document-range
    (make-document-position table-index 0)
    (make-document-position (1+ table-index) 0))
   (list new-table))
  new-table)

(defun table-location-or-error (document cell)
  "定位 CELL；不是在顶层表格里就报错，返回
\(values TABLE-INDEX ROW-INDEX COLUMN-INDEX TABLE ROW)。"
  (multiple-value-bind (table-index row-index column-index table row)
      (table-cell-location document cell)
    (unless table-index
      (error "这个单元格不在顶层表格里。"))
    (values table-index row-index column-index table row)))

(defun table-insert-row-after (document cell)
  "在 CELL 所在的表格行之后插一行空单元格；返回新表格块。"
  (multiple-value-bind (table-index row-index column-index table row)
      (table-location-or-error document cell)
    (declare (ignore column-index row))
    (let* ((rows (table-block-rows table))
           (header-rows (table-header-rows table))
           (width (max 1 (length (table-row-cells (nth row-index rows)))))
           (new-row (make-block
                     :table-row
                     (loop repeat width collect (make-empty-table-cell))))
           (new-rows (append (subseq rows 0 (1+ row-index))
                             (list new-row)
                             (subseq rows (1+ row-index))))
           ;; Inserting inside the header block (before its last row) adds a
           ;; header row; after the last header row the new row is a data row.
           (new-header-rows (if (< row-index (max 0 (1- header-rows)))
                                (1+ header-rows)
                                header-rows))
           (new-table (table-rebuild-with-rows
                       table new-rows
                       :header-rows (when (> new-header-rows header-rows)
                                      new-header-rows))))
      (table-replace document table-index new-table))))

(defun table-insert-column-after (document cell)
  "在 CELL 所在的列之后插一列空单元格；返回新表格块。"
  (multiple-value-bind (table-index row-index column-index table row)
      (table-location-or-error document cell)
    (declare (ignore row-index row))
    (let* ((rows (table-block-rows table))
           (width (max 1 (length (table-row-cells (first rows)))))
           (column (min column-index (1- width)))
           (new-rows
             (mapcar
              (lambda (row)
                (let* ((cells (table-row-cells row))
                       (new-cells (append (subseq cells 0 (1+ column))
                                          (list (make-empty-table-cell))
                                          (subseq cells (1+ column)))))
                  (make-block
                   :table-row new-cells
                   :attributes (node-attributes row))))
              rows))
           (aligns (getf (node-attributes table) :aligns))
           (new-aligns
             (when aligns
               (let ((vector (coerce aligns 'vector)))
                 (concatenate 'simple-vector
                              (subseq vector 0 (min (1+ column) (length vector)))
                              (vector :left)
                              (subseq vector (min (1+ column) (length vector)))))))
           (new-table (table-rebuild-with-rows table new-rows :aligns new-aligns)))
      (table-replace document table-index new-table))))

(defun table-delete-row-at (document cell)
  "删掉 CELL 所在的表格行；语义表头行拒绝删除。"
  (multiple-value-bind (table-index row-index column-index table row)
      (table-location-or-error document cell)
    (declare (ignore column-index row))
    (let* ((rows (table-block-rows table))
           (header-rows (table-header-rows table)))
      (when (< row-index header-rows)
        (error "不能删表头行。"))
      (when (and (zerop header-rows) (= (length rows) 1))
        (error "不能删掉表格最后一行。"))
      (let* ((new-rows (append (subseq rows 0 row-index)
                               (subseq rows (1+ row-index))))
             (new-table (table-rebuild-with-rows table new-rows)))
        (table-replace document table-index new-table)))))

(defun table-delete-column-at (document cell)
  "删掉 CELL 所在的列；只剩一列时拒绝。"
  (multiple-value-bind (table-index row-index column-index table row)
      (table-location-or-error document cell)
    (declare (ignore row-index row))
    (let* ((rows (table-block-rows table))
           (width (max 1 (length (table-row-cells (first rows)))))
           (column (min column-index (1- width))))
      (when (<= width 1)
        (error "表格至少保留一列。"))
      (let* ((new-rows
               (mapcar
                (lambda (row)
                  (let* ((cells (table-row-cells row))
                         (new-cells (append (subseq cells 0 column)
                                            (subseq cells (1+ column)))))
                    (make-block
                     :table-row new-cells
                     :attributes (node-attributes row))))
                rows))
             (aligns (getf (node-attributes table) :aligns))
             (new-aligns
               (when aligns
                 (let ((vector (coerce aligns 'vector)))
                   (concatenate 'simple-vector
                                (subseq vector 0 (min column (length vector)))
                                (subseq vector (min (1+ column) (length vector)))))))
             (new-table (table-rebuild-with-rows table new-rows
                                                  :aligns new-aligns)))
        (table-replace document table-index new-table)))))

(defun table-sort-rows-by (document cell)
  "按 CELL 所在列的纯文本升序排数据行；前 :HEADER-ROWS 行留在最上面。"
  (multiple-value-bind (table-index row-index column-index table row)
      (table-location-or-error document cell)
    (declare (ignore row-index row))
    (let* ((rows (table-block-rows table))
           (header-count (min (table-header-rows table) (length rows)))
           (header (subseq rows 0 header-count))
           (data (subseq rows header-count)))
      (unless data
        (error "表格没有数据行可排序。"))
      (let* ((sorted (stable-sort (copy-list data) #'string-lessp
                                  :key (lambda (data-row)
                                         (let ((cells (table-row-cells data-row)))
                                           (if (< column-index (length cells))
                                               (string-downcase
                                                (node-plain-text
                                                 (nth column-index cells)))
                                               "")))))
             (new-table (table-rebuild-with-rows
                         table (append header sorted))))
        (table-replace document table-index new-table)))))

(defun code-block-with-language (block language)
  "克隆代码块 BLOCK，把语言设成 LANGUAGE（空串表示清除）。"
  (let* ((attributes (node-attributes block))
         (language (string-trim '(#\Space #\Tab #\Return #\Newline)
                                (or language "")))
         (attributes (%plist-set-key
                      (if (zerop (length language))
                          (%plist-without-key
                           (%plist-without-key attributes :language)
                           :code-language)
                          (%plist-set-key
                           (%plist-set-key attributes :language language)
                           :code-language language))
                      :attributes-edited t)))
    (make-block (node-block-kind block) (node-children block)
                :attributes attributes)))
