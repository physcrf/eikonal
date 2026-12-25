;;;; 盒模型。盒子带节点区间和几何，绘制/命中不再回头问 document。
(cl:in-package #:eikonal.typesetting)

(defstruct box
  (x 0 :type real)
  (width 0 :type real)
  (height 0 :type real)
  (depth 0 :type real)
  ;; 扩展自带的「这块盒对应谁的哪个子式」标记（公式是路径，图片可以是别的）；
  ;; 排版/绘制不解释它，只透传（K1c-2b）。
  (source nil)
  ;; 行内对象盒对应的 document 节点下标；-1 表示未标（文字盒用自己的 NODE-INDEX）。
  ;; 命中/选区靠它把对象盒映射回节点，不再按对象身份反查。
  (%node-index -1 :type integer))

(defmethod print-object ((box box) stream)
  "Print only the box's type and geometry.

The default structure printer walks CHILDREN/SOURCE and turns a layout or
formula box tree into megabytes of text; an error reporter or backtrace that
happens to include a box then spends all available heap pretty-printing it
(2026-12-16: HEAP-EXHAUSTED while reporting an interactive interrupt).  A box
is never read back from its printed form, so the summary is enough."
  (print-unreadable-object (box stream :type t)
    (format stream "~a x ~a"
            (box-width box)
            (+ (box-height box) (box-depth box)))))

(defun box-node-index (box)
  "盒子对应的 document 节点下标；-1 表示未标。"
  (box-%node-index box))

(defun (setf box-node-index) (value box)
  (setf (box-%node-index box) value))

(defstruct (text-box (:include box))
  "一段文字：STRING 是绘制文本，OFFSETS[i] 是第 i 个 item 的 x。

CONTEXT 是样式 plist（:text-style/:ink/:background-ink/:strikethrough/:presentation），
由调用方给的 style-context 解析；STYLE 是其中的 :text-style，供度量与绘制。"
  (string "" :type string)
  (style nil)
  (context nil :read-only t)
  (ink nil)
  (offsets #() :type vector)
  (node-index 0 :type integer)
  ;; 文字盒的**路径**（`#(顶层 子 …)`）：顶层 text-run 是 `#(i)`，块里的 text-run
  ;; 逐层追加。`NODE-INDEX` 仍是顶层/块内局部下标（旧调用点），路径给块内位置用
  ;; （UD1 Stage 1.5）。
  (path #() :type simple-vector)
  (start 0 :type integer)
  (end 0 :type integer)
  ;; 正文上下标：RISE 是相对行基线的签名抬升（正数上标，负数下标）；ASCENT /
  ;; DESCENT 是**未抬升时**的字体度量（绘制、下划线、背景用），HEIGHT / DEPTH
  ;; 则是按 RISE 偏移后的占位范围（行高与命中用）。
  (rise 0.0 :type real)
  (ascent 0.0 :type real)
  (descent 0.0 :type real))

(defstruct (decoration-box (:include text-box)
                           (:constructor %make-decoration-box))
  "A generated text box that belongs to no document node (CG3.0).

Line prefixes (section numbers, list markers) and equation numbers are painted
text with an empty path.  Keeping them in their own type makes that a
constructor invariant instead of a comment: no geometry entry may turn one into
a DOCUMENT-POSITION.  See TEXT-BOX-DOCUMENT-P / BOX-DOCUMENT-P in
CONTENT-LINES.LISP.")

(defun make-decoration-box (&key string (style nil) (context nil)
                                 (width 0) (height 0) (depth 0)
                                 (rise 0.0) (ascent height) (descent depth)
                                 (offsets #()) (start 0) (end 0)
                                 (source :line-prefix))
  "Build a generated text box; PATH is always #() and NODE-INDEX is -1."
  (let ((box (%make-decoration-box
              :string string :style style :context context
              :width width :height height :depth depth :offsets offsets
              :rise rise :ascent ascent :descent descent
              :node-index -1 :start start :end end)))
    (setf (text-box-path box) #()
          (box-source box) source)
    box))

(defun text-box-line-prefix-p (box)
  "BOX 是不是行首那个**生成**的前缀（节号、列表圆点）。

前缀盒留在行里参与绘制与占宽，但它不是文档文字：`SOURCE` 是 `:LINE-PREFIX`、
`PATH` 是 `#()`、`NODE-INDEX` 是 -1，文档位置查询（`LAYOUT-CARET` /
`LAYOUT-POSITION-AT` / `LAYOUT-PATH-AT` / 光标格）一律跳过它 —— 否则标题第一个
文字的偏移会命中前缀，光标画在节号上、方块里是标题首字（2026-12-09 用户报
「光标把编号 1 完全遮住」）。前缀自己的光标停在
`DOCUMENT-SURFACE-CARET-PREFIX` 里记（见 `LAYOUT-PATH-LINE-PREFIX`）。"
  (and (text-box-p box)
       (eq (box-source box) :line-prefix)))

(defstruct (hbox (:include box))
  (children '() :type list))

(defstruct (vbox (:include box))
  (children '() :type list))

(defstruct (block-box (:include vbox))
  "块盒：子行 + block-kind；padding 先留 0，表格/引用/代码由调用方特化。

PATH 是块在 document 里的路径（`#(i j …)`；顶层是 `#(i)`）。嵌套块的排版/命中/
光标都靠它，而不是块内的局部下标（UD1 Stage 1.5 / 3.1）。"
  (path #() :type simple-vector)
  ;; 块在自己父块里的纵向位置（行盒有 LINE-BOX-Y；行/单元格盒用它叠放，UD1 3.1）。
  (y 0.0 :type real)
  (block-kind nil)
  ;; 代码块的语言标签（`PAINT-BLOCK-FRAME` 画在卡片抬头里）；别的块不用。
  (language nil)
  ;; :CODE-OUTPUT 的流标签（:STDOUT / :STDERR / :TRACE / :RESULT / :ERROR），
  ;; 帧绘制按它选标题与颜色；别的块不用。
  (stream nil)
  (padding 0 :type real)
  (indent 0 :type real)
  (spacing-before 0 :type real)
  (spacing-after 0 :type real)
  (background nil)
  (columns #() :type vector)
  ;; 表格行盒的语义表头标记（由 :HEADER-ROWS 派生；绘制/导出共享）。
  (table-header-p nil :type boolean))

(defun block-box-kind (box) (block-box-block-kind box))

(defstruct (card-box (:include block-box) (:constructor %make-card-box))
  "无装饰卡片盒：块盒 + 行几何表；DO1.1 先直通，装饰留给 DO1.2/DO1.3。

ROW-GEOMETRY 是 `(Y . HEIGHT)` 的向量，按块内行顺序排；绘制/命中/滚动以后
共用这一张表，不再各自算。"
  (row-geometry #() :type vector)
  (decorations nil))

(defun make-card-box (&key children width height depth path y block-kind language stream
                           padding indent spacing-before spacing-after background columns
                           row-geometry decorations)
  "CARD-BOX 的完整构造器：先建 block-box 的槽，再挂行几何/装饰数据。"
  (%make-card-box :children children :width width :height height :depth depth
                  :path (or path #()) :y (or y 0.0)
                  :block-kind block-kind :language language
                  :stream stream
                  :padding (or padding 0) :indent (or indent 0.0)
                  :spacing-before (or spacing-before 0.0)
                  :spacing-after (or spacing-after 0.0)
                  :background background :columns (or columns #())
                  :row-geometry (or row-geometry #())
                  :decorations decorations))

(defstruct (glue (:include box))
  (stretch 0 :type real)
  (shrink 0 :type real)
  (stretch-order 0 :type integer)
  (shrink-order 0 :type integer))

(defstruct (kern (:include box)))
(defstruct (rule (:include box)))

(defstruct (line-box (:include box))
  (boxes '() :type list)
  ;; 这一行第一个文字盒的路径；行里没有文字盒时给 #()。块内的行也靠它回到 document
  ;; （UD1 Stage 1.5）。
  (path #() :type simple-vector)
  (ascent 0 :type real)
  (descent 0 :type real)
  (y 0 :type real)
  (node-first 0 :type integer)
  (node-last 0 :type integer)
  ;; CM3 T2：这一行的第一个/最后一个**文档缝隙**（位置是 path + offset）。
  ;; 包装行（行里只有 block-box）不写（NIL），内容行都写；软换行两侧共享同一个缝隙。
  (start-position nil)
  (end-position nil)
  ;; EL1 P1：惰性盒恢复用；这一行属于哪个段落缓存键（非惰性时为 NIL）。
  (paragraph-key nil)
  ;; **被裁掉的行尾空白**（%TRIM-TRAILING-WHITESPACE 丢掉的那些盒）：行宽不算它们，
  ;; 但光标落在里面时必须往右走 —— 否则行尾敲空格光标不动，要等下一个字才「跳」过去
  ;; （用户 2026-11-02 报「输入空格光标不动」）。只给 LAYOUT-CARET 用。
  (trailing '() :type list))

(defun line-box-paragraph-placement-key (line)
  "The placement half of a paragraph record key, as a snapshot of LINE's x.

The content key (`LINE-BOX-PARAGRAPH-KEY') says *what* the paragraph is; this
says *where its boxes sit*.  Group alignment (right/centre), indent, hanging
offsets and equation-number boxes all move `BOX-X` without changing the node
list, so a record cache keyed only by content reuses last frame's boxes at the
wrong x (the 2026-12-11 user bubble drifting to the left).

Taking the line's own x plus every box's x is deliberately literal: it is the
exact state the recorder paints.  Do not replace it with a proxy such as the
first box's x -- a later per-line offset would slip through again.  The values
are copied, not referenced, so a later layout may mutate the boxes safely."
  (cons (box-x line)
        (loop for box in (line-box-boxes line)
              collect (box-x box))))

(defstruct (layout (:conc-name layout-))
  (cache-key nil)
  ;; 这份版面属于哪个 document（2026-12-11）：光标/行边界的规范缝隙要靠它折叠
  ;; `(run, len)` → 下一个缝隙；没有它，布局只能按拼法比较，同一个缝隙会被当成
  ;; 行尾和下一行行首两个东西。
  (document nil)
  (lines #() :type vector)
  (flows #() :type vector)
  (index #() :type vector)
  (width 0 :type real)
  ;; 排版时给的**可用宽**。WIDTH 是内容实际用到的最大宽（标题整行居中、整行底色
  ;; 这类「铺满可用宽」的东西不能拿它当行宽）。
  (available-width nil)
  (height 0 :type real)
  (version 0 :type integer)
  (paragraph-cache (make-hash-table :test #'equal)
                   :type hash-table)
  ;; 这份版面用到的派生编号（DOCUMENT-NUMBERING 的缓存对象）。
  (numbering nil)
  ;; EL1 P1：行索引（lazily built；见 line-index.lisp）。
  (%line-index nil)
  ;; EL1 P1：惰性盒。大文档只留行几何，盒按视口/查询重建。
  (%lazy-boxes-p nil :type boolean)
  (%lazy-sources (make-hash-table :test #'eq) :type hash-table)
  (%lazy-cache (make-hash-table :test #'eq) :type hash-table)
  (%lazy-tick 0 :type integer)
  (%lazy-capacity 128 :type integer))

(defmethod print-object ((layout layout) stream)
  "Print the layout's size, not every line and box in it.

See the BOX print-object method: a frame argument holding a whole page layout
used to make the crash handler allocate gigabytes."
  (print-unreadable-object (layout stream :type t)
    (format stream "~d lines ~a x ~a"
            (length (layout-lines layout))
            (layout-width layout)
            (layout-height layout))))

;;; ---------------------------------------------------------------------------
;;; 往外提供的「打包成盒」原语（K1c-2b）
;;; ---------------------------------------------------------------------------
;;;
;;; 扩展（eikonal.math 的公式、图片）要能交出**子盒树**：每个子式一个盒，几何由这里
;;; 算好，绘制/命中才能在子盒之间递归。原来的盒只在 typeset 内部由版面代码造，扩展拿
;;; 不到也不该重算几何。

(defun hbox-from-boxes (boxes &key (x 0))
  "把 BOXES 从左到右排成一个 hbox：子盒的 x 依次累加，宽/高/深按子盒算。

子盒的 `BOX-X` 会被改写成本 hbox 内的相对位置（从 X 起算）。"
  (let ((cursor x)
        (height 0)
        (depth 0))
    (dolist (box boxes)
      (setf (box-x box) cursor)
      (incf cursor (box-width box))
      (setf height (max height (box-height box)))
      (setf depth (max depth (box-depth box))))
    (make-hbox :x x :width (- cursor x) :height height :depth depth
               :children boxes)))
