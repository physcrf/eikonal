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
  "Y 像素落在哪一行；返回线盒或 NIL。"
  (let ((index (%line-index-at-y layout y)))
    (when index
      (let ((line (%line-at-index layout index)))
        (when (< y (+ (line-box-y line) (line-box-height line)))
          line)))))

(defun layout-boxes-in (layout y0 y1)
  "与 [Y0,Y1) 相交的盒，按行序返回。二分到第一行，再取连续区间。"
  (let ((result '())
        (lines (layout-lines layout))
        (index (layout-index layout)))
    (when (plusp (length index))
      (let ((low 0) (high (length index)))
        (loop while (< low high)
              do (let ((mid (floor (+ low high) 2)))
                   (if (< (+ (aref index mid)
                             (line-box-height (aref lines mid)))
                          y0)
                       (setf low (1+ mid))
                       (setf high mid))))
        (loop for i from low below (length lines)
              for line = (aref lines i)
              while (< (line-box-y line) y1)
              do (dolist (box (line-box-boxes line))
                   (push box result)))))
    (nreverse result)))

(defun %line-node-range-p (line node-index)
  (<= (line-box-node-first line) node-index (line-box-node-last line)))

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

(defun layout-caret (layout position)
  "节点位置 -> (values x y ascent descent)；找不到返回 NIL。

**节点下标可以等于节点数**（文档末尾；BUFFER-DOCUMENT-POSITION 就是这么表示行尾的）。
这种位置、以及 LINE-BREAK 节点上的位置不在任何 text-box 里，按「前一行/最后一行的
行尾」回答：行尾位置 = 行宽处，y/ascent/descent 取那一行。没有这个兜底，`abc` 打
完字后光标没有像素位置（NIL）、也画不出来；空文档仍然返回 NIL（由 surface 用字体
度量兜底）。"
  (let ((node-index (doc:document-position-index position))
        (offset (doc:document-position-offset position))
        (found-line nil)
        (found-x nil))
    (let ((range (%line-range-for-node layout node-index)))
      (when range
        (loop for i from (car range) below (cdr range)
              for line = (aref (layout-lines layout) i)
              do (let ((cursor-x 0.0))
                   (dolist (box (line-box-boxes line))
                     (when (and (null found-line)
                                (= (%box-node-index box) node-index))
                       (cond
                         ((text-box-p box)
                          (when (and (<= (text-box-start box) offset)
                                     (<= offset (text-box-end box)))
                            (let* ((relative (- offset (text-box-start box)))
                                   (offsets (text-box-offsets box))
                                   (dx (cond ((< relative (1- (length offsets)))
                                              (aref offsets relative))
                                             ((= relative (1- (length offsets)))
                                              (box-width box))
                                             (t 0.0))))
                              (setf found-line line
                                    found-x (+ cursor-x dx)))))
                         ((zerop offset)
                          (setf found-line line
                                found-x cursor-x))))
                     (incf cursor-x (box-width box)))))))
    ;; 兜底：LINE-BREAK 上的位置 / 文档末尾（下标 = 节点数）不在任何盒里。
    ;; 取**节点区间覆盖到它之前**的最后一行，光标放在那一行的行尾。
    (unless found-line
      (loop for i below (length (layout-lines layout))
            for line = (aref (layout-lines layout) i)
            when (<= (line-box-node-first line) node-index)
              do (setf found-line line
                       found-x (box-width line))))
    (when found-line
      (values found-x
              (line-box-y found-line)
              (line-box-ascent found-line)
              (line-box-descent found-line)))))

(defun layout-position-at (layout x y)
  "像素 -> (values node-index offset)；对象框回答对象节点、偏移 0。"
  (let ((line (layout-line-at-y layout y)))
    (when line
      (let ((cursor-x 0.0))
        (dolist (box (line-box-boxes line))
          (when (<= cursor-x x (+ cursor-x (box-width box)))
            (return
              (if (text-box-p box)
                  (let* ((offsets (text-box-offsets box))
                         (relative (- x cursor-x))
                         (offset 0))
                    (loop for i below (1- (length offsets))
                          while (<= (aref offsets (1+ i)) relative)
                          do (setf offset (1+ i)))
                    (values (text-box-node-index box)
                            (+ (text-box-start box) offset)))
                  (values (%box-node-index box) 0))))
          (incf cursor-x (box-width box)))))))

(defun layout-selection-rects (layout range)
  "选区的矩形列表 (x y width height)；跨行按行拆。"
  (let* ((start (doc:document-range-start range))
         (end (doc:document-range-end range))
         (start-index (doc:document-position-index start))
         (end-index (doc:document-position-index end))
         (rects '()))
    (loop for line across (layout-lines layout)
          do (let* ((line-start (line-box-node-first line))
                    (line-end (line-box-node-last line)))
               (when (and (<= line-start end-index)
                          (>= line-end start-index))
                 (let ((x0 nil) (x1 nil))
                   (dolist (box (line-box-boxes line))
                     (let ((index (%box-node-index box)))
                       (when (and (>= index start-index)
                                  (<= index end-index))
                         (unless x0 (setf x0 (box-x box)))
                         (setf x1 (+ (box-x box) (box-width box))))))
                   (when x0
                     (push (list x0 (line-box-y line)
                                 (- (or x1 x0) x0)
                                 (line-box-height line))
                           rects))))))
    (nreverse rects)))
