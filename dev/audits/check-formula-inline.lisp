;;; 审计 11：数学公式当作行内对象 —— 度量来自 TeX 盒，绘制走 CLIM 遍历。
;;;
;;; 验证：
;;;   * TYPESETTING 排出的盒给出精确的 width/ascent/descent（这里是 px）；
;;;   * 公式作为 buffer item 插进一行后，布局按它的实测宽高排（列 → x 包含它）；
;;;   * 行高被公式撑起来（分数有 depth）；
;;;   * 命中测试落在公式所在的那一列；
;;;   * 真的画出来：公式盒子范围内有墨迹像素。
;;;
;;;   sbcl --non-interactive --load check-formula-inline.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  ;; 核心（含 fundamental 视图）+ 画到位图用的后端 + **显式**加载公式扩展：
  ;; eikonal.math 不在 eikonal.package 的默认列表里，它是一个
  ;; "想要才加载"的例子（见 code/package/eikonal.package.asd）。
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defparameter *failures* 0)

(defun check (label ok &optional detail)
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok label detail)
  (unless ok (incf *failures*)))

(defun char-tree (family code)
  (eikonal.typesetting:make-math-char-tree
   (eikonal.typesetting:make-mchar :family family :code code)))

;;; cmmi 的 x 是 120，cmr 的数字/字母就是 ASCII
(defun x-squared () (eikonal.typesetting:make-superscript-tree (char-tree 1 120)
                                                        (char-tree 0 50)))
(defun a-over-b () (eikonal.typesetting:make-fraction-tree (char-tree 0 97)
                                                   (char-tree 0 98)))

(defparameter *scale* 2/65536)          ; 每 pt 两像素，字够大能看出墨迹

