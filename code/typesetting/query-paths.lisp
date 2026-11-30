;;; 按**路径**查询版面（UD1 Stage 1.5 第二片）。
;;;
;;; `QUERY.LISP` 的 `LAYOUT-POSITION-AT` / `LAYOUT-CARET` 按顶层 `NODE-INDEX` 找盒，
;;; 看不见块里（表格单元格/引用）的文字。这里沿盒树递归、用 `TEXT-BOX-PATH`：
;;;
;;;   * `LAYOUT-PATH-AT`：像素 → (values path offset)；落在块内 padding 上给块路径；
;;;   * `LAYOUT-PATH-CARET`：路径 + 偏移 → 光标像素与行度量。
;;;
;;; 坐标与绘制同源：行盒加自己的 Y，块/单元格按 `BOX-X` / `BLOCK-BOX-Y` 叠放。
(cl:in-package #:eikonal.typesetting)

(defun map-box-tree (layout function)
  "对 LAYOUT 里每个盒调 (FUNCTION BOX ABS-X ABS-Y LINE)。

ABS 坐标与 `PAINT-TYPESET-LAYOUT` 的规则一致：行盒把 Y 加上，块/单元格按
`BOX-X` / `BLOCK-BOX-Y` 偏移；LINE 是包含这个盒的行盒（盒自己在行里时）。"
  (labels ((walk (box x y line)
             (funcall function box x y line)
             (typecase box
               (line-box
                (dolist (child (line-box-boxes box))
                  (walk child x (+ y (line-box-y box)) box)))
               (block-box
                (dolist (child (vbox-children box))
                  (walk child
                        (+ x (box-x child))
                        (+ y (if (typep child 'line-box)
                                 0
                                 (block-box-y child)))
                        line)))
               (hbox
                (dolist (child (hbox-children box))
                  (walk child (+ x (box-x child)) y line)))
               (vbox
                (dolist (child (vbox-children box))
                  (walk child (+ x (box-x child)) y line)))
               (t nil))))
    (loop for line across (layout-lines layout)
          do (walk line 0 0 nil))
    layout))

(defun %box-absolute-rect (box x y)
  "盒的绝对矩形 (values left top right bottom)。"
  (values (+ x (box-x box))
          y
          (+ x (box-x box) (box-width box))
          (+ y (box-height box) (box-depth box))))

(defun %text-box-hit-column (box x left)
  "TEXT-BOX 内 X 落在第几个字符（0 起）。"
  (let* ((offsets (text-box-offsets box))
         (count (1- (length offsets))))
    (loop for index below count
          when (< x (+ left (aref offsets index)))
            return index
          finally (return (max 0 (1- count))))))

(defun layout-path-at (layout x y)
  "像素 (X, Y) → (values PATH OFFSET)；没命中给 NIL。

优先回答**最深**的文字盒（块里的字符）；只落在块/单元格的内边距上时回答块路径、
偏移 0。"
  (let ((best nil)
        (best-depth -1)
        (block nil)
        (block-depth -1))
    (map-box-tree
     layout
     (lambda (box bx by line)
       (declare (ignore line))
       (multiple-value-bind (left top right bottom) (%box-absolute-rect box bx by)
         (cond
           ((and (text-box-p box)
                 (<= left x right)
                 (<= top y bottom)
                 (> (length (text-box-path box)) best-depth))
            (let* ((path (text-box-path box))
                   (column (%text-box-hit-column box x left)))
              (setf best (list path (+ (text-box-start box) column))
                    best-depth (length path))))
           ((and (block-box-p box)
                 (<= left x right)
                 (<= top y bottom)
                 (> (length (block-box-path box)) block-depth))
            (setf block (list (block-box-path box) 0)
                  block-depth (length (block-box-path box))))))))
    (cond (best (values (first best) (second best)))
          (block (values (first block) (second block)))
          (t nil))))

(defun %path-first-line (layout path)
  "PATH 所指块的第一行（块里没有行时退回 NIL）。"
  (let ((found nil))
    (map-box-tree
     layout
     (lambda (box bx by line)
       (declare (ignore bx by))
       (when (and (null found)
                  (block-box-p box)
                  (equalp (block-box-path box) path))
         (setf found (or (find-if (lambda (child) (typep child 'line-box))
                                 (vbox-children box))
                         line)))))
    found))

(defun layout-path-caret (layout path offset &key prefer-next-line)
  "路径位置 → (values x y ascent descent boundary-p)；找不到给 NIL。

`PREFER-NEXT-LINE` 与 `LAYOUT-CARET` 同义（软换行边界取下一行行首），这里先按
路径盒里的行回答，不做跨行边界判定（块内行本来就是独立的行）。"
  (declare (ignore prefer-next-line))
  (let ((path (coerce path 'simple-vector))
        (target nil))
    (map-box-tree
     layout
     (lambda (box bx by line)
       (when (and (null target)
                  (text-box-p box)
                  (equalp (text-box-path box) path)
                  (<= (text-box-start box) offset)
                  (<= offset (text-box-end box)))
         (setf target (list box bx by line)))))
    (if target
        (destructuring-bind (box bx by line) target
          (let* ((relative (- offset (text-box-start box)))
                 (offsets (text-box-offsets box))
                 (dx (cond ((< relative (1- (length offsets)))
                            (aref offsets relative))
                           ((= relative (1- (length offsets)))
                            (box-width box))
                           (t 0.0))))
            (values (+ bx (box-x box) dx)
                    by
                    (if line (line-box-ascent line) (box-height box))
                    (if line (line-box-descent line) (box-depth box))
                    nil)))
        ;; 不是文字位置：块/行起点（offset 0 的块路径）。
        (let ((line (%path-first-line layout path)))
          (when line
            (let ((first-box (find-if (lambda (box) (typep box 'text-box))
                                      (line-box-boxes line))))
              (values (if first-box
                          (box-x first-box)
                          (box-x line))
                      (line-box-y line)
                      (line-box-ascent line)
                      (line-box-descent line)
                      nil)))))))

;;; ---------------------------------------------------------------------------
;;; 选区（UD1 4.1 前置）：带块版面上的选区矩形
;;; ---------------------------------------------------------------------------

(defun layout-has-block-boxes-p (layout)
  "LAYOUT 的顶层行里有没有块盒（与 GUI 的 `DOCUMENT-LAYOUT-HAS-BLOCKS-P` 同判断）。"
  (loop for line across (layout-lines layout)
        thereis (some (lambda (box) (typep box 'block-box))
                      (line-box-boxes line))))

(defun %path-selection-rects (layout start end &key y-min y-max)
  "按路径/偏移算选区矩形（块里按文字盒拆）。START/END 是 document 位置。

Y-MIN/Y-MAX 非空时只收纵向与这一段相交的盒（版面坐标）：大选区每键都全量构造
矩形会卡，局部重画只需要看得见的那几行（2026-11-30）。"
  (let ((start-path (doc:document-position-path start))
        (start-offset (doc:document-position-offset start))
        (end-path (doc:document-position-path end))
        (end-offset (doc:document-position-offset end))
        (start-position start)
        (end-position end)
        (rects '()))
    (map-box-tree
     layout
     (lambda (box bx by line)
       ;; 装饰盒（公式编号等）的 path 是 #()：它不属于任何 document 节点，没有
       ;; 可选的文字位置。跳过 —— 以前不判空，选到带编号的公式就报
       ;; 「document-position 的路径不能为空」（用户 2026-11-26 报）。
       (when (and (text-box-p box) line
                  (or (null y-min) (<= by y-max))
                  (or (null y-max) (>= (+ by (line-box-height line)) y-min))
                  (let ((path (text-box-path box)))
                    (and path (plusp (length path)))))
         (let* ((path (text-box-path box))
                (box-start (text-box-start box))
                (box-end (text-box-end box))
                (first-position (doc:make-document-position-path path box-start))
                (last-position (doc:make-document-position-path path box-end)))
           ;; 盒与选区相交：盒尾不在选区头之前，盒头不在选区尾之后。
           (when (and (not (doc:position< last-position start-position))
                      (not (doc:position< end-position first-position)))
             (let* ((same-start (equalp path start-path))
                    (same-end (equalp path end-path))
                    (from (if same-start
                              (max box-start (min start-offset box-end))
                              box-start))
                    (to (if same-end
                            (min box-end (max end-offset box-start))
                            box-end)))
               (when (< from to)
                 (let* ((offsets (text-box-offsets box))
                        (x1 (+ bx (box-x box) (aref offsets (- from box-start))))
                        (x2 (+ bx (box-x box) (aref offsets (- to box-start)))))
                   (push (list x1 by (- x2 x1)
                               (+ (line-box-ascent line) (line-box-descent line)))
                         rects)))))))))
    (nreverse rects)))
