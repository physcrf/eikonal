;;;; 渲染：把 SKETCH 的当前帧画到任意 CLIM stream/medium 上。
;;;;
;;;; 这是 sketch 与宿主的唯一接口：给定 stream 和盒（左上角 + 宽高），在
;;;; 盒内画一帧。窗口（document surface）和离屏导出都走它，所以两边的
;;;; 形状/颜色/变换逐像素同源。
(cl:in-package #:eikonal.sketch)

(defun %draw-failure (sketch stream width height)
  "演示失败/超预算时画占位：浅红底 + 原因文字（不改文档内容）。"
  (clim:draw-rectangle* stream 0 0 (max 1 width) (max 1 height)
                        :filled t :ink (clim:make-rgb-color 0.98 0.92 0.92))
  (clim:draw-rectangle* stream 0 0 (max 1 width) (max 1 height)
                        :filled nil :ink (clim:make-rgb-color 0.75 0.25 0.25))
  (let ((text (or (sketch-failure sketch) "sketch 失败"))
        (style (clim:make-text-style :sans-serif :roman 12)))
    (clim:draw-text* stream text 6 6 :text-style style
                     :ink (clim:make-rgb-color 0.5 0.1 0.1))
    (clim:draw-text* stream "M-x sketch-reset-at-point 重试" 6 24
                     :text-style style
                     :ink (clim:make-rgb-color 0.5 0.1 0.1))))

(defun render-sketch-frame (sketch stream left top width height)
  "在 STREAM 上把 SKETCH 的当前帧画进 (LEFT, TOP, WIDTH, HEIGHT)。

只画，不推进时钟：调用方先用 `SKETCH-TICK' 推进（窗口的动画 tick），
导出则是先 tick 到目标帧再画。"
  (unless (sketch-p sketch)
    (%sketch-error nil "不是 sketch：~s" sketch))
  (when (and (plusp width) (plusp height))
    (setf (sketch-render-width sketch) width
          (sketch-render-height sketch) height)
    (let ((*sketch* sketch)
          (*frame* (sketch-frame sketch))
          (*time* (sketch-time sketch))
          (*delta* (sketch-delta sketch))
          (*stream* stream)
          (*canvas-width* width)
          (*canvas-height* height)
          (*shape-count* 0)
          (*frame-start* (get-internal-real-time))
          (*matrix-stack* '())
          (*pen* nil)
          (*text-style* nil)
          (*modifiers* nil))
      (clim:with-drawing-options
          (stream :transformation
                  (clim:make-translation-transformation left top))
        (climi::with-clipping-region (stream (clim:make-rectangle* 0 0 width height))
          ;; 每帧先擦底：demo 自己画背景也行，但漏画时上一帧的像素不会留在
          ;; 对象里（局部重绘只给这块矩形，擦不干净就是鬼影）。
          (clim:draw-rectangle* stream 0 0 width height
                                :filled t
                                :ink (%ink (sketch-clear-ink sketch)))
          (sketch-prepare sketch)
          (if (sketch-failure sketch)
              (%draw-failure sketch stream width height)
              (handler-case
                  (progn
                    (draw sketch)
                    (%check-frame-budget))
                (error (condition)
                  (%record-failure sketch condition)
                  (%draw-failure sketch stream width height))))))))
  sketch)

(defun sketch-image-frame (sketch &key (frame 0))
  "把 SKETCH 推到第 FRAME 帧（导出用）：从头 setup，再 tick 到目标帧。
返回 SKETCH；调用方随后用 RENDER-SKETCH-FRAME 画它。"
  (setf (sketch-frame sketch) 0
        (sketch-time sketch) 0.0d0
        (sketch-delta sketch) 0.0d0
        (sketch-prepared-p sketch) nil
        (sketch-failure sketch) nil
        (sketch-paused-p sketch) nil
        (sketch-running-p sketch) t
        (%last-tick sketch) (get-internal-real-time))
  (sketch-prepare sketch)
  (loop repeat (max 0 (round frame))
        while (and (sketch-running-p sketch)
                   (null (sketch-failure sketch)))
        do (sketch-tick sketch))
  sketch)
