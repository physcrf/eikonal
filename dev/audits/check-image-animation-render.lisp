;;; 审计：APNG 在文档绘制路径里按帧播放（P5）。
;;;
;;;   sbcl --non-interactive --load check-image-animation-render.lisp
;;;
;;; 不开窗口：把带 APNG 的 document typeset 后画到离屏 RGBA pattern，
;;; 第 0 帧应只有红色，过 120ms 后应只有蓝色；同时验 OBJECT-SINK 收到的动画矩形。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.image" :silent t)
  (ql:quickload "eikonal.clim.bitmaps" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defparameter *fixture*
  (merge-pathnames "eikonal.image/tests/fixtures/big.png" (truename *workspace*)))

(defun pattern-array-of (pattern)
  (funcall (find-symbol "PATTERN-ARRAY" "EIKONAL.CLIM.INTERNALS") pattern))

(defun count-colour (pattern predicate)
  (let* ((array (pattern-array-of pattern))
         (height (array-dimension array 0))
         (width (array-dimension array 1))
         (count 0))
    (dotimes (y height count)
      (dotimes (x width)
        (when (funcall predicate (aref array y x))
          (incf count))))))

(defun red-p (pixel)
  (and (> (ldb (byte 8 16) pixel) 200)
       (< (ldb (byte 8 8) pixel) 80)
       (< (ldb (byte 8 0) pixel) 80)))

(defun blue-p (pixel)
  (and (< (ldb (byte 8 16) pixel) 80)
       (< (ldb (byte 8 8) pixel) 80)
       (> (ldb (byte 8 0) pixel) 200)))

(defun make-document (image)
  (let ((document (eikonal.document:make-text-document "APNG ")))
    (eikonal.document:document-insert
     document
     (eikonal.document:make-document-position
      (eikonal.document:document-node-count document) 0)
     (list (eikonal.document:make-inline-object image)))
    document))

(defun paint (document &key sink)
  (eikonal.clim.raster-image:with-output-to-rgba-pattern
      (stream :width 200 :height 80)
    (let ((layout (eikonal.typesetting:typeset-document
                   document
                   (eikonal.editor.base:make-clim-metrics stream)
                   :width 400)))
      (eikonal.editor.base:paint-typeset-layout
       layout stream :x 8 :y 8 :object-sink sink))))

(let* ((image (eikonal.image:make-image (namestring *fixture*)))
       (document (make-document image)))
  (check "APNG 源被识别" (eikonal.image:image-object-apng-source-p image))
  (check "同步解码得到动画"
         (and (eikonal.image:image-object-pattern image)
              (eikonal.image:image-object-animated-p image)))
  (check "base 协议报告动画对象"
         (eikonal.editor.base:animated-inline-object-p image))
  (let (seen)
    (let ((pattern (paint document
                          :sink (lambda (object x1 y1 x2 y2)
                                  (push (list object x1 y1 x2 y2) seen)))))
      (check "OBJECT-SINK 收集到动画对象"
             (and (= 1 (length seen)) (eq image (first (first seen)))))
      (check "第一帧红色"
             (and (= 64 (count-colour pattern #'red-p))
                  (zerop (count-colour pattern #'blue-p))))
      (check "第一帧的下一帧延时存在"
             (let ((delay (eikonal.editor.base:animated-inline-object-next-delay
                           image)))
               (and delay (plusp delay))))))
  (sleep 0.12)
  (let ((pattern (paint document)))
    (check "120ms 后第二帧蓝色"
           (and (= 64 (count-colour pattern #'blue-p))
                (zerop (count-colour pattern #'red-p))))))

(unless (report-audit :label "APNG 渲染检查") (uiop:quit 1))
(format t "~&@@@ IMAGE-ANIMATION-OK~%")
(finish-output)
