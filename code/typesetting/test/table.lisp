;;; 表格：单元格内边距、公式列宽、题注折行。
(in-package #:eikonal.typesetting.tests)

(def-suite :typesetting/table :in :typesetting)

(in-suite :typesetting/table)

(defun find-table-block-box (box kind)
  (cond
    ((and (typep box 'block-box) (eq (block-box-kind box) kind))
     box)
    ((typep box 'vbox)
     (loop for child in (vbox-children box)
           for found = (find-table-block-box child kind)
           when found return found))
    ((typep box 'line-box)
     (loop for child in (line-box-boxes box)
           for found = (find-table-block-box child kind)
           when found return found))
    ((typep box 'hbox)
     (loop for child in (hbox-children box)
           for found = (find-table-block-box child kind)
           when found return found))
    (t nil)))

(defun table-layout (table width)
  (layout-cache-clear)
  (typeset-document (eikonal.document:make-simple-document :nodes (list table))
                     (make-fixed-metrics)
                     :width width))

(defun table-box (layout)
  (let ((line (aref (layout-lines layout) 0)))
    (find-table-block-box (first (line-box-boxes line)) :table)))

(defun table-cell-row (cell)
  (eikonal.document:make-block
   :table-row (list cell)))

(test table-cell-padding-is-applied-once
  "单元格内边距/对齐只加一次（每个盒只移一份 DX）。

  单元格是块盒：绘制时父块把 LINE 的 X 加一次，行盒再逐盒加 X。以前 %CELL-LINE-BOXES
  同时改 LINE 和内容盒的 X，内边距从 6 变 12，文字贴到右框线，居中/右对齐也多偏一倍
  （2026-12-17 用户截图里表头越界就是这条）。"
  (let* ((cell (eikonal.document:make-block
                :table-cell
                (list (eikonal.document:make-text-run "ab"))))
         (layout (table-layout
                  (eikonal.document:make-block
                   :table (list (table-cell-row cell)))
                  200))
         (box (table-box layout))
         (cell-box (find-table-block-box box :table-cell))
         (line (first (vbox-children cell-box)))
         (text (first (line-box-boxes line))))
    (is (not (null box)))
    ;; 固定度量：每个字符 8px；内容 16 + 两侧 10 = 36。
    (is (= 36.0 (box-width cell-box)))
    (is (= 0.0 (box-x line))
        "行自己的 X 归父块加；单元格行不能再带一份内边距。")
    (is (= 10.0 (box-x text))
        "内容盒只右移一份水平 padding。")))

(test table-center-alignment-is-not-doubled
  "居中/右对齐的位移也只加一次。"
  (let* ((wide (eikonal.document:make-block
                :table-cell
                (list (eikonal.document:make-text-run "abcd"))))
         (narrow (eikonal.document:make-block
                  :table-cell
                  (list (eikonal.document:make-text-run "x"))))
         (table (eikonal.document:make-block
                 :table (list (table-cell-row wide)
                              (table-cell-row narrow))
                 :attributes (list :aligns (list :center))))
         (layout (table-layout table 200))
         (box (table-box layout))
         (rows (vbox-children box))
         (narrow-cell (first (vbox-children (second rows))))
         (line (first (vbox-children narrow-cell)))
         (text (first (line-box-boxes line))))
    ;; 列盒 = 内容 32 + 20 = 52；内层 32；"x" 宽 8，余量 24，居中 dx = 10 + 12 = 22。
    (is (= 52.0 (box-width narrow-cell)))
    (is (= 0.0 (box-x line)))
    (is (= 22.0 (box-x text)))))

(test table-column-width-includes-inline-objects
  "列宽按实际内容量，公式/交叉引用等行内对象不能按空串漏掉。

  以前 %TABLE-COLUMNS 只看 NODE-PLAIN-TEXT，inline-object 的纯文本投影是空串；含公式
  的单元格只按文字量宽，公式会跨过列线压到隔壁列。"
  (let* ((cell (eikonal.document:make-block
                :table-cell
                (list (eikonal.document:make-text-run "a")
                      (eikonal.document:make-inline-object 42))))
         (table (eikonal.document:make-block
                 :table (list (table-cell-row cell))))
         (layout (table-layout table 200))
         (box (table-box layout))
         (columns (block-box-columns box))
         (cell-box (find-table-block-box box :table-cell)))
    ;; 文字 8 + 测试 inline-object 桩 10 = 18；列盒 18 + 20 = 38。
    (is (= 18.0 (aref columns 0)))
    (is (= 38.0 (box-width cell-box)))))

(defclass table-caption-test-block (eikonal.document:block) ())

(defmethod typeset-block-caption ((node table-caption-test-block) context)
  (declare (ignore node context))
  (format nil "~{~a~^ ~}" (loop repeat 40 collect "word")))

(test block-caption-wraps-to-available-width
  "长题注按可用宽折行，不再排成一行撑破版面/被右侧裁掉。"
  (let* ((block (make-instance 'table-caption-test-block
                               :block-kind :probe
                               :children
                               (list (eikonal.document:make-text-run "body"))))
         (document (eikonal.document:make-simple-document :nodes (list block)))
         (layout (progn (layout-cache-clear)
                        (typeset-document document (make-fixed-metrics)
                                          :width 100)))
         (box (find-table-block-box (first (line-box-boxes
                                            (aref (layout-lines layout) 0)))
                                    :probe))
         (lines (remove-if-not (lambda (child) (typep child 'line-box))
                               (vbox-children box))))
    (is (not (null box)))
    (is (> (length lines) 2) "题注应折成多行。")
    (is (<= (box-width box) 100.5)
        "题注行宽不能超过可用宽。")
    (is (every (lambda (line) (<= (box-width line) 100.5)) lines))))

(test table-header-row-gets-header-style
  "表格第 0 行的文字带 :table-header（显示层加粗），数据行不带。"
  (let* ((head (eikonal.document:make-block
                :table-cell
                (list (eikonal.document:make-text-run "head"))))
         (body (eikonal.document:make-block
                :table-cell
                (list (eikonal.document:make-text-run "body"))))
         (table (eikonal.document:make-block
                 :table (list (table-cell-row head)
                              (table-cell-row body))))
         (document (eikonal.document:make-simple-document :nodes (list table)))
         (seen '()))
    (layout-cache-clear)
    (typeset-document
     document (make-fixed-metrics)
     :width 200
     :style-context
     (lambda (node start end attributes)
       (declare (ignore start end))
       (when (eq (eikonal.document:node-kind node) :text)
         (push (cons (eikonal.document:node-text node)
                     (getf attributes :table-header))
               seen))
       attributes))
    (is (eq t (cdr (assoc "head" seen :test #'equal))))
    (is (null (cdr (assoc "body" seen :test #'equal))))))

(defun table-header-style-flags (table)
  "每个单元格文字的 :table-header 标记，按行顺序。"
  (let ((seen '()))
    (layout-cache-clear)
    (typeset-document
     (eikonal.document:make-simple-document :nodes (list table))
     (make-fixed-metrics)
     :width 200
     :style-context
     (lambda (node start end attributes)
       (declare (ignore start end))
       (when (eq (eikonal.document:node-kind node) :text)
         (push (cons (eikonal.document:node-text node)
                     (getf attributes :table-header))
               seen))
       attributes))
    (nreverse seen)))

(defun table-row-boxes (table)
  (let* ((layout (table-layout table 200))
         (box (table-box layout)))
    (remove-if-not
     (lambda (child)
       (and (typep child 'eikonal.typesetting:block-box)
            (eq (eikonal.typesetting:block-box-kind child) :table-row)))
     (eikonal.typesetting:vbox-children box))))

(test table-header-rows-zero-marks-no-row
  ":header-rows 0 时任何行的文字都不带 :table-header。"
  (let* ((cell (lambda (text)
                 (table-cell-row
                  (eikonal.document:make-block
                   :table-cell
                   (list (eikonal.document:make-text-run text))))))
         (table (eikonal.document:make-block
                 :table (list (funcall cell "r0") (funcall cell "r1"))
                 :attributes (list :header-rows 0)))
         (flags (table-header-style-flags table)))
    (is (null (cdr (assoc "r0" flags :test #'equal))))
    (is (null (cdr (assoc "r1" flags :test #'equal))))))

(test table-header-rows-two-marks-first-two
  ":header-rows 2 时前两行是表头，第三行不是；行盒也带同一标记。"
  (let* ((cell (lambda (text)
                 (table-cell-row
                  (eikonal.document:make-block
                   :table-cell
                   (list (eikonal.document:make-text-run text))))))
         (table (eikonal.document:make-block
                 :table (list (funcall cell "r0")
                              (funcall cell "r1")
                              (funcall cell "r2"))
                 :attributes (list :header-rows 2)))
         (flags (table-header-style-flags table)))
    (is (eq t (cdr (assoc "r0" flags :test #'equal))))
    (is (eq t (cdr (assoc "r1" flags :test #'equal))))
    (is (null (cdr (assoc "r2" flags :test #'equal))))
    (is (equal (mapcar (lambda (row)
                         (eikonal.typesetting::block-box-table-header-p row))
                       (table-row-boxes table))
               '(t t nil)))))

(test table-caption-child-paths-use-real-child-indices
  "题注块放在表格孩子开头时，题注/行/单元格路径都使用真实孩子下标。"
  (let* ((caption (eikonal.document:make-block
                   :caption
                   (list (eikonal.document:make-text-run "Cap"))))
         (cell (eikonal.document:make-block
                :table-cell
                (list (eikonal.document:make-text-run "H"))))
         (row (eikonal.document:make-block :table-row (list cell)))
         (table (eikonal.document:make-block
                 :table (list caption row)
                 :attributes '(:header-rows 0)))
         (layout (table-layout table 200))
         (box (table-box layout))
         (caption-box (find-table-block-box box :caption))
         (row-box (find-table-block-box box :table-row))
         (cell-box (find-table-block-box box :table-cell)))
    (is (not (null caption-box)))
    (is (not (null row-box)))
    (is (not (null cell-box)))
    (is (equalp #(0 0) (block-box-path caption-box)))
    (is (equalp #(0 1) (block-box-path row-box)))
    (is (equalp #(0 1 0) (block-box-path cell-box)))))

(test table-grid-centered-under-wide-caption
  "题注比网格宽时，网格在表块内水平居中。"
  (let* ((cell (eikonal.document:make-block
                :table-cell
                (list (eikonal.document:make-text-run "x"))))
         (table (make-instance 'table-caption-test-block
                               :block-kind :table
                               :children (list (table-cell-row cell))))
         (document (eikonal.document:make-simple-document :nodes (list table)))
         (layout (progn (layout-cache-clear)
                        (typeset-document document (make-fixed-metrics)
                                          :width 300)))
         (box (table-box layout))
         (row (find-table-block-box box :table-row))
         (expected (/ (- (box-width box) (box-width row)) 2.0)))
    (is (plusp (box-x row)))
    (is (= expected (box-x row)))))

(test content-line-and-selection-include-centered-table-block-x
  "居中表格的块盒 X 要进内容行/选区几何（绘制已加，遍历不能漏）。

  以前 `%WALK-LINE-BOXES` / `MAP-BOX-TREE` 从顶层行走进块盒时不加块自己的 X，
  于是块被居中后，绘制在 X，光标格与选区矩形还在 X-偏移处。表格里有公式时看起来
  就是「光标压到另一个字上」。
"
  (let* ((cell (eikonal.document:make-block
                :table-cell
                (list (eikonal.document:make-text-run "x"))))
         (table (eikonal.document:make-block
                 :table (list (table-cell-row cell))))
         (document (eikonal.document:make-simple-document :nodes (list table)))
         (layout (progn
                   (layout-cache-clear)
                   (typeset-document
                    document (make-fixed-metrics)
                    :width 200
                    :paragraph-style
                    (lambda (nodes width &optional base)
                      (declare (ignore nodes base))
                      (list :align :center :align-width width)))))
         (line (aref (layout-lines layout) 0))
         (block (find-if (lambda (box) (typep box 'block-box))
                         (line-box-boxes line)))
         (cl (loop for candidate across (layout-content-lines layout)
                   when (some (lambda (box)
                                (and (text-box-p box)
                                     (equal (text-box-string box) "x")))
                              (content-line-boxes candidate))
                     return candidate)))
    (is (not (null block)))
    (is (plusp (box-x block)))
    (is (not (null cl)))
    (when (and block cl)
      (is (= (box-x block) (content-line-x cl)))
      (let* ((box (find-if (lambda (b)
                             (and (text-box-p b)
                                  (equal (text-box-string b) "x")))
                           (content-line-boxes cl)))
             (path (text-box-path box))
             (range (eikonal.document:make-document-range
                     (eikonal.document:make-document-position-path
                      path (text-box-start box))
                     (eikonal.document:make-document-position-path
                      path (text-box-end box))))
             (rect (first (layout-selection-rects layout range
                                                  :y-min 0 :y-max 1000))))
        (is (= (+ (box-x block) (box-x box)) (first rect)))))))
