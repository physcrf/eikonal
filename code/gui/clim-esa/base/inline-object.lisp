;;; 行内对象：不是字符的缓冲项，自报尺寸并在行内自绘（inline-object-p /
;;; inline-object-metrics / draw-inline-object），另提供 pattern 与 box-object
;;; 两个现成实现和把对象呈成 CLIM presentation 的 present-inline-object。
(cl:in-package #:eikonal.editor.base)

;;; Inline objects: a buffer item that is not a character and knows how to be
;;; measured and drawn inside a line.
;;;
;;; The buffer has always been able to hold items that are not characters
;;; (a buffer line is a vector of arbitrary objects), and the editing
;;; commands move over and delete them as one item each.  What was missing was
;;; the display side: the layout used to coerce every line to a string, so an
;;; item that was not a character ended in a TYPE-ERROR.
;;;
;;; An item that answers INLINE-OBJECT-P with true is laid out as one box:
;;;
;;;   INLINE-OBJECT-METRICS  -> (values width ascent descent)
;;;   DRAW-INLINE-OBJECT     -> draw it with its baseline at Y
;;;
;;; where ASCENT is how far the object reaches above the baseline and DESCENT
;;; how far below.  Anything else in the line is drawn as text - a character as
;;; itself, any other item by its printed representation - so a buffer holding
;;; an integer draws "42" instead of failing.
;;;
;;; What this is for: anything that is not text - an image, a formula, a control.
;;; The framework does not care which: an image is a CLIM pattern and needs
;;; nothing else (see the methods below), and anything more particular is an
;;; object of its own that reports its size and draws itself.
;;; documentation/rich-text.md lists the whole interface and what is deliberately
;;; left to extensions.

(defgeneric inline-object-p (object)
  (:documentation
   "True when OBJECT is laid out as a box of its own inside a line.")
  (:method ((object t)) nil)
  (:method ((object character)) nil))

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
    (eikonal.clim:presentation-type-of object)))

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
up by position (see MAP-OVER-OUTPUT-RECORDS-CONTAINING-POSITION).  The text
pane resolves the object from the layout instead.")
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
    (render-inline-object object stream x baseline ascent)))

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
  (:documentation
   "OBJECT 是会在文档里自动播放动画的行内对象吗？默认 NIL。")
  (:method ((object t)) nil))

(defgeneric animated-inline-object-frame-token (object)
  (:documentation
   "OBJECT 当前帧的 token；同 token 表示这一帧不用重画。默认 NIL。")
  (:method ((object t)) nil))

(defgeneric animated-inline-object-next-delay (object)
  (:documentation
   "OBJECT 到下一帧还有多少秒；已经播完/暂停/不播放给 NIL。默认 NIL。")
  (:method ((object t)) nil))

(defun outline-with-background (stream x1 y1 x2 y2)
  "Outline a box in the stream's own background colour: no pixels change, but the
output record gets an extent, which is what a presentation needs to be pointable.

A fully transparent ink ((COMPOSE-IN +BLACK+ (MAKE-OPACITY 0))) would be the
honest way to say this, but the raster backend does not honour the alpha on a
line drawing and the box came out as a black frame around every object -- most
visible once the text is enlarged."
  (eikonal.clim:draw-rectangle* stream x1 y1 x2 y2
                        :filled nil :ink (eikonal.clim:medium-background stream)))

(defun present-inline-object (object stream x y ascent)
  "Put OBJECT on the screen as a CLIM presentation, left edge at X, baseline at
Y.  Text and objects are not two different things here: a formula in a line is
presented the way a character is, so a command can point at it, describe it or
(as the editor grows the other half) accept it back.

The presentation is recorded over the object's box first, then the object is
drawn on top of it.  The order matters: the presentation record needs a real
extent, which OUTLINE-WITH-BACKGROUND gets by stroking the box in the background
colour.  Drawing that outline *after* the object put a background-coloured line
on the object's last row; a formula whose descender reached the bottom of its
TeX box lost that row on every recorded (full) repaint while a partial repaint,
which does not record presentations, showed it -- the user saw the bottom of
`f(x)=sin x` appear and disappear (2026-11-24).  Drawing the object last keeps
the record and cannot cover the ink.  A stream that is not recording has nowhere
to keep the presentation, and there is nothing to record."
  (when (and (eikonal.clim:output-recording-stream-p stream)
             (eikonal.clim:stream-recording-p stream))
    (multiple-value-bind (width ascent-here descent)
        (inline-object-metrics object stream)
      (declare (ignore ascent-here))
      (eikonal.clim:with-output-as-presentation
          (stream object (inline-object-presentation-type object) :single-box t)
        (outline-with-background stream x (- y ascent)
                                 (+ x width) (+ y descent)))))
  (draw-inline-object object stream x y ascent))

(defun present-text-span (object stream x1 y1 x2 y2)
  "Record OBJECT as a CLIM presentation over the rectangle (X1, Y1)-(X2, Y2),
without drawing anything: the text is already on the stream.  This is how a run
of rich text -- characters with attributes, which are not one item and cannot be
drawn by a method of their own -- is still an object a command can point at."
  (when (and (eikonal.clim:output-recording-stream-p stream)
             (eikonal.clim:stream-recording-p stream))
    (eikonal.clim:with-output-as-presentation
        (stream object (inline-object-presentation-type object) :single-box t)
      (outline-with-background stream x1 y1 x2 y2))))

(defgeneric draw-inline-object (object stream x y ascent)
  (:documentation
   "Draw OBJECT with its left edge at X and its baseline at Y, having told the
layout that it reaches ASCENT above the baseline.")
  (:method ((object t) stream x y ascent)
    (declare (ignore stream x y ascent))
    (error "No inline object drawing for ~s." object)))

;;; A CLIM pattern - an image - is an inline object out of the box.