(defun buffer-text (buffer)
  (loop for i from 0 below (eikonal.cluffer:line-count buffer)
        collect (coerce (eikonal.cluffer:items (eikonal.cluffer:find-line buffer i)) 'string)))

(defun make-line-buffer (object)
  "\"a\" + OBJECT + \"b\""
  (let* ((buffer (eikonal.base:make-empty-standard-buffer))
         (cursor (eikonal.text.editing:point buffer)))
    (eikonal.cluffer:insert-item cursor #\a)
    (eikonal.cluffer:insert-item cursor object)
    (eikonal.cluffer:insert-item cursor #\b)
    buffer))

(defun make-view (stream buffer)
  (let* ((syntax-view (make-instance 'eikonal.syntax.fundamental:view
                                     :buffer buffer))
         (clim-view (eikonal.editor.base:make-eikonal.clim.view syntax-view))
         (record (eikonal.editor.base:output-history clim-view)))
    (reinitialize-instance record :stream stream)
    (setf (eikonal.clim:stream-default-view stream) clim-view)
    (eikonal.base:update-view-from-analyzer syntax-view record)
    clim-view))

(defun dark-p (pixel)
  (and (> (ldb (byte 8 24) pixel) 128)
       (< (ldb (byte 8 16) pixel) 128)
       (< (ldb (byte 8 8) pixel) 128)
       (< (ldb (byte 8 0) pixel) 128)))

(defun count-dark (image &key x1 y1 x2 y2)
  "Dark pixels of IMAGE, optionally only inside the rectangle."
  (let ((array (climi::pattern-array image))
        (width (climi::pattern-width image))
        (height (climi::pattern-height image))
        (count 0))
    (dotimes (y height)
      (dotimes (x width)
        (when (and (or (null x1) (<= x1 x (or x2 width)))
                   (or (null y1) (<= y1 y (or y2 height)))
                   (dark-p (aref array y x)))
          (incf count))))
    count))

(defparameter *formula* nil)
(defparameter *sizes* nil)
(defparameter *segments* nil)
(defparameter *line-height* nil)
(defparameter *text-height* nil)
(defparameter *formula-width* nil)
(defparameter *dark-in-box* nil)
(defparameter *dark-outside* nil)
(defparameter *hit* nil)
(defparameter *fraction-size* nil)
(defparameter *fraction-line-height* nil)

(eikonal.clim.raster-image:with-output-to-rgba-pattern (stream :width 600 :height 200)
  (setf *text-height*
        (eikonal.clim:text-style-height (eikonal.clim:medium-text-style stream) stream))
  (setf *formula* (eikonal.math:make-formula (x-squared)
                                                    :scale *scale*)
        *sizes* (multiple-value-list
                 (eikonal.math:formula-size *formula*))
        *fraction-size* (multiple-value-list
                         (eikonal.math:formula-size
                          (eikonal.math:make-formula (a-over-b)
                                                            :scale *scale*))))
  (let* ((buffer (make-line-buffer *formula*))
         (view (make-view stream buffer))
         (record (eikonal.editor.base:output-history view))
         (layout (eikonal.editor.fundamental-view::line-layout-for
                  record stream 0
                  (eikonal.editor.fundamental-view::contents-of-line
                   record 0))))
    (setf *line-height* (eikonal.editor.base:view-line-height view 0)
          *formula-width* (eikonal.editor.base:view-line-width view 0)
          *segments*
          (mapcar (lambda (segment)
                    (list (eikonal.editor.fundamental-view::segment-kind
                           segment)
                          (eikonal.editor.fundamental-view::segment-start
                           segment)
                          (eikonal.editor.fundamental-view::segment-end
                           segment)
                          (round (eikonal.editor.fundamental-view::segment-x
                                  segment))
                          (round
                           (eikonal.editor.fundamental-view::segment-width
                            segment))))
                  (eikonal.editor.fundamental-view::line-layout-segments
                   layout)))
    ;; 命中公式中间：x = 公式段起点 + 半个公式宽
    ;;
    ;; SEGMENT-X 是**行内相对**的，而 VIEW-POSITION-AT-PIXEL 收的是窗格坐标 —— view 绘制
    ;; 时会给每一行加上 *TEXT-MARGIN* 那圈内边距（见 view/fundamental/view.lisp），
    ;; 这里跟着加，否则命中测试会落在公式左边的文本上。
    (let* ((segment (second (eikonal.editor.fundamental-view::line-layout-segments
                             layout)))
           (x (+ eikonal.editor.fundamental-view::*text-margin*
                 (eikonal.editor.fundamental-view::segment-x segment)
                 (/ (eikonal.editor.fundamental-view::segment-width segment)
                    4))))
      (setf *hit* (multiple-value-list
                   (eikonal.editor.base:view-position-at-pixel
                    view x 3))))
    ;; 画出来，数公式盒子内 / 外的墨迹
    (let* ((segment (second (eikonal.editor.fundamental-view::line-layout-segments
                             layout)))
           (x1 (floor (+ eikonal.editor.fundamental-view::*text-margin*
                         (eikonal.editor.fundamental-view::segment-x segment))))
           (x2 (ceiling (+ eikonal.editor.fundamental-view::*text-margin*
                           (eikonal.editor.fundamental-view::segment-x segment)
                           (eikonal.editor.fundamental-view::segment-width
                            segment))))
           (image (eikonal.clim.raster-image:with-output-to-rgba-pattern
                      (canvas :width 600 :height 200)
                    (setf (eikonal.clim:stream-default-view canvas) view)
                    (eikonal.editor.fundamental-view::draw-line
                     canvas record
                     (eikonal.editor.fundamental-view::contents-of-line
                      record 0) 0))))
      (setf *dark-in-box* (count-dark image :x1 x1 :x2 x2)
            *dark-outside* (count-dark image :x1 (+ x2 4))))))

;;; 分数那一行单独来一次，看 depth 是否把行撑高
(eikonal.clim.raster-image:with-output-to-rgba-pattern (stream :width 600 :height 200)
  (let* ((buffer (make-line-buffer (eikonal.math:make-formula
                                    (a-over-b) :scale *scale*)))
         (view (make-view stream buffer)))
    (setf *fraction-line-height*
          (eikonal.editor.base:view-line-height view 0))))

(format t "~&@@@ x^2 的 (width ascent descent) = ~s~%" *sizes*)
(format t "~&@@@ a/b 的 (width ascent descent) = ~s~%" *fraction-size*)
(format t "~&@@@ segments (kind start end x width) = ~s~%" *segments*)
(format t "~&@@@ 行高 = ~a（纯文本行高 ~a）~%" *line-height* *text-height*)
(format t "~&@@@ 公式盒内墨迹 = ~a，盒外右侧墨迹 = ~a~%" *dark-in-box*
        *dark-outside*)
(format t "~&@@@ 命中公式中间 = ~s~%" *hit*)

(check "公式有正的宽和 ascent" (and (plusp (first *sizes*))
                                    (plusp (second *sizes*)))
       (format nil "~s" *sizes*))
(check "x^2 的 depth 很小（上标不往下伸）" (< (third *sizes*) 1)
       (format nil "~a" (third *sizes*)))
(check "分数的 depth > 0（分母在基线下面）" (plusp (third *fraction-size*))
       (format nil "~a" (third *fraction-size*)))
(check "一行 = 文本 + 公式 + 文本 三段"
       (equal (mapcar #'first *segments*) '(:text :object :text))
       (format nil "~s" *segments*))
(check "公式段的宽度 = 公式自己的宽度"
       (< (abs (- (fifth (second *segments*)) (first *sizes*))) 2)
       (format nil "~a vs ~a" (fifth (second *segments*)) (first *sizes*)))
(check "行高被公式撑起来"
       (> *line-height* *text-height*)
       (format nil "~a > ~a" *line-height* *text-height*))
(check "分数那一行更高（有 depth）"
       (> *fraction-line-height* *line-height*)
       (format nil "~a > ~a" *fraction-line-height* *line-height*))
(check "命中公式中间落在公式所在列"
       (and (equal (first *hit*) 0) (equal (second *hit*) 1))
       (format nil "~s" *hit*))
(check "公式盒子里真的有墨迹" (plusp *dark-in-box*)
       (format nil "~a 个暗像素" *dark-in-box*))
(check "公式右边的文本也画出来了（b）" (plusp *dark-outside*)
       (format nil "~a 个暗像素" *dark-outside*))

(format t "~&@@@ 失败数 = ~a~%@@@ DONE~%" *failures*)
(finish-output)
