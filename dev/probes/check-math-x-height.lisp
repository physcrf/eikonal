;;; check-math-x-height.lisp --- 数学公式字号：小写字母按正文 x 高，数字按正文数字高度。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-math-x-height.lisp
;;;
;;; 用户 2026-12-17 对比 LaTeX PDF：eikonal 的数学公式字体应该更大一点，数学里的小写
;;; 字母要和正文同等大小。数学字体（CM/LM Math Italic）x 高 431/1000 em，正文族
;;; （HarmonyOS Sans SC 519、Noto Sans CJK SC 543）更高；同样名义字号下公式小写字母
;;; 显得偏小。FORMULA-SCALE-FOR-STREAM 按 *MATH-X-HEIGHT-SCALE* 放大，让 'x' 的墨迹
;;; 高度与正文相当。
;;;
;;; 数字不能跟着这个 1.2 倍走：cmr 的数字墨迹高 0.666em，正文数字约 0.745em，
;;; 合适的倍数是 *MATH-DIGIT-SCALE* = 1.12。数字走独立的 math font family，字体
;;; 在 CM-FONTS 里预缩放；显式 SCALE 的公式仍用原样数字字体。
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

(defparameter *size* 26)

(defclass probe-stream () ())

(defmethod eikonal.clim:medium-text-style ((stream probe-stream))
  (declare (ignore stream))
  (eikonal.clim:make-text-style :prose :roman *size*))

(let* ((stream (make-instance 'probe-stream))
       (scale (eikonal.math::formula-scale-for-stream stream))
       (nominal (/ *size* 655360))
       (formula (eikonal.math:make-math-formula (eikonal.math:var "x"))))
  (check "公式 scale 按正文 x 高放大（~1.2 倍名义字号）"
         (<= 1.15 (/ scale nominal) 1.25)
         (format nil "scale/nominal = ~,3f" (/ scale nominal)))
  (multiple-value-bind (width ascent descent)
      (eikonal.math:formula-size formula stream)
    (declare (ignore width descent))
    (let ((ratio (/ ascent *size*)))
      ;; 正文 x 高 ≈ 0.519–0.543 em；数学 'x' 的 TeX 盒高 431/1000 em，
      ;; 放大 1.2 倍后应落在 0.50–0.54。
      (check "公式 x 的高度与正文 x 高相当（约 0.52 em）"
             (<= 0.50 ratio 0.54)
             (format nil "ascent/size = ~,3f" ratio))))
  (multiple-value-bind (width ascent descent)
      (eikonal.math:formula-size
       (eikonal.math:make-math-formula (eikonal.math:num 0))
       stream)
    (declare (ignore width descent))
    (let ((ratio (/ ascent *size*)))
      ;; cmr 数字的 TeX 盒高 644/1000 em；*MATH-X-HEIGHT-SCALE* 是 1.2，
      ;; 数字 family 预缩放 1.12/1.2 后，流公式里的数字应落在 0.644×1.12 ≈ 0.72。
      (check "公式数字按正文数字高度标定（约 0.72 em，不再跟 x 高放大）"
             (<= 0.70 ratio 0.74)
             (format nil "ascent/size = ~,3f" ratio))))
  (check "显式 SCALE 的公式不受影响（仍用给定 scale）"
         (let ((explicit (eikonal.math:make-math-formula (eikonal.math:var "x")
                                                         :scale nominal)))
           (< (multiple-value-bind (w a d)
                  (eikonal.math:formula-size explicit stream)
                (declare (ignore w d))
                (/ a *size*))
              0.45))
         nil))
(let* ((stream (make-instance 'probe-stream))
       (nominal (/ *size* 655360)))
  (check "显式 SCALE 的公式数字仍用原样 cmr 比例（不套数字 family 的标定）"
         (let ((explicit (eikonal.math:make-math-formula
                          (eikonal.math:num 0) :scale nominal)))
           (multiple-value-bind (w a d)
               (eikonal.math:formula-size explicit stream)
             (declare (ignore w d))
             (<= 0.63 (/ a *size*) 0.66)))
         nil))

(format t "~&@@@ ~d/~d checks passed~%" (- *checks* *failures*) *checks*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
