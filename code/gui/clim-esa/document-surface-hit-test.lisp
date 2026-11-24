;;; 像素 → box/position、链接/对象命中、点击与光标移动。
;;; 绘制见 DOCUMENT-SURFACE-PAINT.LISP。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 命中与点击
;;; ---------------------------------------------------------------------------

(defun %typeset-box-at (layout x y)
  "LAYOUT 坐标下**最内层**的文字/对象盒 (values box line)；没有 NIL。

老写法只扫顶层行的盒：块节点（代码卡/表格单元格/引用）上线后，行里只有 block-box，
块里的链接/公式永远点不到。这里沿盒树递归（`MAP-BOX-TREE` 与绘制同源），取命中的
最深文字/对象盒 —— 块里的链接也能命中（UD1 3.5）。
"
  (let ((best nil)
        (best-line nil)
        (best-depth -1))
    (eikonal.typesetting:map-box-tree
     layout
     (lambda (box bx by line)
       (when (or (eikonal.typesetting:text-box-p box)
                 (typep box 'typeset-object-box))
         (multiple-value-bind (left top right bottom) (%box-absolute-rect box bx by)
           (when (and (<= left x right) (<= top y bottom)
                      (> (box-depth-of box) best-depth))
             (setf best box
                   best-line line
                   best-depth (box-depth-of box)))))))
    (values best best-line)))

(defun %box-absolute-rect (box x y)
  "盒的绝对矩形（LEFT TOP RIGHT BOTTOM）。"
  (values (+ x (eikonal.typesetting:box-x box))
          y
          (+ x (eikonal.typesetting:box-x box) (eikonal.typesetting:box-width box))
          (+ y (eikonal.typesetting:box-height box) (eikonal.typesetting:box-depth box))))

(defun box-depth-of (box)
  "用来在重叠的盒里挑「最内层」：文字/对象 > 行 > 块。"
  (typecase box
    (eikonal.typesetting:text-box 3)
    (typeset-object-box 3)
    (eikonal.typesetting:line-box 2)
    (eikonal.typesetting:block-box 1)
    (t 0)))

(defun %typeset-link-at (document layout x y)
  (multiple-value-bind (box line) (%typeset-box-at layout x y)
    (declare (ignore line))
    (when box
      (cond
        ((eikonal.typesetting:text-box-p box)
         (let* ((path (eikonal.typesetting:text-box-path box))
                (node (if (and path (> (length path) 1))
                          (eikonal.document:document-node-at-path document path)
                          (let ((index (eikonal.typesetting:text-box-node-index box)))
                            (and (< index (eikonal.document:document-node-count document))
                                 (eikonal.document:document-node-at document index))))))
           (and node (getf (eikonal.document:node-attributes node) :link))))
        ((typep box 'typeset-object-box)
         (let ((object (typeset-object-box-object box)))
           (and (eq (eikonal.document:document-object-kind object) :link)
                (eikonal.document:document-object-link-target object))))
        (t nil)))))

(defun document-layout-has-blocks-p (layout)
  "LAYOUT 的顶层行里有没有块盒（树文档/带块的 eikon 页）。

有块时位置必须走路径（`LAYOUT-PATH-AT` / `LAYOUT-PATH-CARET`）：扁平下标只指到
顶层块，块里的单元格/代码行拿不到（UD1 1.5 第三片）。"
  (loop for line across (eikonal.typesetting:layout-lines layout)
        thereis (some (lambda (box)
                        (typep box 'eikonal.typesetting:block-box))
                      (eikonal.typesetting:line-box-boxes line))))

(defun document-surface-position-at-pixel-position (document layout x y)
  "像素 → document 位置；块文档走路径，扁平文档走扁平下标。没有命中给 NIL。"
  (let ((x (- x +document-surface-inset+)))
    (if (document-layout-has-blocks-p layout)
        (multiple-value-bind (path offset)
            (eikonal.typesetting:layout-path-at layout x y)
          (when path
            (eikonal.document:document-position-from-path document path offset)))
        (multiple-value-bind (index offset)
            (eikonal.typesetting:layout-position-at layout x y)
          (when index
            (eikonal.document:make-document-position index offset))))))

(defun document-surface-position-at-pixel (pane layout x y)
  (declare (ignore pane))
  (eikonal.typesetting:layout-position-at
   layout (- x +document-surface-inset+) y))

(defun document-surface-position-at-pixel-near (pane layout x y)
  "像素 → 位置；点在行尾右边 / 最后一行下面时落到最近那一行的行尾。

`LAYOUT-POSITION-AT` 只在点**落在某个盒子里**时回答位置，于是窗口底下一大片空白等于点
不动 —— 对话区很高、内容很短时，点空白处什么也不会发生（用户 2026-11-02 报「鼠标点击不能
把光标移动到对话框」）。Emacs 的规矩是：行尾右边落在行尾，最后一行下面落在正文末尾。"
  (multiple-value-bind (index offset)
      (document-surface-position-at-pixel pane layout x y)
    (if index
        (values index offset)
        (let* ((lines (eikonal.typesetting:layout-lines layout))
               (count (length lines)))
          (when (plusp count)
            (let* ((first (aref lines 0))
                   (last (aref lines (1- count)))
                   (top (eikonal.typesetting:line-box-y first))
                   (bottom (+ (eikonal.typesetting:line-box-y last)
                              (eikonal.typesetting:line-box-ascent last)
                              (eikonal.typesetting:line-box-descent last)))
                   (y (min (max y top) (max top (1- bottom))))
                   (line (eikonal.typesetting:layout-line-at-y layout y)))
              (when line
                (document-surface-position-at-pixel
                 pane layout
                 ;; 夹到**这一行盒的实际左右沿**（`BOX-X` 起算），不是 0..行宽：右对齐的
                 ;; 用户气泡整行在右边，按 0..行宽夹会把点在气泡左边的点击算进正文，
                 ;; 点在气泡上反倒落空（用户 2026-11-03 报）。
                 (let ((left (+ +document-surface-inset+
                                (eikonal.typesetting:box-x line))))
                   (max left
                        (min x (+ left (eikonal.typesetting:box-width line)))))
                 y))))))))

(defun document-surface-object-box-at-pixel (layout x y &optional document)
  "LAYOUT 坐标 (X, Y) 下的对象框；返回 (values box object node-index)。"
  (when document
    (loop for line across (eikonal.typesetting:layout-lines layout)
          for line-y = (eikonal.typesetting:line-box-y line)
          do (dolist (box (eikonal.typesetting:line-box-boxes line))
               (when (typep box 'typeset-object-box)
                 (let ((box-x (+ +document-surface-inset+
                                (eikonal.typesetting:box-x box))))
                   (when (and (<= box-x x)
                              (< x (+ box-x
                                      (eikonal.typesetting:box-width box)))
                              (<= line-y y)
                              (< y (+ line-y
                                      (eikonal.typesetting:box-height box)
                                      (eikonal.typesetting:box-depth box))))
                     (let* ((object (typeset-object-box-object box))
                            (box-index (eikonal.typesetting:box-node-index box))
                            (index (if (>= box-index 0)
                                       box-index
                                       (or (position
                                            object
                                            (eikonal.document:document-nodes document)
                                            :key (lambda (node)
                                                   (and (eq (eikonal.document:node-kind node)
                                                            :inline-object)
                                                        (eikonal.document:node-object node)))
                                            :test #'eq)
                                           0))))
                       (return-from document-surface-object-box-at-pixel
                         (values (make-document-layout-box
                                  :kind :object :node-index index
                                  :object object :x box-x :y line-y
                                  :width (eikonal.typesetting:box-width box)
                                  :ascent (eikonal.typesetting:box-height box)
                                  :descent (eikonal.typesetting:box-depth box))
                                 object index)))))))))
  nil)

(defun document-surface-link-at (pane x y)
  "PANE 上 (X, Y) 的链接目标；没有给 NIL。"
  (let* ((session (document-surface-session pane))
         (layout (and session (document-surface-layout pane)))
         (state (and session (base:session-view-state session))))
    (when (and layout state)
      (let ((content-y (- y (- +document-surface-inset+
                               (base:view-state-scroll state)))))
        (%typeset-link-at (base:session-document session) layout
                          (- x +document-surface-inset+) content-y)))))

(defun document-surface-object-editable-p (pane node)
  "对象 NODE 是否可以在 PANE 里进入编辑（mode 同时允许 object.edit 与节点能力）。"
  (let ((session (document-surface-session pane)))
    (and session
         (let ((mode (base:session-mode session)))
           (and (base:mode-document-editable-p mode)
                (base:mode-allows-operation-p mode :edit-object :node node))))))

(defun document-surface-click (pane x y &key shift)
  "处理 PANE 上 (X, Y) 的左键点击，返回是否消费。

对象在文本之前命中：先 SESSION-OBJECT-AT，再按 :OBJECT.EDIT 能力决定进对象编辑器
（INLINE-OBJECT-CLICK）还是只选中；点文字仍是普通光标。SHIFT 时从 mark 拉选区。
"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (layout (and session (document-surface-layout pane)))
         (state (and session (base:session-view-state session))))
    (when (and document layout state)
      (let* ((scroll (base:view-state-scroll state))
             (draw-y (- +document-surface-inset+ scroll))
             (content-y (- y draw-y)))
        ;; 只读视图点链接直接打开；可编辑视图仍放光标/选对象，打开走 C-c C-o。
        (when (base:session-read-only-p session)
          (let ((link (document-surface-link-at pane x y)))
            (when link
              (open-link link)
              (document-surface-refresh pane)
              (return-from document-surface-click t))))
        (multiple-value-bind (box object index)
            (document-surface-object-box-at-pixel layout x content-y document)
          (declare (ignore object))
          (if box
              (progn
                (when (and shift (not (document-surface-mark pane)))
                  (setf (document-surface-mark pane)
                        (base:view-state-caret state)))
                (if shift
                    (let* ((local-x (- x (document-layout-box-x box)))
                           (local-y (- content-y (document-layout-box-y box)))
                           (internal (and object
                                          (inline-object-position-at
                                           object local-x local-y pane))))
                      (when (and object internal)
                        (let* ((mark (document-surface-mark pane))
                               (mark-index (and mark
                                                (eikonal.document:document-position-index mark)))
                               (side (cond ((and mark-index (< mark-index index))
                                            :prefix)
                                           ((and mark-index (> mark-index index))
                                            :suffix)
                                           (t :cell))))
                          (inline-object-select-internal
                           object pane internal side)))
                      (document-surface-set-caret
                       pane (eikonal.document:make-document-position
                             index 0 internal)))
                    (progn
                      (setf (document-surface-mark pane) nil)
                      (document-surface-select-object pane index)
                      (let ((node (eikonal.document:document-node-at
                                   document index)))
                        (when (and (document-surface-object-editable-p pane node)
                                   (base:session-object-at
                                    session
                                    (eikonal.document:make-document-position
                                     index 0)))
                          (with-noted-errors ()
                           (inline-object-click
                            (eikonal.document:node-object node)
                            pane nil nil
                            (- x (document-layout-box-x box))
                            (- content-y (document-layout-box-y box))))))))
                (document-surface-refresh pane)
                t)
              (progn
                (when (document-layout-has-blocks-p layout)
                (let ((position (document-surface-position-at-pixel-position
                                 document layout x content-y)))
                  (when position
                    (unless shift
                      (setf (document-surface-mark pane) nil))
                    (document-surface-set-caret pane position)
                    ;; 块内位置没有「软换行边界定侧」这一说（那是扁平折行的事）。
                    (setf (document-surface-caret-affinity pane) nil)
                    (document-surface-refresh pane)
                    (return-from document-surface-click t))))
              (multiple-value-bind (index offset)
                  (document-surface-position-at-pixel-near pane layout x content-y)
                (when index
                  (when (and shift (not (document-surface-mark pane)))
                    (setf (document-surface-mark pane)
                          (base:view-state-caret state)))
                  (unless shift
                    (setf (document-surface-mark pane) nil))
                  (document-surface-set-caret
                   pane (eikonal.document:make-document-position index offset))
                  ;; 点在软换行边界上时按**点在哪一行**定侧：点下一行行首就画在下一行，
                  ;; 别又跳回上一行行尾。
                  (setf (document-surface-caret-affinity pane)
                        (and (document-surface-caret-boundary-p pane)
                             (let ((clicked (eikonal.typesetting:layout-line-at-y
                                             layout content-y)))
                               (and clicked
                                    (/= (eikonal.typesetting:line-box-y clicked)
                                        (nth-value
                                         1 (eikonal.typesetting:layout-caret
                                            layout
                                            (eikonal.document:make-document-position
                                             index offset))))
                                    :next))))
                  (document-surface-refresh pane)
                  t)))))))))

(defun document-surface-drag-to (pane x y)
  "鼠标拖动到 (X, Y)：保持按下时的 mark，把光标移过去扩选。

块文档走路径位置（`DOCUMENT-SURFACE-POSITION-AT-PIXEL-POSITION`）；扁平文档仍用
原来的像素命中 + 软换行定侧。拖动只负责选区，不碰对象/链接。
"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (layout (and session (document-surface-layout pane)))
         (state (and session (base:session-view-state session))))
    (when (and document layout state (document-surface-drag-anchor pane))
      (let* ((scroll (base:view-state-scroll state))
             (content-y (- y (- +document-surface-inset+ scroll))))
        (if (document-layout-has-blocks-p layout)
            (let ((position (document-surface-position-at-pixel-position
                             document layout x content-y)))
              (when position
                (setf (document-surface-mark pane)
                      (document-surface-drag-anchor pane))
                (document-surface-set-caret pane position)
                (setf (document-surface-caret-affinity pane) nil)
                (document-surface-refresh pane)
                t))
            (multiple-value-bind (index offset)
                (document-surface-position-at-pixel-near pane layout x content-y)
              (when index
                (setf (document-surface-mark pane)
                      (document-surface-drag-anchor pane))
                (document-surface-set-caret
                 pane (eikonal.document:make-document-position index offset))
                (setf (document-surface-caret-affinity pane)
                      (and (document-surface-caret-boundary-p pane)
                           (let ((dragged (eikonal.typesetting:layout-line-at-y
                                           layout content-y)))
                             (and dragged
                                  (/= (eikonal.typesetting:line-box-y dragged)
                                      (nth-value
                                       1 (eikonal.typesetting:layout-caret
                                          layout
                                          (eikonal.document:make-document-position
                                           index offset))))
                                  :next))))
                (document-surface-refresh pane)
                t)))))))

;;; ---------------------------------------------------------------------------
;;; 光标移动
;;; ---------------------------------------------------------------------------

(defun %document-surface-move-left (document index offset)
  "光标左移一步；跨节点时落到前一个 run 的末尾。"
  (let* ((nodes (eikonal.document:document-nodes document))
         (node (nth index nodes)))
    (cond
      ((and node (eq (eikonal.document:node-kind node) :text) (plusp offset))
       (values index (1- offset)))
      ((plusp index)
       (let ((previous (nth (1- index) nodes)))
         (values (1- index)
                 (if (and previous
                          (eq (eikonal.document:node-kind previous) :text))
                     (length (eikonal.document:node-text previous))
                     0))))
      (t (values index offset)))))

(defun %document-surface-move-up (document index offset)
  "光标上移一个节点（聊天里就是上一条消息）；已经在开头就停住。"
  (declare (ignore offset))
  (if (plusp index)
      (values (1- index) 0)
      (values index 0)))

(defun %document-surface-move-down (document index offset)
  "光标下移一个节点；已经在末尾就停住。"
  (declare (ignore offset))
  (let ((count (eikonal.document:document-node-count document)))
    (if (< (1+ index) count)
        (values (1+ index) 0)
        (values index offset))))

(defun %document-surface-move-right (document index offset)
  "光标右移一步；跨节点时落到下一个节点的开头。"
  (let* ((nodes (eikonal.document:document-nodes document))
         (node (nth index nodes)))
    (cond
      ((and node (eq (eikonal.document:node-kind node) :text)
            (< offset (length (eikonal.document:node-text node))))
       (values index (1+ offset)))
      ((< (1+ index) (length nodes))
       (values (1+ index) 0))
      ;; 文档最后一个节点之后也是合法位置（index = node-count）。公式是页面
      ;; 唯一节点时，末尾按右键退出结构编辑后光标要落到公式**后面**；旧代码
      ;; 只在还有下一个节点时前进，于是停在公式前/对象上（用户 2026-11-24）。
      ((< index (length nodes))
       (values (length nodes) 0))
      (t (values index offset)))))

(defun %document-surface-display-row-target-p (direction current target)
  "TARGET 是不是 DIRECTION 方向上的合法落点（不能往回跳）。

`LAYOUT-POSITION-AT` 对空行/装饰行可能返回 (0,0) 而不是 NIL；如果照单全收，
从对话区文末按下就会跳到文首，再在一小段里来回循环（用户 2026-11-24）。"
  (if (eq direction :down)
      (not (eikonal.document:position< target current))
      (not (eikonal.document:position< current target))))

(defun %document-surface-move-display-row (pane direction affinity)
  "光标上下移一个**显示行**（软换行之后的视觉行），尽量保持横向位置。

和编辑区那条 DISPLAY-ROW-NEIGHBOR（BASE/MOTION-TABLE.LISP）是同一套几何：先问版面光标
在哪一行的哪个像素，往上一像素（上一行）或下一行的行高（下一行），再问那个像素落在哪个
(index, offset)。

以前这里按**节点**上下移：一条消息的正文是一串 run，按一下只挪几个字、常常还停在同一
显示行上，看上去就是「方向键不管用」（用户 2026-11-02 报「光标在聊天框（输入框上面）
时无法移动」）。目标行比当前行短时贴到它的行尾，不因为 x 越界就原地不动。

AFFINITY 是光标在软换行边界上的当前一侧；返回第三个值是新一侧。从上一行行尾往下走到
下一行行首时 offset 不变、只换一侧 —— 不再「前进一个字符」跳过下一行开头的字。"
  (let* ((layout (document-surface-layout pane))
         (caret (document-surface-caret pane)))
    (when (and layout caret)
      (let ((index (eikonal.document:document-position-index caret))
            (offset (eikonal.document:document-position-offset caret))
            (path (eikonal.document:document-position-path caret)))
        (multiple-value-bind (x y)
            (if (and path (> (length path) 1))
                (eikonal.typesetting:layout-path-caret
                 layout path offset :prefer-next-line (eq affinity :next))
                (eikonal.typesetting:layout-caret
                 layout (eikonal.document:make-document-position index offset)
                 :prefer-next-line (eq affinity :next)))
          (when y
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
                             (line-x (eikonal.typesetting:box-x line))
                             (line-width (max 0 (eikonal.typesetting:box-width line)))
                             (line-right (+ line-x line-width))
                             (x (max line-x
                                     (cond
                                       ((> x line-right) (1- line-right))
                                       ;; 目标行整体在右边（聊天用户气泡右对齐）：
                                       ;; 直接把 x 夹到行首会让上/下移动每次回行首。
                                       ;; 按字符列在当前行的偏移找回目标行里的 x。
                                       ((< x line-x)
                                        (or (multiple-value-bind (start-index start-offset)
                                                (eikonal.typesetting:layout-position-at
                                                 layout line-x target-y)
                                              (when start-index
                                                (multiple-value-bind (cx cy)
                                                    (eikonal.typesetting:layout-caret
                                                     layout
                                                     (eikonal.document:make-document-position
                                                      start-index
                                                      (+ start-offset offset)))
                                                  (declare (ignore cy))
                                                  cx)))
                                            line-x))
                                       (t (min x line-right))))))
                        (multiple-value-bind (new-index new-offset)
                            (eikonal.typesetting:layout-position-at layout x target-y)
                          (when new-index
                            ;; **方向必须单调。** 空行/装饰行没有可落位的盒时，
                            ;; LAYOUT-POSITION-AT 可能返回 (0,0) 而不是 NIL；照单全收就会
                            ;; 从文末一下跳到文首，然后在一小段里来回循环（用户
                            ;; 2026-11-24：在对话区最上方按下，光标在问题和输入之间
                            ;; 循环，最后消失）。往回跳的落点直接当这一行不可落位，
                            ;; 继续找下一行；都找不到就停在原地。
                            (let ((new-position
                                    (eikonal.document:make-document-position
                                     new-index new-offset))
                                  (current-position
                                    (eikonal.document:make-document-position
                                     index offset)))
                              ;; 目标行如果是块（聊天气泡/代码卡），
                              ;; LAYOUT-POSITION-AT 只回答块起点 offset 0；那会让
                              ;; 上下移动每次都“回行首”。LAYOUT-PATH-AT 能拿到块
                              ;; 内文字的真实路径，换成路径位置再走。先问行顶附近：
                              ;; 块的行高通常大于文字盒，行中心可能落在气泡内边距上。
                              (let ((path nil) (deep-offset nil))
                                (multiple-value-setq (path deep-offset)
                                  (eikonal.typesetting:layout-path-at
                                   layout x (1+ (eikonal.typesetting:line-box-y line))))
                                (when (or (null path) (<= (length path) 1))
                                  (multiple-value-setq (path deep-offset)
                                    (eikonal.typesetting:layout-path-at
                                     layout x target-y)))
                                (when (and path deep-offset
                                           (> (length path) 1))
                                  (let ((candidate
                                          (eikonal.document:make-document-position-path
                                           path deep-offset)))
                                    (setf new-position candidate
                                          new-index
                                          (eikonal.document:document-position-index
                                           candidate)
                                          new-offset
                                          (eikonal.document:document-position-offset
                                           candidate)))))
                              (when (%document-surface-display-row-target-p
                                     direction current-position new-position)
                                ;; 落点必须真的落在**目标行**上：LAYOUT-POSITION-AT
                                ;; 对空行/装饰行也可能给 (0,0)，Up 时 (0,0) 在方向上是
                                ;; “合法”的，单靠单调检查拦不住；那会让光标回文首/行首
                                ;; （用户 2026-11-24）。用落点自己的 LAYOUT-CARET 反查
                                ;; y，和当前目标行不一致就继续找下一行。
                                (multiple-value-bind (cx cy ca cd boundary-p)
                                    (if (> (length (eikonal.document:document-position-path
                                                    new-position))
                                           1)
                                        (eikonal.typesetting:layout-path-caret
                                         layout
                                         (eikonal.document:document-position-path
                                          new-position)
                                         new-offset)
                                        (eikonal.typesetting:layout-caret
                                         layout new-position))
                                  (declare (ignore cx ca cd))
                                  (when (and cy
                                             (or (= cy (eikonal.typesetting:line-box-y line))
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
                                          (%document-surface-move-right
                                           (base:session-document
                                            (document-surface-session pane))
                                           new-index new-offset)
                                        (setf new-index ni new-offset no)))
                                    (setf found (cons new-index new-offset)
                                          found-position new-position)
                                    (return)))))))))
                    (if found
                        (values (car found) (cdr found) found-affinity
                                found-position)
                        (values index offset affinity nil)))))))))))

