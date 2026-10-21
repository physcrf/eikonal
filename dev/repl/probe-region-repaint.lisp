;;; 验证第 2 步真的把重画限制在 region 覆盖的那几行。
;;;
;;;   ./repl-eval.sh probe-region-repaint.lisp
;;;
;;; 一个人为的小区域 repaint：只擦窗格坐标 y∈[500,600) 这条带（约 2 行）。
;;; 第 2 步之前，HANDLE-REPAINT :AFTER 会忘掉全部指纹再整屏重放，于是可见的
;;; 约 30 行全被重画；第 2 步之后只该重画与这条带相交的那 2~3 行。
;;; 用 DRAWL-LINE 的调用次数数出来——这是「真画了几行」的直接证据。
(cl:in-package #:cl-user)

(defparameter *draw-count* 0)

(defmethod eikonal.editor.fundamental-view::draw-line :around
    (pane (analyzer eikonal.editor.fundamental-view::output-history) contents
     line-number)
  (incf *draw-count*)
  (call-next-method))

(defun region-repaint-test (&optional frame)
  (let ((frame (or frame *frame*)))
    (on-frame-result
     (lambda ()
       (let* ((pane (find-text-pane frame))
              (visible (eikonal.clim:pane-viewport-region pane)))
         (multiple-value-bind (vl vt vr vb)
             (eikonal.clim:bounding-rectangle* visible)
           (declare (ignore vl vr))
           ;; 取可见带竖直方向的中间 100 像素，避开首尾
           (let* ((mid (/ (+ vt vb) 2))
                  (band (eikonal.clim:make-bounding-rectangle
                         0 (- mid 50) 1000 (+ mid 50))))
             (setf *draw-count* 0)
             (eikonal.clim:dispatch-repaint pane band)
             (sleep 0.3)
             (list :scroll (pane-scroll-y frame)
                   :visible-y (list (round vt) (round vb))
                   :band-y (list (round (- mid 50)) (round (+ mid 50)))
                   :draw-count *draw-count*)))))
     frame)))

(format t "~&@@@ 小区域 repaint = ~s~%" (region-repaint-test))
