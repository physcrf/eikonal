;;; 像素 → box/position、链接/对象命中、点击与光标移动。
;;; 绘制见 DOCUMENT-SURFACE-PAINT.LISP。
(cl:in-package #:eikonal.editor.surface)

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
                          (doc:document-node-at-path document path)
                          ;; 装饰盒（公式编号等）的 NODE-INDEX 是 -1：没有节点，
                          ;; 也就没有 link 可查，别拿 -1 去 DOCUMENT-NODE-AT（会越界）。
                          (let ((index (eikonal.typesetting:text-box-node-index box)))
                            (and (>= index 0)
                                 (< index (doc:document-node-count document))
                                 (doc:document-node-at document index))))))
           (and node (getf (doc:node-attributes node) :link))))
        ((typep box 'typeset-object-box)
         ;; P2/CB1：不按 :LINK 特判——任何实现了 DOCUMENT-OBJECT-LINK-TARGET 的
         ;; 对象（链接、文献引用……）都能参与 hover/链接查询。核心泛函对普通对象
         ;; 返回 NIL，所以这里不需要认识新种类。
         (let ((object (typeset-object-box-object box)))
           (doc:document-object-link-target object)))
        (t nil)))))

(defun document-layout-has-blocks-p (layout)
  "LAYOUT 的顶层行里有没有块盒（树文档/带块的 eikon 页）。

有块时位置必须走路径（`LAYOUT-PATH-AT` / `LAYOUT-PATH-CARET`）：扁平下标只指到
顶层块，块里的单元格/代码行拿不到（UD1 1.5 第三片）。"
  (loop for line across (eikonal.typesetting:layout-lines layout)
        thereis (some (lambda (box)
                        (typep box 'eikonal.typesetting:block-box))
                      (eikonal.typesetting:line-box-boxes line))))

(defun document-surface-position-at-pixel-position (document layout x y &optional pane)
  "像素 → document 位置；块文档走路径，扁平文档走扁平下标。没有命中给 NIL。"
  (let ((x (document-surface-pane-x->layout-x x pane)))
    (if (document-layout-has-blocks-p layout)
        (multiple-value-bind (path offset)
            (eikonal.typesetting:layout-path-at layout x y)
          (when path
            (doc:document-position-from-path document path offset)))
        (multiple-value-bind (index offset)
            (eikonal.typesetting:layout-position-at layout x y)
          (when index
            (doc:make-document-position index offset))))))

(defun document-surface-position-at-pixel (pane layout x y)
  (eikonal.typesetting:layout-position-at
   layout (document-surface-pane-x->layout-x x pane) y))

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
                 (let ((left (document-surface-layout-x->pane-x
                              (eikonal.typesetting:box-x line) pane)))
                   (max left
                        (min x (+ left (eikonal.typesetting:box-width line)))))
                 y))))))))

