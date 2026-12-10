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
    ;; 比到**下一个**字符边界：拿 x 和 offsets[INDEX] 比，第 0 列永远不命中，
    ;; 点在行首/第一个字上会落到第 1 列（2026-12-08 复查：块文档点选总偏右一格）。
    (loop for index below count
          when (< x (+ left (aref offsets (1+ index))))
            return index
          ;; 点到/越过最后一个字之后：列是 COUNT（行尾之后），不是最后一个字本身。
          finally (return count))))

(defun layout-path-at (layout x y)
  "像素 (X, Y) → (values PATH OFFSET)；没命中给 NIL。

优先回答**最深**的文字盒（块里的字符）；只落在块/单元格的内边距上时回答块路径、
偏移 0。

生成的行首前缀（节号、圆点）不是文档位置，跳过它：点在节号上回答块路径、偏移 0，
光标落在标题第一个文字前面（见 `TEXT-BOX-LINE-PREFIX-P`）。

点在**同一行文字右边**的空白（标题只有一个字、整行大半是空白时最常见）时按「最近的
那个字」回答：那里没有盒，但视觉上属于这一行。以前这种情况给 NIL，于是点标题右侧的
空白毫无反应、上下移动的目标列越过短线也走不进来（用户 2026-12-10 报「有个
1.1.1.1.1 G，光标无法进去」，点、方向键都不行）。整行一个文字盒都没有（内容全是
行内对象）时退回最近的块盒。"
  (let ((best nil)
        (best-depth -1)
        (block nil)
        (block-depth -1)
        (next-box nil)                  ; 在点的右边、最近的那个文字盒
        (prev-box nil)                  ; 在点的左边、最近的那个文字盒
        (near-block nil)                ; 同一行里离点最近的块盒（不要求点在盒里）
        (near-dist most-positive-double-float))
    (map-box-tree
     layout
     (lambda (box bx by line)
       (declare (ignore line))
       (multiple-value-bind (left top right bottom) (%box-absolute-rect box bx by)
         (cond ((and (text-box-p box)
                     (not (text-box-line-prefix-p box))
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
                      block-depth (length (block-box-path box))))
           ;; 行内对象：点落在对象盒里就是**对象自己的路径**（`#(17 0)`），不是块路径
           ;; —— B 方案：位置可以指向节点本身，删除/选中才有对象可谈。
           ((and (not (typep box 'text-box))
                 (not (typep box 'block-box))
                 (let ((source (ignore-errors (box-source box))))
                   (and source (> (length source) 1)))
                 (<= left x right)
                 (<= top y bottom)
                 (> (length (box-source box)) best-depth))
            (setf best (list (coerce (box-source box) 'simple-vector) 0)
                  best-depth (length (box-source box))))
               ((and (text-box-p box)
                     (not (text-box-line-prefix-p box))
                     (<= top y bottom))
                (if (> left x)
                    (when (or (null next-box)
                              (< left (box-x next-box)))
                      (setf next-box box))
                    (when (or (null prev-box)
                              (> right (+ (box-x prev-box) (box-width prev-box))))
                      (setf prev-box box))))
               ((and (block-box-p box)
                     (<= top y bottom))
                (let ((dist (cond ((< x left) (- left x))
                                  ((> x right) (- x right))
                                  (t 0.0))))
                  (when (or (< dist near-dist)
                            (and (= dist near-dist)
                                 (or (null near-block)
                                     (> (length (block-box-path box))
                                        (length (block-box-path near-block))))))
                    (setf near-block box
                          near-dist dist))))))))
    (cond (best (values (first best) (second best)))
          (block (values (first block) (second block)))
          (next-box (values (text-box-path next-box)
                            (text-box-start next-box)))
          (prev-box (values (text-box-path prev-box)
                            (+ (text-box-start prev-box)
                               (length (text-box-string prev-box)))))
          (near-block (values (block-box-path near-block) 0))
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

(defvar *layout-path-box-index-cache*
  (make-hash-table :test #'eq :weakness :key)
  "LAYOUT -> (TABLE . LAZY-TICK)。表把 path 映射到 ((BOX LINE BX BY) ...)。")

(defvar *layout-block-box-index-cache*
  (make-hash-table :test #'eq :weakness :key)
  "LAYOUT -> (TABLE . LAZY-TICK)。表把 block path 映射到 (BOX BX BY)。")

(defun %layout-index-tick (layout)
  "惰性 layout 的盒恢复/淘汰计数；非惰性恒 0。"
  (layout-%lazy-tick layout))

(defun layout-path-box-index (layout)
  "LAYOUT 的 path -> 文字盒索引，按 `%LAZY-TICK` 失效。

`MAP-BOX-TREE` 只见当前已恢复的盒；惰性 layout 恢复新段后 tick 会变，下一
次查询重扫当前可见盒。这样索引不会把旧段/已淘汰段的盒留在表里。
"
  (let* ((tick (%layout-index-tick layout))
         (cached (gethash layout *layout-path-box-index-cache*)))
    (if (and cached (= (cdr cached) tick))
        (car cached)
        (let ((table (make-hash-table :test #'equalp)))
          (map-box-tree
           layout
           (lambda (box bx by line)
             (when (and (text-box-p box) line
                        (let ((path (text-box-path box)))
                          (and path (plusp (length path)))))
               (push (list box line bx by)
                     (gethash (text-box-path box) table)))))
          ;; **要写回表**：只 `(setf entries ...)` 是改局部变量，表里仍是
          ;; PUSH 出来的倒序（后一折在前）。倒序下默认侧取到下一折行首、
          ;; PREFER-NEXT-LINE 反倒取到上一折行尾 —— 块内软换行边界的侧永远反着。
          (maphash (lambda (path entries)
                     (setf (gethash path table) (nreverse entries)))
                   table)
          (setf (gethash layout *layout-path-box-index-cache*)
                (cons table tick))
          table))))

(defun layout-block-box-index (layout)
  "LAYOUT 的 block path -> (BOX BX BY) 索引；同样按惰性 tick 失效。"
  (let* ((tick (%layout-index-tick layout))
         (cached (gethash layout *layout-block-box-index-cache*)))
    (if (and cached (= (cdr cached) tick))
        (car cached)
        (let ((table (make-hash-table :test #'equalp)))
          (map-box-tree
           layout
           (lambda (box bx by line)
             (declare (ignore line))
             (when (block-box-p box)
               (setf (gethash (block-box-path box) table)
                     (list box bx by)))))
          (setf (gethash layout *layout-block-box-index-cache*)
                (cons table tick))
          table))))

(defun %layout-path-entry-at (layout path offset &key strict-end)
  "PATH + OFFSET 的 (BOX LINE BX BY)；没有给 NIL。

STRICT-END 为真时要求 OFFSET < 盒尾（`%CARET-CELL-BY-PATH` 的旧语义：正好在
盒尾的 offset 属于下一个盒）；默认包含盒尾（`LAYOUT-PATH-CARET` 画行尾用）。
"
  (let* ((path (coerce path 'simple-vector))
         (entries (gethash path (layout-path-box-index layout))))
    (or (loop for entry in entries
              for box = (first entry)
              when (and (<= (text-box-start box) offset)
                        (if strict-end
                            (< offset (text-box-end box))
                            (<= offset (text-box-end box))))
                return entry)
        ;; 懒恢复竞态：索引建好之后才有盒的冷路径，退回一次全树扫。
        (let ((found nil))
          (map-box-tree
           layout
           (lambda (box bx by line)
             (when (and (null found)
                        (text-box-p box)
                        (equalp path (text-box-path box))
                        (<= (text-box-start box) offset)
                        (if strict-end
                            (< offset (text-box-end box))
                            (<= offset (text-box-end box))))
               (setf found (list box line bx by)))))
          found))))

(defun layout-path-text-box-at (layout path offset &key strict-end)
  "PATH + OFFSET 所在的文字盒 (values BOX LINE)；没有给 NIL。

块内光标/`%CARET-CELL-BY-PATH` 的 O(1) 入口（索引未命中时退回全树扫）。
STRICT-END 语义见 `%LAYOUT-PATH-ENTRY-AT`。
"
  (let ((entry (%layout-path-entry-at layout path offset :strict-end strict-end)))
    (when entry
      (values (first entry) (second entry)))))

(defun layout-innermost-block-at-path (layout path)
  "PATH 的最深前缀块盒 (values BOX BX BY)；不在块里给 NIL。"
  (let* ((path (coerce path 'simple-vector))
         (index (layout-block-box-index layout)))
    (loop for length downfrom (length path) to 1
          for prefix = (subseq path 0 length)
          for entry = (gethash prefix index)
          when entry
            return (values (first entry) (second entry) (third entry)))))

(defun layout-path-line-prefix (layout path offset)
  "PATH + OFFSET 所在视觉行上**生成**的行首前缀（节号、列表圆点）。

Returns (values PREFIX-BOX LINE X Y ASCENT DESCENT FIRST-TEXT-BOX)；行上没有前缀给
NIL。X/Y 与 `LAYOUT-PATH-CARET` 用同一个原点（只差那个盒的 `BOX-X`），所以前缀里的
光标位和文字上的光标位不会互相错一格。FIRST-TEXT-BOX 是这一行第一个真文字盒：调用方
用它判断「光标正停在文字开头」，从而允许往左走进前缀。
"
  (let* ((path (or path #()))
         (entry (and (plusp (length path))
                     (%layout-path-entry-at layout path offset)))
         (line (second entry))
         (bx (or (third entry) 0.0))
         (by (or (fourth entry) 0.0)))
    (unless line
      ;; 位置不在文字盒里（块路径、软换行边界的行尾侧）：退回块的第一折行。
      (let ((block-entry (and (plusp (length path))
                              (gethash (coerce path 'simple-vector)
                                       (layout-block-box-index layout)))))
        (when block-entry
          (let ((first-line (find-if #'line-box-p (vbox-children (first block-entry)))))
            (when first-line
              (setf line first-line
                    bx (+ (second block-entry) (box-x first-line))
                    by (+ (third block-entry)
                          (line-box-y first-line))))))))
    (when line
      (ensure-line-boxes layout line)
      (let ((prefix (find-if #'text-box-line-prefix-p (line-box-boxes line)))
            (first-text (find-if (lambda (box)
                                   (and (text-box-p box)
                                        (not (text-box-line-prefix-p box))))
                                 (line-box-boxes line))))
        (when prefix
          (values prefix line
                  (+ bx (box-x prefix)) by
                  (line-box-ascent line) (line-box-descent line)
                  first-text))))))


(defun %object-box-at-path (layout path)
  "PATH 指向**行内对象**时返回 (values BOX BX BY)。

对象盒的 `BOX-SOURCE` 就是文档路径（`#(17 0)`）；TEXT-BOX / BLOCK-BOX 另有一套
偏移语义，这里只认「有源路径、既不是文字也不是块」的盒。"
  (when (and path (> (length path) 1))
    (let ((wanted (coerce path 'simple-vector))
          (found nil))
      (map-box-tree
       layout
       (lambda (box bx by line)
         (declare (ignore line))
         (unless found
           (let ((source (ignore-errors (box-source box))))
             (when (and source
                        (not (typep box 'text-box))
                        (not (typep box 'block-box))
                        (equalp (coerce source 'simple-vector) wanted))
               (setf found (list box bx by)))))))
      (values-list found))))

(defun layout-path-object-rect (layout path)
  "PATH 指向行内对象时返回 (values X WIDTH Y ASCENT DESCENT)，否则 NIL。

给光标的「对象右侧」用：对象是原子节点，左右两侧共用同一个位置，只能靠 X 区分。
"
  (multiple-value-bind (box bx by) (%object-box-at-path layout path)
    (when box
      (values (+ bx (box-x box))
              (box-width box)
              by
              (box-height box)
              (box-depth box)))))

(defun layout-path-caret (layout path offset &key prefer-next-line)
  "路径位置 → (values x y ascent descent boundary-p)；找不到给 NIL。

`PREFER-NEXT-LINE` 与 `LAYOUT-CARET` 同义：软换行边界上取下一折行首，并在第五个
返回值报 BOUNDARY-P。块里的长段落同样会折行，所以路径版不能假设「块内行都是独立的
行」——同一路径的两折共用同一个 offset。
"
  (let* ((entry (%layout-path-entry-at layout path offset))
         ;; 同一个 offset 既是上一折行尾（盒 A 的 end）、又是下一折行首（盒 B 的
         ;; start）时，strict-end 查询会跳过 A、给出 B —— 两者在不同行就是软换行
         ;; 边界。块里的长段落也会折行，所以路径版光标必须和扁平 `LAYOUT-CARET`
         ;; 一样有「画在哪一侧」。
         (next-entry (and entry
                          (= offset (text-box-end (first entry)))
                          (%layout-path-entry-at layout path offset :strict-end t)))
         (boundary-p (and next-entry
                          (second entry) (second next-entry)
                          (not (eq (second entry) (second next-entry)))
                          (= offset (text-box-start (first next-entry))))))
    (when (and prefer-next-line boundary-p)
      (setf entry next-entry))
    (if entry
        (destructuring-bind (box line bx by) entry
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
                    boundary-p)))
        ;; 行内对象的位置（`#(17 0)`）：对象的盒就是它的几何，没有字符偏移。
        (multiple-value-bind (object-box obx oby)
            (%object-box-at-path layout path)
          (if object-box
              (values (+ obx (box-x object-box))
                      oby
                      (box-height object-box)
                      (box-depth object-box)
                      nil)
              ;; 不是文字位置：块/行起点（offset 0 的块路径）。
              (let ((line (%path-first-line layout path)))
                (when line
            (let ((first-box (find-if (lambda (box)
                                        (and (typep box 'text-box)
                                             (not (text-box-line-prefix-p box))))
                                      (line-box-boxes line))))
              (values (if first-box
                          (box-x first-box)
                          (box-x line))
                      (line-box-y line)
                      (line-box-ascent line)
                      (line-box-descent line)
                      nil)))))))))

;;; ---------------------------------------------------------------------------
;;; 路径版视觉行首/行尾与下一折（块内 C-a / C-e / C-k）
;;; ---------------------------------------------------------------------------
;;;
;;; QUERY.LISP 的 `LAYOUT-LINE-EDGE-AT` / `LAYOUT-LINE-NEXT-ROW-START` 回答
;;; `(NODE-INDEX OFFSET)`；块内的文字盒 `TEXT-BOX-NODE-INDEX` 是**块内局部**下标，
;;; 拿它拼顶层位置会落到别的节点或块首。这里用 `TEXT-BOX-PATH` 回答路径位置，
;;; 与 document 的 path+offset 位置协议一致。

(defun %path-after-node (path)
  "PATH 指向的节点之后那个兄弟路径。"
  (let ((after (copy-seq path)))
    (incf (aref after (1- (length after))))
    after))

(defun %box-edge-path (box edge)
  "BOX 的起点/终点位置，回答 (values PATH OFFSET)；不能定位给 NIL。

文字盒用 `TEXT-BOX-PATH`；行内对象盒用 `BOX-SOURCE`（排版时写入的完整路径）。
行内对象的终点是对象之后那个兄弟的起点（对象内部没有 document 字符位置）。
"
  (cond
    ((text-box-p box)
     (let ((path (text-box-path box)))
       (when (and path (plusp (length path)))
         (values path (if (eq edge :start)
                          (text-box-start box)
                          (text-box-end box))))))
    ((and (vectorp (box-source box))
          (plusp (length (box-source box))))
     (let ((path (box-source box)))
       (values (if (eq edge :start) path (%path-after-node path)) 0)))
    (t nil)))

(defun %block-edge-line (box edge)
  "块盒 BOX 最前/最后一折的 LINE-BOX；没有给 NIL。嵌套块递归。"
  (when (block-box-p box)
    (let ((children (vbox-children box)))
      (when children
        (let ((child (if (eq edge :start)
                         (first children)
                         (car (last children)))))
          (cond ((line-box-p child) child)
                ((block-box-p child) (%block-edge-line child edge))
                (t nil)))))))

(defun %line-edge-path (line edge)
  "LINE 这一折的行首/行尾，回答 (values PATH OFFSET)；没有文字盒给 NIL。

块内的一折里是文字盒；顶层块盒占一整行时进块取第一/最后一折。行首那个
合成盒（列表 marker、章节编号）的 path 是块路径本身，所以 C-a 会落在块首，
这与「行首 = marker 之前」一致；行尾取最后一个真正的文字盒。
"
  (let* ((boxes (line-box-boxes line))
         (text (remove-if-not
                (lambda (box)
                  (and (text-box-p box)
                       (let ((path (text-box-path box)))
                         (and path (plusp (length path))))))
                boxes)))
    (cond
      (text
       (if (eq edge :start)
           (%box-edge-path (first text) :start)
           (%box-edge-path (car (last text)) :end)))
      ((some #'block-box-p boxes)
       (let ((line (%block-edge-line
                    (if (eq edge :start)
                        (first boxes)
                        (car (last boxes)))
                    edge)))
         (when line (%line-edge-path line edge))))
      (t nil))))

(defun layout-line-edge-path-at (layout position edge &key prefer-next-line)
  "PATH 位置所在**视觉行**的行首/行尾，回答 (values PATH OFFSET)。

和 `LAYOUT-LINE-EDGE-AT` 同一语义，但块内位置也按这一折回答，不把块当成
一个没有位置的行。找不到版面位置给 NIL，调用方可以退回按源码行算。
"
  (let* ((path (doc:document-position-path position))
         (offset (doc:document-position-offset position)))
    (if (> (length path) 1)
        (let ((entry (%layout-path-entry-at layout path offset)))
          (if entry
              (destructuring-bind (box line bx by) entry
                (declare (ignore box bx by))
                (%line-edge-path line edge))
              (multiple-value-bind (block bx by)
                  (layout-innermost-block-at-path layout path)
                (declare (ignore bx by))
                (let ((line (and block (%block-edge-line block edge))))
                  (when line (%line-edge-path line edge))))))
        (multiple-value-bind (x y)
            (layout-caret layout position :prefer-next-line prefer-next-line)
          (declare (ignore x))
          (let ((line (and y (layout-line-at-y layout y))))
            (when line (%line-edge-path line edge)))))))

(defun layout-line-next-row-start-path (layout position &key prefer-next-line)
  "POSITION 所在视觉行的下一折行首，回答 (values PATH OFFSET)；没有给 NIL。

块内只在同一块的行之间走，走到块末就返回 NIL —— 不跨出块。跨块/顶层
行由 `LAYOUT-LINE-NEXT-ROW-START` 的老语义负责；C-k 在块末宁可不动，
也不能算出覆盖整块的 range（2026-12-06 块内 C-k 事故）。
"
  (let* ((path (doc:document-position-path position))
         (offset (doc:document-position-offset position)))
    (if (> (length path) 1)
        (let ((entry (%layout-path-entry-at layout path offset)))
          (when entry
            (destructuring-bind (box line bx by) entry
              (declare (ignore box bx))
              ;; `MAP-BOX-TREE` 给块内文字盒的 LINE 可能是外层顶行（甚至 NIL）；
              ;; 这里用绝对 Y 找到块自己的那一折，找不到行对象也不影响。
              (multiple-value-bind (block block-x block-y)
                  (layout-innermost-block-at-path layout path)
                (declare (ignore block-x))
                (when block
                  (let* ((rows (remove-if-not #'line-box-p (vbox-children block)))
                         (here (or (and line (position line rows :test #'eq))
                                   (and by
                                        (loop for i below (length rows)
                                              for row = (nth i rows)
                                              when (= (+ block-y
                                                         (line-box-y row))
                                                      by)
                                                return i)))))
                    (when (and here (< (1+ here) (length rows)))
                      (%line-edge-path (nth (1+ here) rows) :start))))))))
        (multiple-value-bind (x y)
            (layout-caret layout position :prefer-next-line prefer-next-line)
          (declare (ignore x))
          (let* ((lines (layout-lines layout))
                 (line (and y (layout-line-at-y layout y)))
                 (here (and line (position line lines :test #'eq))))
            (when (and here (< (1+ here) (length lines)))
              (%line-edge-path (aref lines (1+ here)) :start)))))))

;;; ---------------------------------------------------------------------------
;;; 选区（UD1 4.1 前置）：带块版面上的选区矩形
;;; ---------------------------------------------------------------------------

(defun layout-has-block-boxes-p (layout)
  "LAYOUT 的顶层行里有没有块盒（与 GUI 的 `DOCUMENT-LAYOUT-HAS-BLOCKS-P` 同判断）。"
  (loop for line across (layout-lines layout)
        thereis (some (lambda (box) (typep box 'block-box))
                      (line-box-boxes line))))

(defun map-box-tree-in-y (layout y-min y-max function)
  "只走纵向与 Y-MIN..Y-MAX 相交的块/行，回调规则与 `MAP-BOX-TREE` 同坐标。

和 `MAP-BOX-TREE` 的区别：块行盒自己的 `BY` 是块的顶（行内 y 在
`LINE-BOX-Y`），所以这里显式把块顶 + 行长 y 算成行顶，再决定是否进这一行。
选区只画可见带时，目录/表格这种一整块几千个盒的子树可以整行跳过。
"
  (labels ((hit-p (top box)
             (and (<= top y-max)
                  (>= (+ top (box-height box) (box-depth box)) y-min)))
           (walk-leaf (box x top line)
             (when (hit-p top box)
               (funcall function box x top line)
               (typecase box
                 (block-box
                  (walk-block box x top line))
                 (hbox
                  (dolist (child (hbox-children box))
                    (walk-leaf child (+ x (box-x child)) top line)))
                 (vbox
                  (dolist (child (vbox-children box))
                    (walk-leaf child (+ x (box-x child)) top line)))
                 (t nil))))
           (walk-block (box x top line)
             (when (hit-p top box)
               (funcall function box x top line)
               (dolist (child (vbox-children box))
                 (cond
                   ((line-box-p child)
                    (let ((row-top (+ top (line-box-y child))))
                      (when (hit-p row-top child)
                        (funcall function child (+ x (box-x child)) row-top line)
                        (dolist (leaf (line-box-boxes child))
                          (walk-leaf leaf (+ x (box-x child)) row-top child)))))
                   (t
                    (walk-leaf child (+ x (box-x child))
                               (+ top (block-box-y child)) line))))))
           (walk-top-line (line)
             (let ((top (line-box-y line)))
               (when (hit-p top line)
                 (funcall function line 0 top nil)
                 (dolist (child (line-box-boxes line))
                   ;; 与 MAP-BOX-TREE 同坐标：行内子盒的 X 相对行盒，绝对 X 由
                   ;; 调用方加 BOX-X（选区矩形就是这么算的）。这里以前传了
                   ;; (BOX-X CHILD)，调用方再加一次，第一个字之后的矩形全部右移
                   ;; 一个盒宽（用户 2026-11-30 报选区「一些蓝一些不蓝」）。
                   (if (block-box-p child)
                       (walk-block child 0 top nil)
                       (walk-leaf child 0 top line)))))))
    (loop for line across (layout-lines layout)
          do (walk-top-line line))
    layout))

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
    (let ((walker (if (and y-min y-max)
                      (lambda (function)
                        (map-box-tree-in-y layout y-min y-max function))
                      (lambda (function)
                        (map-box-tree layout function)))))
      (funcall walker
     (lambda (box bx by line)
       (when (and line
                  (or (null y-min) (<= by y-max))
                  (or (null y-max) (>= (+ by (line-box-height line)) y-min)))
         (cond
           ;; 装饰盒（公式编号等）的 path 是 #()：它不属于任何 document 节点，没有
           ;; 可选的文字位置。跳过 —— 以前不判空，选到带编号的公式就报
           ;; 「document-position 的路径不能为空」（用户 2026-11-26 报）。
           ((and (text-box-p box)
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
                            rects)))))))
           ;; 行内对象（公式/图片）：在块版面里也是一个盒，整块落在选区里就铺底色。
           ;; 以前这里只认 TEXT-BOX，带块的页面（.eikon/.md）选到公式时文字有蓝色、
           ;; 公式位置留白，看起来像「选区一段一段的」；扁平版面走 %SELECTION-X-RANGE
           ;; 本来就铺对象盒，两边不一致。部分选中的对象由对象自己画内部选区。
           ((and (not (text-box-p box))
                 (not (or (line-box-p box) (block-box-p box)
                          (vbox-p box) (hbox-p box)))
                 (plusp (box-width box))
                 (let ((source (box-source box)))
                   (and (vectorp source) (plusp (length source)))))
            (let* ((path (box-source box))
                   (after (copy-seq path))
                   (first-position (doc:make-document-position-path path 0))
                   (last-position nil))
              (incf (aref after (1- (length after))))
              (setf last-position (doc:make-document-position-path after 0))
              (when (and (not (doc:position< first-position start-position))
                         (not (doc:position< end-position last-position)))
                (push (list (+ bx (box-x box)) by (box-width box)
                            (+ (line-box-ascent line) (line-box-descent line)))
                      rects))))))))
     (nreverse rects))))
