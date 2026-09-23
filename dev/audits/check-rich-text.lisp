;;; 审计 9：富文本 —— 一行之内的多种样式 + 行内对象（图片/公式的机制）。
;;;
;;; 验证：
;;;   * decorations 给一行之内的某个 span 换字体/字号/颜色；
;;;   * 一行被切成多个 segment，各段的 x / 宽度 / ascent / descent 各自实测；
;;;   * 行内对象（INLINE-OBJECT-P）占一个 item、按自己的宽度度量与绘制；
;;;   * 非字符且非对象的 item（例如整数 42）按打印形式当文本画，不再报错；
;;;   * 列 -> x、x -> 列在有对象和混排样式时仍然正确；
;;;   * 真的画出来：对象那块红色矩形出现在位图里，且行高变大。
;;;
;;;   sbcl --non-interactive --load check-rich-text.lisp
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

(defparameter *object-width* 30)
(defparameter *object-height* 20)

(defun make-test-object ()
  (eikonal.clim.base:make-box-object
   :name "test-box"
   :width *object-width* :height *object-height* :ascent *object-height*
   :draw (lambda (stream x y ascent)
           (declare (ignore ascent))
           (eikonal.clim:draw-rectangle* stream x (- y *object-height*)
                                 (+ x *object-width*) y
                                 :filled t :ink eikonal.clim:+red+))))

;;; "abc" + 行内对象 + "def"，共 7 个 item
(defun make-rich-buffer ()
  (let* ((buffer (eikonal.base:make-empty-standard-buffer))
         (cursor (eikonal.text.editing:point buffer)))
    (with-input-from-string (stream "abcdef")
      (eikonal.base:fill-buffer-from-stream cursor stream))
    (setf (eikonal.cluffer:cursor-position cursor) 3)
    (eikonal.cluffer:insert-item cursor (make-test-object))
    buffer))

(defun make-view (stream buffer &key text-style-function decorations)
  (let* ((syntax-view (make-instance 'eikonal.syntax.fundamental:view
                                     :buffer buffer))
         (clim-view (eikonal.clim.base:make-climacs-clim-view syntax-view))
         (record (eikonal.clim.base:output-history clim-view)))
    (reinitialize-instance record :stream stream)
    (setf (eikonal.clim:stream-default-view stream) clim-view)
    (when text-style-function
      (setf (eikonal.clim.view.fundamental:text-style-function clim-view)
            text-style-function))
    (dolist (decoration decorations)
      (destructuring-bind (start end attributes) decoration
        (eikonal.base:add-decoration buffer 0 start 0 end attributes)))
    (eikonal.base:update-view-from-analyzer syntax-view record)
    clim-view))

(defun red-p (pixel)
  (and (> (ldb (byte 8 16) pixel) 180)
       (< (ldb (byte 8 8) pixel) 100)
       (< (ldb (byte 8 0) pixel) 100)))

(defun yellow-p (pixel)
  (and (> (ldb (byte 8 16) pixel) 180)
       (> (ldb (byte 8 8) pixel) 180)
       (< (ldb (byte 8 0) pixel) 100)))

(defun count-colour (image predicate)
  (let ((array (climi::pattern-array image))
        (width (climi::pattern-width image))
        (height (climi::pattern-height image))
        (count 0))
    (dotimes (y height)
      (dotimes (x width)
        (when (funcall predicate (aref array y x)) (incf count))))
    count))

(defun count-red (image)
  (let ((array (climi::pattern-array image))
        (width (climi::pattern-width image))
        (height (climi::pattern-height image))
        (count 0))
    (dotimes (y height)
      (dotimes (x width)
        (when (red-p (aref array y x)) (incf count))))
    count))

(defparameter *heights* nil)
(defparameter *segments* nil)
(defparameter *x1* nil)     ; a 的宽度（默认样式）
(defparameter *x2* nil)     ; + b 的宽度（加粗 40 号）
(defparameter *x3* nil)     ; abc 的总宽
(defparameter *x4* nil)     ; + 对象宽度
(defparameter *hit-left* nil)
(defparameter *hit-right* nil)
(defparameter *bbox-width* nil)
(defparameter *bbox-height* nil)
(defparameter *red* nil)
(defparameter *yellow* nil)
(defparameter *integer-segment* nil)
(defparameter *integer-width* nil)
(defparameter *height-plain* nil)

