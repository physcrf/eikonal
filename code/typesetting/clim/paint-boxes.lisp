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
           ;; 行内代码 chip：灰底比整行文字矮一点、四角圆一点；块级代码有自己的卡，
           ;; 不再套 chip。
           (inline-code (and (getf context :code)
                             (not (getf context :code-block))))
           (chip-height (and inline-code
                             (eikonal.typesetting:text-box-ascent box)))
           (chip-radius (and chip-height
                             (max 3 (round chip-height 6))))
           (chip-inset (and chip-height
                            (max 3 (round chip-height 14)))))
      (render-text stream
                   (eikonal.typesetting:text-box-string box)
                   x (- baseline rise)
                   :text-style style
                   :ink ink
                   :background-ink (getf context :background-ink)
                   :background-radius (or (getf context :background-radius)
                                          chip-radius)
                   :background-inset (or (getf context :background-inset)
                                         chip-inset)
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

(defmethod eikonal.typesetting:paint-box
    ((painter typeset-painter) (box eikonal.typesetting:line-box))
  "块里的行：按行自己的 y/ascent 设基线，再画行内盒。

子盒（尤其是嵌套的 block-box）要拿到**这一行的 y**：块的正文行是相对块排的，
块的 y 又从行来 —— 少了这一步，嵌套块会画回版面顶部。"
  (let* ((line-y (eikonal.typesetting:line-box-y box))
         (baseline (+ (typeset-painter-y painter)
                      line-y
                      (eikonal.typesetting:line-box-ascent box))))
    (dolist (child (eikonal.typesetting:line-box-boxes box))
      (eikonal.typesetting:paint-box
       (line-box-child-painter
        (typeset-painter-subpainter
         painter
         :x (typeset-painter-x painter)
         :y (+ (typeset-painter-y painter) line-y)
         :baseline baseline)
        child)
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
                       (dolist (box (eikonal.typesetting:line-box-boxes line))
                         (eikonal.typesetting:paint-box
                          (line-box-child-painter line-painter box) box)))))))))
  layout))
