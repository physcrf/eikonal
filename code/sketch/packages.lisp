;;;; eikonal.sketch 的公共面。
;;;;
;;;; 只依赖 CLIM：CLIM 的包名在这台机器上是 EIKONAL.CLIM（本地 fork），
;;;; 用 local nickname 写成 `clim`，源码里读起来仍是常见 CLIM 名字。
(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.sketch
  (:use #:common-lisp)
  (:local-nicknames
   (#:clim #:eikonal.clim)
   (#:climi #:eikonal.clim.internals)
   (#:clime #:eikonal.clim.extensions))
  (:export
   ;; 条件
   #:sketch-error
   #:sketch-budget-exceeded
   #:sketch-budget-exceeded-kind
   #:sketch-budget-exceeded-limit
   ;; 生命周期
   #:sketch
   #:sketch-p
   #:defsketch
   #:setup
   #:update
   #:draw
   #:sketch-prepare
   #:sketch-prepared-p
   #:sketch-frame
   #:sketch-time
   #:sketch-delta
   #:sketch-width
   #:sketch-height
   #:sketch-fps
   #:sketch-running-p
   #:sketch-paused-p
   #:sketch-pause
   #:sketch-resume
   #:sketch-reset
   #:sketch-tick
   #:sketch-failure
   #:sketch-clear-failure
   #:sketch-clear-ink
   #:sketch-deterministic-p
   #:sketch-random-state
   #:sketch-params
   #:sketch-set-params
   ;; 帧内动态变量
   #:*sketch*
   #:*frame*
   #:*time*
   #:*delta*
   #:*stream*
   #:*canvas-width*
   #:*canvas-height*
   #:*shape-count*
   #:*modifiers*
   ;; 颜色与画笔
   #:rgb
   #:rgba
   #:gray
   #:alpha
   #:make-pen
   #:pen
   #:pen-p
   #:pen-fill
   #:pen-stroke
   #:pen-weight
   #:pen-cap
   #:pen-join
   #:pen-dashes
   #:*pen*
   #:with-pen
   #:with-fill
   #:with-stroke
   #:no-fill
   #:no-stroke
   #:background
   ;; 形状
   #:rect
   #:circle
   #:ellipse
   #:line
   #:polyline
   #:polygon
   #:ngon
   #:text
   #:image
   #:sketch-image-size
   #:draw-sketch-image
   ;; 变换与字体
   #:with-translation
   #:with-rotation
   #:with-scaling
   #:with-transformation
   #:push-matrix
   #:pop-matrix
   #:with-font
   #:*text-style*
   ;; 输入（鼠标/键盘的接口；投递在 SK1.3/SK1.4 的宿主里）
   #:on-click
   #:on-middle-click
   #:on-right-click
   #:on-mouse-button
   #:on-mouse-left
   #:on-mouse-middle
   #:on-mouse-right
   #:on-mouse-left-down
   #:on-mouse-left-up
   #:on-mouse-middle-down
   #:on-mouse-middle-up
   #:on-mouse-right-down
   #:on-mouse-right-up
   #:on-hover
   #:on-enter
   #:on-leave
   #:on-key
   #:on-text
   #:mouse-x
   #:mouse-y
   #:pmouse-x
   #:pmouse-y
   #:mouse-down-p
   #:mouse-button
   #:key-down-p
   #:sketch-wants-mouse-p
   #:sketch-wants-hover-p
   #:sketch-wants-wheel-p
   #:sketch-deliver-mouse-down
   #:sketch-deliver-mouse-move
   #:sketch-deliver-mouse-up
   #:sketch-deliver-hover
   #:sketch-deliver-key
   #:sketch-deliver-text
   #:sketch-handle-down
   #:sketch-handle-move
   #:sketch-handle-up
   #:sketch-handle-hover
   #:sketch-handle-key
   #:sketch-handle-text
   ;; 绘制入口（宿主：document surface / 导出）
   #:render-sketch-frame
   #:sketch-image-frame
   #:sketch-render-width
   #:sketch-render-height
   ;; 预算
   #:*max-shapes-per-frame*
   #:*max-frame-seconds*))

(defpackage #:eikonal.sketch.user
  (:use #:common-lisp #:eikonal.sketch)
  (:documentation
   "写演示的便利包：`(in-package :eikonal.sketch.user)` 后形状/画笔/颜色与
`*time*` 等动态变量都不用包限定。和 vydd/sketch 的 sketch-user 同构。"))
