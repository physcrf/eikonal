;;; check-image-display-cache.lisp --- RD3.1: target-size pattern cache.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-image-display-cache.lisp
;;;
;;; The cache is per image object: one nearest-neighbour display-size pattern,
;;; keyed by the source pattern (generation), target size and page/DPI.
;;; Animated objects bypass it; refresh clears it.

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.image" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun make-test-pattern ()
  (let ((array (make-array (list 2 2) :element-type '(unsigned-byte 32))))
    (setf (aref array 0 0) #xFFFF0000
          (aref array 0 1) #x8000FF00
          (aref array 1 0) #xFF0000FF
          (aref array 1 1) #x40FFFFFF)
    (make-instance 'eikonal.clim.extensions:image-pattern :array array)))

(defun object-with-pattern (pattern width)
  (let ((object (eikonal.image:make-image "probe.png" :width width)))
    (setf (eikonal.image::%pattern object) pattern
          (eikonal.image::%pattern-tried-p object) t)
    object))

(defun draw-image (object width height)
  (eikonal.clim.raster-image:with-output-to-rgba-pattern
      (stream :width width :height height)
    (eikonal.editor.api:draw-inline-object object stream 0 height height)))

(let* ((source (make-test-pattern))
       (object (object-with-pattern source 4)))
  (check "初始没有显示尺寸缓存"
         (null (eikonal.image::%display-pattern object)))
  (let ((canvas (draw-image object 8 8))
        (first-cache nil))
    (declare (ignore canvas))
    (setf first-cache (eikonal.image::%display-pattern object))
    (check "首次绘制生成并缓存目标尺寸 pattern"
           (and first-cache
                (= 4 (eikonal.clim:pattern-width first-cache))
                (= 4 (eikonal.clim:pattern-height first-cache))))
    (check "缩放保留 ARGB alpha"
           (let ((array (eikonal.clim.extensions:pattern-array first-cache)))
             (and (= (ldb (byte 8 24) (aref array 0 0)) #xFF)
                  (= (ldb (byte 8 24) (aref array 1 1)) #x40))))
    (check "源像素重复/映射到目标（左上和右下）"
           (let ((array (eikonal.clim.extensions:pattern-array first-cache)))
             (and (= (aref array 0 0) #xFFFF0000)
                  (= (aref array 3 3) #x40FFFFFF))))
    (draw-image object 8 8)
    (check "第二次绘制复用缓存对象"
           (eq first-cache (eikonal.image::%display-pattern object)))
    (dotimes (i 20) (draw-image object 8 8))
    (check "重复重放不增长缓存（仍是同一对象）"
           (eq first-cache (eikonal.image::%display-pattern object)))
    ;; A different target size must resample and replace the one-slot cache.
    (setf (eikonal.image:image-object-width object) 3)
    (draw-image object 8 8)
    (let ((small (eikonal.image::%display-pattern object)))
      (check "目标尺寸变化后重新缩放"
             (and (not (eq first-cache small))
                  (= 3 (eikonal.clim:pattern-width small))
                  (= 3 (eikonal.clim:pattern-height small)))))
    ;; A new decoded pattern is a new generation even if the source path is the
    ;; same; the key includes the pattern object.
    (let* ((before (eikonal.image::%display-pattern object))
           (new-source (make-test-pattern)))
      (setf (eikonal.image::%pattern object) new-source)
      (draw-image object 8 8)
      (check "源 pattern 换新后重算"
             (not (eq before (eikonal.image::%display-pattern object))))
      ;; refresh clears the one-slot cache outright.
      (eikonal.image:refresh-image-object object)
      (check "refresh 清掉显示尺寸缓存"
             (and (null (eikonal.image::%display-pattern object))
                  (null (eikonal.image::%display-pattern-key object))))))
  ;; Animations must never pin one frame in this cache.
  (let ((object (object-with-pattern (make-test-pattern) 4)))
    (setf (eikonal.image::%animation object) t)
    (check "动画对象跳过显示缓存"
           (null (eikonal.image::%image-display-pattern
                  object (eikonal.image::%pattern object) 4 4)))))

(format t "~&@@@ image display cache：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ IMAGE-DISPLAY-CACHE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ IMAGE-DISPLAY-CACHE-FAILED~%") (uiop:quit 1)))