(defun document-surface-object-box-at-pixel (layout x y &optional document)
  "LAYOUT 坐标 (X, Y) 下的对象框；返回 (values box object node-index path)。

PATH is the object's document path when DOCUMENT knows it.  A display equation
is an inline object inside a block, not a direct line box: the old line-only
scan never found it, so clicking/dragging the equation could only reach the
block path (users could not select or copy a math environment).  MAP-BOX-TREE
walks block and line boxes alike."
  (when document
    (eikonal.typesetting:map-box-tree
     layout
     (lambda (box bx by line)
       (declare (ignore line))
       (when (typep box 'typeset-object-box)
         (let ((box-x (+ bx (eikonal.typesetting:box-x box))))
           (when (and (<= box-x x)
                      (< x (+ box-x (eikonal.typesetting:box-width box)))
                      (<= by y)
                      (< y (+ by
                              (eikonal.typesetting:box-height box)
                              (eikonal.typesetting:box-depth box))))
             (let* ((object (typeset-object-box-object box))
                    (path (doc:document-object-path document object))
                    (index (if path
                               (aref path 0)
                               (let ((box-index
                                       (eikonal.typesetting:box-node-index box)))
                                 (if (>= box-index 0)
                                     box-index
                                     (or (position
                                          object
                                          (doc:document-nodes document)
                                          :key (lambda (node)
                                                 (and (eq (doc:node-kind node)
                                                          :inline-object)
                                                      (doc:node-object node)))
                                          :test #'eq)
                                         0))))))
               (return-from document-surface-object-box-at-pixel
                 (values (make-document-layout-box
                          :kind :object :node-index index
                          :object object :x box-x :y by
                          :width (eikonal.typesetting:box-width box)
                          :ascent (eikonal.typesetting:box-height box)
                          :descent (eikonal.typesetting:box-depth box))
                         object index path))))))))
  nil))

(defun document-surface-link-at (pane x y)
  "PANE 上 (X, Y) 的链接目标；没有给 NIL。"
  (let* ((session (document-surface-session pane))
         (layout (and session (document-surface-layout pane)))
         (state (and session (base:session-view-state session))))
    (when (and layout state)
      (let ((content-y (document-surface-pane-y->content-y
                        y (base:view-state-scroll state))))
        (%typeset-link-at (base:session-document session) layout
                          (document-surface-pane-x->layout-x x pane) content-y)))))

(defun document-surface-object-editable-p (pane node)
  "对象 NODE 是否可以在 PANE 里进入编辑（mode 同时允许 object.edit 与节点能力）。"
  (let ((session (document-surface-session pane)))
    (and session
         (let ((mode (base:session-mode session)))
           (and (base:mode-document-editable-p mode)
                (base:mode-allows-operation-p mode :edit-object :node node))))))

(defun document-surface-card-choice-at-pixel (layout x y)
  "X/Y（layout 坐标）落在选择框卡片的某一行时，返回该行的 :CHOICE-INDEX。"
  (loop for line across (eikonal.typesetting:layout-lines layout)
        do (let ((line-y (eikonal.typesetting:line-box-y line)))
             (dolist (box (eikonal.typesetting:line-box-boxes line))
               (when (and (typep box 'eikonal.typesetting:card-box)
                          (<= (eikonal.typesetting:box-x box) x)
                          (< x (+ (eikonal.typesetting:box-x box)
                                  (eikonal.typesetting:box-width box)))
                          (<= line-y y)
                          (< y (+ line-y
                                  (eikonal.typesetting:box-height box)
                                  (eikonal.typesetting:box-depth box))))
                 (let* ((local-y (- y line-y))
                        (geometry (eikonal.typesetting:card-box-row-geometry box))
                        (row (loop for cell across geometry
                                   for index from 0
                                   when (and (<= (car cell) local-y)
                                             (< local-y (+ (car cell) (cdr cell))))
                                     return index))
                        ;; GM1.2：优先按行里的文字盒找 :CHOICE-INDEX（长标签折行时
                        ;; 行号会漂）；找不到再退回节点侧的 :CHOICE-ROWS。
                        (hit-line
                          (find-if (lambda (child)
                                     (and (typep child 'eikonal.typesetting:line-box)
                                          (<= (eikonal.typesetting:line-box-y child)
                                              local-y)
                                          (< local-y
                                             (+ (eikonal.typesetting:line-box-y child)
                                                (eikonal.typesetting:box-height child)
                                                (eikonal.typesetting:box-depth child)))))
                                   (eikonal.typesetting:vbox-children box)))
                        (hit-text
                          (and hit-line
                               (find-if
                                (lambda (text)
                                  (and (typep text 'eikonal.typesetting:text-box)
                                       (getf (eikonal.typesetting:text-box-context text)
                                             :choice-index)))
                                (eikonal.typesetting:line-box-boxes hit-line))))
                        (choice (or (and hit-text
                                         (getf (eikonal.typesetting:text-box-context
                                                hit-text)
                                               :choice-index))
                                    (and row
                                         (cdr (assoc row
                                                     (getf (eikonal.typesetting:card-box-decorations
                                                            box)
                                                           :choice-rows)))))))
                   (when choice (return-from document-surface-card-choice-at-pixel choice))))))))

(defun focus-choice-input (pane)
  "点选择框只把键盘焦点交回迷你缓冲（提问循环正在读它），不选行。

PANE 是聊天记录 surface；读键的是 frame 的标准输入（迷你缓冲）。不抢回来，点一下
选择框焦点就落到 surface 上，后面的 ↑/↓/空格没人读。
"
  (ignore-errors
    (let* ((frame (eikonal.clim:pane-frame pane))
           (minibuffer (and frame (eikonal.clim:frame-standard-input frame)))
           (port (and frame (eikonal.clim:port frame))))
      (when (and port minibuffer)
        (setf (eikonal.clim:port-keyboard-input-focus port) minibuffer)))))

(defun %document-surface-soft-wrap-side-at-y (pane layout position y)
  "点击/拖到版面 Y 时软换行边界该用哪一侧：目标行不是默认侧 → :NEXT。

点击、拖选、方向键现在共用同一个边界/侧概念（`DOCUMENT-SURFACE-CARET-BOUNDARY-P`
对块内路径也回答真）；以前块内分支直接把侧清成 NIL，点在块里折行的下一行行首时
光标又跳回上一行行尾。
"
  (and position
       (let* ((path (doc:document-position-path position))
              (offset (doc:document-position-offset position))
              (deep (> (length path) 1))
              (caret-y (if deep
                           (nth-value 1 (eikonal.typesetting:layout-path-caret
                                         layout path offset))
                           (nth-value 1 (eikonal.typesetting:layout-caret
                                         layout position))))
              (boundary-p (if deep
                              (nth-value 4 (eikonal.typesetting:layout-path-caret
                                            layout path offset))
                              (nth-value 4 (eikonal.typesetting:layout-caret
                                            layout position))))
              (target (eikonal.typesetting:layout-line-at-y layout y)))
         (and boundary-p caret-y target
              (/= (eikonal.typesetting:line-box-y target) caret-y)
              :next))))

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
             (content-y (document-surface-pane-y->content-y y scroll))
             ;; **对象内部坐标也在 layout 坐标里**：命中测试已经把鼠标 pane-x
             ;; 换成 layout-x，本框的 X 也是 layout 的；再把未换算的 pane-x
             ;; 减一次会多出左边的 INSET（12px），点公式中间就落到右边一格
             ;; （GB1 slice 2 的回归，用户 2026-11-26 报「光标进去后不在点的
             ;; 位置」）。shift+点击的 internal 用同一份 local-x，必须一起换。
             (layout-x (document-surface-pane-x->layout-x x pane)))
        ;; 只读视图点链接直接打开；可编辑视图仍放光标/选对象，打开走 C-c C-o。
        (when (base:session-read-only-p session)
          (let ((link (document-surface-link-at pane x y)))
            (when link
              (open-link link)
              (document-surface-refresh pane)
              (return-from document-surface-click t))))
        (multiple-value-bind (box object index path)
            (document-surface-object-box-at-pixel
             layout layout-x content-y document)
          (if box
              (progn
                (when (and shift (not (document-surface-mark pane)))
                  (setf (document-surface-mark pane)
                        (base:view-state-caret state)))
                ;; SK1.3：自己收鼠标的行内对象（sketch 演示）先拿按下：记捕获、
                ;; 把光标放到对象上（键盘焦点靠它），不走选中/公式点击。
                (when (and (not shift)
                           object
                           (inline-object-mouse-p object))
                  (document-surface-start-inline-mouse
                   pane object
                   (if path
                       (doc:make-document-position-path path 0)
                       (doc:make-document-position index 0))
                   layout-x content-y
                   (document-layout-box-x box)
                   (document-layout-box-y box))
                  (document-surface-refresh pane)
                  (return-from document-surface-click t))
                (if shift
                    (let* ((local-x (- layout-x (document-layout-box-x box)))
                           (local-y (- content-y (document-layout-box-y box)))
                           (internal (and object
                                          (inline-object-position-at
                                           object local-x local-y pane))))
                      (when (and object internal)
                        (let* ((mark (document-surface-mark pane))
                               (mark-index (and mark
                                                (doc:document-position-index mark)))
                               (side (cond ((and mark-index (< mark-index index))
                                            :prefix)
                                           ((and mark-index (> mark-index index))
                                            :suffix)
                                           (t :cell))))
                          (inline-object-select-internal
                           object pane internal side)))
                      (document-surface-apply-caret
                       pane (if path
                                (doc:make-document-position-path
                                 path 0 internal)
                                (doc:make-document-position
                                 index 0 internal))
                       :refresh :full))
                    (progn
                      (setf (document-surface-mark pane) nil)
                      (if path
                          (eikonal.editor.surface:document-surface-select-object-path pane path)
                          (eikonal.editor.surface:document-surface-select-object pane index))
                      (let* ((node (if path
                                       (doc:document-node-at-path document path)
                                       (doc:document-node-at document index)))
                             (position (if path
                                           (doc:make-document-position-path path 0)
                                           (doc:make-document-position index 0))))
                        (when (and (document-surface-object-editable-p pane node)
                                   (base:session-object-at session position))
                          (with-noted-errors ()
                           (inline-object-click
                            (or object (doc:node-object node))
                            pane nil nil
                            (- layout-x (document-layout-box-x box))
                            (- content-y (document-layout-box-y box))))))))
                (document-surface-refresh pane)
                t)
              (progn
                (when (document-layout-has-blocks-p layout)
                ;; 2026-12-08：聊天里弹出的选择框不按鼠标选行。点中卡片/选项行
                ;; 只把键盘焦点交回迷你缓冲，然后把这一下吞掉（不改高亮、也不让
                ;; 点击落进下面的正文）。
                (when (document-surface-card-choice-at-pixel
                       layout layout-x content-y)
                  (focus-choice-input pane)
                  (return-from document-surface-click t))
                (let ((position (document-surface-position-at-pixel-position
                                 document layout x content-y pane)))
                  (when position
                    (when (and (not shift)
                               (let* ((path (doc:document-position-path position))
                                      (node (doc:document-node-at-path document path)))
                                 (and node
                                      (eq (doc:node-kind node) :text)
                                      (integerp (getf (doc:node-attributes node)
                                                      :choice-index)))))
                      (focus-choice-input pane)
                      (return-from document-surface-click t))
                    (unless shift
                      (setf (document-surface-mark pane) nil))
                    ;; 点击也是导航：位置/侧/选区/滚动/整块刷新走同一个
                    ;; `DOCUMENT-SURFACE-APPLY-CARET`，不再自己拼 SET-CARET + REFRESH。
                    (document-surface-apply-caret
                     pane position
                     :side (%document-surface-soft-wrap-side-at-y
                            pane layout position content-y)
                     :refresh :full)
                    (return-from document-surface-click t))))
              (multiple-value-bind (index offset)
                  (document-surface-position-at-pixel-near pane layout x content-y)
                (when index
                  (when (and shift (not (document-surface-mark pane)))
                    (setf (document-surface-mark pane)
                          (base:view-state-caret state)))
                  (unless shift
                    (setf (document-surface-mark pane) nil))
                  (let ((position (doc:make-document-position index offset)))
                    ;; 点在软换行边界上时按**点在哪一行**定侧：点下一行行首就画在
                    ;; 下一行，别又跳回上一行行尾。
                    (document-surface-apply-caret
                     pane position
                     :side (%document-surface-soft-wrap-side-at-y
                            pane layout position content-y)
                     :refresh :full))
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
             (content-y (document-surface-pane-y->content-y y scroll))
             ;; 拖选的每次 motion 都改一次光标/选区；以前这里 `REFRESH` 整块窗格，
             ;; 鼠标一动就是 70ms（用户 2026-11-30 报「复制选区的时候尤其卡顿」）。
             ;; 记下移动前的位置，下面只重画旧/新光标与它们之间的选区变化。
             (old-position (eikonal.editor.surface:document-surface-caret pane))
             (old-rect (document-surface-caret-rect pane))
             (old-mark (document-surface-mark pane))
             (old-selection (eikonal.editor.surface:document-surface-selection pane)))
        (if (document-layout-has-blocks-p layout)
            (let* ((layout-x (document-surface-pane-x->layout-x x pane))
                   (object-hit
                     (multiple-value-list
                      (document-surface-object-box-at-pixel
                       layout layout-x content-y document))))
              (destructuring-bind (box object index path)
                  (if (first object-hit) object-hit
                      (list nil nil nil nil))
                (declare (ignore index object))
                (when box
                  ;; Dragging across an object selects the **whole** object:
                  ;; internal cell endpoints are for Shift+click / in-formula
                  ;; editing.  A whole-object range is what copy needs, and
                  ;; it keeps a drag that starts inside an equation from
                  ;; collapsing to an empty range (copy then pushed nothing).
                  (let* ((anchor (document-surface-drag-anchor pane))
                         (start (if path
                                    (doc:make-document-position-path path 0)
                                    (doc:make-document-position
                                     (document-layout-box-node-index box) 0)))
                         (end (if path
                                  (doc:make-document-position-path
                                   (eikonal.editor.surface:%document-path-after-node path) 0)
                                  (doc:make-document-position
                                   (1+ (document-layout-box-node-index box)) 0))))
                    (cond
                      ((doc:position<= anchor start)
                       (setf (document-surface-mark pane) anchor)
                       (document-surface-apply-caret
                        pane end :refresh :none :ensure nil))
                      ((doc:position<= end anchor)
                       (setf (document-surface-mark pane) start)
                       (document-surface-apply-caret
                        pane anchor :refresh :none :ensure nil))
                      (t
                       (setf (document-surface-mark pane) start)
                       (document-surface-apply-caret
                        pane end :refresh :none :ensure nil)))
                    (document-surface-repaint-drag-move
                     pane old-position old-rect scroll old-mark old-selection)
                    (return-from document-surface-drag-to t))))
              (let ((position (document-surface-position-at-pixel-position
                               document layout x content-y pane)))
                (when position
                  ;; A drag that started inside a block object and left it
                  ;; must not keep a nested path as its start: the fragment
                  ;; code only knows top-level block starts.  Promote the
                  ;; anchor to the block's top-level node.
                  (let* ((anchor (document-surface-drag-anchor pane))
                         (anchor-path (doc:document-position-path anchor))
                         (anchor-node (and (> (length anchor-path) 1)
                                           (doc:document-node-at-path
                                            document anchor-path))))
                    (when (and anchor-node
                               (eq (doc:node-kind anchor-node) :inline-object))
                      (setf anchor
                            (doc:make-document-position
                             (aref anchor-path 0) 0)))
                    ;; **SETF 必须在 LET* 里面**：以前它写在 LET* 外，ANCHOR 在这里
                    ;; 未绑定，鼠标在带块页面上拖选会报「The variable
                    ;; EIKONAL.EDITOR.BASE::ANCHOR is unbound」，整个拖选失败
                    ;;（2026-11-30 用户窗口实测）。
                    (setf (document-surface-mark pane) anchor)
                    (document-surface-apply-caret
                     pane position
                     :side (%document-surface-soft-wrap-side-at-y
                            pane layout position content-y)
                     :refresh :none :ensure nil))
                  (document-surface-repaint-drag-move
                   pane old-position old-rect scroll old-mark old-selection)
                  t)))
            (multiple-value-bind (index offset)
                (document-surface-position-at-pixel-near pane layout x content-y)
              (when index
                (setf (document-surface-mark pane)
                      (document-surface-drag-anchor pane))
                (let ((position (doc:make-document-position index offset)))
                  (document-surface-apply-caret
                   pane position
                   :side (%document-surface-soft-wrap-side-at-y
                          pane layout position content-y)
                   :refresh :none :ensure nil))
                (document-surface-repaint-drag-move
                 pane old-position old-rect scroll old-mark old-selection)
                t)))))))
