;;;; typeset 盒的绘制遍历。盒子已经带几何；这里只画，不再度量。
;;;;
;;;; EX1.1：从 `eikonal.editor.base` 下沉。GUI 与导出层共用**同一套**遍历：
;;;;   * 结构（line / hbox / vbox / block）在这里递归；
;;;;   * 叶子（text / inline object / piece）走 `PAINT-TYPESET-*` 泛型，SVG 之类
;;;;     的矢量后端只需要特化叶子，不必复制遍历；
;;;;   * CLIM presentation 只在 GUI 里记（`NOTE-TYPESET-*` 钩子），导出层默认空。
(cl:in-package #:eikonal.typesetting.clim)

;;; 行内对象的盒。TYPESET 引擎只认 BOX，这里额外带 OBJECT 供绘制/命中。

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

(defvar *paint-clip-band* nil
  "可选可见带 `(TOP . BOTTOM)`，坐标与当前 PAINTER 的 Y 相同（流/窗格坐标）。

绑上之后，结构盒绘制跳过完全落在带外的子盒。文档 surface 的局域重画把 damage
的 Y 带传进来，整页显示则给窗格视口：长代码块/表格在 layout 里是**一个**
block-box，以前的块遍历会把块内所有行都交给叶子绘制，CLIM 再按介质裁剪 ——
一行光标移动因此重画整块正文（实测 240 行代码块每步调用 4080 次 text-box
绘制、约 35ms/键）。只跳过带外的子盒，带内的绘制与原来逐像素一致。NIL 表示
不裁剪，导出/无窗格绘制不受影响。")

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

;;; 排版引擎的 inline-object 节点 → 盒。

(defmethod eikonal.typesetting:typeset-node
    ((node doc:inline-object)
     (context eikonal.typesetting:typeset-context))
  (let* ((metrics (eikonal.typesetting:typeset-context-metrics context))
         (stream (and (typep metrics 'clim-metrics)
                      (clim-metrics-stream metrics)))
         (width (eikonal.typesetting:typeset-context-width context))
         (object (doc:node-object node))
         ;; 盒提供者**不看 stream 有没有**：公式的 TeX 盒在 headless 排版里也算得出来
         ;; （SCALE 跟着 stream 走，没 stream 用公式自己的缩放）。图片之类的对象还是
         ;; 落到 CLIM 度量那条（提供者默认 NIL）。
         (own-box (inline-object-typeset-box
                   object :stream stream :width width
                   :document (eikonal.typesetting:typeset-context-document context)
                   :numbering (eikonal.typesetting:typeset-context-numbering context)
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

;;; ---------------------------------------------------------------------------
;;; Painter
;;; ---------------------------------------------------------------------------

(defclass typeset-painter ()
  ((stream :initarg :stream :reader typeset-painter-stream)
   (x :initarg :x :initform 0 :accessor typeset-painter-x)
   (y :initarg :y :initform 0 :accessor typeset-painter-y)
   (baseline :initarg :baseline :initform 0 :accessor typeset-painter-baseline))
  (:documentation
   "绘制一个盒时的坐标系：流、当前 x/y 与基线。

SVG 之类的后端用子类携带自己的画布，并特化 `PAINT-TYPESET-*` 叶子与
`TYPESET-PAINTER-SUBPAINTER`；结构遍历仍然只有这一份。"))

(defun make-typeset-painter (&key stream (x 0) (y 0) (baseline 0))
  (make-instance 'typeset-painter :stream stream :x x :y y :baseline baseline))

(defgeneric typeset-painter-subpainter (painter &key x y baseline)
  (:documentation "在同一后端上换坐标；子类据此携带自己的画布。")
  (:method ((painter typeset-painter) &key (x (typeset-painter-x painter))
                                        (y (typeset-painter-y painter))
                                        (baseline (typeset-painter-baseline painter)))
    (make-instance (class-of painter)
                   :stream (typeset-painter-stream painter)
                   :x x :y y :baseline baseline)))

(defun box-offset-y (box)
  "盒在父盒里的纵向偏移：块盒有自己的 Y，其余盒靠行/父盒摆放（0）。"
  (if (typep box 'eikonal.typesetting:block-box)
      (eikonal.typesetting:block-box-y box)
      0.0))
