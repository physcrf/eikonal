;;; 审计：过程行/工具行的行首图标 —— 每一档都要真画出墨，而且画的是 dsh web 那套线稿。
;;;
;;;   sbcl --non-interactive --load check-chat-icons.lisp
;;;
;;; 与 check-glyph-dump.lisp 同一套离屏渲染（RasterImage 后端 + 真字体/真图元），把
;;; +CHAT-ICON-BOX+ 的方框按 1:1 打印 ASCII 点阵：`#` 是墨。逐档打印一遍，最后报
;;; 「有墨的档数 / 总档数」—— 某档画空（包名写错、图元参数不吃、坐标算错）就会在这里现形。
;;;
;;; 为什么要这一道：图标是**画**出来的，不是字。字形缺不缺有 check-glyph-dump 看着，
;;; 而「几何画出来有没有墨」只有渲染一遍才知道（2026-10-17 起）。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  ;; 图标在 eikonal.clim 里（CHAT-ICONS.LISP），离屏渲染那套在 raster.image 里 ——
  ;; 与 check-glyph-dump.lisp 同一个后端（SDL2 软件后端同款 mcclim-render + TTF）。
  (ql:quickload "eikonal.clim" :silent t)
  (ql:quickload "eikonal.mcclim.raster.image" :silent t))

(defparameter *icon-categories*
  '(:think :search :globe :browse :terminal :edit :code :checklist :question :generic)
  "CHAT-MESSAGE-DISPLAY-CATEGORY 会给到的每一档。")

(defun icon-ink (category)
  "把 CATEGORY 的图标渲染进 +CHAT-ICON-BOX+ 的方框，打印点阵并回答墨点数。"
  (let* ((size eikonal.clim.base::+chat-icon-box+)
         (image (eikonal.clim.extensions:with-output-to-drawing-stream
                     (stream :raster :pattern :width size :height size)
                   (eikonal.clim.base::chat-draw-category-icon stream category 0 0)))
         (arr (climi::pattern-array image))
         (w (climi::pattern-width image))
         (h (climi::pattern-height image))
         (ink 0))
    (format t "~&@@@ ===== ~a (~ax~a) =====" category w h)
    (dotimes (y h)
      (let ((line (make-string w :initial-element #\space)))
        (dotimes (x w)
          (let ((v (aref arr y x)))
            (when (and (> (ldb (byte 8 24) v) 128)      ; alpha
                       (< (ldb (byte 8 16) v) 128)      ; r
                       (< (ldb (byte 8 8) v) 128)       ; g
                       (< (ldb (byte 8 0) v) 128))      ; b
              (setf (char line x) #\#)
              (incf ink))))
        (format t "~&@@@ |~a|" line)))
    ink))

(let ((ok 0))
  (dolist (category *icon-categories*)
    (let ((ink (icon-ink category)))
      (format t "~&@@@ ~a：墨点 ~a~%" category ink)
      (when (plusp ink) (incf ok))))
  (format t "~&@@@ 有墨的档：~a/~a~%" ok (length *icon-categories*))
  (if (= ok (length *icon-categories*))
      (format t "~&@@@ PASSED~%")
      (format t "~&@@@ FAILED（有档画出来是空的）~%"))
  (finish-output))
