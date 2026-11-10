;;; 探针：第二个字体（FreeSerif）注册上了没有、那些字形画不画得出来。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(format t "~&@@@ :free-serif 可用 = ~a~%"
        eikonal.math::*fallback-font-available-p*)
(format t "~&@@@ 家族表里的 free-serif: ~a~%"
        (assoc '(:free-serif :roman)
               (symbol-value (find-symbol "*FAMILIES/FACES*" "EIKONAL.CLIM.TRUETYPE"))
               :test #'equal))
(format t "~&@@@ \\<frak-A\\> 的 unicode-fallback = ~s~%"
        (multiple-value-list (eikonal.math::unicode-fallback "frak-A")))
(format t "~&@@@ \\<b-A\\> 的 unicode-fallback = ~s~%"
        (multiple-value-list (eikonal.math::unicode-fallback "b-A")))
(format t "~&@@@ \\<Bumpeq\\> 的 unicode-fallback = ~s~%"
        (multiple-value-list (eikonal.math::unicode-fallback "Bumpeq")))

(defun dark-p (pixel)
  (and (> (ldb (byte 8 24) pixel) 128)
       (< (ldb (byte 8 16) pixel) 128)
       (< (ldb (byte 8 8) pixel) 128)
       (< (ldb (byte 8 0) pixel) 128)))

(defun ink-of (markup)
  "把公式画进一行，返回 (values 暗像素数 横向跨度 纵向跨度)。"
  (let ((formula (eikonal.math:make-math-formula (read-from-string markup) :scale 4/65536))
        (image nil))
    (eikonal.clim.raster-image:with-output-to-rgba-pattern (stream :width 400 :height 200)
      (let* ((buffer (eikonal.base:make-empty-standard-buffer))
             (_ (eikonal.text.editing:insert-item (eikonal.text.editing:point buffer) formula))
             (syntax-view (make-instance 'eikonal.editor.base:line-cache-view
                                         :buffer buffer))
             (view (eikonal.editor.base:make-eikonal.clim.view syntax-view))
             (record (eikonal.editor.base:output-history view)))
        (declare (ignore _))
        (reinitialize-instance record :stream stream)
        (setf (eikonal.clim:stream-default-view stream) view)
        (eikonal.base:update-view-from-analyzer syntax-view record)
        (setf image
              (eikonal.clim.raster-image:with-output-to-rgba-pattern (canvas :width 400 :height 200)
                (setf (eikonal.clim:stream-default-view canvas) view)
                (eikonal.editor.fundamental-view::draw-line
                 canvas record
                 (eikonal.editor.fundamental-view::contents-of-line record 0)
                 0)))))
    (let ((array (climi::pattern-array image))
          (width (climi::pattern-width image))
          (height (climi::pattern-height image))
          (count 0) (xmin nil) (xmax nil) (ymin nil) (ymax nil))
      (dotimes (y height)
        (dotimes (x width)
          (when (dark-p (aref array y x))
            (incf count)
            (setf xmin (if xmin (min xmin x) x)
                  xmax (if xmax (max xmax x) x)
                  ymin (if ymin (min ymin y) y)
                  ymax (if ymax (max ymax y) y)))))
      (values count (and xmin (- xmax xmin)) (and ymin (- ymax ymin))))))

(dolist (markup (list "(math frak-A)"
                      "(math frak-a)"
                      "(math b-A)"
                      "(math Bumpeq)"
                      "(math cal-A)"
                      "(math bbb-R)"
                      "(math alpha)"))
  (multiple-value-bind (ink w h) (ink-of markup)
    (format t "~&@@@ ~28a 墨迹 ~5a 跨 ~a×~a~%"
            markup ink w h)))

(format t "~&@@@ DONE~%")
(finish-output)
