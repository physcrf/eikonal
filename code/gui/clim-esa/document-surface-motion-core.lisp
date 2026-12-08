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
             (column (loop for i below count
                           when (< (- x left) (aref offsets i))
                             return i
                           finally (return (max 0 (1- count))))))
        (values (eikonal.typesetting:text-box-path text)
                (+ (eikonal.typesetting:text-box-start text) column))))))

(defun %document-surface-move-block-row (layout path y x direction)
  "光标在块里时，按**块自己的行盒**上下走一行。

块在版面里是顶层的一整行（目录、引用、代码卡、聊天气泡都是），`LAYOUT-LINES` 里只有
它这一条：不进块里走的话，从目录第一行按「下」会直接落到块后面的正文，目录整块被
当成一个原子跳过去（用户 2026-11-30 报「光标没法在目录里面移动」）。

返回 (VALUES NEW-PATH NEW-OFFSET X)；到了块的首/末行返回 NIL —— 调用方接着按顶层行
走，于是再按一次就干干净净地离开块。"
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
                  (values new-path new-offset x))))))))))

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

(defun %display-row-path-position (layout line x target-y direction
                                     new-position new-index new-offset)
  "Resolve the path/deep-offset for a candidate on LINE, if it is a block.

LAYOUT-POSITION-AT answers only the block start for a block line, which makes
up/down look like \"back to the first line\".  LAYOUT-PATH-AT returns the real
path inside the block; probe the near edge so entering a multi-line block from
below lands on its last inner line.  Answers (VALUES POSITION INDEX OFFSET);
POSITION is the original one when no deeper path was found."
                              (let ((path nil) (deep-offset nil)
                                    ;; 进入块时问目标行的**近端**：从上往下落在块顶，
                                    ;; 从下往上落在块底。多行块（目录、代码卡、聊天
                                    ;; 气泡）在顶层行表里只有一行，问「行顶附近」会让
                                    ;; 从块下方按「上」一路回到块的第一行，跨过整个
                                    ;; 目录（用户 2026-11-30 报目录进不去，这是同一条
                                    ;; 路径的另一半）。
                                    (probe-y (if (eq direction :up)
                                                 (max (eikonal.typesetting:line-box-y line)
                                                      (1- (+ (eikonal.typesetting:line-box-y line)
                                                             (eikonal.typesetting:box-height line))))
                                                 (1+ (eikonal.typesetting:line-box-y line)))))
                                (multiple-value-setq (path deep-offset)
                                  (eikonal.typesetting:layout-path-at
                                   layout x probe-y))
                                (when (or (null path) (<= (length path) 1))
                                  (multiple-value-setq (path deep-offset)
                                    (eikonal.typesetting:layout-path-at
                                     layout x target-y)))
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
              (multiple-value-bind (block-path block-offset block-x)
                  (%document-surface-move-block-row
                   layout path y desired-x direction)
                (when block-path
                  (let ((position (doc:make-document-position-path
                                   block-path block-offset)))
                    (return-from %document-surface-move-display-row
                      (values (doc:document-position-index position)
                              (doc:document-position-offset position)
                              affinity position block-x))))))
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
                                    (when (and (= new-index index) (= new-offset offset)
                                               (eq direction :down)
                                               (null found-affinity))
                                      ;; 目标行不是这条边界的下一行、位置却又没变：旧兜底 ——
                                      ;; 往下再前进一个字符，别让方向键原地不动。
                                      (multiple-value-bind (ni no)
                                          (%document-surface-move-right-flat
                                           (base:session-document
                                            (document-surface-session pane))
                                           new-index new-offset)
                                        (setf new-index ni new-offset no)))
                                    (setf found (cons new-index new-offset)
                                          found-position new-position)
                                    (return)))))))))
                    (if found
                        (values (car found) (cdr found) found-affinity
                                found-position desired-x)
                        (values index offset affinity nil desired-x))))))))))))

