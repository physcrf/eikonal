;;; check-integral-outline-aspect.lisp --- 积分号轮廓按设计自然宽度绘制（不再压瘦）
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-integral-outline-aspect.lisp
;;;
;;; 用户 2026-12-17：「积分号太瘦高了，和 tex 的积分对比一下」。
;;;
;;; TeX 按设计自然比例画轮廓（SVG-DRAW-GLYPH-PATH 也是）：cmex10 的积分号墨迹本来就
;;; 比 TeX 的 advance 盒宽（\int 的墨迹 x 56..943 = 887 单位，盒宽 555.6 单位，溢出
;;; 盒两侧），宽高比 887/2222 ≈ 0.40。旧代码把墨迹横向压进 advance（555.6/999 =
;;; 0.556 倍），积分号被压成 0.22 宽高比，看起来又瘦又高。
;;;
;;; 判据：DRAW-GLYPH-OUTLINE 使用的横向/纵向比例相等（自然比例），轮廓多边形的宽高比
;;; 等于 *MATH-GLYPH-PATHS* 墨迹盒的宽高比。查 display \int (cmex 90)、text \int
;;; (cmex 82)、display \oint (cmex 73)。
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.math"))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defun probe-polygon-extent (polygons)
  "Return (values min-x min-y max-x max-y) over flat (x1 y1 x2 y2 ...) polygons."
  (let ((min-x nil) (min-y nil) (max-x nil) (max-y nil))
    (dolist (poly polygons)
      (loop for (x y) on poly by #'cddr
            do (setf min-x (if min-x (min min-x x) x)
                     max-x (if max-x (max max-x x) x)
                     min-y (if min-y (min min-y y) y)
                     max-y (if max-y (max max-y y) y))))
    (values min-x min-y max-x max-y)))

(defun probe-outline-case (cmex code name label)
  (multiple-value-bind (entry pixel-x pixel-y)
      (eikonal.math::outline-geometry cmex code 1.0d0)
    (when (not (and entry (string= (first entry) name)))
      (check (format nil "~a~a 使用轮廓 ~a" label "：" name) nil "找不到轮廓映射")
      (return-from probe-outline-case nil))
    (check (format nil "~a~a 横向按自然比例绘制" label "：" name)
           (<= 0.99 (/ pixel-x pixel-y) 1.01)
           (format nil "pixel-x/pixel-y = ~,3f（旧代码 0.556）"
                   (/ pixel-x pixel-y)))
    (let* ((polygons (eikonal.math::outline-polygons
                      (eikonal.math::outline-segments name)
                      0 0 pixel-x pixel-y))
           (ink (third entry)))
      (multiple-value-bind (min-x min-y max-x max-y)
          (probe-polygon-extent polygons)
        (let* ((drawn-ratio (/ (- max-x min-x) (- max-y min-y)))
               (ink-ratio (/ (- (third ink) (first ink))
                             (- (fourth ink) (second ink)))))
          (check (format nil "~a~a 轮廓宽高比等于设计墨迹" label "：" name)
                 (<= 0.98 (/ drawn-ratio ink-ratio) 1.02)
                 (format nil "drawn = ~,3f, ink = ~,3f"
                         drawn-ratio ink-ratio)))))))

(let ((cmex (aref (eikonal.math:cm-fonts) 3)))
  (probe-outline-case cmex 90 "cm-cmex-integraldisplay" "display \\int")
  (probe-outline-case cmex 82 "cm-cmex-integraltext" "text \\int")
  (probe-outline-case cmex 73 "cm-cmex-contintegraldisplay" "display \\oint"))

(format t "~&@@@ ~d/~d checks passed~%" (- *checks* *failures*) *checks*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
