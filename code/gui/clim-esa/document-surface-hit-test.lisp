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

(defun document-surface-gap-at-pane-pixel (pane layout x y)
  "窗格像素 (X, Y) → (values POSITION PREFIX-INDEX)；没有版面给 NIL。

CM3 T2/T3：唯一命中入口是 `LAYOUT-GAP-AT-PIXEL`；前缀命中的第二个值是字符位。
"
  (let ((hit (eikonal.typesetting:layout-gap-at-pixel
              layout
              (document-surface-pane-x->layout-x x pane)
              y)))
    (cond
      ((null hit) nil)
      ((consp hit) (values (second hit) (third hit)))
      (t (values hit nil)))))

(defun document-surface-position-at-pixel-position (document layout x y &optional pane)
  "窗格像素 → document 位置；CM3 T2/T3 只走 LAYOUT-GAP-AT-PIXEL。"
  (declare (ignore document))
  (multiple-value-bind (position prefix)
      (document-surface-gap-at-pane-pixel pane layout x y)
    (declare (ignore prefix))
    position))

(defun document-surface-position-and-prefix-at-pixel (pane x y)
  "像素 → (values position prefix)，内部经过 text-cursor；拖选路径用。"
  (multiple-value-bind (cursor prefix)
      (document-surface-cursor-at-pixel pane x y)
    (values (and cursor
                 (eikonal.focus:location-position
                  (eikonal.focus:cursor-location cursor)))
            prefix)))

(defun document-surface-position-at-pixel (pane layout x y)
  "扁平兼容入口：只回答位置（前缀停靠点取文档位置那一半）。"
  (document-surface-position-at-pixel-position nil layout x y pane))

(defun document-surface-cursor-at-pixel (pane x y)
  "PANE 上像素 (X, Y) 的 hit-test 结果，作为 text-cursor 返回（FM1.5）。

命中不到返回 NIL。cursor 的 navigable 是 session 的 document，revision 取当前值；
调用方可以把 location 交给 session/命令层，不必再自己拼 document position。
"
  (document-surface-sync-retained-history pane)
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (layout (and session (document-surface-layout pane))))
    (when (and document layout)
      (multiple-value-bind (position prefix)
          (document-surface-gap-at-pane-pixel pane layout x y)
        (when position
          (values
           (make-instance 'eikonal.focus:text-cursor
                          :location (eikonal.focus:make-location
                                     :navigable document
                                     :position position
                                     :revision (doc:document-revision document)))
           prefix))))))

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

