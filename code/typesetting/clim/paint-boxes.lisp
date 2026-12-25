;;;; typeset 盒的叶子绘制与结构遍历（paint.lisp 的后半，文件大小棘轮拆分）。
;;;;
;;;; 这里放：presentation 钩子、叶子泛型（text/object/piece）、结构盒的
;;;; PAINT-BOX 方法、以及 PAINT-TYPESET-LAYOUT。盒/painter 的定义在 paint.lisp。
(cl:in-package #:eikonal.typesetting.clim)

;;; ---------------------------------------------------------------------------
;;; Presentation hooks (GUI-only; export leaves the defaults).
;;; ---------------------------------------------------------------------------

(defgeneric call-with-typeset-presentation-scope (thunk)
  (:documentation
   "在「一次绘制」的 presentation 作用域里调用 THUNK。

GUI 在这里绑一个共享 handle 缓存（同一节点的多个盒段共用一个 handle）；导出层
默认什么都不绑，也不为 presentation 付代价。")
  (:method (thunk)
    (funcall thunk)))

(defgeneric note-typeset-text-presentation (painter box x1 y1 x2 y2)
  (:documentation "画完一个 text-box 后记录节点 presentation；导出层默认不记。")
  (:method (painter box x1 y1 x2 y2)
    (declare (ignore painter box x1 y1 x2 y2))
    nil))

(defgeneric note-typeset-block-presentation (painter box x y width height)
  (:documentation "画块框前记录整块 presentation；导出层默认不记。")
  (:method (painter box x y width height)
    (declare (ignore painter box x y width height))
    nil))

(defgeneric note-typeset-object-presentation (painter box x1 y1 x2 y2)
  (:documentation "画行内对象前记录 presentation（根盒 + 子式盒）；导出层默认不记。")
  (:method (painter box x1 y1 x2 y2)
    (declare (ignore painter box x1 y1 x2 y2))
    nil))

;;; ---------------------------------------------------------------------------
;;; Leaf painting (backend-specific)
;;; ---------------------------------------------------------------------------

(defvar *text-background-runs* nil
  "当前行直接文字盒的底色分组表：段首盒 → (宽 ascent descent)，其余盒 → `:CONTINUE`。

`PAINT-TYPESET-TEXT` 只在段首盒画一次整段底色；不分组时，一个字一个盒的圆角底色
会在每个字边界各画一次圆角，chip 与选中行看起来像一串小方块。NIL 表示这一行没
绑定分组表（嵌套结构里的文字仍按单盒画）。")

(defvar *paint-row-width* nil
  "当前行从 PAINTER 原点起可用的宽度（像素）；NIL 表示不画整行底色。

清单的一行要铺满窗格，但缓冲区里的一行只是文字，字墙顶不满的地方没有盒子可画。
绘制时由调用方（`PAINT-TYPESET-LAYOUT` 与 document surface 的段落录制）把可用宽
绑进来，`PAINT-TYPESET-ROW-BACKGROUND` 才能把底色画到整行右沿。")

(defun text-box-background-key (box)
  "文字盒的底色分组键：墨、显式圆角/内缩、行内代码标志、抬升。

只把会改变底色外观的显式属性放进键；行内代码的圆角/内缩由运行时的 ascent 算，
不在键里，混排文字才不会被拆成多个 chip。"
  (let* ((context (eikonal.typesetting:text-box-context box))
         (ink (getf context :background-ink)))
    (when ink
      (list ink
            (getf context :background-radius)
            (getf context :background-inset)
            (and (getf context :code)
                 (not (getf context :code-block)))
            (eikonal.typesetting:text-box-rise box)))))

(defun text-box-background-parts (box &key (ascent
                                            (eikonal.typesetting:text-box-ascent
                                             box)))
  "文字盒的底色 (values 墨 圆角 内缩)；ASCENT 可给整段底色的最大 ascent。"
  (let* ((context (eikonal.typesetting:text-box-context box))
         (ink (getf context :background-ink))
         (inline-code (and (getf context :code)
                           (not (getf context :code-block))))
         (chip-height (and inline-code ascent))
         (chip-radius (and chip-height (max 3 (round chip-height 6))))
         (chip-inset (and chip-height (max 3 (round chip-height 14)))))
    (values ink
            (or (getf context :background-radius) chip-radius)
            (or (getf context :background-inset) chip-inset))))

(defgeneric paint-typeset-text (painter box x baseline)
  (:documentation
   "把 TEXT-BOX 画在 PAINTER 的 (X, BASELINE) 上；LASER/CLIM 后端有默认实现。")
  (:method ((painter typeset-painter) (box eikonal.typesetting:text-box) x baseline)
    (let* ((stream (typeset-painter-stream painter))
           (style (eikonal.typesetting:text-box-style box))
           (context (eikonal.typesetting:text-box-context box))
           (rise (eikonal.typesetting:text-box-rise box))
           (ink (or (eikonal.typesetting:text-box-ink box)
                    (getf context :ink)))
           (entry (and *text-background-runs*
                       (gethash box *text-background-runs*))))
      ;; 底色：分组表里的段首盒画整段，其余盒跳过；不在表里的（嵌套结构、没有
      ;; 绑定分组表的路径）仍按单盒画。跳过的盒子由同一行里较早的段首盒盖住了。
      (unless (eq entry :continue)
        (if (consp entry)
            (destructuring-bind (width ascent descent) entry
              (multiple-value-bind (background radius inset)
                  (text-box-background-parts box :ascent ascent)
                (draw-text-background stream x
                                      (- (- baseline rise) ascent)
                                      (+ (- baseline rise) descent)
                                      width background radius inset)))
            (multiple-value-bind (background radius inset)
                (text-box-background-parts box)
              (draw-text-background stream x
                                    (- baseline rise
                                       (eikonal.typesetting:text-box-ascent box))
                                    (+ (- baseline rise)
                                       (eikonal.typesetting:text-box-descent box))
                                    (eikonal.typesetting:box-width box)
                                    background radius inset))))
      (render-text stream
                   (eikonal.typesetting:text-box-string box)
                   x (- baseline rise)
                   :text-style style
                   :ink ink
                   :presentation (getf context :presentation)
                   :strikethrough (getf context :strikethrough)
                   :underline (getf context :underline)
                   :width (eikonal.typesetting:box-width box)
                   :ascent (eikonal.typesetting:text-box-ascent box)
                   :descent (eikonal.typesetting:text-box-descent box))
      box)))

(defgeneric draw-typeset-inline-object (object stream x baseline ascent)
  (:documentation
   "在 typeset 盒里画一个行内对象。GUI 特化成 PRESENT-INLINE-OBJECT（记录 + 绘制）；
导出设备上的流不记录 presentation，于是同一条路径只画。")
  (:method (object stream x baseline ascent)
    (draw-inline-object object stream x baseline ascent)))

(defgeneric paint-typeset-object (painter box x baseline)
  (:documentation
   "画一个行内对象盒（整对象）。默认走 CLIM 的 `DRAW-INLINE-OBJECT`。")
  (:method ((painter typeset-painter) (box typeset-object-box) x baseline)
    (let ((object (typeset-object-box-object box)))
      (call-with-image-auto-fit
       (eikonal.typesetting:box-width box)
       (lambda ()
         (draw-typeset-inline-object object (typeset-painter-stream painter)
                                     x baseline
                                     (eikonal.typesetting:box-height box))))
      box)))

(defgeneric paint-typeset-piece (painter box x baseline)
  (:documentation
   "画一个断点单元盒。默认走 CLIM 的 `PAINT-INLINE-OBJECT-PIECE`。")
  (:method ((painter typeset-painter) (box typeset-object-piece-box) x baseline)
    (paint-inline-object-piece (typeset-object-piece-box-object box)
                               (typeset-object-piece-box-piece box)
                               (typeset-painter-stream painter)
                               x baseline
                               (eikonal.typesetting:box-height box))
    box))

;;; ---------------------------------------------------------------------------
;;; Structural box methods
;;; ---------------------------------------------------------------------------

(defmethod eikonal.typesetting:paint-box
    ((painter typeset-painter) (box eikonal.typesetting:text-box))
  (let* ((x (+ (typeset-painter-x painter)
               (eikonal.typesetting:box-x box)))
         (baseline (typeset-painter-baseline painter)))
    (paint-typeset-text painter box x baseline)
    ;; One record per painted text box, never one per character.  The box may
    ;; be a wrapped line of a longer run; all its boxes share one handle (the
    ;; path is the node, the handle cache is per paint).
    (note-typeset-text-presentation
     painter box x (- baseline (eikonal.typesetting:box-height box))
     (+ x (eikonal.typesetting:box-width box))
     (+ baseline (eikonal.typesetting:box-depth box)))
    box))

(defmethod eikonal.typesetting:paint-box
    ((painter typeset-painter) (box typeset-object-box))
  (let* ((x (+ (typeset-painter-x painter)
               (eikonal.typesetting:box-x box)))
         (baseline (typeset-painter-baseline painter)))
    ;; **先记录 presentation，再画对象。** GUI 的记录用背景色描边给 record 一个
    ;; extent；描边若在对象之后，会正好压在 baseline 上，把对象最下面一行擦掉
    ;; （用户 2026-11-24）。对象最后画，所有描边都在它下面。
    (note-typeset-object-presentation
     painter box x (- baseline (eikonal.typesetting:box-height box))
     (+ x (eikonal.typesetting:box-width box))
     (+ baseline (eikonal.typesetting:box-depth box)))
    (paint-typeset-object painter box x baseline)
    (note-painted-inline-object
     (typeset-object-box-object box)
     x (- baseline (eikonal.typesetting:box-height box))
     (+ x (eikonal.typesetting:box-width box))
     (+ baseline (eikonal.typesetting:box-depth box)))
    box))

(defmethod eikonal.typesetting:paint-box
    ((painter typeset-painter) (box typeset-object-piece-box))
  (let* ((x (+ (typeset-painter-x painter)
               (eikonal.typesetting:box-x box)))
         (baseline (typeset-painter-baseline painter)))
    (note-typeset-object-presentation
     painter box x (- baseline (eikonal.typesetting:box-height box))
     (+ x (eikonal.typesetting:box-width box))
     (+ baseline (eikonal.typesetting:box-depth box)))
    (paint-typeset-piece painter box x baseline)
    (note-painted-inline-object
     (typeset-object-piece-box-object box)
     x (- baseline (eikonal.typesetting:box-height box))
     (+ x (eikonal.typesetting:box-width box))
     (+ baseline (eikonal.typesetting:box-depth box)))
    box))

(defun line-box-child-painter (painter box)
  "给行里的一个盒配上 painter：结构盒（VBOX/BLOCK-BOX/HBOX）把 painter 的 X 当自己的
左沿，自己不另加 BOX-X —— 所以调用方要先把 BOX-X 算进 painter 的 X。叶盒（文字/对象）
在自己的 PAINT-BOX 里加 BOX-X，不用动。

`%SHIFT-LINE-X` 给整行（组右对齐、段首缩进、居中）挪的位移记在盒的 BOX-X 上；少了
这一步，行里的块盒（结构化用户消息里的引用块/列表/代码块）会画回版面左缘：气泡在右、
内容贴面板左边（用户 2026-12-16 报「结构化用户消息的蓝色气泡内容左对齐到面板边界」）。"
  (if (or (typep box 'eikonal.typesetting:vbox)
          (typep box 'eikonal.typesetting:hbox))
      (typeset-painter-subpainter
       painter
       :x (+ (typeset-painter-x painter)
             (eikonal.typesetting:box-x box))
       :y (typeset-painter-y painter)
       :baseline (typeset-painter-baseline painter))
      painter))

(defun %line-row-background (line)
  "LINE 上第一个声明整行底色的文字盒，返回 (INK RADIUS INSET)；没有给 NIL。"
  (dolist (box (eikonal.typesetting:line-box-boxes line))
    (when (eikonal.typesetting:text-box-p box)
      (let ((context (eikonal.typesetting:text-box-context box)))
        (when (getf context :row-background-ink)
          (return (list (getf context :row-background-ink)
                        (getf context :row-background-radius)
                        (or (getf context :row-background-inset) 0))))))))

(defun text-background-runs-for-line (line)
  "把 LINE 里相邻、底色相同的文字盒并成一段，返回分组表；没有底色给 NIL。

表里段首盒 → (WIDTH ASCENT DESCENT)，同段其余盒 → `:CONTINUE`。字距/坐标仍按
盒自己的 x；分组只影响底色矩形，不改文字位置。"
  (let ((table (make-hash-table :test #'eq))
        (run nil)
        (any nil))
    (labels ((flush ()
               (when run
                 (setf any t
                       (gethash (getf run :first) table)
                       (list (getf run :width)
                             (getf run :ascent)
                             (getf run :descent)))
                 (dolist (box (getf run :rest))
                   (setf (gethash box table) :continue))
                 (setf run nil))))
      (dolist (box (eikonal.typesetting:line-box-boxes line))
        (let ((key (and (eikonal.typesetting:text-box-p box)
                        (text-box-background-key box))))
          (if key
              (let ((x (eikonal.typesetting:box-x box))
                    (width (eikonal.typesetting:box-width box)))
                (if (and run
                         (equal key (getf run :key))
                         ;; 中间夹了别的盒（空隙/行内对象）就不能并：底色的连续性
                         ;; 要跟着文字走，不能盖住没有底色的那一段。
                         (<= (abs (- x (+ (getf run :left)
                                          (getf run :width))))
                             0.5))
                    (setf (getf run :width) (+ (getf run :width) width)
                          (getf run :ascent)
                          (max (getf run :ascent)
                               (eikonal.typesetting:text-box-ascent box))
                          (getf run :descent)
                          (max (getf run :descent)
                               (eikonal.typesetting:text-box-descent box))
                          (getf run :rest) (cons box (getf run :rest)))
                    (progn
                      (flush)
                      (setf run
                            (list :key key
                                  :first box
                                  :left x
                                  :width width
                                  :ascent (eikonal.typesetting:text-box-ascent box)
                                  :descent (eikonal.typesetting:text-box-descent box)
                                  :rest nil)))))
              (flush))))
    (flush)
    (when any table))))

(defun %row-background-neighbor-extension (line-index line-number line)
  "LINE 上下相邻的对话行之间各补多少像素，返回 (values TOP BOTTOM)。

清单的每一行是一个段落，段间留白会把整行底色切成一条条带子。相邻两行都有整行
底色时，共用那段空白各吃一半：上面一行吃 `floor`，下面一行吃 `ceil`，两半相加
正好盖满空白（奇数像素不留缝）。中间夹着展开的子行/别的块时邻行没有底色，不补。"
  (let* ((count (eikonal.typesetting:line-index-count line-index))
         (top (eikonal.typesetting:line-box-y line))
         (bottom (+ top
                    (eikonal.typesetting:line-box-ascent line)
                    (eikonal.typesetting:line-box-descent line)))
         (previous (and (> line-number 0)
                        (eikonal.typesetting:line-index-line
                         line-index (1- line-number))))
         (next (and (< (1+ line-number) count)
                    (eikonal.typesetting:line-index-line
                     line-index (1+ line-number))))
         (above (if (and previous (%line-row-background previous))
                    (max 0 (ceiling
                            (- top
                               (+ (eikonal.typesetting:line-box-y previous)
                                  (eikonal.typesetting:line-box-ascent previous)
                                  (eikonal.typesetting:line-box-descent previous)))
                            2))
                    0))
         (below (if (and next (%line-row-background next))
                    (max 0 (floor
                            (- (eikonal.typesetting:line-box-y next) bottom)
                            2))
                    0)))
    (values above below)))

(defun paint-typeset-row-background (painter line &key line-index line-number)
  "把 LINE 的整行底色铺到 `*PAINT-ROW-WIDTH*`，画在本行所有文字之下。

几何按行盒的 ascent/descent 定上下边（`ROW-BACKGROUND-INSET` 可在上下各收几像素，
让相邻行之间留缝），X 从 PAINTER 原点铺到原点加可用宽。文字盒自己的
`:BACKGROUND-INK` 仍走相邻盒分组（chip 走这条路），整行底色不走它。"
  (let ((spec (%line-row-background line))
        (stream (typeset-painter-stream painter)))
    (when (and stream spec *paint-row-width* (plusp *paint-row-width*))
      (multiple-value-bind (above below)
          (if (and line-index line-number)
              (%row-background-neighbor-extension line-index line-number line)
              (values 0 0))
        (destructuring-bind (ink radius inset) spec
          (draw-text-background
           stream
           (typeset-painter-x painter)
           (- (typeset-painter-y painter) above)
           (+ (typeset-painter-y painter)
              (eikonal.typesetting:line-box-ascent line)
              (eikonal.typesetting:line-box-descent line)
              below)
           *paint-row-width* ink radius inset))))))

(defmethod eikonal.typesetting:paint-box
    ((painter typeset-painter) (box eikonal.typesetting:line-box))
  "块里的行：按行自己的 y/ascent 设基线，再画行内盒。

子盒（尤其是嵌套的 block-box）要拿到**这一行的 y**：块的正文行是相对块排的，
块的 y 又从行来 —— 少了这一步，嵌套块会画回版面顶部。"
  (let* ((line-y (eikonal.typesetting:line-box-y box))
         (baseline (+ (typeset-painter-y painter)
                      line-y
                      (eikonal.typesetting:line-box-ascent box)))
         (line-painter
           (typeset-painter-subpainter
            painter
            :x (typeset-painter-x painter)
            :y (+ (typeset-painter-y painter) line-y)
            :baseline baseline))
         (*text-background-runs* (text-background-runs-for-line box)))
    (paint-typeset-row-background line-painter box)
    (dolist (child (eikonal.typesetting:line-box-boxes box))
      (eikonal.typesetting:paint-box
       (line-box-child-painter line-painter child)
       child)))
  box)

(defmethod eikonal.typesetting:paint-box
    ((painter typeset-painter) (box eikonal.typesetting:hbox))
  "水平盒：子盒按自己的 X 偏移画。"
  (let ((x (typeset-painter-x painter))
        (y (typeset-painter-y painter)))
    (dolist (child (eikonal.typesetting:hbox-children box))
      (eikonal.typesetting:paint-box
       (typeset-painter-subpainter
        painter
        :x (+ x (eikonal.typesetting:box-x child))
        :y y
        :baseline (typeset-painter-baseline painter))
       child)))
  box)

(defmethod eikonal.typesetting:paint-box
    ((painter typeset-painter) (box eikonal.typesetting:vbox))
  "垂直盒：子盒按自己的 X/Y 偏移画（行盒自己管 y，别的盒用 BOX-Y）。"
  (let ((x (typeset-painter-x painter))
        (y (typeset-painter-y painter)))
    (dolist (child (eikonal.typesetting:vbox-children box))
      (let ((offset-y (if (typep child 'eikonal.typesetting:line-box)
                          0
                          (box-offset-y child))))
        (eikonal.typesetting:paint-box
         (typeset-painter-subpainter
          painter
          :x (+ x (eikonal.typesetting:box-x child))
          :y (+ y offset-y)
          :baseline (typeset-painter-baseline painter))
         child))))
  box)

(defmethod eikonal.typesetting:paint-box
    ((painter typeset-painter) (box eikonal.typesetting:block-box))
  "块：先画外框/底色（`PAINT-BLOCK-FRAME`），再按偏移画子盒。

`*PAINT-BLOCK-FRAMES*` 为 NIL 时只画子盒（聊天有自己那层卡片/表格框）。
"
  ;; 块段先记 presentation（与框是否绘制无关）：标题/表格单元格命令要指认整块，
  ;; 不依赖 `*PAINT-BLOCK-FRAMES*` 的开关。
  (let* ((x (typeset-painter-x painter))
         (y (typeset-painter-y painter))
         (width (eikonal.typesetting:box-width box))
         (height (+ (eikonal.typesetting:box-height box)
                    (eikonal.typesetting:box-depth box))))
    (when (and (plusp width) (plusp height))
      (note-typeset-block-presentation painter box x y width height)))
  (when (eikonal.typesetting:block-frame-paint-enabled-p
         (eikonal.typesetting:block-box-kind box))
    (eikonal.typesetting:paint-block-frame painter box))
  (let ((x (typeset-painter-x painter))
        (y (typeset-painter-y painter)))
    (dolist (child (eikonal.typesetting:vbox-children box))
      (let ((offset-y (if (typep child 'eikonal.typesetting:line-box)
                          0
                          (box-offset-y child))))
        ;; **块内也要按可见带剪**：代码块整块在 layout 里只占一行，外层
        ;; `%PAINT-LINE-P` 只能整行放行；不在这里过滤，240 行代码的块每按一次
        ;; 方向键都会走完所有行的 text-box 绘制（实测 4080 个/步）。带是流坐标，
        ;; 子行的顶 = 块顶 + 行自己的 Y（非行盒用 BOX-OFFSET-Y，与上面的遍历一致）。
        (let* ((child-top (+ y offset-y
                             (if (typep child 'eikonal.typesetting:line-box)
                                 (eikonal.typesetting:line-box-y child)
                                 0)))
               (child-bottom (+ child-top
                                (eikonal.typesetting:box-height child)
                                (eikonal.typesetting:box-depth child))))
          (when (or (null *paint-clip-band*)
                    (and (< child-top (cdr *paint-clip-band*))
                         (> child-bottom (car *paint-clip-band*))))
            (eikonal.typesetting:paint-box
             (typeset-painter-subpainter
              painter
              :x (+ x (eikonal.typesetting:box-x child))
              :y (+ y offset-y)
              :baseline (typeset-painter-baseline painter))
             child))))))
  box)

(defmethod eikonal.typesetting:paint-box
    ((painter typeset-painter) (box eikonal.typesetting:box))
  (declare (ignore painter box))
  nil)

;;; ---------------------------------------------------------------------------
;;; Layout traversal
;;; ---------------------------------------------------------------------------

(defun %line-holds-block-p (line)
  "LINE 里有没有块盒（表格/代码卡/引用）。"
  (some (lambda (box) (typep box 'eikonal.typesetting:block-box))
        (eikonal.typesetting:line-box-boxes line)))

(defun %paint-line-p (line clip-y0 clip-y1 whole-lines)
  "PAINT-TYPESET-LAYOUT 该不该画 LINE。

WHOLE-LINES 会跳过「底边超过 CLIP-Y1」的行，避免聊天转录下沿露出半行。但这条
规则不能用在带块盒的行上：整张表格在 layout 里就是**一行**（一个 block-box），
要求整行都放得下，比视口高的表格就会永远不画——表现是空间不够时整块空白、够了
才冒出来（用户 2026-11-10 报的）。带块的行照常画，超出部分交给介质裁剪。"
  (let* ((y (eikonal.typesetting:line-box-y line))
         (bottom (+ y
                    (eikonal.typesetting:line-box-ascent line)
                    (eikonal.typesetting:line-box-descent line))))
    (and (or (null clip-y0) (>= bottom clip-y0))
         (or (null clip-y1)
             (if (and whole-lines (not (%line-holds-block-p line)))
                 (<= bottom clip-y1)
                 (<= y clip-y1))))))

(defun paint-typeset-layout (layout stream &key (x 0) (y 0) clip-y0 clip-y1
                                          object-sink whole-lines painter)
  "在 STREAM 的 (X, Y) 画 LAYOUT；每行按自己的 baseline。

CLIP-Y0/CLIP-Y1 是 layout 坐标（line-box-y）的可见区间：给了就跳过区间外的行，
只画视口里的盒。NIL 表示不裁（基准/快照用）。OBJECT-SINK 非空时，每画一个行内
对象就用 (OBJECT X1 Y1 X2 Y2) 调一次，收集这一屏真正画到的对象。

WHOLE-LINES 为真时**跨过 CLIP-Y1 的行整行不画**：聊天转录的底边紧贴着状态行，压进
下边距的半行会被窗格裁掉、只剩顶上几像素 —— 看上去就是「末行下面一条很细的残线」
（用户 2026-10-26 报过一次，2026-11-04 又见）。下边距因此永远是白的。编辑区不要这条：
滚动时下沿露出半行是正常的。"
  (let ((*inline-object-paint-sink* object-sink)
        ;; PAINTER 是给矢量后端用的：同一份遍历，叶子由子类特化；STREAM 只在
        ;; CLIM 后端用来建根 painter。
        (root (or painter (make-typeset-painter :stream stream))))
    (call-with-typeset-presentation-scope
     (lambda ()
    (let* ((line-index (eikonal.typesetting:layout-page-line-index layout))
           (line-count (eikonal.typesetting:line-index-count line-index)))
      (multiple-value-bind (start end)
          (if (and clip-y0 clip-y1 (< clip-y0 clip-y1))
              ;; 视口范围用行索引二分，别每帧从第 0 行扫到页末。
              (eikonal.typesetting:line-index-range-in-y
               line-index clip-y0 clip-y1)
              (values 0 line-count))
        (loop for line-number from start below end
              for line = (eikonal.typesetting:line-index-line line-index line-number)
              for line-y = (eikonal.typesetting:line-box-y line)
              when (%paint-line-p line clip-y0 clip-y1 whole-lines)
                do (let ((baseline (+ y line-y
                                      (eikonal.typesetting:line-box-ascent line))))
                     ;; **Painter 的 Y 要带上这一行的 Y**：文本盒用 BASELINE，但块盒
                     ;; （代码卡/表格/引用）按 box 的绝对 Y 画；不带行 Y 的话第二行起
                     ;; 所有块都会画回版面顶部（UD1 3.2 的块框审计抓到）。
                     (let ((line-painter
                             (typeset-painter-subpainter root
                                                         :x x
                                                         :y (+ y line-y)
                                                         :baseline baseline)))
                       (let ((*paint-row-width*
                               (or (eikonal.typesetting:layout-available-width
                                    layout)
                                   (eikonal.typesetting:layout-width layout)))
                             (*text-background-runs*
                               (text-background-runs-for-line line)))
                         (paint-typeset-row-background
                          line-painter line
                          :line-index line-index :line-number line-number)
                         (dolist (box (eikonal.typesetting:line-box-boxes line))
                           (eikonal.typesetting:paint-box
                            (line-box-child-painter line-painter box) box))))))))))
  layout))
