;;; APNG 动画模型：帧、每帧延时、循环次数和时间 → 帧的映射。
;;;
;;; 这一层**不认识 PNG**：解码器（apng.lisp）把每帧合成好，交成一串 CLIM
;;; pattern 和秒数；这里只负责“过了 T 秒该显示第几帧”。播放时钟留在
;;; image-object 上（见 image.lisp），所以窗口卡顿、滚动离开再回来都不会把
;;; 帧序号算漂移。
(cl:in-package #:eikonal.image)

(defparameter +image-animation-min-frame-delay+ 0.01d0
  "单帧延时下限（秒）。0 延时会把重绘定时器打满，按 10ms 处理。")

(defstruct (image-animation
             (:constructor %make-image-animation)
             (:copier nil))
  "一张已解码动画。FRAMES 是 CLIM pattern 的简单向量；DELAYS 是秒（double-float）；
CUMULATIVE 是延时前缀和；LOOP-COUNT 为 0 表示无限循环。"
  (frames #() :type vector :read-only t)
  (delays #() :type vector :read-only t)
  (cumulative #() :type vector :read-only t)
  (loop-count 0 :type (integer 0 *) :read-only t)
  (total-duration 0d0 :type double-float :read-only t)
  (canvas-width 0 :type (integer 0 *) :read-only t)
  (canvas-height 0 :type (integer 0 *) :read-only t)
  (byte-size 0 :type (integer 0 *) :read-only t))

(defun make-image-animation (frames delays &key (loop-count 0)
                                            canvas-width canvas-height)
  "由 FRAMES 与 DELAYS（秒，正数）造一个动画；延时过小按 10ms 计。"
  (let* ((count (length frames))
         (delays (map 'vector (lambda (delay)
                                (max +image-animation-min-frame-delay+
                                     (coerce delay 'double-float)))
                      delays))
         (cumulative (make-array count :element-type 'double-float))
         (total 0d0))
    (unless (= count (length delays))
      (error "帧数（~d）与延时数（~d）不一致。" count (length delays)))
    (dotimes (index count)
      (incf total (aref delays index))
      (setf (aref cumulative index) total))
    (%make-image-animation
     :frames (coerce frames 'simple-vector)
     :delays delays
     :cumulative cumulative
     :loop-count (max 0 (or loop-count 0))
     :total-duration total
     :canvas-width (or canvas-width 0)
     :canvas-height (or canvas-height 0)
     :byte-size (* 4 (or canvas-width 0) (or canvas-height 0) count))))

(defun image-animation-frame-count (animation)
  (length (image-animation-frames animation)))

(defun image-animation-finished-p (animation elapsed)
  "有限循环播完（或单帧）时真。ELAPSED 是秒。"
  (let ((plays (image-animation-loop-count animation))
        (total (image-animation-total-duration animation)))
    (or (<= (image-animation-frame-count animation) 1)
        (<= total 0)
        (and (> plays 0) (>= elapsed (* total plays))))))

(defun image-animation-frame-at (animation elapsed)
  "ELAPSED 秒时该显示的帧下标；ANIMATION 没有帧给 NIL。"
  (let ((count (image-animation-frame-count animation))
        (total (image-animation-total-duration animation)))
    (cond
      ((zerop count) nil)
      ((or (<= total 0) (= count 1)) 0)
      ((and (> (image-animation-loop-count animation) 0)
            (>= elapsed (* total (image-animation-loop-count animation))))
       (1- count))
      (t
       (let* ((local (mod (max 0d0 elapsed) total))
              (cumulative (image-animation-cumulative animation)))
         (loop for index below count
               when (< local (aref cumulative index))
                 do (return index)
               finally (return (1- count))))))))

(defun image-animation-next-frame-delay (animation elapsed)
  "ELAPSED 之后到下一帧边界的秒数；已经播完 / 单帧给 NIL。"
  (let ((count (image-animation-frame-count animation))
        (total (image-animation-total-duration animation)))
    (unless (or (<= count 1) (<= total 0)
                (image-animation-finished-p animation elapsed))
      (let* ((local (mod (max 0d0 elapsed) total))
             (cumulative (image-animation-cumulative animation)))
        (dotimes (index count)
          (let ((boundary (aref cumulative index)))
            (when (> boundary local)
              (return-from image-animation-next-frame-delay
                (- boundary local)))))
        (max +image-animation-min-frame-delay+ (- total local))))))