(defun document-surface-caret-rect (pane)
  "光标块在窗格坐标里的矩形（四周留 2 像素余量）；算不出来给 NIL。

**坐标必须和 DOCUMENT-SURFACE-DRAW-CARET 同源**，所以这里走
DOCUMENT-SURFACE-CARET-PIXELS，而不是直接拿 LAYOUT-CARET 的 X：后者是版面坐标，少加了
左边那 `+DOCUMENT-SURFACE-INSET+` 像素的留白。差了这 12 像素，矩形就比真正画出来的方块
左移一格：重画时**新**方块被裁掉右边一截（裁剪区只到新矩形右缘），**旧**方块右边留下一条
10 像素的残影。往右移时下一个矩形恰好盖住那条残影，往左移时它留在屏幕上 —— 用户
2026-11-02 报的「从左往右没有残影，从右往左有」就是它（在此之前，不擦底让整块都留着，
方向看不出来）。"
  (let* ((layout (document-surface-layout pane))
         (caret (and layout (document-surface-caret pane)))
         (session (and caret (document-surface-session pane)))
         (state (and session (base:session-view-state session))))
    (when (and layout caret state)
      (let ((index (eikonal.document:document-position-index caret))
            (offset (eikonal.document:document-position-offset caret))
            (affinity (document-surface-caret-affinity pane)))
        (multiple-value-bind (x y ascent descent)
            (document-surface-caret-pixels pane layout index offset
                                          (eq affinity :next))
          (when (and x y)
            (let* ((scroll (base:view-state-scroll state))
                   (draw-y (- +document-surface-inset+ scroll))
                   (top (+ y draw-y))
                   ;; 宽度和 DRAW-CARET 用同一份：字符格宽优先（汉字两格），取不到才退回
                   ;; 一个空格宽；算小了会留下半块旧光标。
                   (width (or (multiple-value-bind (cell-width character style)
                                  (document-surface-caret-cell
                                   layout index offset (eq affinity :next) caret)
                                (declare (ignore character style))
                                (and cell-width (plusp cell-width) cell-width))
                              (with-noted-errors ()
                                (eikonal.clim:stream-character-width pane #\Space))
                              8))
                   (height (+ ascent descent)))
              (eikonal.clim:make-bounding-rectangle (- x 2) (- top 2)
                                                   (+ x width 2) (+ top height 2)))))))))

(defun %repaint-erase-region (pane medium region)
  "把 REGION 的包围矩形先填成窗格底色，再让调用方在上面重画。

**局域重绘必须自己擦底**：这棵树上擦底的是 HANDLE-REPAINT（`ALWAYS-REPAINT-BACKGROUND-MIXIN`
的 `:before` 方法按重绘区域铺底色），而 REPAINT-PANE-RECTS 故意绕开它（见下面）。少了这一步，
上一帧画在这个矩形里的像素就原样留在屏幕上 —— 光标每挪一格留下一个方块，正文又画在自己的
残影上，看着就是「光标滑过的地方不消失、字有重影」（用户 2026-11-02 报）。动画行内对象
缩小 / 换帧时同样会留下脏像素。

底色取介质的 `MEDIUM-BACKGROUND`，与 HANDLE-REPAINT 同源（`COMPOSE-OVER ... +BLACK+`
是那边把半透明底色变不透明的老办法）。"
  (let ((ink (or (with-noted-errors ()
                  (eikonal.clim:compose-over
                   (eikonal.clim:medium-background medium)
                   eikonal.clim:+black+))
                 eikonal.clim:+white+)))
    (multiple-value-bind (x1 y1 x2 y2)
        (eikonal.clim:bounding-rectangle* region)
      ;; 右 / 下各多要一像素：填充矩形在这个后端上是半开的（画到 X2、Y2 之前为止），
      ;; 少这一格，裁剪区右下那一列就会「没擦掉却又重画一遍」—— 正是重影。多要的那一格
      ;; 落在裁剪区外面，会被裁掉，不会涂到别处。
      (eikonal.clim:draw-rectangle* pane x1 y1 (1+ x2) (1+ y2)
                                    :filled t :ink ink))))

(defun %rect-with-margin (region margin)
  "REGION 的包围矩形四周各外扩 MARGIN 像素。

裁剪区比擦底矩形大一圈是**有意的**：擦底那一步会把边界像素（含右 / 下相邻那一列）涂成
底色，只要这些像素落在裁剪区里，显示函数就会照着版面把它们画回来；落在外面就是「擦掉
却不再画」，重画完少几个抗锯齿像素，或者反过来变成一条没擦掉的残影。实测两种各差 4 个
与 12 个像素，逐像素比对才看得出来。"
  (multiple-value-bind (x1 y1 x2 y2)
      (eikonal.clim:bounding-rectangle* region)
    (eikonal.clim:make-bounding-rectangle (- x1 margin) (- y1 margin)
                                          (+ x2 margin) (+ y2 margin))))

(defun %call-with-pane-clip (pane region thunk)
  "把 PANE 真正用来画的**那个**介质的裁剪区临时换成 REGION，再调 THUNK。

**介质要在关掉输出记录之后取**：`SHEET-MEDIUM` 对 `STANDARD-OUTPUT-RECORDING-STREAM`
有两种答案 —— 正在记录时给的是 record-context 的介质，不记录时才回落到窗格自己的介质
（见 RECORD-STREAM.LISP 里的方法）。REPAINT-PANE-RECTS 在 `:record nil` 下画，用的因此
是**后者**；以前在 `:record` 还开着的时候取介质、设裁剪区，设的却是前者 —— 裁剪区落在
一个没人画的介质上，整块重绘就把整个窗格重画了一遍：正文叠在自己的残影上，越动越粗
（用户 2026-11-02 报「文字有重影」，之前被光标残影盖住了）。"
  (let ((medium (with-noted-errors () (eikonal.clim:sheet-medium pane))))
    (if (null medium)
        (funcall thunk)
        (eikonal.clim:with-sheet-medium (medium pane)
          (let ((old-clip (eikonal.clim:medium-clipping-region medium)))
            (unwind-protect
                 (progn
                   (setf (eikonal.clim:medium-clipping-region medium) region)
                   (funcall thunk))
              (setf (eikonal.clim:medium-clipping-region medium) old-clip)))))))

(defun repaint-pane-rects (pane display-function &rest rects)
  "只重画 RECTS 覆盖的那几块（PANE 坐标）；NIL 跳过。

不走 REPAINT-SHEET / DISPATCH-REPAINT：那条路对**普通 pane** 在这棵树上不通
（`repaint-sheet` 的 :around 要求 sheet 自己带镜像，pane 只有顶层有；实测重画 0 次）。
这里自己做：把介质裁剪到这个小区域，按窗格底色擦掉这一块，再跑一遍显示函数，端口就只上传
这一块。光标移动因此从「整块 5~16ms」降到「两块小矩形 ~1ms」。

显示函数在 `:record nil` 下跑：重画是**画**，不是重新记录输出历史；否则每移动一次
光标、每播一帧动画都会往输出历史里再塞一份 presentation，越积越多。

裁剪也必须在 `:record nil` 之下设（见 %CALL-WITH-PANE-CLIP）：那之前 SHEET-MEDIUM 给的
是另一个介质，裁剪区设了等于没设。"
  ;; 裁剪区取所有矩形的**包围矩形**（而不是各块自己）：擦底与重画必须覆盖同一块区域。
  ;; 两块相距较远时光擦那两块、却把中间也重画一遍，中间就叠成重影（审计实测 84 个像素）。
  (let ((rects (remove nil rects))
        (region nil))
    (when rects
      (setf region (%rect-with-margin
                    (reduce #'eikonal.clim:region-union rects) 1)))
    (when region
      (flet ((draw ()
               (let ((*document-surface-clip-band*
                       (multiple-value-bind (x1 y1 x2 y2)
                           (eikonal.clim:bounding-rectangle* region)
                         (declare (ignore x1 x2))
                         (cons y1 y2))))
               (eikonal.clim:with-output-buffered (pane)
                 (%repaint-erase-region
                  pane (eikonal.clim:sheet-medium pane) region)
                 (funcall display-function (eikonal.clim:pane-frame pane) pane)))))
        (if (eikonal.clim:output-recording-stream-p pane)
            (eikonal.clim:with-output-recording-options
                (pane :record nil :draw t)
              (%call-with-pane-clip pane region #'draw))
            (%call-with-pane-clip pane region #'draw))))))

(defun document-surface-repaint-rect (pane &rest rects)
  "只重画 RECTS 覆盖的那几块（PANE 坐标）；NIL 跳过。见 REPAINT-PANE-RECTS。"
  (apply #'repaint-pane-rects pane #'document-surface-display rects))

(defun document-surface-move-caret (pane direction)
  "按 DIRECTION（:LEFT / :RIGHT / :UP / :DOWN）移动光标；有 mark 时同步选区。

上下走**显示行**（见 %DOCUMENT-SURFACE-MOVE-DISPLAY-ROW），左右走字符；没有版面的
时候上下退回按节点移动。

软换行边界上左右各多一站：同一个 offset 先换到下一行行首（:NEXT 一侧），再按一次才
跨过那个字 —— 否则从行尾按右会直接落到下一行末尾，中间的句号看不见（用户 2026-11-04
报）。"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (caret (document-surface-caret pane))
         (layout (document-surface-layout pane))
         (affinity (document-surface-caret-affinity pane)))
    (when (and document caret)
      (let ((index (eikonal.document:document-position-index caret))
            (offset (eikonal.document:document-position-offset caret)))
        (when (and (> (length (eikonal.document:document-position-path caret)) 1)
                   (member direction '(:left :right)))
          (let ((new-position (%document-surface-move-path-position
                               document caret direction)))
            (unless (equalp new-position caret)
              (let ((old-rect (document-surface-caret-rect pane))
                    (old-scroll (base:view-state-scroll
                                 (base:session-view-state session))))
                (document-surface-set-caret pane new-position)
                (setf (document-surface-caret-affinity pane) nil)
                ;; 有按键排队时只改模型；最后一个键会看到空队列并做最终 ensure + 重画。
                (let ((pending (document-surface-input-pending-p pane)))
                  (if pending
                      ;; 中间帧没画，OLD-RECT 不再是屏幕上那一格：记一笔，下一次整块重画。
                      (setf (document-surface-caret-repaint-deferred-p pane) t)
                      (progn
                        (document-surface-ensure-caret-visible pane)
                        (if (and old-rect
                                 (not (document-surface-caret-repaint-deferred-p pane))
                                 (null (document-surface-mark pane))
                                 (= old-scroll
                                    (base:view-state-scroll
                                     (base:session-view-state session))))
                            (document-surface-repaint-rect
                             pane old-rect (document-surface-caret-rect pane))
                            (document-surface-refresh pane)))))))
            (document-surface-caret-moved pane direction))
          (return-from document-surface-move-caret
            (values (eikonal.document:document-position-index
                     (document-surface-caret pane))
                    (eikonal.document:document-position-offset
                     (document-surface-caret pane)))))
        (multiple-value-bind (new-index new-offset new-affinity new-position)
            ;; **不能写成 (or (…多值…) (ecase …))**：OR 只保留第一个值（其余变 NIL），
            ;; 于是 make-document-position 收到 NIL 偏移，整条命令直接报错、光标不动。
            (cond
              ((member direction '(:up :down))
               (multiple-value-bind (row-index row-offset row-affinity
                                     row-position)
                   (%document-surface-move-display-row pane direction affinity)
                 (if row-index
                     (values row-index row-offset row-affinity row-position)
                     (ecase direction
                       (:up (multiple-value-bind (ni no)
                                (%document-surface-move-up document index offset)
                              (values ni no nil nil)))
                       (:down (multiple-value-bind (ni no)
                                  (%document-surface-move-down document index offset)
                                (values ni no nil nil)))))))
              ;; 边界上：右移先换到下一行行首（offset 不变），左移先换回上一行行尾。
              ((and (document-surface-caret-boundary-p pane)
                    (eq direction :right)
                    (null affinity))
               (values index offset :next))
              ((and (document-surface-caret-boundary-p pane)
                    (eq direction :left)
                    (eq affinity :next))
               (values index offset nil))
              ((eq direction :left)
               (multiple-value-bind (ni no)
                   (%document-surface-move-left document index offset)
                 ;; 左移落到边界上时画在下一行行首：从「。」后面按左，应该先回到
                 ;; 「。」前面，而不是直接跳到上一行行尾（同一处的另一半）。
                 (values ni no
                         (and layout
                              (nth-value 4
                                         (eikonal.typesetting:layout-caret
                                          layout
                                          (eikonal.document:make-document-position
                                           ni no)))
                              :next))))
              (t
               (multiple-value-bind (ni no)
                   (%document-surface-move-right document index offset)
                 (values ni no nil))))
          (let* ((session-state (base:session-view-state session))
                 (old-rect (document-surface-caret-rect pane))
                 (old-scroll (base:view-state-scroll session-state)))
            (document-surface-set-caret
             pane (or new-position
                      (eikonal.document:make-document-position
                       new-index new-offset)))
            (setf (document-surface-caret-affinity pane) new-affinity)
            (document-surface-ensure-caret-visible pane)
            ;; 滚动没变时只重画新旧两块光标（整块重画一次 5~16ms，按键就卡）；
            ;; 滚动变了（翻页跟着走）才整块重画。
            ;;
            ;; **有选区锚点时也整块重画**：那时光标一动，变的是 MARK..光标之间**整段**选区，
            ;; 只重画两块光标矩形的话旧选区留在屏幕上（选区是从光标位置推出来的，见
            ;; DOCUMENT-SURFACE-SET-CARET）。
            (if (and old-rect
                     (not (document-surface-caret-repaint-deferred-p pane))
                     (null (document-surface-mark pane))
                     (= old-scroll (base:view-state-scroll session-state)))
                (document-surface-repaint-rect
                 pane old-rect (document-surface-caret-rect pane))
                ;; 上一次移动跳了帧 / 滚动或选区变了：整块重画，残影一并清掉。
                (document-surface-refresh pane))
            (document-surface-caret-moved pane direction))
          (values new-index new-offset))))))
