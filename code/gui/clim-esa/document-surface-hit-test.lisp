;;; 像素 → box/position、链接/对象命中、点击与光标移动。
;;; 绘制见 DOCUMENT-SURFACE-PAINT.LISP。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 命中与点击
;;; ---------------------------------------------------------------------------

(defun %typeset-box-at (layout x y)
  "LAYOUT 坐标下的盒 (values box line)；没有 NIL。"
  (let ((line (eikonal.typesetting:layout-line-at-y layout y)))
    (when line
      (dolist (box (eikonal.typesetting:line-box-boxes line))
        (when (and (<= (eikonal.typesetting:box-x box) x)
                   (< x (+ (eikonal.typesetting:box-x box)
                           (eikonal.typesetting:box-width box))))
          (return-from %typeset-box-at (values box line)))))
    nil))

(defun %typeset-link-at (document layout x y)
  (multiple-value-bind (box line) (%typeset-box-at layout x y)
    (declare (ignore line))
    (when box
      (cond
        ((eikonal.typesetting:text-box-p box)
         (let* ((index (eikonal.typesetting:text-box-node-index box))
                (node (and (< index (eikonal.document:document-node-count document))
                           (eikonal.document:document-node-at document index))))
           (and node (getf (eikonal.document:node-attributes node) :link))))
        ((typep box 'typeset-object-box)
         (let ((object (typeset-object-box-object box)))
           (and (eq (eikonal.document:document-object-kind object) :link)
                (eikonal.document:document-object-link-target object))))
        (t nil)))))

(defun document-surface-position-at-pixel (pane layout x y)
  (declare (ignore pane))
  (eikonal.typesetting:layout-position-at
   layout (- x +document-surface-inset+) y))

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
                    (document-surface-set-caret
                     pane (eikonal.document:make-document-position index 0))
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
                          (ignore-errors
                           (inline-object-click
                            (eikonal.document:node-object node)
                            pane nil nil
                            (- x (document-layout-box-x box))
                            (- content-y (document-layout-box-y box))))))))
                (document-surface-refresh pane)
                t)
              (multiple-value-bind (index offset)
                  (document-surface-position-at-pixel pane layout x content-y)
                (when index
                  (when (and shift (not (document-surface-mark pane)))
                    (setf (document-surface-mark pane)
                          (base:view-state-caret state)))
                  (unless shift
                    (setf (document-surface-mark pane) nil))
                  (document-surface-set-caret
                   pane (eikonal.document:make-document-position index offset))
                  (document-surface-refresh pane)
                  t))))))))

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
      (t (values index offset)))))

(defun %document-surface-move-display-row (pane direction)
  "光标上下移一个**显示行**（软换行之后的视觉行），尽量保持横向位置。

和编辑区那条 DISPLAY-ROW-NEIGHBOR（BASE/MOTION-TABLE.LISP）是同一套几何：先问版面光标
在哪一行的哪个像素，往上一像素（上一行）或下一行的行高（下一行），再问那个像素落在哪个
(index, offset)。

以前这里按**节点**上下移：一条消息的正文是一串 run，按一下只挪几个字、常常还停在同一
显示行上，看上去就是「方向键不管用」（用户 2026-11-02 报「光标在聊天框（输入框上面）
时无法移动」）。目标行比当前行短时贴到它的行尾，不因为 x 越界就原地不动。"
  (let* ((layout (document-surface-layout pane))
         (caret (document-surface-caret pane)))
    (when (and layout caret)
      (let ((index (eikonal.document:document-position-index caret))
            (offset (eikonal.document:document-position-offset caret)))
        (multiple-value-bind (x y ascent descent)
            (eikonal.typesetting:layout-caret
             layout (eikonal.document:make-document-position index offset))
          (when y
            (let* ((target-y (ecase direction
                               (:down (+ y ascent descent))
                               (:up (1- y))))
                   (line (eikonal.typesetting:layout-line-at-y layout target-y)))
              (when line
                ;; 目标行比当前行短：把 X 夹到那一行的宽度里，别因为越界就原地不动。
                (let* ((width (eikonal.typesetting:box-width line))
                       (x (min x (max 0 (1- width)))))
                  (multiple-value-bind (new-index new-offset)
                      (eikonal.typesetting:layout-position-at layout x target-y)
                    (and new-index (values new-index new-offset))))))))))))

