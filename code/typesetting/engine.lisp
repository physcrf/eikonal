;;; 2026-11-02 LF1：本文件保留文件头、盒上下文、节点排版与文本盒生成；
;;; CJK/断行算法见 ENGINE-LINES.LISP，段落/document 排版见
;;; ENGINE-DOCUMENT.LISP。
;;;; 排版引擎：document -> 盒/行/流。纯函数，不依赖 CLIM。
(cl:in-package #:eikonal.typesetting)

;; %MAKE-TEXT-BOX is defined lower in this file; the block prefixer below uses it.
(declaim (ftype (function (t t t t t t &optional t) t) %make-text-box)
         (ftype (function (t t integer t t) t) %context-for))

(defstruct (typeset-context
             (:constructor make-typeset-context
                 (&key metrics width style-context annotations boundaries
                       (line-break :greedy) justify cjk-spacing
                       document numbering)))
  (metrics nil :read-only t)
  (width 0 :type real :read-only t)
  (style-context nil :read-only t)
  ;; :GREEDY（默认）或 :OPTIMAL（Knuth-Plass 风格最少余量平方和）。
  (line-break :greedy :read-only t)
  ;; 两端对齐：把除段末行外的行用空白拉开到 WIDTH。
  (justify nil :read-only t)
  ;; CJK 与拉丁字母/数字之间加一点间距。
  (cjk-spacing nil :read-only t)
  ;; NODE-INDEX -> 覆盖该节点的 (annotation start-index start-offset
  ;; end-index end-offset) 列表；引擎自己从 document 注解建。
  (annotations nil :read-only t)
  ;; NODE-INDEX -> 节点内注解端点偏移，样式按段解析。
  (boundaries nil :read-only t)
  ;; XR1 X2：引用/文献渲染需要的文档图与派生编号。TEXT 排版可以没有。
  (document nil :read-only t)
  (numbering nil :read-only t))

(defgeneric typeset-node (node context)
  (:documentation "扩展点：自定义节点返回一个盒。公式/图片由包在 T5/T9 接入。"))

(defgeneric typeset-block-caption (node context)
  (:documentation
   "Optional caption line for a block (XR1 X3): a string the core renders above
the block and counts in its height.  Default NIL; eikon answers for :table/:code
blocks with a :caption attribute.")
  (:method (node context)
    (declare (ignore node context))
    nil))

(defgeneric typeset-block-prefix (node context)
  (:documentation
   "Generated first-line prefix for a block (section numbers, figure caption label),
or NIL.  The core inserts it as a non-document box and reserves its width before
wrapping.")
  (:method (node context)
    (declare (ignore node context))
    nil))

(defgeneric typeset-block-paragraph-style (node paragraph context)
  (:documentation
   "Optional paragraph style for one paragraph inside a block: an alignment and
after-gap plist, or NIL.  Block children do not go through the document-level
paragraph-style callback, so extensions that need centered display objects or
extra spacing inside a block answer here.")
  (:method (node paragraph context)
    (declare (ignore node paragraph context))
    nil))

(defun %shift-line-boxes-x (line dx)
  "Only shift LINE's content boxes horizontally.

A nested line is painted inside its parent block's vbox, which adds the line's own
X once; a block paragraph therefore has to shift its boxes, not the line, for
alignment.  Equation-number boxes stay at the right margin."
  (when (and dx (plusp dx))
    (dolist (box (line-box-boxes line))
      (unless (eq (box-source box) :equation-number)
        (incf (box-x box) dx))))
  line)

(defgeneric typeset-display-object-p (object)
  (:documentation
   "对象是否要求独占一行并居中（display 公式等）。

   TYPESET-DOCUMENT 在切段时问它：真值对象单独成段，不跟前后文字挤在一行。
   默认 NIL；只有真正需要 display 语义的对象（公式的 :DISPLAY 样式）才覆盖。")
  (:method (object)
    (declare (ignore object))
    nil))

(defgeneric typeset-document-prepare (document)
  (:documentation
   "Optional pre-layout hook: refresh derived document content before the cache
key is computed (e.g. generated bibliography/list blocks).  Default does nothing.")
  (:method (document)
    (declare (ignore document))
    nil))

(defgeneric typeset-numbered-equation-p (object)
  (:documentation
   "对象是否作为 display 公式参与公式编号（XR1 X1）。

   与 TYPESET-DISPLAY-OBJECT-P 分开：图/表也独占一行，但不消耗公式号。
   默认 NIL；eikonal.math:formula 覆盖为真。")
  (:method (object)
    (declare (ignore object))
    nil))

(defmethod typeset-node ((node doc:inline-object) context)
  (declare (ignore node context))
  (error "typeset-node 没有为这个行内对象提供盒。"))

(defparameter +code-cell-header-height+ 32.0)
(defparameter +code-cell-padding+ 12.0)
(defparameter +code-cell-control-height+ 22.0)
(defparameter +code-cell-run-width+ 52.0)
(defparameter +code-cell-run-right-margin+ 12.0)
(defparameter +code-output-label-height+ 20.0)

(defun code-cell-run-button-rect (x y width)
  "Run-button rectangle for a code cell at (X, Y) with WIDTH.

The frame painter and the GUI click hit-test both use this one geometry.
"
  (let* ((margin +code-cell-run-right-margin+)
         (height +code-cell-control-height+)
         (y1 (+ y (/ (- +code-cell-header-height+ height) 2)))
         (x2 (- (+ x width) margin))
         (x1 (- x2 +code-cell-run-width+)))
    (values x1 y1 x2 (+ y1 height))))

(defun %block-style (kind &key compact)
  "块的基本排版参数：quote/code/list；未知的块不额外留白。

COMPACT 为真时不留缩进/段距（只保留背景标记）：聊天用它把代码块排成和旧的摊平
投影一样的位置（块节点上线后视觉基线不能整体位移，见 UD1 3.3）。
"
  (if compact
      (values 0.0 0.0 0.0 (and (eq kind :code) :code))
      (case kind
        (:quote (values 12.0 4.0 4.0 nil))
        ;; Code cards draw an 18px language header over the top of the block; leave
        ;; that height before the first text line (2026-11-16 review §2.7).
        (:code (values 8.0 22.0 4.0 :code))
        ;; 可执行代码格外壳：顶部抬头由 CODE-CELL 帧画；源块在格内不再另画卡。
        (:code-cell (values 0.0 +code-cell-header-height+ 8.0 nil))
        ;; 输出块上方留标签/分隔条高度；流标题由 CODE-OUTPUT 帧画。
        (:code-output (values 0.0 +code-output-label-height+ 2.0 nil))
        (:list (values 12.0 2.0 2.0 nil))
        (:list-item (values 12.0 2.0 2.0 nil))
        (:rule (values 0.0 8.0 8.0 nil))
        ;; DE1.3 的连续视图注文区：派生块，不落盘；给每条注文一点上下间距。
        (:footnote-entry (values 0.0 4.0 4.0 nil))
        (t (values 0.0 0.0 0.0 nil)))))

(defun %split-table-row (text)
  "表格行优先按 | 切，其次按 Tab；去掉首尾空白。"
  (let ((delimiter (if (find #\| text) #\| #\Tab)))
    (mapcar (lambda (cell) (string-trim '(#\Space #\Tab #\Newline) cell))
            (loop with start = 0
                  for pos = (position delimiter text :start start)
                  collect (subseq text start pos)
                  while pos
                  do (setf start (1+ pos))))))

(defun %table-column-widths (paragraphs metrics)
  "内容宽策略：每列取所有行里最宽单元格；只量文本，不建单元格盒。

PARAGRAPHS 是 %PARAGRAPHS 的返回值（V4 起是 vector，每段是节点 list）；
扁平 `:table` 块（子节点直接是文本 + LINE-BREAK，没有 :TABLE-ROW）也走这里，
所以外层必须按序列遍历：`dolist` 在 vector 上会 `type-error`（RF1.0.1）。"
  (let ((widths (make-array 0 :adjustable t :fill-pointer 0)))
    (loop for paragraph across (coerce paragraphs 'vector)
          do (let ((text (with-output-to-string (out)
                    (dolist (node paragraph)
                      (when (eq (doc:node-kind node) :text)
                        (write-string (doc:node-text node) out))))))
        (when (plusp (length text))
          (loop for cell in (%split-table-row text)
                for index from 0
                for cell-width = (nth-value 0 (measure-run metrics nil cell))
                do (if (< index (length widths))
                       (setf (aref widths index)
                             (max (aref widths index) cell-width))
                       (vector-push-extend cell-width widths))))))
    (coerce widths 'vector)))

(defvar *typeset-path* #()
  "排版时当前块在 document 里的路径；嵌套块按层追加（UD1 3.1）。")

(defvar *typeset-parent-block* nil
  "排版嵌套块时，当前块的直接父块；没有父块（顶层块）时是 NIL。
题注块靠它找到所属 figure block，再解析生成的图号前缀。")

(defvar *typeset-section-numbers-p* nil
  "When true, heading blocks get generated section numbers (\"1 \", \"1.1 \").")

(defvar *typeset-heading-level* nil
  "Heading level of the block currently being typeset, or NIL.

Lets old heading blocks (whose text runs predate :heading-level) still use the
heading text style.")
(defvar *section-numbers* (make-hash-table :test #'eq)
  "heading block -> rendered section number: 1, 1.1, and so on.

Bound by %TYPESET-DOCUMENT for one layout pass; numbering is presentation, not
stored in the document, so inserting/removing a heading renumbers the rest
automatically.")

(defvar *equation-numbers* (make-hash-table :test #'eq)
  "display 公式节点 -> 这一版面的编号串，\"(1)\"、\"(2)\"……

由 %TYPESET-DOCUMENT 在 :EQUATION-NUMBERS 为真时按文档顺序建表（见
%EQUATION-NUMBER-TABLE）；和节号一样是排版产物，不写进 document，插入/删除一条
公式会自动重排后面的号。聊天的摊平投影不打开这个开关，编号只属于页面。")

(defparameter +equation-number-gap+ 8.0
  "公式编号与正文右边缘之间的最小空隙（像素）。

放在右边距上、与公式同一基线；公式很宽时不缩公式，只让号往左让一让。")

(defun child-path (parent index)
  "PARENT 路径后追加一层子节点下标。"
  (concatenate 'vector parent (vector index)))

(defparameter +table-cell-padding-x+ 10.0
  "表格单元格左右内边距（像素）。现代卡片表格留白大一点，文字不顶框。")
(defparameter +table-cell-padding-y+ 8.0
  "表格单元格上下内边距（像素）。")

(defun %table-rows (node)
  (remove-if-not (lambda (child)
                   (and (eq (doc:node-kind child) :block)
                        (eq (doc:node-block-kind child) :table-row)))
                 (doc:node-children node)))

(defun %row-cells (row)
  (remove-if-not (lambda (child)
                   (and (eq (doc:node-kind child) :block)
                        (eq (doc:node-block-kind child) :table-cell)))
                 (doc:node-children row)))

(defvar *table-row-index* 0
  "排版表格单元格时的逻辑行下标（表头/列宽用，不直接当路径下标）。")
(defvar *table-row-child-index* 0
  "排版表格单元格时该行在表块 :CHILDREN 里的真实下标（路径用）。")
(defvar *table-column-index* 0
  "排版表格单元格时的列下标（动态绑定，只给路径用）。")
(defvar *table-header-rows* 1
  "当前表格的语义表头行数（由表格块的 :HEADER-ROWS 派生）。")
(defvar *typeset-table-header-p* nil
  "排版表格语义表头行的单元格时为真。

样式层据此给文字加 `:table-header`（粗体/底色），绘制层使用同一行盒标记。表头行数
来自表格块的 :HEADER-ROWS；旧页面缺省为 1。")

(defun %cell-natural-width (cell context)
  "单元格内容的自然宽（单行），行内对象也计入。

以前只按 NODE-PLAIN-TEXT 量文字，公式等 inline-object 的纯文本投影是空串，
所以含公式的单元格会被量成很窄，公式跨过列线压到隔壁列。这里用与正式排版
相同的 %BOXES-FOR-NODES 路径（经 TYPESET-PARAGRAPH）按单行排出再取行宽，
公式、交叉引用等对象的几何就与画出来的完全一致。"
  (let* ((metrics (typeset-context-metrics context))
         (*typeset-table-header-p* (< *table-row-index* *table-header-rows*))
         (base-path (child-path (child-path *typeset-path*
                                            *table-row-child-index*)
                                *table-column-index*))
         (lines (typeset-paragraph
                 (doc:node-children cell)
                 metrics
                 most-positive-fixnum
                 :base-path base-path
                 :style-context (typeset-context-style-context context)
                 :boundaries (typeset-context-boundaries context)
                 :line-break (typeset-context-line-break context)
                 :document (typeset-context-document context)
                 :numbering (typeset-context-numbering context)
                 :position-document nil)))
    (reduce #'max lines :key #'line-box-width :initial-value 0.0)))

(defun %table-columns (rows context &optional row-child-indices)
  "每列的内容宽：所有行里该列最宽单元格的自然宽（含公式等行内对象）。

ROW-CHILD-INDICES 是每行在表块孩子里的真实下标；不给时按行序。"
  (let ((widths (make-array 0 :adjustable t :fill-pointer 0)))
    (loop for row in rows
          for row-index from 0
          for row-child-index = (if row-child-indices
                                    (aref row-child-indices row-index)
                                    row-index)
          do (loop for cell in (%row-cells row)
                   for column from 0
                   for width = (let ((*table-row-index* row-index)
                                     (*table-row-child-index*
                                       row-child-index)
                                     (*table-column-index* column))
                                 (%cell-natural-width cell context))
                   do (if (< column (length widths))
                          (setf (aref widths column)
                                (max (aref widths column) width))
                          (vector-push-extend width widths))))
    (coerce widths 'vector)))

(defun %cell-line-boxes (cell context width &optional table-align)
  "单元格里的一行一盒；在 WIDTH 内按对齐方式摆放。

对齐的**表级真源**是表格块的 `:aligns`（TABLE-ALIGN 是当前列的值）；单元格
自己的 `:align` 仍是显式覆盖（旧文档/手工构造的块可能只有它）。"
  (let* ((align (or (getf (doc:node-attributes cell) :align)
                    table-align
                    :left))
         (*typeset-table-header-p* (< *table-row-index* *table-header-rows*))
         (inner (max 1.0 (- width (* 2 +table-cell-padding-x+))))
         (base-path (child-path (child-path *typeset-path*
                                            *table-row-child-index*)
                                *table-column-index*))
         (lines (or (typeset-paragraph
                     (doc:node-children cell)
                     (typeset-context-metrics context)
                     inner
                     :base-path base-path
                     :style-context (typeset-context-style-context context)
                     :boundaries (typeset-context-boundaries context)
                     :line-break (typeset-context-line-break context)
                     :document (typeset-context-document context)
                     :numbering (typeset-context-numbering context)
                     :position-document nil)
                    ;; 空单元格也必须有一行：否则它唯一的缝隙（容器尾隙）没有
                    ;; content-line，LAYOUT-STOP-GEOMETRY 返回 NIL —— 光标进空表格
                    ;; 单元格时没有几何。尾隙的路径是 cell path + [0]，和
                    ;; DOCUMENT-GAP-NEXT 对空块的回答一致。
                    (list (make-empty-line-box
                           (typeset-context-metrics context)
                           (aref base-path 0)
                           (child-path base-path 0)))))
         (y +table-cell-padding-y+))
    (dolist (line lines)
      (let* ((natural (line-box-width line))
             (slack (max 0.0 (- inner natural)))
             (dx (case align
                   (:right (+ +table-cell-padding-x+ slack))
                   (:center (+ +table-cell-padding-x+ (/ slack 2)))
                   (t +table-cell-padding-x+))))
        (setf (line-box-y line) y)
        ;; 单元格是块盒，绘制时父块已经加了一次 LINE 自己的 X，再逐盒加 X。
        ;; 这里只能移内容盒；以前 LINE 和内容盒都加 DX，内边距/居中/右对齐全部
        ;; 变成两倍：文字贴着右框线、表头越界（2026-12-17 用户截图）。
        (%shift-line-boxes-x line dx)
        (incf y (+ (line-box-height line) 2.0))))
    lines))

(defun %table-fit-column-widths (natural-widths available min-width)
  "把自然列宽缩到 AVAILABLE 以内，每列不低于 MIN-WIDTH；放不下就返回 NIL。

三条规矩（2026-11-16 审查 §3.4 的后续）：
  * 放得下就原样；
  * 放不下按比例缩，但每列都夹在 MIN-WIDTH 以上；
  * 夹完还是超宽（列太多 / 窗太窄）就返回 NIL，让调用方保留最小宽、由外层裁 ——
    以前是硬 `DECF` 最后一列，能把它压到比一个宽字符还窄，那一列的正文就跨到隔壁。"
  (let* ((widths (coerce natural-widths 'vector))
         (total (reduce #'+ widths :initial-value 0.0)))
    (cond
      ((or (not (realp available)) (not (plusp available)) (<= total available))
       widths)
      (t (let* ((scale (/ available total))
                (scaled (map '(vector real)
                             (lambda (width) (max min-width (* width scale)))
                             widths))
                (scaled-total (reduce #'+ scaled :initial-value 0.0)))
           (when (<= scaled-total available)
             (return-from %table-fit-column-widths scaled))
           ;; 夹过最小宽之后还超：把**还有余量**的列按余量比例再收一点。
           (let* ((excess (- scaled-total available))
                  (slack (map '(vector real)
                              (lambda (width) (- width min-width))
                              scaled))
                  (slack-total (reduce #'+ slack :initial-value 0.0)))
             (when (and (plusp slack-total) (<= excess slack-total))
               (return-from %table-fit-column-widths
                 (map '(vector real)
                      (lambda (width room)
                        (- width (* excess (/ room slack-total))))
                      scaled slack)))
             nil))))))

(defun %inline-caption-text-boxes (value metrics context)
  (labels ((boxes-for-string (text)
             (let* ((node (doc:make-text-run text))
                    (plist (%context-for context node -1 0 (length text))))
               (%text-boxes-range node metrics (getf plist :text-style)
                                  -1 0 (length text) plist)))
           (boxes-for-node (node)
             (case (doc:node-kind node)
               (:text
                (let* ((text (doc:node-text node))
                       (plist (%context-for context node -1 0 (length text))))
                  (%text-boxes-range node metrics (getf plist :text-style)
                                     -1 0 (length text) plist)))
               (:line-break nil)
               (t (let ((text (doc:node-plain-text node)))
                    (when (plusp (length text))
                      (boxes-for-string text))))))
           (walk (item)
             (cond
               ((stringp item) (boxes-for-string item))
               ((typep item 'doc:node) (boxes-for-node item))
               ((listp item) (loop for sub in item append (walk sub)))
               (t nil))))
    (walk value)))

(defun %block-caption-lines (node context)
  "The legacy string-caption lines for NODE, or NIL.  Shared by normal blocks and tables.

题注现在是可编辑的 `:CAPTION` 子块；这一个是旧的 `:caption` 字符串属性的兼容
渲染路径，只在块没有 `:CAPTION` 子块时使用。长题注按可用宽折行；以前整段题注
放进一个 text-box：长题注排成一行、宽达几千像素，既不折行也被版面右侧裁掉，还把
整个 table block 撑到页面外（用户 2026-12-17 的报告）。每个盒的 NODE-INDEX
仍是 -1，表示它不落在任何文档位置上。"
  (let ((caption (and (null (eikonal.document::block-caption-node node))
                      (typeset-block-caption node context))))
    (when caption
      (let* ((metrics (typeset-context-metrics context))
             (boxes
               (if (stringp caption)
                   (let ((text (doc:make-text-run caption)))
                     (%text-boxes-range text metrics nil -1 0
                                        (length caption) nil))
                   (%inline-caption-text-boxes caption metrics context)))
             (lines (%wrap-boxes boxes
                                 (max 1.0 (typeset-context-width context))
                                 metrics))
             (y 0.0))
        (dolist (line lines)
          (setf (line-box-path line) *typeset-path*
                (line-box-y line) y)
          (incf y (line-box-height line)))
        lines))))

(defun %typeset-table-block (node context)
  "树里的 `:TABLE` 块：行 → 单元格盒，列宽按内容量、按 :ALIGN 对齐。

每个盒带 `PATH`（`#(表 行 单元格 …)`），命中/光标可以按路径回到 document。"
  (let* ((rows (%table-rows node))
         (children (coerce (doc:node-children node) 'list))
         (row-child-indices
           (coerce (loop for row in rows
                         collect (or (position row children :test #'eq) 0))
                   'vector))
         (caption-node (eikonal.document::block-caption-node node))
         (caption-index (and caption-node
                             (position caption-node children :test #'eq)))
         (table-aligns (getf (doc:node-attributes node) :aligns))
         (header-rows (eikonal.document::table-header-rows node))
         (*table-header-rows* header-rows)
         (columns (%table-columns rows context row-child-indices))
         (column-count (length columns))
         ;; 列**盒**宽 = 内容宽 + 两侧内边距；`COLUMNS` 仍报内容宽（调用方按内容量）。
         (natural-widths (map '(vector real)
                              (lambda (width)
                                (+ width (* 2 +table-cell-padding-x+)))
                              columns))
         (available (typeset-context-width context))
         ;; 压缩列宽也不能压到连一个宽字符都放不下：单个字符比行宽还宽时断行器
         ;; 无法再拆（会原地递归）。最小列盒 = 两侧 padding + 一个宽字符。
         (metrics (typeset-context-metrics context))
         (min-column-width
           (+ (* 2 +table-cell-padding-x+)
              (max 8.0
                   (or (nth-value 0 (measure-run metrics nil "0")) 8.0)
                   (or (nth-value 0 (measure-run metrics nil "字")) 8.0))))
         ;; 宽表不能直接让 total-width 冲出可用宽，否则 TABLE 块比窗格宽，右侧列
         ;; 被 PAINT 裁掉且没有横向滚动（2026-11-16 GUI 审查 §3.4）。超宽时按比例
         ;; 缩列，单元格在更窄的列宽里折行；NATURAL 宽仍留在 :COLUMNS 里给调用方。
         (column-box-widths
           (or (%table-fit-column-widths natural-widths available min-column-width)
               ;; 缩到最小宽仍放不下（列特别多 / 窗特别窄）：保留最小宽，外层裁。
               (map '(vector real)
                    (lambda (width) (max min-column-width width))
                    natural-widths)))
         (column-offsets (make-array column-count))
         (x 0.0)
         (row-boxes '())
         (y 0.0)
         (total-width 0.0))
    (loop for column below column-count
          do (setf (aref column-offsets column) x)
             (incf x (aref column-box-widths column))
             (setf total-width x))
    (loop for row in rows
          for row-index from 0
          for row-child-index = (aref row-child-indices row-index)
          do (let* ((cells (%row-cells row))
                    (cell-boxes '())
                    (cell-height 0.0))
               (loop for cell in cells
                     for column from 0
                     for width = (if (< column column-count)
                                     (aref column-box-widths column)
                                     0.0)
                     for lines = (let ((*table-row-index* row-index)
                                       (*table-row-child-index* row-child-index)
                                       (*table-column-index* column))
                                   (%cell-line-boxes
                                    cell context width
                                    (and table-aligns
                                         (nth column table-aligns))))
                     for height = (if lines
                                      ;; 上内边距 + 各行（行间 2px）+ 下内边距：**末尾
                                      ;; 没有那一份行间**，所以减回 2。以前直接
                                      ;; sum(h+2)+padding，底部只剩 2px，整行看着偏上。
                                      (+ +table-cell-padding-y+
                                         (reduce #'+ lines
                                                 :key (lambda (line)
                                                        (+ (line-box-height line) 2.0)))
                                         -2.0
                                         +table-cell-padding-y+)
                                      (* 2 +table-cell-padding-y+))
                     do (let ((cell-box (make-block-box
                                         :children lines
                                         :width width
                                         :height height
                                         :depth 0.0
                                         :x (if (< column column-count)
                                                (aref column-offsets column)
                                                0.0)
                                         :y 0.0
                                         :block-kind :table-cell
                                         :path (child-path (child-path *typeset-path*
                                                                       row-child-index)
                                                           column))))
                          (push cell-box cell-boxes)
                          (setf cell-height (max cell-height height))))
               ;; 同一行里的单元格高度对齐：短的那几格也撑到行高，否则它们的框和命中区
               ;; 都只到自己的文字下面，右边/下面的格子看着「缺一块」。
               (loop for cell-box in cell-boxes
                     do (setf (box-height cell-box) cell-height))
               (let ((row-box (make-block-box
                               :children (nreverse cell-boxes)
                               :width total-width
                               :height cell-height
                               :depth 0.0
                               :x 0.0
                               :y y
                               :block-kind :table-row
                               :table-header-p (< row-index header-rows)
                               :path (child-path *typeset-path* row-child-index))))
                 (push row-box row-boxes)
                 (incf y cell-height))))
    (let* ((rows (nreverse row-boxes))
           (caption-box
             (when caption-node
               (let ((*typeset-path* (child-path *typeset-path* caption-index))
                     (*typeset-parent-block* node))
                 (%block-child-paragraph caption-node context caption-index))))
           (caption-lines
             (if caption-box
                 (list caption-box)
                 (unless caption-node
                   (%block-caption-lines node context))))
           (caption-height
             (reduce #'+ caption-lines :key #'line-box-height
                        :initial-value 0.0))
           (caption-width
             (reduce #'max caption-lines :key #'line-box-width
                        :initial-value 0.0))
           (block-width (max total-width caption-width))
           ;; 题注/可用宽比表格网格宽时，网格在块内水平居中（题注仍从左侧起排）。
           ;; 网格本身的居中偏移记在行盒的 X 上；绘制/命中/光标都按盒子的 X 链走。
           (margin (max 0.0 (/ (- block-width total-width) 2.0))))
      (when (plusp margin)
        (dolist (row rows)
          (incf (box-x row) margin)))
      (when caption-lines
        (dolist (row rows)
          (incf (block-box-y row) caption-height)))
      (make-block-box :children (append caption-lines rows)
                      :width block-width
                      :height (+ y caption-height)
                      :depth 0.0
                      :block-kind :table
                      :columns columns
                      :path *typeset-path*))))

(defun %block-child-paragraph (child context base)
  "把一个**嵌套块**排成一行盒：调 TYPESET-NODE 递归，包装成 line-box。"
  (let ((box (typeset-node child context)))
    (make-line-box
     :boxes (list box)
     :node-first base
     :node-last base
     :width (box-width box)
     :height (+ (box-height box) (box-depth box))
     :ascent (box-height box)
     :descent (box-depth box))))

(defun %list-marker-text (attributes)
  "Prefix text for a :LIST-ITEM block: task box, ordered marker, or bullet.

无序列表的源码 marker（`-` / `*` / `+`）归一成 `•`，任务项画 `☑/☐`，与聊天侧
`MARKDOWN-RUN-NODES` 的输出一致。以前 tree 文档直接把源码 `-` / `[x]` 画出来，
同一个 `.md` 在编辑区和聊天里长得不一样（2026-11-16 GUI 审查 §2.2）。
"
  (cond
    ((member :checked attributes)
     (if (getf attributes :checked) "☑ " "☐ "))
    (t
     (let ((marker (getf attributes :marker)))
       (cond
         ((null marker) "• ")
         ((member marker '("-" "*" "+") :test #'string=) "• ")
         ((plusp (length marker)) (concatenate 'string marker " "))
         (t "• "))))))

(defun %prefix-block-line (line marker metrics node-index path
                                      &key style context)
  "Prepend MARKER to LINE; shift the existing boxes right by the marker width.

MARKER 是**生成**的行首前缀（节号、列表圆点）：它留在行里参与绘制、占宽，但不是
文档文字。盒子上打 `SOURCE :LINE-PREFIX`，`PATH` 给 `#()`、`NODE-INDEX` 给 -1，
于是任何文档位置都解析不到它（见 `TEXT-BOX-LINE-PREFIX-P`）；前缀自己的光标位在
surface 的 `DOCUMENT-SURFACE-CARET-PREFIX` 里，用 `LAYOUT-PATH-LINE-PREFIX` 查。
"
  (declare (ignore node-index path context))
  (let* ((box (%make-decoration-text-box metrics style marker :line-prefix))
         (width (box-width box)))
    (dolist (existing (line-box-boxes line))
      (incf (box-x existing) width))
    (setf (box-x box) 0.0
          (line-box-boxes line) (cons box (line-box-boxes line))
          (line-box-width line) (+ (line-box-width line) width))
    width))

(defun %generated-prefix-text (prefix)
  "Flatten a generated prefix VALUE (string, node or list of them) for width."
  (cond
    ((stringp prefix) prefix)
    ((typep prefix 'doc:node) (doc:node-plain-text prefix))
    ((listp prefix)
     (with-output-to-string (out)
       (dolist (piece prefix)
         (write-string (%generated-prefix-text piece) out))))
    (t (princ-to-string prefix))))

(defun %prefix-block-line-label (line label metrics node-index path
                                       &key text-style context)
  "Prepend a heading label VALUE to LINE.

VALUE may be a string or inline document nodes (a text-run, or a proper list
of text-runs/strings).  Strings keep the old single decoration box; node labels
are converted to one decoration box per piece so their :BOLD/:ITALIC/:SCRIPT
etc. attributes can reach the style context.  Prefix boxes remain generated
decoration boxes with no document position."
  (if (stringp label)
      (%prefix-block-line line label metrics node-index path
                          :style text-style :context context)
      (let* ((pieces (cond ((typep label 'doc:node) (list label))
                           ((listp label) label)
                           (t (list label))))
             (boxes '())
             (width 0.0))
        (dolist (piece pieces)
          (let* ((text (cond ((stringp piece) piece)
                             ((typep piece 'doc:text-run) (doc:node-text piece))
                             (t (doc:node-plain-text piece))))
                 (style (cond ((stringp piece) text-style)
                              ((typep piece 'doc:text-run)
                               (let* ((text (doc:node-text piece))
                                      (plist (%context-for context piece -1 0
                                                           (length text))))
                                 (or (getf plist :text-style) text-style)))
                              (t text-style))))
            (when (and text (plusp (length text)))
              (let ((box (%make-decoration-text-box metrics style text
                                                    :line-prefix)))
                (push box boxes)
                (incf width (box-width box))))))
        (setf boxes (nreverse boxes))
        (dolist (existing (line-box-boxes line))
          (incf (box-x existing) width))
        (let ((x 0.0))
          (dolist (box boxes)
            (setf (box-x box) x)
            (incf x (box-width box))))
        (setf (line-box-boxes line) (append boxes (line-box-boxes line))
              (line-box-width line) (+ (line-box-width line) width))
        width)))

(defmethod typeset-node ((node doc:block) context)
  "默认块：把子节点按段落排成 block-box；quote/code/list 带缩进与间距。

`:TABLE` 且子节点是 `:TABLE-ROW` 块时走单元格排版；嵌套块按 `*TYPESET-PATH*`
逐层追加路径。"
  (when (eq (doc:node-block-kind node) :table)
    (let ((rows (%table-rows node)))
      (when rows (return-from typeset-node (%typeset-table-block node context)))))
  (let* ((children (doc:node-children node))
         (kind (doc:node-block-kind node))
         (attributes (doc:node-attributes node))
         ;; A :CODE block inside a :CODE-CELL is the cell's source body; the cell
         ;; frame owns the card/header, so this nested block keeps only its text.
         (cell-source-p
           (and (eq kind :code)
                *typeset-parent-block*
                (eq (doc:node-block-kind *typeset-parent-block*) :code-cell)))
         (source-node
           (and (eq kind :code-cell)
                (find-if (lambda (child)
                           (and (eq (doc:node-kind child) :block)
                                (eq (doc:node-block-kind child) :code)))
                         children)))
         (block-language
           (if (eq kind :code-cell)
               (and source-node
                    (getf (doc:node-attributes source-node) :language))
               (getf attributes :language)))
         (paragraphs (%paragraphs children))
         ;; 生成的块前缀（如 figure 题注的 FIG. 1.）在断行前先量宽，第一段让出它；
         ;; 否则前缀后插，长题注会在右边溢出。
         (prefix (typeset-block-prefix node context))
         (prefix-width (if prefix
                           (or (nth-value 0 (measure-run
                                             (typeset-context-metrics context)
                                             nil (%generated-prefix-text prefix)))
                               0.0)
                           0.0))
         ;; 列表项的圆点/任务框也占**行内宽度**：它插在内层文字前面。内层可用宽要先
         ;; 让出它，否则文字按「可用宽 - indent」排满、圆点再挤在前面一行里，右沿就冲
         ;; 出可用宽（实测 1090 的版面上列表项右沿到 1102 —— 4~19px，用户 2026-12-08
         ;; 报「一个长行换行的时候，字符显示可能超出边界」）。宽度与 %PREFIX-BLOCK-LINE
         ;; 用同一把尺，两处才对得上。
         (marker (and (eq kind :list-item)
                      (or (and (typeset-context-document context)
                               (typeset-document-list-marker
                                (typeset-context-document context)
                                node context))
                          (%list-marker-text attributes))))
         (marker-width (if marker
                           (or (nth-value 0 (measure-run
                                             (typeset-context-metrics context)
                                             nil (%generated-prefix-text marker)))
                               0.0)
                           0.0))
         ;; 卡片的内边距也是行内让出的宽度：行先右移 PADDING、块宽再加回两侧 PADDING，
         ;; 所以内层可用宽必须扣掉两侧 —— 不扣的话文字能排到「可用宽 + PADDING」，
         ;; 卡的右沿再溢出 2×PADDING。
         (card-padding (cond
                         ((eq kind :code-cell) +code-cell-padding+)
                         ((eq kind :card) (or (getf attributes :padding) 0))
                         (t 0)))
         (*typeset-heading-level*
           (and (eq (doc:node-block-kind node) :heading)
                (let ((raw (getf (doc:node-attributes node) :level)))
                  (if (and (integerp raw) (<= 1 raw 6)) raw 1))))
         (child-indices (make-hash-table :test #'eq))
         (lines '())
         (y 0.0)
         (width 0.0))
    (loop for child in children
          for index from 0
          do (setf (gethash child child-indices) index))
    (multiple-value-bind (indent before after background)
        (%block-style kind
                      :compact (getf attributes :compact))
      (when cell-source-p
        (setf indent 0.0 before 0.0 after 0.0 background nil))
      ;; 列表项的 :INDENT 是源码里的缩进**列数**（嵌套），不是像素；先按一个空格的
      ;; 宽度换算，再叠在块的基础横向缩进上。以前直接当像素用，`  - nested` 只多 2px，
      ;; 嵌套层级在版面上看不出来（2026-11-16 GUI 审查 §2.1）。
      ;; 任何块（不止 :LIST-ITEM）都会消费 :INDENT（列的缩进），以前段落/引用上的
      ;; :INDENT 被静默忽略，列表项后的续段没法对齐到项的文字列。
      (when (or (eq kind :list-item) (getf attributes :indent))
        (let* ((columns (or (getf attributes :indent) 0))
               (space (or (nth-value
                           0 (measure-run (typeset-context-metrics context) nil " "))
                          0)))
          (incf indent (* columns (max 1.0 space)))))
      ;; INDENT 是**横向**缩进：只移动行的 x（见下面的 %SHIFT-LINE-X），不能同时加进
      ;; y。以前上下各加一次，列表项每项多出 24px（42.8px 一行），引用也被拉成两倍
      ;; 行距（2026-11-16 GUI 审查 §2.1/§2.3）。
      (incf y before)
      (loop for paragraph across paragraphs
            for paragraph-index from 0
            do (let* ((empty (typep paragraph 'empty-paragraph))
                      (base (if empty
                                (empty-paragraph-index paragraph)
                                (gethash (first paragraph) child-indices 0)))
                      (paragraph-style
                        (typeset-block-paragraph-style node paragraph context))
                      ;; 文档标题（:TITLE 标题块）整行居中：文字在可用宽里居中，
                      ;; 位移每次排版按当前行宽重算，删字后位置跟着变（用户 2026-12-24）。
                      (paragraph-align
                        (or (getf paragraph-style :align)
                            (and (eq kind :heading)
                                 (getf attributes :title)
                                 :center)))
                      (paragraph-after (or (getf paragraph-style :after) 0.0))
                      ;; **可用宽要扣掉块的横向缩进**：代码卡左边留 8px、引用条 12px，
                      ;; 行随后整体右移 INDENT。不扣的话行宽仍是整幅宽，右边缘就冲出
                      ;; 可用宽（实测宽 300 的版面上代码块到 304，右边被窗格裁掉）。
                      ;; 列表项的圆点（MARKER-WIDTH）同理先让出来：它是插在文字前面的盒。
                      ;; 生成的块前缀只在第一段占宽。
                      (paragraph-width
                        (max 1.0 (- (typeset-context-width context)
                                    indent marker-width
                                    (* 2 card-padding)
                                    (if (zerop paragraph-index) prefix-width 0.0))))
                      (paragraph-lines
                        (cond
                          (empty
                           (list (make-empty-line-box
                                  (typeset-context-metrics context)
                                  (empty-paragraph-index paragraph)
                                  (child-path *typeset-path* base))))
                          ((and (= (length paragraph) 1)
                                (eq (doc:node-kind (first paragraph)) :block))
                           (let ((*typeset-path* (child-path *typeset-path* base))
                                 (*typeset-parent-block* node))
                             (list (%block-child-paragraph (first paragraph) context base))))
                          (t
                           (typeset-paragraph
                            paragraph
                            (typeset-context-metrics context)
                            paragraph-width
                            :style-context (typeset-context-style-context context)
                            :boundaries (typeset-context-boundaries context)
                            :line-break (typeset-context-line-break context)
                            :justify (typeset-context-justify context)
                            :base-index base
                            :base-path *typeset-path*
                            :document (typeset-context-document context)
                            :numbering (typeset-context-numbering context)
                            :position-document nil))))
                      (count (length paragraph-lines))
                      (index 0))
                 (when (member paragraph-align '(:center :right))
                   ;; 居中的块内段落（figure 的图片）要让块盒占满可用宽；否则外层拿
                   ;; 线宽当块宽，居中位移会落到块盒外面。
                   (setf width (max width (typeset-context-width context))))
                 (dolist (line paragraph-lines)
                   (let* ((cloned (%clone-line line y
                                               (and (typeset-context-justify context)
                                                    (< (incf index) count)
                                                    (typeset-context-width context))))
                          (line-width (line-box-width cloned))
                          (align-shift
                            (cond
                              ((eq paragraph-align :center)
                               (/ (- paragraph-width line-width) 2))
                              ((eq paragraph-align :right)
                               (- paragraph-width line-width))
                              (t 0.0))))
                     ;; 块缩进是横向的：引用条/代码卡左缘之外才排文字（2026-11-16 审查 §2.7）。
                     (when (plusp indent)
                       (%shift-line-x cloned indent))
                     ;; 块内对齐只移内容盒；行自己的 X 由父块 vbox 在绘制时再加一次。
                     (when (plusp align-shift)
                       (%shift-line-boxes-x cloned align-shift))
                     (push cloned lines)
                     (incf y (line-box-height line))
                     (setf width (max width (line-box-width cloned)))))
                 (when (plusp paragraph-after)
                   (incf y paragraph-after))))
      (incf y after)
      (let* ((ordered (nreverse lines)))
        ;; 选择框卡片：行间留呼吸，中文密排时不互相压字（DO1.2）。
        ;; GM1.2：间距可由 :ROW-GAP 覆盖（选择框要更紧的 4px，默认仍是 10）。
        (let ((row-gap (if (eq kind :card)
                           (or (getf attributes :row-gap) 10.0)
                           10.0)))
          (when (eq kind :card)
            (loop for line in ordered
                  for offset from 0
                  do (incf (line-box-y line) (* offset row-gap)))
            (unless (zerop row-gap)
              (incf y (* (max 0 (1- (length ordered))) row-gap)))))
        (when marker
          (let ((first-line (first ordered)))
            (when first-line
              ;; 圆点从第一行行首起（行已经右移 INDENT），后面的字再整体让出它的宽。
              (let ((label-width
                      (%prefix-block-line-label
                       first-line marker
                       (typeset-context-metrics context)
                       0 *typeset-path*
                       :context context)))
                (setf (box-x (first (line-box-boxes first-line))) indent)
                ;; 悬挂缩进：续行同样让出圆点的宽，跟第一行的**文字**行首对齐，而不是
                ;; 跟圆点对齐（用户 2026-12-27：「换行应该和上一行的行首，即字母 T，
                ;; 对齐，而不是和 3 对齐」）。
                (when (and label-width (plusp label-width))
                  (dolist (line (rest ordered))
                    (%shift-line-boxes-x line label-width)
                    (incf (line-box-width line) label-width)
                    (setf width (max width (line-box-width line))))))
              (setf width (max width (line-box-width first-line))))))
        (when (eq kind :rule)
          ;; 水平线没有子节点：块宽取可用宽，高度由 before/after 撑出来。
          (setf width (typeset-context-width context)))
        (when (eq kind :heading)
          ;; 标题是整行，不是贴着文字宽的有限块：块盒占满可用宽，
          ;; 居中的标题才有整行可居中（用户 2026-12-24）。
          (setf width (max width (- (typeset-context-width context) indent))))
        ;; Section numbers are generated at layout time: "1 ", "1.1 ", ….
        ;; The number is a non-document text box, so editing the title does not
        ;; have to keep a number string in sync with the document tree.
        (let ((number (and (eq kind :heading)
                           (gethash node *section-numbers*))))
          (when (and number ordered)
            (let* ((first-line (first ordered))
                   (text-node (find-if (lambda (child)
                                         (eq (doc:node-kind child) :text))
                                       children))
                   (style-plist
                     ;; 标题被删空后块里没有 text 子节点：行首节号仍要用标题字号，
                     ;; 否则前缀盒的 :TEXT-STYLE 是 NIL，整行节号画不出来
                     ;; （用户 2026-12-24：删掉标题最后一个字符后 "1" 看不见）。
                     (if text-node
                         (%context-for context text-node 0 0
                                       (length (doc:node-text text-node)))
                         (%context-for context node 0 0 0))))
              (%prefix-block-line-label
               first-line number (typeset-context-metrics context)
               0 *typeset-path*
               :text-style (getf style-plist :text-style)
               :context context)
              (setf width (max width (line-box-width first-line))))))
        ;; Generated first-line prefix from the block protocol (e.g. figure caption
        ;; label).  It is a non-document box: caret positions cannot land inside it.
        (when (and prefix ordered)
          (let* ((first-line (first ordered))
                 (text-node (find-if (lambda (child)
                                       (eq (doc:node-kind child) :text))
                                     children))
                 (style-plist
                   (and text-node
                        (%context-for context text-node 0 0
                                      (length (doc:node-text text-node))))))
            (%prefix-block-line-label
             first-line prefix (typeset-context-metrics context)
             0 *typeset-path*
             :text-style (getf style-plist :text-style)
             :context context)
            (setf width (max width (line-box-width first-line)))))
        (let* ((caption-lines (and ordered (%block-caption-lines node context)))
               (caption-height
                 (reduce #'+ caption-lines :key #'line-box-height
                            :initial-value 0.0)))
          (when caption-lines
            (when (plusp indent)
              (dolist (line caption-lines)
                (%shift-line-x line indent)))
            (dolist (line ordered)
              (incf (line-box-y line) caption-height))
            (incf y caption-height)
            (setf ordered (append caption-lines ordered)
                  width (max width
                             (reduce #'max caption-lines
                                     :key #'line-box-width
                                     :initial-value 0.0)))))
        (when (plusp card-padding)
          ;; 内边距是块内容整体让出的空间：行右移/下移 PADDING，块宽高各加 2P。
          (dolist (line ordered)
            (%shift-line-x line card-padding)
            (incf (line-box-y line) card-padding))
          (incf width (* 2 card-padding))
          (incf y (* 2 card-padding)))
        ;; GM1.2：选择框卡片可以撑满可用宽（DSH 的 composer 是整列宽）。
        ;; 只放大、不缩小；文字仍按自然宽从左排。
        (when (and (eq kind :card) (getf attributes :stretch))
          (let ((room (- (typeset-context-width context) indent)))
            (when (> room width)
              (setf width room))))
        ;; Executable cells and their outputs read as structured cards: occupy the
        ;; full measure so the frame, divider and output labels line up.  Text
        ;; still wraps to the measure already used above.
        (when (member kind '(:code-cell :code-output))
          (setf width (max width (- (typeset-context-width context) indent))))
        (let ((common (list :children ordered
                          ;; 行已经右移 INDENT；块宽只再加左侧这一份，别把缩进算两遍。
                          :width (+ width indent)
                          :height y :depth 0.0
                          :path *typeset-path*
                          :language block-language
                          :stream (getf attributes :stream)
                          :block-kind kind
                          :padding (or card-padding 0) :indent indent
                          :spacing-before before :spacing-after after
                          :background background
                          :columns (if (eq kind :table)
                                       (%table-column-widths
                                        paragraphs
                                        (typeset-context-metrics context))
                                       #()))))
        (if (member kind '(:card :code))
            (apply #'make-card-box
                   (append common
                           (list :row-geometry
                                 (coerce
                                  (loop for line in ordered
                                        collect (cons (line-box-y line)
                                                      (line-box-height line)))
                                  'vector)
                                 :decorations (getf attributes :decorations))))
            (apply #'make-block-box common)))))))

(defvar *layouts* (make-hash-table :test #'eq :weakness :key :synchronized t)
  "document -> 最近一次 layout；弱键，document 回收后缓存跟着回收。")
