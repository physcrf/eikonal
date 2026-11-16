;;; 审计：quote/code/list 的块盒样式与几何（T9b）。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.typesetting" :silent t))

(defun block-box-of (kind)
  (let* ((block (eikonal.document:make-block
                 kind (list (eikonal.document:make-text-run "body"))))
         (layout (eikonal.typesetting:typeset-document
                  (eikonal.document:make-simple-document :nodes (list block))
                  (eikonal.typesetting:make-fixed-metrics) :width 200))
         (line (aref (eikonal.typesetting:layout-lines layout) 0)))
    (first (eikonal.typesetting:line-box-boxes line))))

(let ((quote (block-box-of :quote))
      (code (block-box-of :code))
      (list (block-box-of :list)))
  (check "quote 是 block-box"
         (and (typep quote 'eikonal.typesetting:block-box)
              (eq (eikonal.typesetting:block-box-kind quote) :quote)))
  (check "quote 有缩进与上下间距"
         (and (plusp (eikonal.typesetting:block-box-indent quote))
              (plusp (eikonal.typesetting:block-box-spacing-before quote))
              (plusp (eikonal.typesetting:block-box-spacing-after quote))))
  (check "code 有背景标记"
         (eq (eikonal.typesetting:block-box-background code) :code))
  (check "list 有缩进"
         (plusp (eikonal.typesetting:block-box-indent list)))
  (check "块高度包含缩进和间距"
         (> (eikonal.typesetting:box-height quote) 14.0)))

;; 2026-11-16 审查 §2.7：列表 marker、横向缩进、代码抬头、水平线。
(defun block-box-of-kind (kind attributes &optional (children nil))
  (let* ((block (eikonal.document:make-block
                 kind (or children
                          (list (eikonal.document:make-text-run "body")))
                 :attributes attributes))
         (layout (eikonal.typesetting:typeset-document
                  (eikonal.document:make-simple-document :nodes (list block))
                  (eikonal.typesetting:make-fixed-metrics) :width 200))
         (line (aref (eikonal.typesetting:layout-lines layout) 0)))
    (first (eikonal.typesetting:line-box-boxes line))))

(let* ((item (block-box-of-kind :list-item '(:marker "-")))
       (child (first (eikonal.typesetting::vbox-children item)))
       (prefix (first (eikonal.typesetting:line-box-boxes child))))
  (check "list-item 第一行带 marker 前缀"
         (and (typep prefix 'eikonal.typesetting:text-box)
              (string= "• " (eikonal.typesetting:text-box-string prefix)))
         (format nil "~s" (and (typep prefix 'eikonal.typesetting:text-box)
                               (eikonal.typesetting:text-box-string prefix)))))

(let* ((quote (block-box-of-kind :quote nil))
       (child (first (eikonal.typesetting::vbox-children quote)))
       (text (first (eikonal.typesetting:line-box-boxes child))))
  (check "quote 文字左缘在强调条右边（横向缩进真的生效）"
         (>= (eikonal.typesetting:box-x text)
             (eikonal.typesetting:block-box-indent quote))
         (format nil "x=~a indent=~a"
                 (eikonal.typesetting:box-x text)
                 (eikonal.typesetting:block-box-indent quote))))

(let ((code (block-box-of-kind :code nil)))
  ;; 抬头带 18px：块的前留白至少留出这个高度，文字才不会压到语言标签上。
  (check "code 前留白让出抬头带（≥ 18px）"
         (>= (eikonal.typesetting:block-box-spacing-before code) 18.0)
         (format nil "before=~a"
                 (eikonal.typesetting:block-box-spacing-before code))))

(let ((rule (block-box-of-kind :rule nil nil)))
  (check "rule 有可用宽度与高度"
         (and (plusp (eikonal.typesetting:box-width rule))
              (>= (eikonal.typesetting:box-height rule) 16.0))
         (format nil "~a×~a"
                 (eikonal.typesetting:box-width rule)
                 (eikonal.typesetting:box-height rule))))

(let* ((table (eikonal.document:make-block
               :table (list (eikonal.document:make-text-run "cell"))))
       (layout (eikonal.typesetting:typeset-document
                (eikonal.document:make-simple-document :nodes (list table))
                (eikonal.typesetting:make-fixed-metrics) :width 200))
       (line (aref (eikonal.typesetting:layout-lines layout) 0))
       (box (first (eikonal.typesetting:line-box-boxes line))))
  (check "table 保留 block-kind"
         (eq (eikonal.typesetting:block-box-kind box) :table))
  (check "table columns 是内容宽向量"
         (plusp (length (eikonal.typesetting:block-box-columns box)))))

;;; ---------------------------------------------------------------------------
;;; 树表格（UD1 Stage 3.1）：行 → 单元格盒，带路径与列宽/对齐
;;; ---------------------------------------------------------------------------

(defun make-cell (text &key align)
  (eikonal.document:make-block
   :table-cell
   (list (eikonal.document:make-text-run text))
   :attributes (and align (list :align align))))

(defun make-row (&rest cells)
  (eikonal.document:make-block :table-row cells))

(let* ((table (eikonal.document:make-block
               :table
               ;; 第 2 列：上行 "b" 右对齐、下行 "bbb" 左对齐 —— 同一列里只有右对齐
               ;; 那行的文字会往右挪（列宽由 "bbb" 决定）。
               (list (make-row (make-cell "a") (make-cell "b" :align :right))
                     (make-row (make-cell "ccc") (make-cell "bbb")))))
       (layout (eikonal.typesetting:typeset-document
                (eikonal.document:make-simple-document :nodes (list table))
                (eikonal.typesetting:make-fixed-metrics) :width 400))
       (line (aref (eikonal.typesetting:layout-lines layout) 0))
       (box (first (eikonal.typesetting:line-box-boxes line)))
       (rows (eikonal.typesetting:vbox-children box)))
  (check "树表格：表格盒是 :table"
         (and (typep box 'eikonal.typesetting:block-box)
              (eq (eikonal.typesetting:block-box-kind box) :table)))
  (check "树表格：表格盒带路径 #(0)"
         (equalp #(0) (eikonal.typesetting:block-box-path box)))
  (check "树表格：两个行盒"
         (and (= 2 (length rows))
              (every (lambda (row)
                       (eq (eikonal.typesetting:block-box-kind row) :table-row))
                     rows)))
  (check "树表格：每行两个单元格盒"
         (every (lambda (row)
                  (and (= 2 (length (eikonal.typesetting:vbox-children row)))
                       (every (lambda (cell)
                                (eq (eikonal.typesetting:block-box-kind cell)
                                    :table-cell))
                              (eikonal.typesetting:vbox-children row))))
                rows))
  (let* ((row0 (first rows))
         (cells (eikonal.typesetting:vbox-children row0))
         (cell0 (first cells))
         (cell1 (second cells)))
    (check "树表格：单元格路径按 (表 行 列)"
           (and (equalp #(0 0 0) (eikonal.typesetting:block-box-path cell0))
                (equalp #(0 0 1) (eikonal.typesetting:block-box-path cell1))))
    (check "树表格：列宽不小于内容宽"
           (>= (aref (eikonal.typesetting:block-box-columns box) 1)
               (nth-value 0 (eikonal.typesetting:measure-run
                             (eikonal.typesetting:make-fixed-metrics) nil "bbb"))))
    (check "树表格：单元格按列偏移"
           (>= (eikonal.typesetting:box-x cell1)
               (+ (eikonal.typesetting:box-x cell0)
                  (eikonal.typesetting:box-width cell0))))
    (check "树表格：单元格里是文字行"
           (let ((lines (eikonal.typesetting:vbox-children cell0)))
             (and (plusp (length lines))
                  (typep (first lines) 'eikonal.typesetting:line-box))))
    (check "树表格：右对齐单元格的文字行更靠右"
           (let* ((right-line (first (eikonal.typesetting:vbox-children cell1)))
                  (left-line (first (eikonal.typesetting:vbox-children
                                     (second (eikonal.typesetting:vbox-children
                                              (second rows)))))))
             (> (eikonal.typesetting:box-x right-line)
                (eikonal.typesetting:box-x left-line)))))
  (let* ((row0 (first rows))
         (row1 (second rows)))
    (check "树表格：第二行在第一行下方"
           (>= (eikonal.typesetting:block-box-y row1)
               (+ (eikonal.typesetting:block-box-y row0)
                  (eikonal.typesetting:box-height row0))))))

;;; ---------------------------------------------------------------------------
;;; 文字盒的路径（UD1 Stage 1.5 第一片）：顶层 `#(i)`、块内逐层追加
;;; ---------------------------------------------------------------------------

(defun text-box-paths (line)
  (loop for box in (eikonal.typesetting:line-box-boxes line)
        when (typep box 'eikonal.typesetting:text-box)
          collect (eikonal.typesetting:text-box-path box)))

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "ab"))))
       (layout (eikonal.typesetting:typeset-document
                document (eikonal.typesetting:make-fixed-metrics) :width 200))
       (line (aref (eikonal.typesetting:layout-lines layout) 0)))
  (check "顶层文字盒路径是 #(0)"
         (equalp '(#(0)) (text-box-paths line))
         (format nil "~s" (text-box-paths line)))
  (check "顶层行盒路径是 #(0)"
         (equalp #(0) (eikonal.typesetting:line-box-path line))))

(let* ((table (eikonal.document:make-block
               :table (list (make-row (make-cell "a") (make-cell "b")))))
       (layout (eikonal.typesetting:typeset-document
                (eikonal.document:make-simple-document :nodes (list table))
                (eikonal.typesetting:make-fixed-metrics) :width 400))
       (line (aref (eikonal.typesetting:layout-lines layout) 0))
       (table-box (first (eikonal.typesetting:line-box-boxes line)))
       (row (first (eikonal.typesetting:vbox-children table-box)))
       (cells (eikonal.typesetting:vbox-children row))
       (cell-line (first (eikonal.typesetting:vbox-children (first cells)))))
  (check "单元格文字盒路径 #(0 0 0 0)"
         (equalp '(#(0 0 0 0)) (text-box-paths cell-line))
         (format nil "~s" (text-box-paths cell-line)))
  (check "单元格行盒路径 #(0 0 0 0)"
         (equalp #(0 0 0 0) (eikonal.typesetting:line-box-path cell-line)))
  (let* ((second-cell (second cells))
         (second-line (first (eikonal.typesetting:vbox-children second-cell))))
    (check "第二个单元格路径 #(0 0 1 0)"
           (equalp '(#(0 0 1 0)) (text-box-paths second-line))
           (format nil "~s" (text-box-paths second-line)))))

(let* ((quote (eikonal.document:make-block
               :quote (list (eikonal.document:make-text-run "q"))))
       (layout (eikonal.typesetting:typeset-document
                (eikonal.document:make-simple-document :nodes (list quote))
                (eikonal.typesetting:make-fixed-metrics) :width 200))
       (line (aref (eikonal.typesetting:layout-lines layout) 0))
       (quote-box (first (eikonal.typesetting:line-box-boxes line)))
       (inner-line (first (eikonal.typesetting:vbox-children quote-box))))
  (check "引用里的文字盒路径 #(0 0)"
         (equalp '(#(0 0)) (text-box-paths inner-line))
         (format nil "~s" (text-box-paths inner-line))))

;; 嵌套块：quote 里再放一个 code 块，两层都带路径。
(let* ((code (eikonal.document:make-block
              :code (list (eikonal.document:make-text-run "line"))))
       (quote (eikonal.document:make-block :quote (list code)))
       (layout (eikonal.typesetting:typeset-document
                (eikonal.document:make-simple-document :nodes (list quote))
                (eikonal.typesetting:make-fixed-metrics) :width 200))
       (line (aref (eikonal.typesetting:layout-lines layout) 0))
       (quote-box (first (eikonal.typesetting:line-box-boxes line)))
       (code-line (first (eikonal.typesetting:vbox-children quote-box)))
       (code-box (first (eikonal.typesetting:line-box-boxes code-line))))
  (check "嵌套块：外层 quote 路径 #(0)"
         (equalp #(0) (eikonal.typesetting:block-box-path quote-box)))
  (check "嵌套块：内层 code 路径 #(0 0)"
         (equalp #(0 0) (eikonal.typesetting:block-box-path code-box))))

;;; ---------------------------------------------------------------------------
;;; 按路径查询版面（UD1 1.5 第二片）：单元格里的像素 ↔ 路径位置
;;; ---------------------------------------------------------------------------

(let* ((table (eikonal.document:make-block
               :table (list (make-row (make-cell "a") (make-cell "bb"))
                            (make-row (make-cell "ccc") (make-cell "d")))))
       (layout (eikonal.typesetting:typeset-document
                (eikonal.document:make-simple-document :nodes (list table))
                (eikonal.typesetting:make-fixed-metrics) :width 400)))
  (multiple-value-bind (x y ascent descent boundary-p)
      (eikonal.typesetting:layout-path-caret layout #(0 0 0 0) 0)
    (check "路径光标有像素位置"
           (and x y (plusp ascent) (>= descent 0))
           (format nil "~s ~s ~s ~s ~s" x y ascent descent boundary-p))
    (multiple-value-bind (path offset)
        (eikonal.typesetting:layout-path-at layout (+ x 2) (+ y (/ ascent 2)))
      (check "像素命中单元格文字：路径 #(0 0 0 0)"
             (equalp #(0 0 0 0) path)
             (format nil "path=~s offset=~s x=~s y=~s" path offset x y))
      (check "像素命中单元格文字：偏移 0" (eql 0 offset)))))

;; 第二个单元格（"bb"）的光标在它自己那一列。
(let* ((table (eikonal.document:make-block
               :table (list (make-row (make-cell "a") (make-cell "bb")))))
       (layout (eikonal.typesetting:typeset-document
                (eikonal.document:make-simple-document :nodes (list table))
                (eikonal.typesetting:make-fixed-metrics) :width 400)))
  (multiple-value-bind (first-x) (eikonal.typesetting:layout-path-caret
                                  layout #(0 0 0 0) 0)
    (multiple-value-bind (second-x) (eikonal.typesetting:layout-path-caret
                                     layout #(0 0 1 0) 1)
      (check "第二个单元格的光标在它自己那一列"
             (and first-x second-x (> second-x first-x))
             (format nil "first=~s second=~s" first-x second-x)))))

;; 块内边距：像素不在文字上也要给出块路径（偏移 0）。
(let* ((quote (eikonal.document:make-block
               :quote (list (eikonal.document:make-text-run "q"))))
       (layout (eikonal.typesetting:typeset-document
                (eikonal.document:make-simple-document :nodes (list quote))
                (eikonal.typesetting:make-fixed-metrics) :width 200)))
  (multiple-value-bind (x y ascent) (eikonal.typesetting:layout-path-caret
                                     layout #(0 0) 0)
    (declare (ignore x y ascent))
    (multiple-value-bind (path offset)
        (eikonal.typesetting:layout-path-at layout 1 1)
      (check "块内边距命中给块路径"
             (or (equalp #(0) path)
                 (equalp #(0 0) path))
             (format nil "path=~s offset=~s" path offset)))))

;; 紧凑块（聊天用）：不留缩进/段距，只留背景标记 —— 块节点上线时视觉基线不能位移。
(let* ((regular (block-box-of :code))
       (compact-block (eikonal.document:make-block
                       :code (list (eikonal.document:make-text-run "body"))
                       :attributes '(:compact t)))
       (layout (eikonal.typesetting:typeset-document
                (eikonal.document:make-simple-document :nodes (list compact-block))
                (eikonal.typesetting:make-fixed-metrics) :width 200))
       (line (aref (eikonal.typesetting:layout-lines layout) 0))
       (compact (first (eikonal.typesetting:line-box-boxes line))))
  (check "紧凑代码块没有缩进/段距"
         (and (zerop (eikonal.typesetting:block-box-indent compact))
              (zerop (eikonal.typesetting:block-box-spacing-before compact))
              (zerop (eikonal.typesetting:block-box-spacing-after compact)))
         (format nil "~s ~s ~s"
                 (eikonal.typesetting:block-box-indent compact)
                 (eikonal.typesetting:block-box-spacing-before compact)
                 (eikonal.typesetting:block-box-spacing-after compact)))
  (check "非紧凑代码块仍有缩进（对照）"
         (plusp (eikonal.typesetting:block-box-indent regular))))


;;; ---------------------------------------------------------------------------
;;; 窄版面里的表格与代码卡（2026-11-16）：压缩列宽、行内等高、缩进扣宽
;;; ---------------------------------------------------------------------------

(defun table-box-at (width)
  (let* ((table (eikonal.document:make-block
                 :table (list (make-row (make-cell "abcdefghij")
                                        (make-cell "klmnopqrst")
                                        (make-cell "uvwxyz0123")))))
         (layout (eikonal.typesetting:typeset-document
                  (eikonal.document:make-simple-document :nodes (list table))
                  (eikonal.typesetting:make-fixed-metrics) :width width)))
    (first (eikonal.typesetting:line-box-boxes
            (aref (eikonal.typesetting:layout-lines layout) 0)))))

(defparameter *min-table-column-width*
  (+ (* 2 eikonal.typesetting::+table-cell-padding+)
     (max 8.0
          (nth-value 0 (eikonal.typesetting:measure-run
                        (eikonal.typesetting:make-fixed-metrics) nil "0"))
          (nth-value 0 (eikonal.typesetting:measure-run
                        (eikonal.typesetting:make-fixed-metrics) nil "字"))))
  "一列盒的最小宽：两侧 padding + 一个宽字符（跟引擎里的算法同源）。")

(let* ((width 200)
       (box (table-box-at width))
       (rows (eikonal.typesetting:vbox-children box))
       (cells (eikonal.typesetting:vbox-children (first rows))))
  (check "宽表压缩后表格盒不超出可用宽"
         (<= (eikonal.typesetting:box-width box) (+ width 0.01))
         (format nil "table=~s width=~s"
                 (eikonal.typesetting:box-width box) width))
  (check "压缩后每列仍不低于「padding + 一个宽字符」，且各列等宽"
         (and (every (lambda (cell)
                       (>= (eikonal.typesetting:box-width cell)
                           (- *min-table-column-width* 0.01)))
                     cells)
              (every (lambda (cell)
                       (< (abs (- (eikonal.typesetting:box-width cell)
                                  (eikonal.typesetting:box-width (first cells))))
                          0.01))
                     cells))
         (format nil "~s" (mapcar #'eikonal.typesetting:box-width cells)))
  (check "压缩后单元格在列宽里折行（不是溢出到隔壁）"
         (every (lambda (cell)
                  (> (length (eikonal.typesetting:vbox-children cell)) 1))
                cells)
         (format nil "~s" (mapcar (lambda (cell)
                                    (length (eikonal.typesetting:vbox-children cell)))
                                  cells)))
  (check "同一行的单元格等高等底"
         (every (lambda (row)
                  (let ((row-cells (eikonal.typesetting:vbox-children row)))
                    (every (lambda (cell)
                             (= (eikonal.typesetting:box-height cell)
                                (eikonal.typesetting:box-height
                                 (first row-cells))))
                           row-cells)))
                rows)
         (format nil "~s" (mapcar #'eikonal.typesetting:box-height cells))))

(let* ((width 400)
       (box (table-box-at width)))
  (check "放得下时保留自然列宽（不缩）"
         (< (eikonal.typesetting:box-width box) width)
         (format nil "table=~s" (eikonal.typesetting:box-width box))))

(let* ((width 60)
       (box (table-box-at width))
       (rows (eikonal.typesetting:vbox-children box))
       (cells (eikonal.typesetting:vbox-children (first rows))))
  (check "列太多放不下：保留自然宽交给外层裁，不把列压到比字还窄"
         (and (> (eikonal.typesetting:box-width box) width)
              (every (lambda (cell)
                       (>= (eikonal.typesetting:box-width cell)
                           (- *min-table-column-width* 0.01)))
                     cells))
         (format nil "table=~s cells=~s"
                 (eikonal.typesetting:box-width box)
                 (mapcar #'eikonal.typesetting:box-width cells))))

(let* ((width 200)
       (code (eikonal.document:make-block
              :code (list (eikonal.document:make-text-run
                           "aaaa bbbb cccc dddd eeee ffff gggg hhhh iiii jjjj kkkk"))
              :attributes (list :language "lisp")))
       (layout (eikonal.typesetting:typeset-document
                (eikonal.document:make-simple-document :nodes (list code))
                (eikonal.typesetting:make-fixed-metrics) :width width))
       (box (first (eikonal.typesetting:line-box-boxes
                    (aref (eikonal.typesetting:layout-lines layout) 0))))
       (lines (eikonal.typesetting:vbox-children box))
       (right-edges (mapcar (lambda (line)
                              (+ (eikonal.typesetting:box-x line)
                                 (eikonal.typesetting::line-box-width line)))
                            lines)))
  (check "代码卡：行右缘 = 缩进 + 行宽，不冲出可用宽"
         (and (plusp (eikonal.typesetting:block-box-indent box))
              (every (lambda (edge) (<= edge (+ width 0.01))) right-edges))
         (format nil "indent=~s right-edges=~s"
                 (eikonal.typesetting:block-box-indent box) right-edges))
  (check "代码卡：长行确实折了（宽只让给缩进，没有整行冲出）"
         (> (length lines) 1)
         (format nil "lines=~d" (length lines))))

(unless (report-audit :label "typeset 块盒检查") (uiop:quit 1))
(format t "@@@ TYPESETTING-BLOCKS-OK~%")
(finish-output)
