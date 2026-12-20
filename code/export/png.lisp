;;;; PNG 后端：CLIM 离屏光栅设备 + 共享 painter + opticl 编码。
;;;;
;;;; 页面几何（pt）→ 设备逻辑坐标；`scale = dpi/72` 决定物理像素。绘制仍走
;;;; `EIKONAL.TYPESETTING.CLIM:PAINT-TYPESET-LAYOUT`，所以与 GUI 是同一份外观。
(cl:in-package #:eikonal.export)

(defclass png-backend (export-backend)
  ()
  (:default-initargs :name :png)
  (:documentation "PNG：每页一个文件。"))

(defun background-ink (background)
  "把 :WHITE / :TRANSPARENT / 一个 ink 统一成 CLIM ink。"
  (case background
    ((nil :white) clim:+white+)
    ((:transparent :none) clim:+transparent-ink+)
    (t background)))

(defun png-scale (dpi scale)
  "PNG 的 device scale：显式 SCALE 优先，否则 DPI/72。"
  (or (and scale (plusp scale) scale)
      (let ((dpi (or dpi *default-dpi*)))
        (unless (and (realp dpi) (plusp dpi))
          (error 'export-error :message (format nil "dpi 必须是正数，得到 ~s" dpi)))
        (/ dpi 72))))

(defun ensure-png-writer ()
  "按需加载 PNG 编码器（`eikonal.clim.bitmaps` / opticl）。

只有真正写 PNG 时才加载：窗格 SVG 走同一个 `eikonal.export` 系统，但不需要
bitmaps/opticl；常驻 GUI 镜像不应该为一次 SVG 导出背整套编码栈。"
  (unless (gethash :png climi::*bitmap-file-writers*)
    (asdf:load-system "eikonal.clim.bitmaps")))

(defun write-png-file (image pathname)
  "把 IMAGE（CLIM image-pattern）写成 PNG。

编码器在 `eikonal.clim.bitmaps`（opticl）；CLIM 还没有公开的位图写出面，所以
这里用内部入口 `WRITE-BITMAP-FILE` —— CD1 明确把格式编码留给导出层，等 CLIM
补公开 API 时只改这一处。"
  (let ((pathname (pathname pathname)))
    (ensure-directories-exist pathname)
    (ensure-png-writer)
    (climi::write-bitmap-file image pathname :format :png)
    pathname))

(defun paint-page-onto (medium page)
  "把 PAGE 的 layout 画到 MEDIUM；内容框左上角对齐，页面外围留给背景。"
  (let ((x (page-content-x page))
        (y (- (page-content-y page) (page-y0 page))))
    (tsclim:paint-typeset-layout (page-layout page) medium
                                 :x x :y y
                                 :clip-y0 (page-y0 page)
                                 :clip-y1 (page-y1 page))
    page))

(defun render-page-png (page pathname &key dpi scale (background :white))
  "渲染一页 PNG；返回写出的 pathname。"
  (let* ((scale (png-scale dpi scale))
         (device (eikonal.clim.raster-image:make-raster-device
                  :width (page-width page)
                  :height (page-height page)
                  :scale scale
                  :background (background-ink background))))
    (unwind-protect
         (progn
           (clim:device-begin device)
           ;; BACKGROUND 已经是设备的清除色；再 clear 一次确保与 :TRANSPARENT 一致。
           (clim:device-clear device)
           ;; SCALE > 1 时 medium 只按矩阵摆放文字，字形本身要显式变换，
           ;; 否则字距按 SCALE 放大、字形不变（页码/标题会散开）。
           (let ((tsclim:*render-text-transform-glyphs* (/= scale 1)))
             (paint-page-onto (clim:device-medium device) page))
           (clim:device-finish-output device)
           (write-png-file (clim:device-image device) pathname))
      ; swallow-ok: PNG 渲染后关闭 device 的清理
      (ignore-errors (clim:device-end device)))))

(defmethod backend-page ((backend png-backend) page pathname
                         &key dpi scale (background :white) &allow-other-keys)
  (declare (ignore backend))
  (render-page-png page pathname :dpi dpi :scale scale :background background))
