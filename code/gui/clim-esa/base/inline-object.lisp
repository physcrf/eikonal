;;;; GUI 侧的行内对象 presentation。
;;;;
;;;; EX1.1 之后，行内对象协议（`INLINE-OBJECT-P` / `-METRICS` / `DRAW-INLINE-OBJECT`
;;;; 等）在 `eikonal.typesetting.clim`；这里只留把对象记成 CLIM presentation 的
;;;; GUI 胶水。导出层（PNG/SVG）不记 presentation，也不需要这些函数。
(cl:in-package #:eikonal.editor.base)

(defun outline-with-background (stream x1 y1 x2 y2)
  "Give the output record an extent without changing any pixel.

A presentation needs real output to be pointable.  The old trick -- stroking the
box in the stream's background colour -- assumed that colour is the page, which
is false in a dark eikonal.theme: the stream's MEDIUM-BACKGROUND can still be the light
canvas while the page is painted dark, and every text span then got a light 1px
frame (the "gray cell grid" over the document in dark mode).

Use a transparent **fill** instead of a stroke: the raster backend blends a
filled rectangle per pixel and a zero alpha is a true no-op, whereas it ignored
the alpha of line drawings (the black frame this comment used to warn about).
The rectangle still produces the output record, so hit testing keeps working."
  (eikonal.clim:draw-rectangle* stream x1 y1 x2 y2
                                :filled t
                                :ink (eikonal.clim:compose-in
                                      eikonal.clim:+black+
                                      (eikonal.clim:make-opacity 0))))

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
  (let* ((recording (and (eikonal.clim:output-recording-stream-p stream)
                         (eikonal.clim:stream-recording-p stream)))
         (scene-recording (and (not recording)
                               *record-scene-presentations*
                               (eikonal.clim:output-recording-stream-p stream))))
    (when (or recording scene-recording)
      (multiple-value-bind (width ascent-here descent)
          (inline-object-metrics object stream)
        (declare (ignore ascent-here))
        (flet ((present ()
                 (eikonal.clim:with-output-as-presentation
                     (stream object (inline-object-presentation-type object)
                             :single-box t)
                   (outline-with-background stream x (- y ascent)
                                            (+ x width) (+ y descent)))))
          (if recording
              (present)
              (eikonal.clim:with-output-recording-options
                  (stream :record t :draw nil)
                (present)))))))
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