(defun %object-hit-box (box box-x by document)
  "TYPESET 对象盒 → (values LAYOUT-BOX OBJECT ROOT-INDEX PATH)。"
  (let* ((object (typeset-object-box-object box))
         (path (doc:document-object-path document object))
         (index (if path
                    (aref path 0)
                    (let ((box-index (eikonal.typesetting:box-node-index box)))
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
    (values (make-document-layout-box
             :kind :object :node-index index
             :object object :x box-x :y by
             :width (eikonal.typesetting:box-width box)
             :ascent (eikonal.typesetting:box-height box)
             :descent (eikonal.typesetting:box-depth box))
            object index path)))

(defun document-surface-object-box-by-object (layout object)
  "LAYOUT 里 OBJECT 的对象盒（绝对 x/y）；没有 NIL。只做几何，不做命中判断。"
  (when object
    (eikonal.typesetting:map-box-tree
     layout
     (lambda (box bx by line)
       (declare (ignore line))
       (when (and (typep box 'typeset-object-box)
                  (eq (typeset-object-box-object box) object))
         (let ((box-x (+ bx (eikonal.typesetting:box-x box))))
           (return-from document-surface-object-box-by-object
             (values box box-x by))))))))

(defun document-surface-object-hit (pane layout document pane-x content-y layout-x)
  "对象命中的唯一入口（FM1.7.3）。

先走 `DOCUMENT-SURFACE-GAP-AT-PANE-PIXEL`（CM3 的唯一命中入口）：位置落在
inline-object 节点上就是对象命中 —— 文本 caret 与对象选择因此是同一个缝隙。
块里的 display 公式不在顶层 content line 上（gap 命中的是块的位置），这时才退回
对象盒几何；盒只提供矩形，不再决定“点没点中”。

返回 (values OBJECT BOX ROOT-INDEX PATH POSITION)；POSITION 是对象的 canonical
缝隙 `(path, 0)`，没有对象时全 NIL。"
  (let* ((position (document-surface-position-at-pixel-position
                    document layout pane-x content-y pane))
         (path (and position (doc:document-position-path position)))
         (node (and document path
                    ; swallow-ok: 文档命中测试的可选路径探测回落；点击仍走主路径
                    (ignore-errors (doc:document-node-at-path document path)))))
    (if (and node (eq (doc:node-kind node) :inline-object))
        (let* ((object (doc:node-object node))
               (path (doc:document-position-path position))
               (position (doc:make-document-position-path path 0)))
          (multiple-value-bind (box bx by)
              (document-surface-object-box-by-object layout object)
            (multiple-value-bind (layout-box boxed-object index boxed-path)
                (if box
                    (%object-hit-box box bx by document)
                    (values nil object (aref path 0) path))
              (declare (ignore boxed-object boxed-path))
              (values object layout-box index path position))))
        (multiple-value-bind (box object index path)
            (document-surface-object-box-at-pixel layout layout-x content-y document)
          (when box
            (values object box index path
                    (if path
                        (doc:make-document-position-path path 0)
                        (doc:make-document-position index 0))))))))

(defun document-surface-link-at (pane x y)
  "PANE 上 (X, Y) 的链接目标；没有给 NIL。"
  (let* ((session (document-surface-session pane))
         (layout (and session (document-surface-layout pane)))
         (state (and session (base:session-view-state session))))
    (when (and layout state)
      (let ((content-y (document-surface-pane-y->content-y
                        y (base:view-state-scroll state) pane)))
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
  "点选择框：FM1.2 起优先确认 :question modal binding，不抢迷你缓冲。

QUESTION-FOCUS-* 在 EIKONAL.EDITOR.CHAT 里，比本文件晚加载；这里运行时找符号，
避免 surface 编译期依赖 chat 包。没有打开的提问时保留旧回退（迷你缓冲）。
"
  ; swallow-ok: 文档命中测试的可选路径探测回落；点击仍走主路径
  (ignore-errors
    (let* ((frame (eikonal.clim:pane-frame pane))
           (package (find-package "EIKONAL.EDITOR.CHAT"))
           (active (and package (find-symbol "QUESTION-FOCUS-ACTIVE-P" package)))
           (activate (and package (find-symbol "QUESTION-FOCUS-ACTIVATE" package))))
      (if (and frame active activate
               (fboundp active) (fboundp activate)
               (funcall active frame))
          (funcall activate frame)
          (let ((minibuffer (and frame (eikonal.clim:frame-standard-input frame)))
                (port (and frame (eikonal.clim:port frame))))
            (when (and port minibuffer)
              (eikonal.clim:activate-sheet-input-focus minibuffer)))))))

(defun %document-surface-soft-wrap-side-at-y (pane layout position y)
  "点击/拖到版面 Y 时软换行边界该用哪一侧：目标行不是默认侧 → :NEXT。

CM3 T2/T3：默认侧由 `LAYOUT-LINE-INDEX` 给（边界取上一行）；点击落在下一行的
纵向带里就换成 :NEXT。"
  (declare (ignore pane))
  (when position
    (let ((line (eikonal.typesetting:layout-line-index layout position))
          (clicked nil)
          (lines (eikonal.typesetting:layout-content-lines layout)))
      (when line
        (loop for candidate across lines
              for top = (eikonal.typesetting:content-line-y candidate)
              for bottom = (+ top
                              (eikonal.typesetting:content-line-ascent candidate)
                              (eikonal.typesetting:content-line-descent candidate))
              when (<= top y bottom)
                do (setf clicked candidate)
                   (return))
        (and clicked
             (not (eq clicked line))
             (nth-value 4 (eikonal.typesetting:layout-stop-geometry layout position))
             :next)))))

(declaim (ftype (function (t t) t) frame-focus-activate-pane)
         (ftype (function (t) t) frame-focus-sync-panes))

(defun focus-editor-pane (frame pane)
  "点击分窗时把 PANE 提升为当前编辑窗格（FM1.3 第一片）。

把 PANE 换成 FRAME-MAIN-SURFACE-PANE 并更新 MAIN-SURFACE-SESSION；旧主窗格退到
EXTRA-PANES。布局 sheet 不动（只换“当前”归属），所以不会重排/闪。EDITOR-WINDOW、
FOCUS-TARGET 的 PANE 和 DOCUMENT-SURFACE-FOCUS-PANE 都从同一个槽派生，点完键/画/
行号才同源。

PORT-KEYBOARD-INPUT-FOCUS 这里是**过渡写点**：编辑区还没变成 EIKONAL.FOCUS 的
binding（FM1.3 后续），在那之前这是“点哪块编辑器，键就去哪块”的唯一入口。"
  (when (and (typep frame 'eikonal) pane)
    (let ((windows (with-noted-errors () (eikonal.clim.esa.frame:windows frame))))
      (when (member pane windows :test #'eq)
        (unless (eq pane (frame-main-surface-pane frame))
          (let ((old (frame-main-surface-pane frame)))
            (setf (frame-main-surface-pane frame) pane
                  (frame-main-surface-session frame)
                  (eikonal.editor.surface:document-surface-session pane))
            (setf (frame-main-surface-extra-panes frame)
                  (cons old (remove pane (frame-main-surface-extra-panes frame)
                                    :test #'eq)))
            ;; 两块都要重画：旧的活动光标灭掉，新的一块亮起。
            (with-noted-errors ()
              (eikonal.clim:redisplay-frame-pane frame old :force-p t))
            (with-noted-errors ()
              (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))
        (eikonal.editor.surface:focus-frame-on frame :editor)
        ;; buffer point 从活动窗格的 cursor 派生；不重新对齐的话模式行/搜索还读旧位置。
        (with-noted-errors ()
          (eikonal.editor.surface::%focus-target-sync-editor-point frame))
        ;; FM1.7.5：点击换分窗不再自己写 port focus；走 focus-target 的唯一包装。
        (eikonal.editor.base:apply-focus-target-port-focus frame)
        ;; FM2 S2：manager 记 pane 切换/history；恢复 pane 上次的 caret。
        (with-noted-errors () (frame-focus-activate-pane frame pane))
        ;; TB1：标签条/history 的「当前」是活动编辑窗格的页面；换活动窗格也要跟。
        (when (fboundp 'eikonal.editor.base:note-tab-focus-changed)
          (eikonal.editor.base:note-tab-focus-changed frame))
        t))))

(defun document-surface-click (pane x y &key shift)
  "处理 PANE 上 (X, Y) 的左键点击，返回是否消费。

对象在文本之前命中：先 SESSION-OBJECT-AT，再按 :OBJECT.EDIT 能力决定进对象编辑器
（INLINE-OBJECT-CLICK）还是只选中；点文字仍是普通光标。SHIFT 时从 mark 拉选区。
"
  (let ((frame (eikonal.clim:pane-frame pane)))
    (when frame
      (with-noted-errors () (focus-editor-pane frame pane))))
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (layout (and session (document-surface-layout pane)))
         (state (and session (base:session-view-state session))))
    (when (and document layout state)
      (let* ((scroll (base:view-state-scroll state))
             (content-y (document-surface-pane-y->content-y y scroll pane))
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
        (multiple-value-bind (object box index path position)
            (document-surface-object-hit
             pane layout document x content-y layout-x)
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
                   (or position
                       (if path
                           (doc:make-document-position-path path 0)
                           (doc:make-document-position index 0)))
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
                             (position (or position
                                           (if path
                                               (doc:make-document-position-path path 0)
                                               (doc:make-document-position index 0)))))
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
                (multiple-value-bind (cursor prefix)
                    (document-surface-cursor-at-pixel pane x content-y)
                  (when cursor
                    (let ((position (eikonal.focus:location-position
                                     (eikonal.focus:cursor-location cursor))))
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
                      ;; `DOCUMENT-SURFACE-APPLY-CARET`。
                      (document-surface-apply-caret
                       pane position
                       :prefix prefix
                       :side (and (not prefix)
                                  (%document-surface-soft-wrap-side-at-y
                                   pane layout position content-y))
                       :refresh :full)
                      (return-from document-surface-click t))))))))))))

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
             (content-y (document-surface-pane-y->content-y y scroll pane))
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
                      (document-surface-object-hit
                       pane layout document x content-y layout-x))))
              (destructuring-bind (object box index path position)
                  (if (first object-hit) object-hit
                      (list nil nil nil nil nil))
                (declare (ignore index object))
                (when box
                  ;; Dragging across an object selects the **whole** object:
                  ;; internal cell endpoints are for Shift+click / in-formula
                  ;; editing.  A whole-object range is what copy needs, and
                  ;; it keeps a drag that starts inside an equation from
                  ;; collapsing to an empty range (copy then pushed nothing).
                  ;; FM1.7.3：起点就是 cursor/gap 命中给的同一个 POSITION。
                  (let* ((anchor (document-surface-drag-anchor pane))
                         (start (or position
                                    (if path
                                        (doc:make-document-position-path path 0)
                                        (doc:make-document-position
                                         (document-layout-box-node-index box) 0))))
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
              (multiple-value-bind (position prefix)
                  (document-surface-position-and-prefix-at-pixel pane x content-y)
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
                     :prefix prefix
                     :side (and (not prefix)
                                (%document-surface-soft-wrap-side-at-y
                                 pane layout position content-y))
                     :refresh :none :ensure nil))
                  (document-surface-repaint-drag-move
                   pane old-position old-rect scroll old-mark old-selection)
                  t)))
            (multiple-value-bind (position prefix)
                (document-surface-position-and-prefix-at-pixel pane x content-y)
              (when position
                (setf (document-surface-mark pane)
                      (document-surface-drag-anchor pane))
                (document-surface-apply-caret
                 pane position
                 :prefix prefix
                 :side (and (not prefix)
                            (%document-surface-soft-wrap-side-at-y
                             pane layout position content-y))
                 :refresh :none :ensure nil)
                (document-surface-repaint-drag-move
                 pane old-position old-rect scroll old-mark old-selection)
                t)))))))