(defun document-surface-caret-rect (pane)
  "光标块在窗格坐标里的矩形（四周留 2 像素余量）；算不出来给 NIL。"
  (let* ((layout (document-surface-layout pane))
         (caret (and layout (document-surface-caret pane)))
         (session (and caret (document-surface-session pane)))
         (state (and session (base:session-view-state session))))
    (when (and layout caret state)
      (multiple-value-bind (x y ascent descent)
          (eikonal.typesetting:layout-caret layout caret)
        (when (and x y)
          (let* ((scroll (base:view-state-scroll state))
                 (draw-y (- +document-surface-inset+ scroll))
                 (top (+ y draw-y))
                 ;; 宽度和 DRAW-CARET 用同一份：字符格宽优先（汉字两格），取不到才退回
                 ;; 一个空格宽；算小了会留下半块旧光标。
                 (width (or (multiple-value-bind (cell-width character style)
                                (document-surface-caret-cell
                                 layout
                                 (eikonal.document:document-position-index caret)
                                 (eikonal.document:document-position-offset caret))
                              (declare (ignore character style))
                              (and cell-width (plusp cell-width) cell-width))
                            (ignore-errors
                              (eikonal.clim:stream-character-width pane #\Space))
                            8))
                 (height (+ ascent descent)))
            (eikonal.clim:make-bounding-rectangle (- x 2) (- top 2)
                                                 (+ x width 2) (+ top height 2))))))))

(defun repaint-pane-rects (pane display-function &rest rects)
  "只重画 RECTS 覆盖的那几块（PANE 坐标）；NIL 跳过。

不走 REPAINT-SHEET / DISPATCH-REPAINT：那条路对**普通 pane** 在这棵树上不通
（`repaint-sheet` 的 :around 要求 sheet 自己带镜像，pane 只有顶层有；实测重画 0 次）。
这里自己做：把介质裁剪到这个小区域，跑一遍显示函数，端口就只上传这一块。
光标移动因此从「整块 5~16ms」降到「两块小矩形 ~1ms」。

显示函数在 `:record nil` 下跑：重画是**画**，不是重新记录输出历史；否则每移动一次
光标、每播一帧动画都会往输出历史里再塞一份 presentation，越积越多。"
  (let ((region (reduce (lambda (a b) (if a (eikonal.clim:region-union a b) b))
                        (remove nil rects))))
    (when region
      (let ((medium (ignore-errors (eikonal.clim:sheet-medium pane))))
        (when medium
          (eikonal.clim:with-sheet-medium (medium pane)
            (let ((old-clip (eikonal.clim:medium-clipping-region medium)))
              (unwind-protect
                   (progn
                     (setf (eikonal.clim:medium-clipping-region medium) region)
                     (flet ((draw ()
                              (eikonal.clim:with-output-buffered (pane)
                                (funcall display-function
                                         (eikonal.clim:pane-frame pane)
                                         pane))))
                       (if (eikonal.clim:output-recording-stream-p pane)
                           (eikonal.clim:with-output-recording-options
                               (pane :record nil :draw t)
                             (draw))
                           (draw))))
                (setf (eikonal.clim:medium-clipping-region medium) old-clip)))))))))

(defun document-surface-repaint-rect (pane &rest rects)
  "只重画 RECTS 覆盖的那几块（PANE 坐标）；NIL 跳过。见 REPAINT-PANE-RECTS。"
  (apply #'repaint-pane-rects pane #'document-surface-display rects))

(defun document-surface-move-caret (pane direction)
  "按 DIRECTION（:LEFT / :RIGHT / :UP / :DOWN）移动光标；有 mark 时同步选区。

上下走**显示行**（见 %DOCUMENT-SURFACE-MOVE-DISPLAY-ROW），左右走字符；没有版面的
时候上下退回按节点移动。"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (caret (document-surface-caret pane)))
    (when (and document caret)
      (let ((index (eikonal.document:document-position-index caret))
            (offset (eikonal.document:document-position-offset caret)))
        (multiple-value-bind (new-index new-offset)
            ;; **不能写成 (or (…多值…) (ecase …))**：OR 只保留第一个值（其余变 NIL），
            ;; 于是 make-document-position 收到 NIL 偏移，整条命令直接报错、光标不动。
            (if (member direction '(:up :down))
                (multiple-value-bind (row-index row-offset)
                    (%document-surface-move-display-row pane direction)
                  (if row-index
                      (values row-index row-offset)
                      (ecase direction
                        (:up (%document-surface-move-up document index offset))
                        (:down (%document-surface-move-down document index offset)))))
                (ecase direction
                  (:left (%document-surface-move-left document index offset))
                  (:right (%document-surface-move-right document index offset))))
          (let* ((session-state (base:session-view-state session))
                 (old-rect (document-surface-caret-rect pane))
                 (old-scroll (base:view-state-scroll session-state)))
            (document-surface-set-caret
             pane (eikonal.document:make-document-position new-index new-offset))
            (document-surface-ensure-caret-visible pane)
            ;; 滚动没变时只重画新旧两块光标（整块重画一次 5~16ms，按键就卡）；
            ;; 滚动变了（翻页跟着走）才整块重画。
            (if (and old-rect (= old-scroll (base:view-state-scroll session-state)))
                (document-surface-repaint-rect
                 pane old-rect (document-surface-caret-rect pane))
                (document-surface-refresh pane)))
          (values new-index new-offset))))))

