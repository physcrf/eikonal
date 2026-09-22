;;; 探针：第二个字体（FreeSerif）注册上了没有、那些字形画不画得出来。
(load (merge-pathnames "setup.lisp"
                       (merge-pathnames ".quicklisp/"
                                        (user-homedir-pathname))))
(defparameter *workspace* #p"/home/crf/.quicklisp/local-projects/")
(defparameter *fasl* (merge-pathnames "_second-climacs-fasl/" *workspace*))
(setf asdf:*user-cache* (merge-pathnames "user-cache/" *fasl*))
(asdf:initialize-output-translations
 `(:output-translations
   (,(merge-pathnames "**/*.*" *workspace*)
    ,(merge-pathnames "**/*.*" *fasl*))
   :inherit-configuration))
(asdf:initialize-source-registry
 `(:source-registry (:tree ,*workspace*) :inherit-configuration))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "second-climacs-clim" :silent t)
  (ql:quickload "mcclim-raster-image" :silent t)
  (ql:quickload "second-climacs-math" :silent t))

(format t "~&@@@ :free-serif 可用 = ~a~%"
        second-climacs-math::*fallback-font-available-p*)
(format t "~&@@@ 家族表里的 free-serif: ~a~%"
        (assoc '(:free-serif :roman)
               (symbol-value (find-symbol "*FAMILIES/FACES*" "MCCLIM-TRUETYPE"))
               :test #'equal))
(format t "~&@@@ \\<frak-A\\> 的 unicode-fallback = ~s~%"
        (multiple-value-list (second-climacs-math::unicode-fallback "frak-A")))
(format t "~&@@@ \\<b-A\\> 的 unicode-fallback = ~s~%"
        (multiple-value-list (second-climacs-math::unicode-fallback "b-A")))
(format t "~&@@@ \\<Bumpeq\\> 的 unicode-fallback = ~s~%"
        (multiple-value-list (second-climacs-math::unicode-fallback "Bumpeq")))

(defun dark-p (pixel)
  (and (> (ldb (byte 8 24) pixel) 128)
       (< (ldb (byte 8 16) pixel) 128)
       (< (ldb (byte 8 8) pixel) 128)
       (< (ldb (byte 8 0) pixel) 128)))

(defun ink-of (markup)
  "把公式画进一行，返回 (values 暗像素数 横向跨度 纵向跨度)。"
  (let ((formula (second-climacs-math:make-math-formula (read-from-string markup) :scale 4/65536))
        (image nil))
    (mcclim-raster-image:with-output-to-rgba-pattern (stream :width 400 :height 200)
      (let* ((buffer (second-climacs-base:make-empty-standard-buffer))
             (_ (cluffer:insert-item (text.editing:point buffer) formula))
             (syntax-view (make-instance 'second-climacs-syntax-fundamental:view
                                         :buffer buffer))
             (view (second-climacs-clim-base:make-climacs-clim-view syntax-view))
             (record (second-climacs-clim-base:output-history view)))
        (declare (ignore _))
        (reinitialize-instance record :stream stream)
        (setf (clim:stream-default-view stream) view)
        (second-climacs-base:update-view-from-analyzer syntax-view record)
        (setf image
              (mcclim-raster-image:with-output-to-rgba-pattern (canvas :width 400 :height 200)
                (setf (clim:stream-default-view canvas) view)
                (second-climacs-clim-view-fundamental::draw-line
                 canvas record
                 (second-climacs-clim-view-fundamental::contents-of-line record 0)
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
