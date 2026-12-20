;;;; 颜色：Processing/sketch 的 0–255 通道 → CLIM ink。
;;;;
;;;; CLIM 的颜色是 0.0–1.0 的 named-color；这里只做一次换算并复用 CLIM 的颜色
;;;; 缓存。`rgba' 的 alpha 存成 CLIM 的 uniform compositum（RGBA ink），后端
;;;; 支持就真的半透明，不支持时按实色画（raster 后端目前忽略 alpha）。
(cl:in-package #:eikonal.sketch)

(defstruct (rgba-color (:constructor %make-rgba-color (color alpha)))
  "一个带 alpha 的 ink：COLOR 是 CLIM color，ALPHA 是 0.0–1.0。"
  (color nil)
  (alpha 1.0))

(defun rgb (red green blue)
  "0–255 的 RED/GREEN/BLUE → CLIM color。"
  (flet ((channel (value name)
           (unless (realp value)
             (%sketch-error nil "~a 通道必须是数字，得到 ~s" name value))
           (let ((n (round value)))
             (unless (<= 0 n 255)
               (%sketch-error nil "~a 通道必须在 0–255，得到 ~s" name value))
             (/ n 255.0))))
    (clim:make-rgb-color (channel red "red")
                         (channel green "green")
                         (channel blue "blue"))))

(defun rgba (red green blue &optional (alpha 1.0))
  "0–255 的 RGB + ALPHA（0.0–1.0 或 0–255）。"
  (let ((a (if (> alpha 1.0) (/ alpha 255.0) (float alpha 1.0))))
    (%make-rgba-color (rgb red green blue) (max 0.0 (min 1.0 a)))))

(defun gray (intensity &optional (alpha 1.0))
  "0–255 的灰度。"
  (rgba intensity intensity intensity alpha))

(defun alpha (ink value)
  "给 INK 加一个 alpha（0.0–1.0 或 0–255）。INK 本身是 rgba 时替换 alpha。"
  (let ((a (if (> value 1.0) (/ value 255.0) (float value 1.0))))
    (setf a (max 0.0 (min 1.0 a)))
    (if (rgba-color-p ink)
        (%make-rgba-color (rgba-color-color ink) a)
        (%make-rgba-color ink a))))

(defun %ink (value)
  "把 sketch 的颜色设计器变成 CLIM ink；NIL 原样返回。"
  (if (rgba-color-p value)
      (let ((color (rgba-color-color value))
            (opacity (rgba-color-alpha value)))
        (if (>= opacity 1.0)
            color
            ;; eikonal.clim 的 RGBA 表示：color + opacity mask。构造函数在内部包，
            ;; 没有导出；拿不到就退回实色（宁可不透明，也不要画错）。
            (let ((maker (find-symbol "MAKE-UNIFORM-COMPOSITUM"
                                      "EIKONAL.CLIM.INTERNALS")))
              (or (and maker
                       (fboundp maker)
                       ; swallow-ok: sketch 颜色构造回落；草图数据不受影响
                       (ignore-errors (funcall maker color opacity)))
                  color))))
      value))