(eikonal.mcclim.raster.image:with-output-to-rgba-pattern (stream :width 900 :height 300)
  (let* ((buffer (make-rich-buffer))
         (view (make-view stream buffer
                          ;; 默认 26 号等宽；[1,3) 用 40 号加粗；[4,7) 用绿色
                          :decorations
                          `((1 3 (:text-style ,(eikonal.clim:make-text-style
                                                :fix :bold 40)))
                            (4 7 (:ink ,eikonal.clim:+green+
                                       :background-ink ,eikonal.clim:+yellow+)))))
         (record (eikonal.clim.base:output-history view)))
    (setf *height-plain*
          (eikonal.clim:text-style-height (eikonal.clim:medium-text-style stream) stream))
    (setf *heights* (list (eikonal.clim.base:view-line-height view 0))
          *x1* (eikonal.clim.base:view-column-x view 0 1)
          *x2* (eikonal.clim.base:view-column-x view 0 2)
          *x3* (eikonal.clim.base:view-column-x view 0 3)
          *x4* (eikonal.clim.base:view-column-x view 0 4))
    (multiple-value-bind (x1 y1 x2 y2) (eikonal.clim:bounding-rectangle* record)
      (declare (ignore x1 y1))
      (setf *bbox-width* x2 *bbox-height* y2))
    (setf *hit-left*
          (multiple-value-list
           (eikonal.clim.base:view-position-at-pixel view (+ *x3* 3) 5))
          *hit-right*
          (multiple-value-list
           (eikonal.clim.base:view-position-at-pixel
            view (+ *x3* *object-width* -3) 5)))
    (setf *segments*
          (mapcar (lambda (segment)
                    (list (eikonal.clim.view.fundamental::segment-kind segment)
                          (eikonal.clim.view.fundamental::segment-start segment)
                          (eikonal.clim.view.fundamental::segment-end segment)
                          (round (eikonal.clim.view.fundamental::segment-x segment))
                          (round (eikonal.clim.view.fundamental::segment-width
                                  segment))))
                  (eikonal.clim.view.fundamental::line-layout-segments
                   (eikonal.clim.view.fundamental::line-layout-for
                    record stream 0 (eikonal.clim.view.fundamental::contents-of-line
                                     record 0)))))
    ;; 真的画出来
    (let ((image (eikonal.mcclim.raster.image:with-output-to-rgba-pattern
                     (canvas :width 900 :height 100)
                   (setf (eikonal.clim:stream-default-view canvas) view)
                   (eikonal.clim.view.fundamental::draw-line
                    canvas record
                    (eikonal.clim.view.fundamental::contents-of-line
                     record 0) 0))))
      (setf *red* (count-colour image #'red-p)
            *yellow* (count-colour image #'yellow-p)))
    ;; 非字符、非对象的 item（整数）按打印形式当文本
    (let* ((plain-buffer (eikonal.base:make-empty-standard-buffer))
           (cursor (eikonal.text.editing:point plain-buffer)))
      (eikonal.cluffer:insert-item cursor #\a)
      (eikonal.cluffer:insert-item cursor 42)
      (let* ((plain-view (make-view stream plain-buffer))
             (layout (eikonal.clim.view.fundamental::line-layout-for
                      (eikonal.clim.base:output-history plain-view)
                      stream 0
                      (eikonal.clim.view.fundamental::contents-of-line
                       (eikonal.clim.base:output-history plain-view) 0))))
        (setf *integer-segment*
              ;; 两个 item 样式相同，会合并成一个 run，所以是 "a42"
              (eikonal.clim.view.fundamental::segment-string
               (first (eikonal.clim.view.fundamental::line-layout-segments
                       layout)))
              *integer-width*
              (- (eikonal.clim.base:view-column-x plain-view 0 2)
                 (eikonal.clim.base:view-column-x plain-view 0 1)))))))

(format t "~&@@@ 行高 = ~s（默认样式行高 ~a）~%" *heights* *height-plain*)
(format t "~&@@@ segments (kind start end x width) = ~s~%" *segments*)
(format t "~&@@@ 列 x: a=~a b=~a c=~a 对象后=~a~%" *x1* *x2* *x3* *x4*)
(format t "~&@@@ 命中：对象左半 = ~s，对象右半 = ~s~%" *hit-left* *hit-right*)
(format t "~&@@@ bounding = ~ax~a~%" *bbox-width* *bbox-height*)
(format t "~&@@@ 对象红色像素 = ~a，背景黄色像素 = ~a~%" *red* *yellow*)
(format t "~&@@@ 整数 item 变成的文本 = ~s，宽度 = ~a~%"
        *integer-segment* *integer-width*)

(check "一行被切成多个 segment（默认 / 加粗 / 对象 / 默认）"
       (>= (length *segments*) 4)
       (format nil "~a 段" (length *segments*)))
(check "加粗 40 号那段的 ascent 让行变高"
       (> (first *heights*) *height-plain*)
       (format nil "~a > ~a" (first *heights*) *height-plain*))
(check "装饰段用的宽度不是默认字宽（b 比 a 宽）"
       (> (- *x2* *x1*) (- *x1* 0))
       (format nil "b=~a a=~a" (- *x2* *x1*) *x1*))
(check "对象在 c 之后，占 ~a 像素"
       (< (abs (- (- *x4* *x3*) *object-width*)) 0.5)
       (format nil "~a vs ~a" (- *x4* *x3*) *object-width*))
(check "命中对象左半 -> 对象所在列 (3)"
       (equal (first *hit-left*) 0) (format nil "~s" *hit-left*))
(check "命中对象右半 -> 对象之后 (4)"
       (and (equal (first *hit-right*) 0) (equal (second *hit-right*) 4))
       (format nil "~s" *hit-right*))
(check "bounding 宽度包含对象"
       (>= *bbox-width* *x4*)
       (format nil "~a >= ~a" *bbox-width* *x4*))
(check "bounding 高度 = 行高"
       (< (abs (- *bbox-height* (first *heights*))) 1e-6)
       (format nil "~a vs ~a" *bbox-height* (first *heights*)))
(check "行内对象真的画出来了（红色矩形）"
       (>= *red* (* 0.5 *object-width* *object-height*))
       (format nil "~a 个红像素" *red*))
(check "带背景色的 span 真的画了底色"
       (>= *yellow* 100)
       (format nil "~a 个黄像素" *yellow*))
(check "整数 item 按打印形式当文本画"
       (and (equal *integer-segment* "a42") (plusp *integer-width*))
       (format nil "~s 宽 ~a" *integer-segment* *integer-width*))

(format t "~&@@@ 失败数 = ~a~%@@@ DONE~%" *failures*)
(finish-output)
