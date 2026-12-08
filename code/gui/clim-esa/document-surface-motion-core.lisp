;;; 光标移动：左/右/上/下、显示行、方向键目标。
(cl:in-package #:eikonal.editor.surface)

;;; ---------------------------------------------------------------------------
;;; 光标移动
;;; ---------------------------------------------------------------------------

(defun %document-surface-move-left-flat (document index offset)
  "光标左移一步；跨节点时落到前一个 run 的末尾。

行尾那个换行节点上的光标（点/版面给的落点）画在上一行行尾，和「文字节点末尾」是
同一个视觉位置；从它左移必须走进那一行里，否则第一按不动（用户 2026-11-29 检查
光标基本移动）。"
  (let* ((nodes (doc:document-nodes document))
         (node (nth index nodes))
         (previous (and (plusp index) (nth (1- index) nodes))))
    (cond
      ((and node (eq (doc:node-kind node) :text) (plusp offset))
       (values index (1- offset)))
      ((and node (eq (doc:node-kind node) :line-break)
            previous (eq (doc:node-kind previous) :text))
       (values (1- index) (max 0 (1- (length (doc:node-text previous))))))
      ((plusp index)
       (values (1- index)
               (if (and previous
                        (eq (doc:node-kind previous) :text))
                   (length (doc:node-text previous))
                   0)))
      (t (values index offset)))))

(defun %document-surface-move-up (document index offset)
  "光标上移一个节点（聊天里就是上一条消息）；已经在开头就停住。"
  (declare (ignore document offset))
  (if (plusp index)
      (values (1- index) 0)
      (values index 0)))

(defun %document-surface-move-down (document index offset)
  "光标下移一个节点；已经在末尾就停住。"
  (let ((count (doc:document-node-count document)))
    (if (< (1+ index) count)
        (values (1+ index) 0)
        (values index offset))))

(defun %document-surface-move-right-flat (document index offset)
  "光标右移一步；跨节点时落到下一个节点的开头。

文字节点末尾与它后面那个换行节点是同一个视觉位置：从行尾右移直接跨到**下一行
开头**，不要先停在换行节点上（那样每个行尾都会多出一按不动，用户 2026-11-29
检查光标基本移动）。"
  (let* ((nodes (doc:document-nodes document))
         (node (nth index nodes))
         (next (1+ index)))
    (cond
      ((and node (eq (doc:node-kind node) :text)
            (< offset (length (doc:node-text node))))
       (values index (1+ offset)))
      ((and node (eq (doc:node-kind node) :text)
            (< next (length nodes))
            (eq (doc:node-kind (nth next nodes)) :line-break))
       (if (< (1+ next) (length nodes))
           (values (1+ next) 0)
           (values (length nodes) 0)))
      ((< next (length nodes))
       (values next 0))
      ;; 文档最后一个节点之后也是合法位置（index = node-count）。公式是页面
      ;; 唯一节点时，末尾按右键退出结构编辑后光标要落到公式**后面**；旧代码
      ;; 只在还有下一个节点时前进，于是停在公式前/对象上（用户 2026-11-24）。
      ((< index (length nodes))
       (values (length nodes) 0))
      (t (values index offset)))))

(defun %document-surface-move-left (document position)
  "左移一位，返回 path position；块内走路径移动，顶层走扁平规则。"
  (let ((path (doc:document-position-path position)))
    (if (> (length path) 1)
        (%document-surface-move-path-position document position :left)
        (multiple-value-bind (index offset)
            (%document-surface-move-left-flat
             document
             (doc:document-position-index position)
             (doc:document-position-offset position))
          (doc:make-document-position index offset)))))

(defun %document-surface-move-right (document position)
  "右移一位，返回 path position；块内走路径移动，顶层走扁平规则。"
  (let ((path (doc:document-position-path position)))
    (if (> (length path) 1)
        (%document-surface-move-path-position document position :right)
        (multiple-value-bind (index offset)
            (%document-surface-move-right-flat
             document
             (doc:document-position-index position)
             (doc:document-position-offset position))
          (doc:make-document-position index offset)))))

(defun %document-surface-display-row-target-p (direction current target)
  "TARGET 是不是 DIRECTION 方向上的合法落点（不能往回跳）。

`LAYOUT-POSITION-AT` 对空行/装饰行可能返回 (0,0) 而不是 NIL；如果照单全收，
从对话区文末按下就会跳到文首，再在一小段里来回循环（用户 2026-11-24）。"
  (if (eq direction :down)
      (not (doc:position< target current))
      (not (doc:position< current target))))

(defun %document-surface-line-continuation-p (layout line)
  "LINE 是不是软换行的**续行**（上一行折下来的），而不是段落的第一个视觉行？

看行首那个位置的 boundary-p：软换行断点两侧共用同一个位置，`LAYOUT-CARET` 会为它报
boundary-p；硬行（换行节点之后的行）的行首不是断点。上下移动落到更短的行时，续行要
保持 offset（只换一侧，见 CARET-AFFINITY），硬行要贴到行尾（最后一个字之后）——
用户 2026-11-29 要的行为。"
  (multiple-value-bind (index offset)
      (eikonal.typesetting:layout-position-at
       layout
       (eikonal.typesetting:box-x line)
       (+ (eikonal.typesetting:line-box-y line)
          (/ (eikonal.typesetting:box-height line) 2)))
    (and index
         (nth-value 4 (eikonal.typesetting:layout-caret
                       layout
                       (doc:make-document-position index offset))))))

(defun %document-surface-innermost-block (layout path)
  "PATH 所在的**最内层**块盒，返回 (VALUES BLOCK ABS-X ABS-Y)。

按路径长度挑最深的那一层：嵌套块（块里的块）只有最内层那一圈的行盒才是「相邻行」。
PATH 长度可以是 1（光标停在块自己的起点上，例如点到目录左边的空白处）：这时块路径
就是 PATH 本身。查询走 `LAYOUT-INNERMOST-BLOCK-AT-PATH` 的 block 索引（CR1.3）。
"
  (eikonal.typesetting:layout-innermost-block-at-path layout path))

(defun %document-surface-row-position (row x)
  "ROW（块内的一行）里按像素列 X 落位，返回 (VALUES PATH OFFSET)；行里没有文字盒给 NIL。

不经过 `LAYOUT-PATH-AT`：块里的行盒把自己的 X 也算进了子盒（`%SHIFT-LINE-X` 同时移
行和行里的盒），`MAP-BOX-TREE` 又会把行 X 加一遍，缩进不为 0 的块（引用、目录里带缩
进的行）用像素回查会偏出一个缩进、落到块首。直接按文字盒的 OFFSETS 求列更稳。
"
  (let ((boxes (remove-if-not
                (lambda (box)
                  (and (eikonal.typesetting:text-box-p box)
                       (plusp (length (eikonal.typesetting:text-box-string box)))))
                (eikonal.typesetting:line-box-boxes row))))
    (when boxes
      ;; 一行的文字通常被切成好几个文字盒（缩进、编号、正文各一个），按 X 落在哪个
      ;; 盒里挑；X 在所有盒右边就取最后一个，列夹到盒尾。
      (let* ((text (or (find-if (lambda (box)
                                  (<= (eikonal.typesetting:box-x box)
                                      x
                                      (+ (eikonal.typesetting:box-x box)
                                         (eikonal.typesetting:box-width box))))
                                boxes)
                       (loop for box in boxes
                             when (<= (eikonal.typesetting:box-x box) x)
                               do (return box)
                             finally (return (first boxes)))))
             (offsets (eikonal.typesetting:text-box-offsets text))
             (left (eikonal.typesetting:box-x text))
             (count (1- (length offsets)))
             ;; 比到**下一个**字符边界：`(< x offsets[i])` 永远为假（x 至少等于
             ;; offsets[i]），第 0 列会被算成第 1 列 —— 光标在块内按列落位总是偏右一格。
             ;; X 在最后一个字右边：落点应是行尾之后（列 = COUNT），和
             ;; `LAYOUT-POSITION-AT` 一致；取 COUNT-1 会让「下移到更短的行」停在
             ;; 最后一个字上而不是字后。
             (column (loop for i below count
                           when (< (- x left) (aref offsets (1+ i)))
                             return i
                           finally (return count))))
        (values (eikonal.typesetting:text-box-path text)
                (+ (eikonal.typesetting:text-box-start text) column))))))

(defun %document-surface-table-cell-path (document path)
  "PATH 里最内层 TABLE-CELL 的路径；不在表格单元格里给 NIL。"
  (loop for length downfrom (length path) to 3
        for prefix = (subseq path 0 length)
        for node = (doc:document-node-at-path document prefix)
        when (and node
                  (eq (doc:node-kind node) :block)
                  (eq (doc:node-block-kind node) :table-cell))
          return prefix))

(defun %document-surface-table-row-neighbor-position (document layout path direction)
  "在表格里从 PATH 的单元格按 DIRECTION 走到相邻一行的同一列。

只处理「本单元格的行走到头、外面还有一行」的情况；返回 (VALUES PATH OFFSET X SIDE)
或 NIL。表格在顶层行表里是一整块，以前这里直接离开表格，↑/↓ 会跨过整张表。
"
  (let* ((cell-path (%document-surface-table-cell-path document path))
         (cell-length (and cell-path (length cell-path))))
    (when (and cell-path (>= cell-length 3))
      (let* ((row-path (subseq cell-path 0 (1- cell-length)))
             (table-path (subseq row-path 0 (1- (length row-path))))
             (table (doc:document-node-at-path document table-path))
             (row (doc:document-node-at-path document row-path)))
        (when (and table row
                   (eq (doc:node-kind table) :block)
                   (eq (doc:node-block-kind table) :table)
                   (eq (doc:node-kind row) :block)
                   (eq (doc:node-block-kind row) :table-row))
          (let* ((rows (table-block-rows table))
                 (row-index (position row rows :test #'eq))
                 (target-row (and row-index
                                  (+ row-index (if (eq direction :up) -1 1)))))
            (when (and target-row (<= 0 target-row (1- (length rows))))
              (let* ((cells (table-row-cells (nth target-row rows)))
                     (column (min (aref cell-path (1- cell-length))
                                  (1- (length cells))))
                     (target-path (concatenate 'vector
                                               table-path
                                               (vector target-row column))))
                (when (plusp (length cells))
                  (multiple-value-bind (box bx by)
                      (eikonal.typesetting:layout-innermost-block-at-path
                       layout target-path)
                    (when box
                      (multiple-value-bind (probe-y probe-x)
                          (%document-surface-block-edge-probe
                           box by bx direction)
                        (when probe-y
                          (multiple-value-bind (new-path new-offset)
                              (eikonal.typesetting:layout-path-at
                               layout probe-x probe-y)
                            (when (and new-path
                                       (> (length new-path) (length cell-path)))
                              (let* ((prefer-y
                                       (nth-value
                                        1 (eikonal.typesetting:layout-path-caret
                                           layout new-path new-offset
                                           :prefer-next-line t)))
                                     (default-y
                                       (nth-value
                                        1 (eikonal.typesetting:layout-path-caret
                                           layout new-path new-offset)))
                                     (side (and (eq direction :down)
                                                prefer-y default-y
                                                (> prefer-y default-y)
                                                :next)))
                                (values new-path new-offset probe-x side)))))))))))))))))

(defun %document-surface-move-block-row (document layout path y x direction)
  "光标在块里时，按**块自己的行盒**上下走一行。

块在版面里是顶层的一整行（目录、引用、代码卡、聊天气泡都是），`LAYOUT-LINES` 里只有
它这一条：不进块里走的话，从目录第一行按「下」会直接落到块后面的正文，目录整块被
当成一个原子跳过去（用户 2026-11-30 报「光标没法在目录里面移动」）。

返回 (VALUES NEW-PATH NEW-OFFSET X SIDE)；到了块的首/末行返回 NIL —— 调用方接着
按顶层行走，于是再按一次就干干净净地离开块。SIDE 是软换行边界上的显示侧：块里的
一段长文也会折行，同一条边界的那一侧不记下来，下一次按键又把光标算回上一折
（2026-12-08 复查：进入引用后第一折往下走不动）。"
  (multiple-value-bind (block block-x by)
      (%document-surface-innermost-block layout path)
    (declare (ignore block-x))
    (when block
      (let* ((block-path (eikonal.typesetting:block-box-path block))
             (rows (sort (loop for child in (eikonal.typesetting:vbox-children block)
                               when (eikonal.typesetting:line-box-p child)
                                 collect child)
                         #'< :key (lambda (row)
                                    (eikonal.typesetting:line-box-y row))))
             (count (length rows)))
        (when (plusp count)
          (let* ((here (let ((found 0))
                         (loop for i below count
                               for row = (nth i rows)
                               for top = (+ by (eikonal.typesetting:line-box-y row))
                               when (<= top y)
                                 do (setf found i))
                         found))
                 (target (+ here (if (eq direction :up) -1 1))))
            (when (<= 0 target (1- count))
              (multiple-value-bind (new-path new-offset)
                  (%document-surface-row-position (nth target rows) x)
                ;; 只认**还在同一块里**的落点：块内的行如果没有文字盒（空行），
                ;; 就交回顶层走（再按一次离开块）。
                (when (and new-path
                           (> (length new-path) (length block-path))
                           (equalp block-path
                                   (subseq new-path 0 (length block-path))))
                  ;; 目标位置如果正好是软换行边界，记下「下一折行首」这一侧：
                  ;; 默认侧画在上一折行尾，下一次按键会从同一行重新算起。
                  (let* ((prefer-y
                           (nth-value
                            1 (eikonal.typesetting:layout-path-caret
                               layout new-path new-offset :prefer-next-line t)))
                         (default-y
                           (nth-value
                            1 (eikonal.typesetting:layout-path-caret
                               layout new-path new-offset)))
                         (row-y (+ by (eikonal.typesetting:line-box-y
                                       (nth target rows))))
                         (side (and (eq direction :down)
                                    prefer-y default-y
                                    (/= prefer-y default-y)
                                    (= prefer-y row-y)
                                    :next)))
                    (return-from %document-surface-move-block-row
                      (values new-path new-offset x side))))))
            ;; 单元格自己的行走到了头：表格里还有相邻行就落到那一行的同一列，
            ;; 没有才回 NIL 让调用方离开整张表（2026-12-08 复查：以前 ↑/↓ 跨表）。
            (%document-surface-table-row-neighbor-position
             document layout path direction)))))))

(defun %display-row-clamped-x (layout line desired-x offset target-y)
  "The x to ask LAYOUT-POSITION-AT for when moving to LINE.

Clamps by the line box's real left/right edges, not 0..width: a right-aligned
chat bubble lives on the right, and clamping to 0 would send the caret to its
left edge on every up/down.  Two edge cases stay distinct: x exactly on the
right edge keeps that column, x past it lands ON the last character for a soft
wrap continuation (so the offset can stay and only affinity flips) or AFTER the
last character for a hard line.  When the target line is entirely to the right,
the old code asked LAYOUT-POSITION-AT at the target line's left edge and used
the resulting caret x; that is kept."
  (let* ((line-x (eikonal.typesetting:box-x line))
         (line-width (max 0 (eikonal.typesetting:box-width line)))
         (line-right (+ line-x line-width)))
    (max line-x
         (cond
           ((> desired-x line-right)
            (if (%document-surface-line-continuation-p layout line)
                (1- line-right)
                line-right))
           ((< desired-x line-x)
            (or (multiple-value-bind (start-index start-offset)
                    (eikonal.typesetting:layout-position-at layout line-x target-y)
                  (when start-index
                    (multiple-value-bind (cx cy)
                        (eikonal.typesetting:layout-caret
                         layout
                         (doc:make-document-position
                          start-index (+ start-offset offset)))
                      (declare (ignore cy))
                      cx)))
                line-x))
           (t (min desired-x line-right))))))

(defun %document-surface-block-edge-probe (block top left direction)
  "BLOCK（绝对顶 TOP、绝对左 LEFT）里最靠近 DIRECTION 那一端的内行探针。

返回 (VALUES Y X)：Y 是那一行行盒的中心，X 是行内第一个文字盒的中心（没有文字盒
时退回行/块左沿）。进入块时不能拿「块顶 +1px / 块底 -1px」当探针：卡片有 padding，
贴边那几像素落在内边距上；目标列又可能落在表格的列缝/块的左缩进外，
`LAYOUT-PATH-AT` 只回顶层块起点，随后整块被当成不可落位跳过（从下方按 ↑ 直接飞过
代码卡/表格）。按块自己的行盒取第一/最后一行的中心与行内文字位置，padding、列缝、
行距都不影响。
"
  (let ((best-y nil) (best-x nil))
    (labels ((child-y (child)
               (if (eikonal.typesetting:block-box-p child)
                   (eikonal.typesetting:block-box-y child)
                   0))
             (walk (box x y)
               (typecase box
                 (eikonal.typesetting:line-box
                  (let* ((top (+ y (eikonal.typesetting:line-box-y box)))
                         (center (+ top (/ (eikonal.typesetting:box-height box) 2))))
                    (when (or (null best-y)
                              (if (eq direction :up) (> center best-y) (< center best-y)))
                      (setf best-y center)
                      (let ((text (find-if #'eikonal.typesetting:text-box-p
                                           (eikonal.typesetting:line-box-boxes box))))
                        (setf best-x
                              (if text
                                  (+ x (eikonal.typesetting:box-x text)
                                     (/ (eikonal.typesetting:box-width text) 2))
                                  (+ x (eikonal.typesetting:box-x box))))))))
                 (eikonal.typesetting:block-box
                  (dolist (child (eikonal.typesetting:vbox-children box))
                    (walk child (+ x (eikonal.typesetting:box-x child))
                          (+ y (child-y child)))))
                 (eikonal.typesetting:vbox
                  (dolist (child (eikonal.typesetting:vbox-children box))
                    (walk child (+ x (eikonal.typesetting:box-x child))
                          (+ y (child-y child))))))))
      (when block
        (walk block left top)))
    (values best-y best-x)))

(defun %display-row-path-position (layout line x target-y direction
                                     new-position new-index new-offset)
  "Resolve the path/deep-offset for a candidate on LINE, if it is a block.

LAYOUT-POSITION-AT answers only the block start for a block line, which makes
up/down look like \"back to the first line\".  LAYOUT-PATH-AT returns the real
path inside the block; probe the near edge so entering a multi-line block from
below lands on its last inner line.  Answers (VALUES POSITION INDEX OFFSET);
POSITION is the original one when no deeper path was found."
                              (let* ((path nil) (deep-offset nil)
                                     ;; 进入块时问目标行的**近端**：从上往下落在块顶，
                                    ;; 从下往上落在块底。多行块（目录、代码卡、聊天
                                    ;; 气泡）在顶层行表里只有一行，问「行顶附近」会让
                                    ;; 从块下方按「上」一路回到块的第一行，跨过整个
                                    ;; 目录（用户 2026-11-30 报目录进不去，这是同一条
                                    ;; 路径的另一半）。
                                    ;; 离行沿要有几个像素：块的第一个文字盒通常比行盒顶低
                                    ;; 几像素，贴边问 `LAYOUT-PATH-AT` 只回顶层块起点，
                                    ;; 于是回落到行中心 —— 对多行块就是「从上方按 ↓ 直接
                                    ;; 落到块中间」（2026-12-08 复查）。取 6px（行矮时取半行）。
                                    (block-box (find-if #'eikonal.typesetting:block-box-p
                                                    (eikonal.typesetting:line-box-boxes line)))
                                    (edge (min 6 (/ (eikonal.typesetting:box-height line) 2)))
                                    (block-top (+ (eikonal.typesetting:line-box-y line)
                                                  (if block-box
                                                      (eikonal.typesetting:block-box-y block-box)
                                                      0)))
                                    (block-left (+ (eikonal.typesetting:box-x line)
                                                   (if block-box
                                                       (eikonal.typesetting:box-x block-box)
                                                       0)))
                                    (edge-probe-y
                                      (and block-box
                                           (nth-value 0
                                                      (%document-surface-block-edge-probe
                                                       block-box block-top block-left direction))))
                                    (edge-probe-x
                                      (and block-box
                                           (nth-value 1
                                                      (%document-surface-block-edge-probe
                                                       block-box block-top block-left direction))))
                                    (probe-y (or edge-probe-y
                                                 (if (eq direction :up)
                                                     (- (+ (eikonal.typesetting:line-box-y line)
                                                           (eikonal.typesetting:box-height line))
                                                        edge 1)
                                                     (+ (eikonal.typesetting:line-box-y line)
                                                        edge))))
                                    ;; 目标列可能落在块**外面**：引用/列表/卡片有自己的
                                    ;; 左缩进，goal x 在缩进左边时 `LAYOUT-PATH-AT` 只回
                                    ;; 顶层块起点（或者干脆 NIL），随后「落点必须在目标行」
                                    ;; 那一关把整块当成不可落位跳过 —— 从块上方按下会直接
                                    ;; 飞过目录/引用/代码卡（2026-12-08 复查）。目标列不
                                    ;; 行就依次改问行中心、块自己的左沿 +1，仍只取深路径。
                                    (tries (remove-duplicates
                                            (remove nil
                                                    (list edge-probe-x
                                                          x
                                                          (+ (eikonal.typesetting:box-x line)
                                                             (max 1 (/ (eikonal.typesetting:box-width line) 2)))
                                                          (and block-box
                                                               (+ (eikonal.typesetting:box-x block-box) 1))))
                                            :test #'=)))
                                (dolist (px tries)
                                  (multiple-value-setq (path deep-offset)
                                    (eikonal.typesetting:layout-path-at
                                     layout px probe-y))
                                  (unless (and path (> (length path) 1))
                                    (multiple-value-setq (path deep-offset)
                                      (eikonal.typesetting:layout-path-at
                                       layout px (if block-box probe-y target-y))))
                                  (when (and path (> (length path) 1))
                                    (return)))
                                (when (and path deep-offset
                                           (> (length path) 1))
                                  (let ((candidate
                                          (doc:make-document-position-path
                                           path deep-offset)))
                                    (setf new-position candidate
                                          new-index
                                          (doc:document-position-index
                                           candidate)
                                          new-offset
                                          (doc:document-position-offset
                                           candidate)))))
  (values new-position new-index new-offset))

(defun %document-surface-visual-row-y (layout position affinity)
  "POSITION 在版面里**画出来的**那一行的顶边 y：AFFINITY 是 :NEXT 时按下一行行首算。

上下移动判「有没有走一行」必须用这个，不能用默认侧的 y：软换行边界上同一个位置有
两种画法（上一行行尾 / 下一行行首），默认侧算出来的 y 永远是上一行。"
  (when (and layout position)
    (let* ((path (doc:document-position-path position))
           (offset (doc:document-position-offset position))
           (prefer (eq affinity :next)))
      (if (and path (> (length path) 1))
          (nth-value 1 (eikonal.typesetting:layout-path-caret
                        layout path offset :prefer-next-line prefer))
          (nth-value 1 (eikonal.typesetting:layout-caret
                        layout position :prefer-next-line prefer))))))

(defun %document-surface-move-display-row (pane direction affinity &key goal-x)
  "光标上下移一个**显示行**（软换行之后的视觉行），尽量保持横向位置。

和编辑区那条 DISPLAY-ROW-NEIGHBOR（BASE/MOTION-TABLE.LISP）是同一套几何：先问版面光标
在哪一行的哪个像素，往上一像素（上一行）或下一行的行高（下一行），再问那个像素落在哪个
(index, offset)。

以前这里按**节点**上下移：一条消息的正文是一串 run，按一下只挪几个字、常常还停在同一
显示行上，看上去就是「方向键不管用」（用户 2026-11-02 报「光标在聊天框（输入框上面）
时无法移动」）。目标行比当前行短时贴到它的行尾，不因为 x 越界就原地不动。

AFFINITY 是光标在软换行边界上的当前一侧；返回第三个值是新一侧。从上一行行尾往下走到
下一行行首时 offset 不变、只换一侧 —— 不再「前进一个字符」跳过下一行开头的字。

GOAL-X 是上一次上下移动留下的目标列（像素），给了就用它代替当前光标的 x —— 穿过比它
短的行之后，下一次还回到原来的列（Emacs 的 goal column）。返回第五个值就是这一趟用的
x，调用方存起来当新的目标列。"
  (let* ((layout (document-surface-layout pane))
         (caret (eikonal.editor.surface:document-surface-caret pane))
         (session (document-surface-session pane))
         (document (and session (base:session-document session))))
    (when (and layout caret)
      (let ((index (doc:document-position-index caret))
            (offset (doc:document-position-offset caret))
            (path (doc:document-position-path caret)))
        (multiple-value-bind (caret-x y)
            (if (and path (> (length path) 1))
                (eikonal.typesetting:layout-path-caret
                 layout path offset :prefer-next-line (eq affinity :next))
                (eikonal.typesetting:layout-caret
                 layout (doc:make-document-position index offset)
                 :prefer-next-line (eq affinity :next)))
          (when y
            ;; 这一趟用的目标列：上下移动记住的 x（goal column），否则光标当前位置。
            (let ((desired-x (or goal-x caret-x)))
            ;; 光标在块里：先按块自己的行盒走（见 %DOCUMENT-SURFACE-MOVE-BLOCK-ROW），
            ;; 走不动才落到下面按顶层行走的逻辑 —— 那是「离开这一块」。光标停在块
            ;; **起点**上（路径长度 1，点目录左边的空白就会这样）同样算「在块里」，
            ;; 否则第一下 ↓ 就整块跳过（用户 2026-11-30 报「依然不行」就是这一格）。
            (when (or (> (length path) 1)
                      (and document
                           (< index (doc:document-node-count document))
                           (eq (doc:node-kind (doc:document-node-at document index))
                               :block)))
              (multiple-value-bind (block-path block-offset block-x block-side)
                  (%document-surface-move-block-row
                   document layout path y desired-x direction)
                (when block-path
                  (let ((position (doc:make-document-position-path
                                   block-path block-offset)))
                    (return-from %document-surface-move-display-row
                      (values (doc:document-position-index position)
                              (doc:document-position-offset position)
                              block-side position block-x))))))
            ;; **按「行」走，不按像素凑**：光标格的 ascent/descent 未必等于行高（折叠行里
            ;; 图标、标题、摘要的盒子高度各不相同），拿它去加会落在本行内部 —— 方向键就
            ;; 变成在本行里横着跳（用户 2026-11-02 报「在折叠行按上下不是到上下行，而是
            ;; 在行内跳转」）。行与行之间还可能有空行留下的缝，所以直接取**相邻的行盒**，
            ;; 不用 `LAYOUT-LINE-AT-Y` 去猜。
            (let* ((lines (eikonal.typesetting:layout-lines layout))
                   (count (length lines))
                   (here (loop for i below count
                               when (= (eikonal.typesetting:line-box-y (aref lines i)) y)
                                 return i)))
              (if (null here)
                  ;; 光标 y 对不上任何一行（版面和位置对不上）：交给调用方退回按节点走。
                  nil
                  ;; 逐行往上下找**能落位的那一行**：有的行没有盒（空代码卡、只剩
                  ;; 装饰的行），`LAYOUT-POSITION-AT` 对它给 NIL —— 直接当成「走不动」
                  ;; 会让光标卡在那里下不去（用户 2026-11-03 报「卡在蓝色气泡那里无法
                  ;; 继续往下」）。所以跳过这种行，继续找下一行。
                  (let ((here2 here)
                        (found nil)
                        (found-affinity affinity)
                        (found-position nil))
                    (loop
                      (setf here2 (+ here2 (if (eq direction :up) -1 1)))
                      (when (or (minusp here2) (>= here2 count))
                        (return))
                      (let* ((line (aref lines here2))
                             (target-y (+ (eikonal.typesetting:line-box-y line)
                                          (/ (eikonal.typesetting:box-height line) 2)))
                             ;; 目标列的夹取也按盒的**实际左右沿**：右对齐的行整行在右边，
                             ;; 按 0..行宽夹会把光标甩到它的行首（用户气泡那一行尤其明显）。
                             ;;
                             ;; 两种「贴边」要分开（2026-11-05 修 f079f4f 的回归）：
                             ;;   * x 还在行内、正好等于右沿：保留 —— 上一行第 3 列落到
                             ;;     「abc」行尾就是 offset 3（CHECK-CHAT-INPUT 的多行 ↑/↓）；
                             ;;   * x 越过右沿（上一行更长）：夹到最后一个字**上**而不是
                             ;;     最后一个字**后** —— 软换行只剩「。」时，从上一行行尾按
                             ;;     下要落到句号前（offset 不变、只换一侧），见
                             ;;     CHECK-TYPESET-SURFACE 的软换行边界用例。
                             (x (%display-row-clamped-x layout line desired-x offset target-y)))
                        (multiple-value-bind (new-index new-offset)
                            (eikonal.typesetting:layout-position-at layout x target-y)
                          ;; 空行（文本里的空段落、只有行高的空行）没有任何盒，
                          ;; LAYOUT-POSITION-AT 对它给 NIL —— 但这一行**是**光标该停的
                          ;; 位置：以前直接跳过它，从「def」按一下下就落到「ghi」，
                          ;; 空行永远走不到（用户 2026-11-29 检查光标基本移动时报的）。
                          ;; 退回按行自己的起点落位，下面「单调 + 落点必须在目标行」
                          ;; 那两道校验照旧把关：块内装饰行会在 y 校验那一关被拒。
                          (unless new-index
                            (setf new-index (eikonal.typesetting:line-box-node-first line)
                                  new-offset 0))
                          (when new-index
                            ;; **方向必须单调。** 空行/装饰行没有可落位的盒时，
                            ;; LAYOUT-POSITION-AT 可能返回 (0,0) 而不是 NIL；照单全收就会
                            ;; 从文末一下跳到文首，然后在一小段里来回循环（用户
                            ;; 2026-11-24：在对话区最上方按下，光标在问题和输入之间
                            ;; 循环，最后消失）。往回跳的落点直接当这一行不可落位，
                            ;; 继续找下一行；都找不到就停在原地。
                            (let ((new-position
                                    (doc:make-document-position
                                     new-index new-offset))
                                  (current-position
                                    (doc:make-document-position
                                     index offset)))
                              ;; 目标行如果是块（聊天气泡/代码卡），
                              ;; LAYOUT-POSITION-AT 只回答块起点 offset 0；那会让
                              ;; 上下移动每次都“回行首”。LAYOUT-PATH-AT 能拿到块
                              ;; 内文字的真实路径，换成路径位置再走。先问行顶附近：
                              ;; 块的行高通常大于文字盒，行中心可能落在气泡内边距上。
                              (multiple-value-setq (new-position new-index new-offset)
                                (%display-row-path-position
                                 layout line x target-y direction
                                 new-position new-index new-offset))
                              (when (%document-surface-display-row-target-p
                                     direction current-position new-position)
                                ;; 落点必须真的落在**目标行**上：LAYOUT-POSITION-AT
                                ;; 对空行/装饰行也可能给 (0,0)，Up 时 (0,0) 在方向上是
                                ;; “合法”的，单靠单调检查拦不住；那会让光标回文首/行首
                                ;; （用户 2026-11-24）。用落点自己的 LAYOUT-CARET 反查
                                ;; y，和当前目标行不一致就继续找下一行。
                                (multiple-value-bind (cx cy ca cd boundary-p)
                                    (if (> (length (doc:document-position-path
                                                    new-position))
                                           1)
                                        (eikonal.typesetting:layout-path-caret
                                         layout
                                         (doc:document-position-path
                                          new-position)
                                         new-offset)
                                        (eikonal.typesetting:layout-caret
                                         layout new-position))
                                  (declare (ignore cx ca cd))
                                  (when (and cy
                                             (or (= cy (eikonal.typesetting:line-box-y line))
                                                 ;; 目标是块：块在顶层行表里是一整行，
                                                 ;; 块内每一行的 y 都不同，所以「落在目标
                                                 ;; 行上」要按块的行高判断，而不是行顶。
                                                 ;; 没有这一条，从块下方按「上」会被判成
                                                 ;; “没落到目标行”，一路退回块首。
                                                 (and (> (length (doc:document-position-path
                                                                  new-position))
                                                         1)
                                                      (<= (eikonal.typesetting:line-box-y line)
                                                          cy
                                                          (+ (eikonal.typesetting:line-box-y line)
                                                             (eikonal.typesetting:box-height line))))
                                                 boundary-p))
                                    ;; 落点正好是软换行边界时，看它画在目标行的哪一侧：
                                    ;; 目标行是下一行 → :NEXT（行首）；是上一行 → NIL（行尾）。
                                    (setf found-affinity
                                          (and boundary-p
                                               (/= cy (eikonal.typesetting:line-box-y line))
                                               :next))
                                    ;; 位置没变、画出来的行也没往下走：往下再前进一个字符。
                                    ;;
                                    ;; 判据必须用**带侧**的 y（`%document-surface-visual-row-y`）：
                                    ;; 边界上的同一个位置，:NEXT 一侧已经画到下一行，那算走动了，
                                    ;; 不能再前进（否则第一行行尾按 ↓ 会跳过下一行第一个字）。
                                    ;; 反过来，侧在整趟移动中被弄丢（重排/ensure 清掉）时，
                                    ;; 这里就是唯一兜底：前进之后**位置本身也要跟着换**，
                                    ;; 否则光标回到原地、再按一次还是同一个结果（用户
                                    ;; 2026-12-08 报「光标到换行的位置按下无法移动」，trace
                                    ;; 里连按 35 次全部返回同一个位置）。
                                    (when (eq direction :down)
                                      (let ((old-y (%document-surface-visual-row-y
                                                    layout
                                                    (doc:make-document-position index offset)
                                                    affinity))
                                            (new-y (%document-surface-visual-row-y
                                                    layout new-position found-affinity)))
                                        (when (and old-y new-y (<= new-y old-y))
                                          (let ((next (%document-surface-move-right
                                                       document new-position)))
                                            (when next
                                              (setf new-position next
                                                    new-index
                                                    (doc:document-position-index next)
                                                    new-offset
                                                    (doc:document-position-offset next)
                                                    found-affinity nil))))))
                                    (setf found (cons new-index new-offset)
                                          found-position new-position)
                                    (return)))))))))
                    (if found
                        (values (car found) (cdr found) found-affinity
                                found-position desired-x)
                        (values index offset affinity nil desired-x))))))))))))

