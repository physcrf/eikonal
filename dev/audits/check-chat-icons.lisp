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
;;;
;;; 2026-10-20 起还验运行状态那只鲸鱼的 60 帧（CHAT-WHALE-FRAMES.LISP）：
;;;   1. 每一帧都画得出墨（数据没写坏、坐标没出方框）；
;;;   2. 静止帧（第 0 帧）与静态 SVG 那只鲸鱼**重合** —— 跑起来的头 0.4 秒不该换个样子；
;;;   3. 游动帧真的离开了静止帧，而且 60 帧里不止三五个不同形状（动画不是一帧贴 60 次）。
;;; 帧的播放节奏（20 fps、3 秒一轮）只有真时钟能验，在 dev/repl/probe-chat-whale.lisp。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  ;; 图标在 eikonal.clim 里（CHAT-ICONS.LISP），离屏渲染那套在 raster.image 里 ——
  ;; 与 check-glyph-dump.lisp 同一个后端（SDL2 软件后端同款 eikonal.clim.render + TTF）。
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defparameter *icon-categories*
  '(:think :search :globe :browse :terminal :edit :code :checklist :question :generic)
  "CHAT-MESSAGE-DISPLAY-CATEGORY 会给到的每一档。")

(defparameter *whale-motion-frames* '(8 12 16 20 24 28 32 36 40 44 48)
  "APNG 里在游的那几帧（0–7 与 54–59 是静止帧，见 CHAT-WHALE-FRAMES.LISP）。")

(defun icon-pixels (draw)
  "把 DRAW（一个接受绘制流的函数）画进 +CHAT-ICON-BOX+ 的方框，返回墨点表 ((X . Y) …)。

墨的判法与 CHECK-GLYPH-DUMP 那套一致：不透明、且红/绿都很暗。蓝鲸鱼的红绿也是 0，
所以这个判法对蓝墨同样成立。"
  (let* ((size eikonal.editor.base::+chat-icon-box+)
         (image (eikonal.clim.extensions:with-output-to-drawing-stream
                     (stream :raster :pattern :width size :height size)
                   (funcall draw stream)))
         (arr (climi::pattern-array image))
         (w (climi::pattern-width image))
         (h (climi::pattern-height image))
         (pixels '()))
    (dotimes (y h)
      (dotimes (x w)
        (let ((v (aref arr y x)))
          (when (and (> (ldb (byte 8 24) v) 128)      ; alpha
                     (< (ldb (byte 8 16) v) 128)      ; r
                     (< (ldb (byte 8 8) v) 128))      ; g
            (push (cons x y) pixels)))))
    (values pixels w h)))

(defun icon-ink (category)
  "把 CATEGORY 的图标渲染进 +CHAT-ICON-BOX+ 的方框，打印点阵并回答墨点数。"
  (multiple-value-bind (pixels w h)
      (icon-pixels (lambda (stream)
                     (eikonal.editor.base::chat-draw-category-icon stream category 0 0)))
    (format t "~&@@@ ===== ~a (~ax~a) =====" category w h)
    (dotimes (y h)
      (let ((line (make-string w :initial-element #\space)))
        (dolist (pixel pixels)
          (when (= (cdr pixel) y)
            (setf (char line (car pixel)) #\#)))
        (format t "~&@@@ |~a|" line)))
    (length pixels)))

(defun whale-pixels (frame)
  "运行鲸鱼那一帧（整数 0–59，或 :STATIC 表示静态 SVG 回退）画出来的墨点表。"
  (icon-pixels
   (lambda (stream)
     (let ((size eikonal.editor.base::+chat-icon-box+))
       (if (eq frame :static)
           (eikonal.editor.base::chat-draw-whale-icon stream 0 0 size)
           (eikonal.editor.base::chat-draw-whale-frame stream 0 0 size frame))))))

(let ((failures 0))
  (flet ((check (name ok &optional detail)
           (unless ok (incf failures))
           (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)))
    ;; 1) 十档图标
    (let ((ok 0))
      (dolist (category *icon-categories*)
        (let ((ink (icon-ink category)))
          (format t "~&@@@ ~a：墨点 ~a~%" category ink)
          (when (plusp ink) (incf ok))))
      (check "十档图标都画得出墨" (= ok (length *icon-categories*))
             (format nil "~a/~a" ok (length *icon-categories*))))

    ;; 2) 运行鲸鱼的 60 帧
    ;; 图标盒在默认 0.7 缩放下是 18×18（+CHAT-ICON-BOX+ = 26 × UI-SCALE）；
    ;; 下面的墨点/游动帧阈值按这个尺度定（26px 时代是 60 点和 6 帧）。
    (multiple-value-bind (rest rest-w rest-h) (whale-pixels 0)
      (multiple-value-bind (static static-w static-h) (whale-pixels :static)
        (let* ((frames (loop for index below 60 collect (whale-pixels index)))
               (distinct (remove-duplicates frames :test #'equal))
               (moving (loop for index in *whale-motion-frames*
                             for pixels = (nth index frames)
                             count (>= (length (set-difference rest pixels
                                                               :test #'equal))
                                       5))))
          (check "静止帧画得出墨" (>= (length rest) 50) (length rest))
          (check "60 帧全都画得出墨"
                 (every (lambda (pixels) (>= (length pixels) 50)) frames))
          (check "60 帧都在方框里"
                 (every (lambda (pixels)
                          (every (lambda (pixel)
                                   (and (< -1 (car pixel) rest-w)
                                        (< -1 (cdr pixel) rest-h)))
                                 pixels))
                        frames))
          (check "静止帧与静态 SVG 的鲸鱼重合"
                 (<= (+ (length (set-difference rest static :test #'equal))
                        (length (set-difference static rest :test #'equal)))
                     20)
                 (format nil "~a/~a" (length rest) (length static)))
          (check "游动帧真的离开了静止帧"
                 (>= moving 4)
                 (format nil "~a/~a" moving (length *whale-motion-frames*)))
          (check "60 帧里形状不止几个"
                 (>= (length distinct) 10)
                 (length distinct))
          (check "静止收尾帧（第 54 帧）与开头一致"
                 (equal rest (nth 54 frames))))))
    (if (zerop failures)
        (format t "~&@@@ PASSED~%")
        (format t "~&@@@ FAILED（~a 项不通过）~%" failures)))
  (finish-output)
  ;; 有失败就非零退出：CHECK-ALL 只看退出码。
  (uiop:quit (if (zerop failures) 0 1)))
