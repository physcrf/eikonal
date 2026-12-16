;;; 行内对象：不是字符的项，自报尺寸并在行内自绘。
;;;
;;; 这一份是**协议**（EX1.1 从 eikonal.editor.base 下沉）：文档/排版层只问
;;; `INLINE-OBJECT-METRICS`（宽 ascent descent）与 `DRAW-INLINE-OBJECT`，
;;; 具体对象（图片、公式、占位符）由各自系统特化。CLIM presentation 的
;;; 记录不在这里：GUI 在自己的绘制钩子里做，导出层不记。
(cl:in-package #:eikonal.typesetting.clim)

(defgeneric inline-object-p (object)
  (:documentation
   "True when OBJECT is laid out as a box of its own inside a line.")
  (:method ((object t)) nil)
  (:method ((object character)) nil))

(defvar *inline-object-ink* nil
  "对象重绘时覆盖的墨色；NIL 表示对象自己决定。

光标压住「文字型」行内对象（引用角标）时，surface 先用光标墨色画实心块，再把对象
文字用反白墨色重画一遍（用户 2026-12-16：光标是完全盖住上标而不是反白）。")

(defgeneric inline-object-caret-cover-p (object)
  (:documentation
   "光标格是否覆盖 OBJECT 本体：对象本身就是一段文字（如引用角标）。

返回 T 时，光标停在对象上/旁时用对象盒宽度画光标块：光标盖住整个标记，左右键
一格格走过它（用户 2026-12-16：作者单位角标 1,2 光标走不上去也盖不住）。默认
   NIL：行内公式/图片旁仍是 2px 细竖条，不挡住公式本身。")
  (:method ((object t))
    (declare (ignore object))
    nil))

(defgeneric inline-object-caret-extent (object ascent descent &key style)
  (:documentation
   "对象本体上的光标块垂直范围：(values RISE ASCENT DESCENT)。

RISE 是相对行基线的抬升（向上为正）；ASCENT/DESCENT 是抬升后相对新基线的上/下
高度；ASCENT/DESCENT 入参是光标所在行的行高。默认 (values 0 ASCENT DESCENT)：
光标块就是整行高。抬高的文字型对象（引用上标角标）返回自己的抬升和字号高度，
光标块才贴得住角标（用户 2026-12-16：盖住了但整行高、贴不住上标）。")
  (:method ((object t) ascent descent &key style)
    (declare (ignore object style))
    (values 0.0 ascent descent)))

(defgeneric inline-object-metrics (object stream)
  (:documentation
   "How much room OBJECT needs in a line, as (values width ascent descent).
ASCENT is above the baseline, DESCENT below it; the line's box grows to fit.")
  (:method ((object t) stream)
    (declare (ignore stream))
    ;; Only called for objects INLINE-OBJECT-P accepts, so reaching this means
    ;; the object says it is an inline object and then does not say how big it
    ;; is.
    (error "No inline object metrics for ~s." object)))

(defgeneric inline-object-presentation-type (object)
  (:documentation
   "The CLIM presentation type OBJECT is presented as.  An extension that wants
its objects to be pointable, describable or acceptable names the type here; the
default asks CLIM.")
  (:method ((object t))
    ;; PRESENTATION-TYPE-OF answers EXPRESSION for an object whose class is not
    ;; a presentation type, which is a fine default: the object is still on the
    ;; screen as a presentation, it just has nothing to say about itself yet.
    (clim:presentation-type-of object)))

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

(defgeneric inline-object-click (object pane line column x y)
  (:documentation
   "Handle a plain left click at (X, Y) inside OBJECT.

X and Y are pixels from OBJECT's left edge and top.  LINE and COLUMN are the
buffer position the view resolved for the click (COLUMN is the object's own
item).  Return true when the click was consumed; NIL lets the normal click
handling run.  An extension that wants in-place editing -- a formula focusing
the clicked subexpression, say -- adds a method here.

The presentation route is not used for this: the editor's output history is a
layout analyzer, not an output-record tree, so CLIM cannot look a presentation
up by position (see MAP-OVER-OUTPUT-RECORDS-CONTAINING-POSITION).
The text pane resolves the object from the layout instead.")
  (:method ((object t) pane line column x y)
    (declare (ignore object pane line column x y))
    nil))

(defgeneric inline-object-break-pieces (object &key stream width)
  (:documentation
   "OBJECT 在 WIDTH 内可以切成的断点单元，或 NIL（整对象一个盒）。

每个 piece 是 plist：:X :WIDTH :HEIGHT :DEPTH 描述它在对象局部坐标里的几何。
默认 NIL；只有真的支持子式断行的对象（公式）才返回列表。核心版面把每个 piece
排成独立的 `typeset-object-piece-box`，于是行断开可以发生在 piece 之间。")
  (:method ((object t) &key stream width)
    (declare (ignore object stream width))
    nil))

(defgeneric paint-inline-object-piece (object piece stream x baseline ascent)
  (:documentation
   "把 OBJECT 的 PIECE 画在 STREAM 的 (X, BASELINE)；ASCENT 是对象的行内高度。

默认退化成画整个 OBJECT；支持切片的对象（公式）可以裁剪到 piece 的 x 范围再画。")
  (:method (object piece stream x baseline ascent)
    (declare (ignore piece))
    (draw-typeset-inline-object object stream x baseline ascent)))

;;; ---------------------------------------------------------------------------
;;; 行内对象的鼠标
;;; ---------------------------------------------------------------------------
;;;
;;; 默认 NIL：图片/公式/链接都不收鼠标，走的还是普通光标/选区路径。只有自己
;;; 收鼠标的对象（SK1 的 sketch 演示）实现这些；坐标是**对象局部像素**、y 向下
;;; （对象左上角是 0,0）。按下/移动/松开分开，是因为 sketch 的 on-click 发生在
;;; 松开时，而按下还要能开始拖拽。

(defgeneric inline-object-mouse-p (object)
  (:documentation "OBJECT 现在要不要自己收鼠标（按下/移动/松开）？默认 NIL。")
  (:method ((object t)) (declare (ignore object)) nil))

(defgeneric inline-object-mouse-down (object pane x y button)
  (:documentation "在对象局部 (X, Y) 按下 BUTTON（:LEFT/:MIDDLE/:RIGHT）。")
  (:method ((object t) pane x y button)
    (declare (ignore object pane x y button))
    nil))

(defgeneric inline-object-mouse-move (object pane x y)
  (:documentation "按住期间的移动；坐标可以出对象盒（capture 不夹紧）。")
  (:method ((object t) pane x y)
    (declare (ignore object pane x y))
    nil))

(defgeneric inline-object-mouse-up (object pane x y button)
  (:documentation "在对象局部 (X, Y) 松开 BUTTON；拖到盒外再松开也要能到这里。")
  (:method ((object t) pane x y button)
    (declare (ignore object pane x y button))
    nil))

(defgeneric inline-object-hover-p (object)
  (:documentation "OBJECT 要不要收未按下的 hover？默认 NIL（避免鼠标一动就重画）。")
  (:method ((object t)) (declare (ignore object)) nil))

(defgeneric inline-object-hover (object pane x y)
  (:documentation "未按下时指针在对象上移动；默认 NIL（不收 hover 的对象不实现）。")
  (:method ((object t) pane x y)
    (declare (ignore object pane x y))
    nil))

(defgeneric inline-object-pointer-leave (object pane)
  (:documentation "指针离开对象（或离开窗口）。")
  (:method ((object t) pane)
    (declare (ignore object pane))
    nil))

(defgeneric inline-object-undo (object)
  (:documentation
   "Undo the object's own last edit, before the buffer's undo history.

A focused object that mutates itself in place (a formula's structural editor) can
answer true and restore its previous value; NIL lets COM-UNDO fall through to the
buffer/document history.")
  (:method ((object t)) nil))

(defgeneric inline-object-redo (object)
  (:documentation
   "Redo the object's own last undone edit; NIL falls through to the buffer.")
  (:method ((object t)) nil))

;;; ---------------------------------------------------------------------------
;;; Animated inline objects
;;; ---------------------------------------------------------------------------
;;;
;;; The document surface does not depend on EIKONAL.IMAGE: it only asks whether
;;; an object animates, which frame it is on, and how long until the next one.
;;; The image package implements these for IMAGE-OBJECT when it is loaded; any
;;; other object gets the default NIL.

(defgeneric animated-inline-object-p (object)
  (:documentation "OBJECT 是会在文档里自动播放动画的行内对象吗？默认 NIL。")
  (:method ((object t)) nil))

(defgeneric animated-inline-object-frame-token (object)
  (:documentation "OBJECT 当前帧的 token；同 token 表示这一帧不用重画。默认 NIL。")
  (:method ((object t)) nil))

(defgeneric animated-inline-object-next-delay (object)
  (:documentation "OBJECT 到下一帧还有多少秒；已经播完/暂停/不播放给 NIL。")
  (:method ((object t)) nil))

(defgeneric animated-inline-object-tick (object)
  (:documentation
   "推进 OBJECT 一帧（动画时钟每拍对可见动画对象调一次）；默认什么也不做。

**不要在 `ANIMATED-INLINE-OBJECT-FRAME-TOKEN' 里推进**：token 在绘制、登记、
调度时都会被读，写在里面会一帧多步。surface 的 tick 先调这个，再比较 token。")
  (:method ((object t)) (declare (ignore object)) nil))

(defgeneric draw-inline-object (object stream x y ascent)
  (:documentation
   "Draw OBJECT with its left edge at X and its baseline at Y, having told the
layout that it reaches ASCENT above the baseline.")
  (:method ((object t) stream x y ascent)
    (declare (ignore stream x y ascent))
    (error "No inline object drawing for ~s." object)))
