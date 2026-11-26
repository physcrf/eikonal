;;;; typeset 盒的绘制。盒子已经带几何；这里只画，不再度量。
(cl:in-package #:eikonal.editor.base)

(defstruct (typeset-object-box
             (:include eikonal.typesetting:box)
             (:constructor make-typeset-object-box
                 (&key object width height depth (children nil))))
  "行内对象的盒；TYPESET 引擎只认 BOX，这里额外带 OBJECT 供绘制/命中。

CHILDREN 是对象自己给的**子盒**（K1c-2b）：公式的子式盒带 `BOX-SOURCE` 路径，
绘制/命中按它递归；没有子盒的对象（图片等）这里是 NIL。"
  (object nil :read-only t)
  (children nil :read-only t))

(defstruct (typeset-object-piece-box
             (:include typeset-object-box)
             (:constructor make-typeset-object-piece-box
                 (&key object piece width height depth)))
  "行内对象的一个断点单元盒：OBJECT 是原对象，PIECE 是对象给的局部几何 plist。

几何直接取自 PIECE 的 :WIDTH/:HEIGHT/:DEPTH，绘制走
PAINT-INLINE-OBJECT-PIECE（默认画整个对象，公式可以裁剪到 piece 的 x 范围）。"
  (piece nil :read-only t))

(defvar *inline-object-paint-sink* nil
  "绘制行内对象时的回调，参数 (OBJECT X1 Y1 X2 Y2)，坐标是当前流的坐标。

只由 PAINT-TYPESET-LAYOUT 动态绑定；文档 surface / document 窗口用它收集
「这一屏真的画了哪些动画对象」，于是滚出视口的图片不会启动重绘时钟。")

(defun note-painted-inline-object (object x1 y1 x2 y2)
  (when *inline-object-paint-sink*
    (funcall *inline-object-paint-sink* object x1 y1 x2 y2)))

(defun call-with-image-auto-fit (width thunk)
  "EIKONAL.IMAGE 已加载时，把它的 *AUTO-FIT-WIDTH* 绑成 WIDTH 再调 THUNK。

图片包是可选的，所以按包名找符号；没加载就只调 THUNK。"
  (let* ((package (find-package "EIKONAL.IMAGE"))
         (symbol (and package (find-symbol "*AUTO-FIT-WIDTH*" package))))
    (if (and symbol (boundp symbol))
        (progv (list symbol) (list width) (funcall thunk))
        (funcall thunk))))

(defgeneric inline-object-typeset-box (object &key stream width document numbering metrics)
  (:documentation
   "对象自己提供的行内盒，或 NIL（没有就落到 INLINE-OBJECT-METRICS 的 CLIM 度量）。

DOCUMENT/NUMBERING/METRICS 是可选的排版上下文（XR1 X2）：引用对象要靠文档图
解析文字，靠 METRICS 量文字盒；不关心这些键的对象忽略它们。

给「几何已经由自己的排版器算好」的对象用 —— 公式的 TeX 盒就是这样：它的宽/高/深来自
TeX，不需要（也不该）再用 CLIM 的文本度量算一遍。返回 RECTANGLE 形状的
`EIKONAL.TYPESETTING:BOX` 或 NIL。")
  (:method (object &key stream width document numbering metrics)
    (declare (ignore object stream width document numbering metrics))
    nil))

(defun inline-object-sub-boxes (object &key stream width)
  "OBJECT 自己给的子盒列表（没有就 NIL）。

只对「盒提供者返回 hbox/vbox」的对象成立（公式、将来的热点图）；子盒的
`BOX-SOURCE` 由对象自己解释（公式是子式路径）。"
  (let ((box (inline-object-typeset-box object :stream stream :width width)))
    (typecase box
      (eikonal.typesetting:hbox (eikonal.typesetting:hbox-children box))
      (eikonal.typesetting:vbox (eikonal.typesetting:vbox-children box))
      (t nil))))

(defun inline-object-sub-box-source-at (object x y &key stream width)
  "OBJECT 在局部像素 (X, Y) 处命中的子盒路径；没命中给 NIL。

X 是从对象左缘起、Y 是从对象顶部起（与 `INLINE-OBJECT-CLICK` 的局部坐标一致）。
命中判定用子盒的 x/宽/高/深（y 轴向上：top = y + height，bottom = y - depth 之类
由子盒几何自己带，这里只做矩形包含）。"
  (dolist (child (inline-object-sub-boxes object :stream stream :width width) nil)
    (let* ((left (eikonal.typesetting:box-x child))
           (right (+ left (eikonal.typesetting:box-width child)))
           (top (eikonal.typesetting:box-height child))
           (bottom (- (eikonal.typesetting:box-depth child))))
      (when (and (<= left x) (< x right)
                 (<= bottom y) (<= y top))
        (return (eikonal.typesetting:box-source child))))))

(defmethod eikonal.typesetting:typeset-node
    ((node doc:inline-object)
     (context eikonal.typesetting::typeset-context))
  (let* ((metrics (eikonal.typesetting::typeset-context-metrics context))
         (stream (and (typep metrics 'clim-metrics)
                      (clim-metrics-stream metrics)))
         (width (eikonal.typesetting::typeset-context-width context))
         (object (doc:node-object node))
         ;; 盒提供者**不看 stream 有没有**：公式的 TeX 盒在 headless 排版里也算得出来
         ;; （SCALE 跟着 stream 走，没 stream 用公式自己的缩放）。图片之类的对象还是
         ;; 落到 CLIM 度量那条（提供者默认 NIL）。
         (own-box (inline-object-typeset-box
                   object :stream stream :width width
                   :document (eikonal.typesetting::typeset-context-document context)
                   :numbering (eikonal.typesetting::typeset-context-numbering context)
                   :metrics metrics))
         (pieces (inline-object-break-pieces object :stream stream :width width)))
    (if pieces
        (mapcar (lambda (piece)
                  (make-typeset-object-piece-box
                   :object (getf piece :object object) :piece piece
                   :width (getf piece :width)
                   :height (getf piece :height)
                   :depth (getf piece :depth)))
                pieces)
    (if own-box
        (make-typeset-object-box
         :object object
         :width (eikonal.typesetting:box-width own-box)
         :height (eikonal.typesetting:box-height own-box)
         :depth (eikonal.typesetting:box-depth own-box)
         :children (typecase own-box
                     (eikonal.typesetting:hbox
                      (eikonal.typesetting:hbox-children own-box))
                     (eikonal.typesetting:vbox
                      (eikonal.typesetting:vbox-children own-box))
                     (t nil)))
        (progn
          (unless stream
            (error "行内对象需要一个 CLIM metrics 后端。"))
          (multiple-value-bind (box-width ascent descent)
              (call-with-image-auto-fit
               width
               (lambda () (inline-object-metrics object stream)))
            (make-typeset-object-box :object object
                                     :width box-width :height ascent
                                     :depth descent)))))))

(defstruct typeset-painter
  stream
  (x 0)
  (y 0)
  (baseline 0))

(defun box-offset-y (box)
  "盒在父盒里的纵向偏移：块盒有自己的 Y，其余盒靠行/父盒摆放（0）。"
  (if (typep box 'eikonal.typesetting:block-box)
      (eikonal.typesetting:block-box-y box)
      0.0))

(defmethod eikonal.typesetting:paint-box
    ((painter typeset-painter) (box eikonal.typesetting:text-box))
  (let* ((stream (typeset-painter-stream painter))
         (style (eikonal.typesetting:text-box-style box))
         (context (eikonal.typesetting:text-box-context box))
         (ink (or (eikonal.typesetting:text-box-ink box)
                  (getf context :ink)))
         (x (+ (typeset-painter-x painter)
               (eikonal.typesetting:box-x box)))
         (baseline (typeset-painter-baseline painter))
         ;; 行内代码 chip：灰底比整行文字矮一点、四角圆一点；块级代码有自己的卡，
         ;; 不再套 chip。
         (inline-code (and (getf context :code)
                           (not (getf context :code-block))))
         (chip-height (and inline-code
                           (eikonal.typesetting:box-height box)))
         (chip-radius (and chip-height
                           (max 3 (round chip-height 6))))
         (chip-inset (and chip-height
                          (max 3 (round chip-height 14)))))
    (render-text stream
                 (eikonal.typesetting:text-box-string box)
                 x baseline
                 :text-style style
                 :ink ink
                 :background-ink (getf context :background-ink)
                 :background-radius chip-radius
                 :background-inset chip-inset
                 :presentation (getf context :presentation)
                 :strikethrough (getf context :strikethrough)
                 :underline (getf context :underline)
                 :width (eikonal.typesetting:box-width box)
                 :ascent (eikonal.typesetting:box-height box)
                 :descent (eikonal.typesetting:box-depth box))
    ;; One record per painted text box, never one per character.  The box may
    ;; be a wrapped line of a longer run; all its boxes share one handle (the
    ;; path is the node, the handle cache is per paint).
    (present-node-segment stream
                          (eikonal.typesetting:text-box-path box)
                          (if (getf context :link) :link :text-run)
                          x (- baseline (eikonal.typesetting:box-height box))
                          (+ x (eikonal.typesetting:box-width box))
                          (+ baseline (eikonal.typesetting:box-depth box)))
    box))

(defun present-object-sub-boxes (stream object node-path x baseline box)
  "记录 OBJECT 的子盒 presentation（公式子式/算子）。

CHILD 的几何是相对对象左缘/基线的；NODE-PATH 指向 document 里的 inline-object
节点，子式路径放进 handle 的 :INTERNAL-PATH 参数。没有 kind/type 的子盒跳过。"
  ;; 不在 presentation 记录上下文里时，别为每个公式遍历子盒/算子盒。
  (unless (and *presentation-document*
               (eikonal.clim:output-recording-stream-p stream)
               (eikonal.clim:stream-recording-p stream))
    (return-from present-object-sub-boxes nil))
  (dolist (child (typeset-object-box-children box))
    (let ((source (eikonal.typesetting:box-source child)))
      (when source
        (let ((kind (eikonal.presentation:inline-object-sub-box-presentation-kind
                     object source)))
          (when kind
            (let ((type (eikonal.presentation:presentation-type-for-kind kind)))
              (when type
                (present-node-segment
                 stream node-path kind
                 (+ x (eikonal.typesetting:box-x child))
                 (- baseline (eikonal.typesetting:box-height child))
                 (+ x (eikonal.typesetting:box-x child)
                    (eikonal.typesetting:box-width child))
                 (+ baseline (eikonal.typesetting:box-depth child))
                 :presentation-type type
                 :parameters (list :internal-path source)))))))))
  ;; 没有 BOX-SOURCE 的额外盒（公式算子）：由对象自己的协议给出。
  (dolist (entry (eikonal.presentation:inline-object-extra-presentation-boxes
                  object :stream stream))
    (let ((kind (getf entry :kind))
          (source (getf entry :source))
          (child (getf entry :box))
          (parameters (getf entry :parameters)))
      (let ((type (eikonal.presentation:presentation-type-for-kind kind)))
        (when (and kind source child type)
          (present-node-segment
           stream node-path kind
           (+ x (eikonal.typesetting:box-x child))
           (- baseline (eikonal.typesetting:box-height child))
           (+ x (eikonal.typesetting:box-x child)
              (eikonal.typesetting:box-width child))
           (+ baseline (eikonal.typesetting:box-depth child))
           :presentation-type type
           :parameters (list* :internal-path source parameters)))))))

(defmethod eikonal.typesetting:paint-box
    ((painter typeset-painter) (box typeset-object-box))
  (let* ((stream (typeset-painter-stream painter))
         (x (+ (typeset-painter-x painter)
               (eikonal.typesetting:box-x box)))
         (baseline (typeset-painter-baseline painter))
         (object (typeset-object-box-object box))
         (path (eikonal.typesetting:box-source box)))
    ;; **先记录 presentation，再画对象。** PRESENT-NODE-SEGMENT 用背景色描边给
    ;; 记录一个 extent；描边若在对象之后，根盒和公式子式/算子盒的描边会正好压在
    ;; baseline 上，把对象最下面一行擦掉（用户 2026-11-24：`f(x)=1` 的 baseline
    ;; 有一条横杠，下面的 `sin x=1` 底行消失）。对象最后画，所有描边都在它下面。
    (when (and (vectorp path) (plusp (length path)))
      (let ((kind (eikonal.presentation:inline-object-presentation-kind object)))
        (present-node-segment
         stream path kind
         x (- baseline (eikonal.typesetting:box-height box))
         (+ x (eikonal.typesetting:box-width box))
         (+ baseline (eikonal.typesetting:box-depth box)))
        ;; 对象自己的子盒（公式子式）：只记录，不重放绘制；每条 presentation
        ;; 的 object 仍是 handle，具体子式路径在 :INTERNAL-PATH 参数里。
        (present-object-sub-boxes stream object path x baseline box)))
    (call-with-image-auto-fit
     (eikonal.typesetting:box-width box)
     (lambda ()
       (render-inline-object object stream x baseline
                             (eikonal.typesetting:box-height box))))
    (note-painted-inline-object
     object
     x (- baseline (eikonal.typesetting:box-height box))
     (+ x (eikonal.typesetting:box-width box))
     (+ baseline (eikonal.typesetting:box-depth box)))
    box))

(defmethod eikonal.typesetting:paint-box
    ((painter typeset-painter) (box eikonal.typesetting:line-box))
  "块里的行：按行自己的 y/ascent 设基线，再画行内盒。

子盒（尤其是嵌套的 block-box）要拿到**这一行的 y**：块的正文行是相对块排的，
块的 y 又从行来 —— 少了这一步，嵌套块会画回版面顶部。
"
  (let* ((stream (typeset-painter-stream painter))
         (line-y (eikonal.typesetting:line-box-y box))
         (baseline (+ (typeset-painter-y painter)
                      line-y
                      (eikonal.typesetting:line-box-ascent box))))
    (dolist (child (eikonal.typesetting:line-box-boxes box))
      (eikonal.typesetting:paint-box
       (make-typeset-painter :stream stream
                             :x (typeset-painter-x painter)
                             :y (+ (typeset-painter-y painter) line-y)
                             :baseline baseline)
       child)))
  box)

(defmethod eikonal.typesetting:paint-box
    ((painter typeset-painter) (box eikonal.typesetting:hbox))
  "水平盒：子盒按自己的 X 偏移画。"
  (let ((stream (typeset-painter-stream painter))
        (x (typeset-painter-x painter))
        (y (typeset-painter-y painter)))
    (dolist (child (eikonal.typesetting:hbox-children box))
      (eikonal.typesetting:paint-box
       (make-typeset-painter :stream stream
                             :x (+ x (eikonal.typesetting:box-x child))
                             :y y
                             :baseline (typeset-painter-baseline painter))
       child)))
  box)

(defmethod eikonal.typesetting:paint-box
    ((painter typeset-painter) (box eikonal.typesetting:vbox))
  "垂直盒：子盒按自己的 X/Y 偏移画（行盒自己管 y，别的盒用 BOX-Y）。"
  (let ((stream (typeset-painter-stream painter))
        (x (typeset-painter-x painter))
        (y (typeset-painter-y painter)))
    (dolist (child (eikonal.typesetting:vbox-children box))
      (let ((offset-y (if (typep child 'eikonal.typesetting:line-box)
                          0
                          (box-offset-y child))))
        (eikonal.typesetting:paint-box
         (make-typeset-painter :stream stream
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
  (let* ((stream (typeset-painter-stream painter))
         (x (typeset-painter-x painter))
         (y (typeset-painter-y painter))
         (width (eikonal.typesetting:box-width box))
         (height (+ (eikonal.typesetting:box-height box)
                    (eikonal.typesetting:box-depth box))))
    (let ((kind (block-presentation-kind
                 (eikonal.typesetting:block-box-kind box))))
      (when (and kind (plusp width) (plusp height))
        (present-node-segment stream
                              (eikonal.typesetting:block-box-path box)
                              kind
                              x y (+ x width) (+ y height)))))
  (when (eikonal.typesetting:block-frame-paint-enabled-p
         (eikonal.typesetting:block-box-kind box))
    (eikonal.typesetting:paint-block-frame painter box))
  (let ((stream (typeset-painter-stream painter))
        (x (typeset-painter-x painter))
        (y (typeset-painter-y painter)))
    (dolist (child (eikonal.typesetting:vbox-children box))
      (let ((offset-y (if (typep child 'eikonal.typesetting:line-box)
                          0
                          (box-offset-y child))))
        (eikonal.typesetting:paint-box
         (make-typeset-painter :stream stream
                               :x (+ x (eikonal.typesetting:box-x child))
                               :y (+ y offset-y)
                               :baseline (typeset-painter-baseline painter))
         child))))
  box)

(defmethod eikonal.typesetting:paint-box
    ((painter typeset-painter) (box eikonal.typesetting:box))
  (declare (ignore painter box))
  nil)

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
                                          object-sink whole-lines)
  "在 STREAM 的 (X, Y) 画 LAYOUT；每行按自己的 baseline。

CLIP-Y0/CLIP-Y1 是 layout 坐标（line-box-y）的可见区间：给了就跳过区间外的行，
只画视口里的盒。NIL 表示不裁（基准/快照用）。OBJECT-SINK 非空时，每画一个行内
对象就用 (OBJECT X1 Y1 X2 Y2) 调一次，收集这一屏真正画到的对象。

`*PRESENTATION-DOCUMENT*` 非空时，绘制过程按节点盒记 CLIM presentation（对象是
EIKONAL.PRESENTATION:PRESENTATION-HANDLE）。聊天投影、离屏图像不绑它，就不记，
也不会为 presentation 付任何代价。

WHOLE-LINES 为真时**跨过 CLIP-Y1 的行整行不画**：聊天转录的底边紧贴着状态行，压进
下边距的半行会被窗格裁掉、只剩顶上几像素 —— 看上去就是「末行下面一条很细的残线」
（用户 2026-10-26 报过一次，2026-11-04 又见）。下边距因此永远是白的。编辑区不要这条：
滚动时下沿露出半行是正常的。"
  (let ((*inline-object-paint-sink* object-sink)
        (*presentation-handle-cache*
          (and *presentation-document* (make-hash-table :test #'equalp))))
    (loop for line across (eikonal.typesetting:layout-lines layout)
        for line-y = (eikonal.typesetting:line-box-y line)
        when (%paint-line-p line clip-y0 clip-y1 whole-lines)
          do (let ((baseline (+ y line-y
                                (eikonal.typesetting:line-box-ascent line))))
               ;; **Painter 的 Y 要带上这一行的 Y**：文本盒用 BASELINE，但块盒
               ;; （代码卡/表格/引用）按 box 的绝对 Y 画；不带行 Y 的话第二行起
               ;; 所有块都会画回版面顶部（UD1 3.2 的块框审计抓到）。
               (let ((painter (make-typeset-painter
                               :stream stream :x x
                               :y (+ y line-y)
                               :baseline baseline)))
                 (dolist (box (eikonal.typesetting:line-box-boxes line))
                   (eikonal.typesetting:paint-box painter box))))))
  layout)


;;; ---------------------------------------------------------------------------
;;; Piece boxes: draw one break unit of a larger inline object.
;;; ---------------------------------------------------------------------------

(defmethod eikonal.typesetting:paint-box
    ((painter typeset-painter) (box typeset-object-piece-box))
  (let* ((stream (typeset-painter-stream painter))
         (x (+ (typeset-painter-x painter)
               (eikonal.typesetting:box-x box)))
         (baseline (typeset-painter-baseline painter))
         (object (typeset-object-piece-box-object box))
         (piece (typeset-object-piece-box-piece box))
         (path (eikonal.typesetting:box-source box)))
    (when (and (vectorp path) (plusp (length path)))
      (let ((kind (eikonal.presentation:inline-object-presentation-kind object)))
        (present-node-segment
         stream path kind
         x (- baseline (eikonal.typesetting:box-height box))
         (+ x (eikonal.typesetting:box-width box))
         (+ baseline (eikonal.typesetting:box-depth box)))))
    (paint-inline-object-piece object piece stream x baseline
                               (eikonal.typesetting:box-height box))))
