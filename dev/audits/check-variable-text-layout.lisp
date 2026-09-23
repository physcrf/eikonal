;;; 审计 8：不等宽 / 不等高布局是否真的成立。
;;;
;;; 用 RasterImage 后端（真 TTF 字体，不开窗）把 fundamental 视图挂到一个
;;; CLIM stream 上，给不同的行不同的 text style，然后检查：
;;;   * 行高、行顶（不等高）
;;;   * 列 -> x（比例字体下不再线性）
;;;   * x,y -> (行,列) 命中测试
;;;   * bounding-rectangle*
;;;   * 真的画出来时墨迹的高度也随字号变
;;;   * invalidate-layout 之后重新度量
;;;
;;;   sbcl --non-interactive --load check-variable-text-layout.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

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
 `(:source-registry
   (:tree ,*workspace*)
   :inherit-configuration))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t)
  (ql:quickload "eikonal.mcclim.raster.image" :silent t))

(defparameter *failures* 0)

(defun check (label ok &optional detail)
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok label detail)
  (unless ok (incf *failures*)))

(defun make-test-buffer ()
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (with-input-from-string (stream "aaaa
iiii
MMMM")
      (eikonal.base:fill-buffer-from-stream
       (eikonal.text.editing:point buffer) stream))
    buffer))

(defun make-test-view (stream style-function)
  "A fundamental view over three lines, displayed in STREAM."
  (let* ((buffer (make-test-buffer))
         (syntax-view (make-instance 'eikonal.syntax.fundamental:view
                                     :buffer buffer))
         (clim-view (eikonal.clim.base:make-climacs-clim-view syntax-view))
         (record (eikonal.clim.base:output-history clim-view)))
    (reinitialize-instance record :stream stream)
    (setf (eikonal.clim:stream-default-view stream) clim-view)
    (setf (eikonal.clim.view.fundamental:text-style-function clim-view)
          style-function)
    ;; The analyzer only knows about the lines after it has scavenged the buffer;
    ;; the editor does this from UPDATE-VIEW before every redisplay.
    (eikonal.base:update-view-from-analyzer syntax-view record)
    clim-view))

;;; 行 1 用 40 号字（更大），行 2 用比例字体。
(defun demo-style-function (default)
  (lambda (line-number contents)
    (declare (ignore contents))
    (case line-number
      (1 (eikonal.clim:make-text-style :fix :roman 40))
      (2 (eikonal.clim:make-text-style :sans-serif :roman 26))
      (t default))))

(defun ink-bounding-box (image)
  "Vertical extent of the drawn (dark, opaque) pixels of IMAGE."
  (let ((array (climi::pattern-array image))
        (width (climi::pattern-width image))
        (height (climi::pattern-height image))
        (min-y nil) (max-y nil))
    (dotimes (y height)
      (dotimes (x width)
        (let ((pixel (aref array y x)))
          (when (and (> (ldb (byte 8 24) pixel) 128)
                     (< (ldb (byte 8 16) pixel) 128)
                     (< (ldb (byte 8 8) pixel) 128)
                     (< (ldb (byte 8 0) pixel) 128))
            (setf min-y (if min-y (min min-y y) y)
                  max-y (if max-y (max max-y y) y))))))
    (values min-y max-y)))

(defparameter *heights* nil)
(defparameter *tops* nil)
(defparameter *column-1-x* nil)
(defparameter *column-10-x* nil)
(defparameter *bbox-width* nil)
(defparameter *bbox-height* nil)
(defparameter *ink-0* nil)
(defparameter *ink-1* nil)
(defparameter *hit* nil)
(defparameter *height-after-invalidate* nil)

(eikonal.mcclim.raster.image:with-output-to-rgba-pattern (stream :width 800 :height 400)
  (let* ((view (make-test-view stream
                               (demo-style-function
                                (eikonal.clim:medium-text-style stream))))
         (record (eikonal.clim.base:output-history view)))
    (format t "~&@@@ 调试: default-view 类型 = ~a，是 climacs 视图 = ~a，样式函数 = ~a~%"
            (type-of (eikonal.clim:stream-default-view stream))
            (typep (eikonal.clim:stream-default-view stream)
                   'eikonal.clim.base:climacs-clim-view)
            (eikonal.clim.view.fundamental:text-style-function view))
    (format t "~&@@@ 调试: 行 1 的样式 = ~s~%"
            (eikonal.clim.base:view-text-style
             view 1
             (eikonal.clim.view.fundamental::contents-of-line record 1)))
    (setf *heights* (loop for n from 0 below 3
                          collect (eikonal.clim.base:view-line-height
                                   view n))
          *tops* (loop for n from 0 below 3
                       collect (eikonal.clim.base:view-line-top view n))
          *column-1-x* (eikonal.clim.base:view-column-x view 2 1)
          *column-10-x* (eikonal.clim.base:view-column-x view 2 10))
    (multiple-value-bind (x1 y1 x2 y2) (eikonal.clim:bounding-rectangle* record)
      (declare (ignore x1 y1))
      (setf *bbox-width* x2 *bbox-height* y2))
    ;; 命中测试：行 1 的中间
    (setf *hit* (multiple-value-list
                 (eikonal.clim.base:view-position-at-pixel
                  view 5 (+ (second *tops*) (/ (second *heights*) 2)))))
    ;; 像素证据：把两行分别画到干净画布上
    (let ((contents-0 (eikonal.clim.view.fundamental::contents-of-line
                       record 0))
          (contents-1 (eikonal.clim.view.fundamental::contents-of-line
                       record 1)))
      (setf *ink-0*
            (multiple-value-list
             (ink-bounding-box
              (eikonal.mcclim.raster.image:with-output-to-rgba-pattern
                  (canvas :width 300 :height 200)
                (setf (eikonal.clim:stream-default-view canvas) view)
                (eikonal.clim.view.fundamental::draw-line
                 canvas record contents-0 0))))
            *ink-1*
            (multiple-value-list
             (ink-bounding-box
              (eikonal.mcclim.raster.image:with-output-to-rgba-pattern
                  (canvas :width 300 :height 200)
                (setf (eikonal.clim:stream-default-view canvas) view)
                (eikonal.clim.view.fundamental::draw-line
                 canvas record contents-1 1))))))
    ;; 换掉样式后 invalidate，重新度量
    (setf (eikonal.clim.view.fundamental:text-style-function view) nil)
    (eikonal.clim.view.fundamental:invalidate-layout record)
    (setf *height-after-invalidate*
          (eikonal.clim.base:view-line-height view 1))))

(format t "~&@@@ 行高 = ~s~%@@@ 行顶 = ~s~%" *heights* *tops*)
(format t "~&@@@ bounding-rectangle* = ~ax~a~%" *bbox-width* *bbox-height*)
(format t "~&@@@ 行内列 1 的 x = ~a，列 10 的 x = ~a（等宽假设下应是 ~a）~%"
        *column-1-x* *column-10-x* (* 10 *column-1-x*))
(format t "~&@@@ 命中 (5, 行 1 中间) = ~s~%" *hit*)
(format t "~&@@@ 墨迹 y 范围：26 号 = ~s，40 号 = ~s~%" *ink-0* *ink-1*)
(format t "~&@@@ invalidate 之后行 1 高 = ~a~%" *height-after-invalidate*)

(check "40 号行的行高大于 26 号行"
       (> (second *heights*) (first *heights*))
       (format nil "~a > ~a" (second *heights*) (first *heights*)))
(check "行顶按各自行高累加"
       (and (< (abs (- (second *tops*) (first *heights*))) 1e-6)
            (< (abs (- (third *tops*)
                       (+ (first *heights*) (second *heights*))))
               1e-6))
       (format nil "~s" *tops*))
(check "比例字体下列 -> x 非线性"
       (> (abs (- *column-10-x* (* 10 *column-1-x*))) 1)
       (format nil "列10=~a vs 10*列1=~a" *column-10-x* (* 10 *column-1-x*)))
(check "bounding 高度 = 三行行高之和"
       (< (abs (- *bbox-height* (reduce #'+ *heights*))) 1e-6)
       (format nil "~a vs ~a" *bbox-height* (reduce #'+ *heights*)))
(check "bounding 宽度 > 0" (plusp *bbox-width*) (format nil "~a" *bbox-width*))
(check "命中测试落回行 1"
       (equal (first *hit*) 1)
       (format nil "~s" *hit*))
(check "40 号字的墨迹比 26 号字高"
       (> (- (second *ink-1*) (first *ink-1*))
          (- (second *ink-0*) (first *ink-0*)))
       (format nil "40号 ~a vs 26号 ~a"
               (- (second *ink-1*) (first *ink-1*))
               (- (second *ink-0*) (first *ink-0*))))
(check "invalidate-layout 之后行高回到默认"
       (< *height-after-invalidate* (second *heights*))
       (format nil "~a < ~a" *height-after-invalidate* (second *heights*)))

(format t "~&@@@ 失败数 = ~a~%@@@ DONE~%" *failures*)
(finish-output)
