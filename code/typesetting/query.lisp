;;;; 布局查询。所有查询不调用度量接口；盒子已经带几何。
(cl:in-package #:eikonal.typesetting)

(defun %line-at-index (layout index)
  (let ((lines (layout-lines layout)))
    (and (<= 0 index (1- (length lines))) (aref lines index))))

(defun %line-index-at-y (layout y)
  "最后一个 top <= Y 的行号；没有返回 NIL。"
  (let ((index (layout-index layout)))
    (when (plusp (length index))
      (let ((low 0) (high (1- (length index))))
        (loop while (< low high)
              do (let ((mid (floor (+ low high 1) 2)))
                   (if (<= (aref index mid) y)
                       (setf low mid)
                       (setf high (1- mid)))))
        (and (<= (aref index low) y) low)))))

(defun layout-line-at-y (layout y)
  "Y 像素落在哪一行；返回线盒或 NIL。

两行之间的**行距**（LEADING，见 ENGINE-DOCUMENT 的 *LINE-LEADING-RATIO*）算下面
那一行：它视觉上是下一行的上边距，点在那里就落到下一行。2026-11-26 加行距之后，
14px 的行高 + 3px 行距让 15px 落在两行之间，以前那里谁都不算，光标会停住不动。
最后一行下方的空白仍然返回 NIL —— 那里不是文字，交给调用方按文末处理。"
  (let* ((line-index (layout-page-line-index layout))
         (index (line-index-line-number-at-y line-index y)))
    (when index
      (let ((line (line-index-line line-index index)))
        (if (< y (+ (line-box-y line) (line-box-height line)))
            line
            (let ((next (1+ index)))
              (and (< next (line-index-count line-index))
                   (line-index-line line-index next))))))))

(defun layout-boxes-in (layout y0 y1)
  "与 [Y0,Y1) 相交的盒，按行序返回。二分到第一行，再取连续区间。"
  (let ((result '())
        (index (layout-page-line-index layout)))
    (multiple-value-bind (start end) (line-index-range-in-y index y0 y1)
      (loop for i from start below end
            for line = (line-index-line index i)
            do (ensure-line-boxes layout line)
               (dolist (box (line-box-boxes line))
                 (push box result))))
    (nreverse result)))

(defun %line-range-for-node (layout node-index)
  "节点 NODE-INDEX 可能落在的行号区间 (start . end)，end 不含。"
  (let ((lines (layout-lines layout)))
    (when (plusp (length lines))
      (let ((low 0) (high (length lines)))
        (loop while (< low high)
              do (let ((mid (floor (+ low high) 2)))
                   (if (<= (line-box-node-first (aref lines mid)) node-index)
                       (setf low (1+ mid))
                       (setf high mid))))
        (let ((last (max 0 (1- low))))
          ;; 往回找到第一个可能覆盖该节点的行（同节点的折行）。
          (loop while (and (plusp last)
                           (>= (line-box-node-last (aref lines (1- last)))
                               node-index))
                do (decf last))
          (let ((first last))
            (loop while (and (< last (length lines))
                             (<= (line-box-node-first (aref lines last))
                                 node-index))
                  do (incf last))
            (cons first last)))))))

(defun %line-starting-at-or-before (layout node-index)
  "最后一个 `line-box-node-first <= NODE-INDEX` 的行；没有给 NIL。

LINE-BREAK 节点和篇末（下标 = 节点数）不在任何盒里，光标兜底要的是「它之前最后
一行」；二分即可，不必从第一行扫。"
  (let ((lines (layout-lines layout)))
    (when (plusp (length lines))
      (let ((low 0) (high (length lines)))
        (loop while (< low high)
              do (let ((mid (floor (+ low high) 2)))
                   (if (<= (line-box-node-first (aref lines mid)) node-index)
                       (setf low (1+ mid))
                       (setf high mid))))
        (when (plusp low)
          (aref lines (1- low)))))))

(defun layout-line-range-for-node (layout node-index)
  "节点 NODE-INDEX 可能落在的行号区间 (START . END)，END 不含；没有给 NIL。

给按节点找光标格/盒的调用方用：不必每次重画都从头扫 LAYOUT-LINES。"
  (%line-range-for-node layout node-index))

(defun %line-content-boxes (line)
  "LINE 里真正属于文档节点的盒；丢掉公式编号之类的合成盒。

`%MAKE-EQUATION-NUMBER-BOX` 造的盒 node-index 是 -1、路径为空：它挂在页边，不是正文的
位置。行尾问「最后一个可见字符之后」时必须跳过它 —— 否则带编号的公式行会算出
(-1 3) 这种非法位置，C-e 原地不动（用户 2026-11-29 检查数学环境光标移动时抓到）。
"
  (remove-if (lambda (box)
               (minusp (if (text-box-p box)
                           (text-box-node-index box)
                           (box-node-index box))))
             (line-box-boxes line)))

(defun layout-line-edge-at (layout position edge &key prefer-next-line)
  "POSITION 所在**视觉行**的行首/行尾，返回 (values node-index offset)。

CM3 T2：行由内容行索引给，行首/尾由 `%LINE-EDGE-PATH` 从这一行的盒算。
"
  (let ((line (layout-line-index layout position (and prefer-next-line :next))))
    (when line
      (multiple-value-bind (path offset)
          (%line-edge-path (content-line-line line) edge)
        (if path
            (values (eikonal.document:document-position-index
                     (eikonal.document:make-document-position-path path offset))
                    offset)
            (let ((start (line-box-start-position (content-line-line line))))
              (when start
                (values (eikonal.document:document-position-index start)
                        (eikonal.document:document-position-offset start)))))))))

(defun layout-line-next-row-start (layout position &key prefer-next-line)
  "POSITION 所在视觉行的**下一折**行首，返回 (values node-index offset)；没有给 NIL."
  (let* ((lines (layout-content-lines layout))
         (line (layout-line-index layout position (and prefer-next-line :next)))
         (here (and line (position line lines :test #'eq))))
    (when (and here (< (1+ here) (length lines)))
      (let ((start (line-box-start-position
                    (content-line-line (aref lines (1+ here))))))
        (when start
          (values (eikonal.document:document-position-index start)
                  (eikonal.document:document-position-offset start)))))))

(defun %selection-x-range (box start-index start-offset end-index end-offset)
  "BOX 与选区重叠时返回 (values x0 x1)，否则 NIL。

文字盒按 TEXT-BOX-OFFSETS 截到字符边界；对象盒整块选中。这样选一个词里的两个字
只高亮两个字，不是整词。"
  (let ((index (%box-node-index box)))
    (cond
      ((and (text-box-p box)
            (>= index start-index)
            (<= index end-index))
       (let* ((box-start (text-box-start box))
              (box-end (text-box-end box))
              (from (if (= index start-index)
                        (max box-start (min start-offset box-end))
                        box-start))
              (to (if (= index end-index)
                      (min box-end (max end-offset box-start))
                      box-end)))
         (when (< from to)
           (let* ((offsets (text-box-offsets box))
                  (first (- from box-start))
                  (last (- to box-start)))
             (when (and (>= first 0)
                        (< last (length offsets)))
               (values (+ (box-x box) (aref offsets first))
                       (+ (box-x box) (aref offsets last))))))))
      ((and (not (text-box-p box))
            (>= index start-index)
            (<= index end-index))
       (values (box-x box) (+ (box-x box) (box-width box)))))))

(defun layout-selection-rects (layout range &key y-min y-max)
  "选区的矩形列表 (x y width height)；跨行按行拆，行内按盒/字符边界截。

带块版面（树文档/eikon 页）走 `%PATH-SELECTION-RECTS`：扁平下标只指到顶层块，
块里的选区画不出来（UD1 4.1 前置）。扁平版面仍走原来的按行算法。

Y-MIN/Y-MAX 非空时只收纵向与这一段相交的矩形（版面坐标）。局部重画/大选区时
按可见带过滤，避免每键都全量构造——用户 2026-11-30 报选区操作尤其卡。
"
  (when (layout-has-block-boxes-p layout)
    (return-from layout-selection-rects
      (%path-selection-rects layout
                             (doc:document-range-start range)
                             (doc:document-range-end range)
                             :y-min y-min :y-max y-max)))
  (let* ((start (doc:document-range-start range))
         (end (doc:document-range-end range))
         (start-index (doc:document-position-index start))
         (end-index (doc:document-position-index end))
         (start-offset (doc:document-position-offset start))
         (end-offset (doc:document-position-offset end))
         (rects '()))
    (loop for line across (layout-lines layout)
          do (let* ((line-start (line-box-node-first line))
                    (line-end (line-box-node-last line)))
               (when (and (<= line-start end-index)
                          (>= line-end start-index)
                          (or (null y-min) (<= (line-box-y line) y-max))
                          (or (null y-max)
                              (>= (+ (line-box-y line)
                                     (line-box-height line))
                                  y-min)))
                 (dolist (box (line-box-boxes line))
                   (multiple-value-bind (x0 x1)
                       (%selection-x-range box start-index start-offset
                                          end-index end-offset)
                     (when (and x0 (> x1 x0))
                       (push (list x0 (line-box-y line)
                                   (- x1 x0)
                                   (line-box-height line))
                             rects)))))))
    (nreverse rects)))
