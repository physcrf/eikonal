;;; 审计：L5 版面的滚动/多窗格绘制（raster，不依赖窗口事件循环）。
;;;
;;;   sbcl --non-interactive --load check-l5-scroll.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t)
  (ql:quickload "eikonal.presentation" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defun make-document ()
  (let ((formula (eikonal.math:make-math-formula
                  (eikonal.math:seq (eikonal.math:var "a") #\+ (eikonal.math:var "b")
                                    #\+ (eikonal.math:var "c") #\+ (eikonal.math:var "d")
                                    #\+ (eikonal.math:var "e") #\+ (eikonal.math:var "f")))))
    (eikonal.document:make-simple-document
     :nodes (list (eikonal.document:make-text-run "before")
                  (eikonal.document:make-line-break)
                  (eikonal.document:make-inline-object formula)
                  (eikonal.document:make-line-break)
                  (eikonal.document:make-text-run "after")))))

(defun make-layout ()
  (let (layout)
    (eikonal.clim.extensions:with-output-to-drawing-stream
        (stream :raster :pattern :width 320 :height 500 :recording-p t)
      (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
             (eikonal.editor.base::*document-surface-style-stream* stream)
             (eikonal.math::*formula-subformula-breaking-p* t))
        (setf layout
              (eikonal.typesetting:typeset-document
               (make-document) metrics :width 90
               :style-context
               #'eikonal.editor.base::document-surface-style-context))))
    layout))

(defun ink-bounds (pattern)
  (let* ((array (eikonal.clim.internals::pattern-array pattern))
         (height (array-dimension array 0))
         (width (array-dimension array 1))
         (min-x nil) (min-y nil) (max-x nil) (max-y nil))
    (dotimes (y height)
      (dotimes (x width)
        (unless (= (aref array y x) #xFFFFFFFF)
          (setf min-x (if min-x (min min-x x) x)
                min-y (if min-y (min min-y y) y)
                max-x (if max-x (max max-x x) x)
                max-y (if max-y (max max-y y) y)))))
    (when min-x (list min-x min-y max-x max-y))))

(defun paint-at (layout draw-y)
  (eikonal.clim.extensions:with-output-to-drawing-stream
      (stream :raster :pattern :width 200 :height 160 :recording-p nil)
    (eikonal.clim:draw-rectangle* stream 0 0 200 160 :filled t
                                  :ink eikonal.clim:+white+)
    (eikonal.editor.base:paint-typeset-layout layout stream :x 0 :y draw-y)))

(let* ((layout (make-layout))
       (piece-count 0))
  (eikonal.typesetting:map-box-tree
   layout
   (lambda (box x y line)
     (declare (ignore x y line))
     (when (typep box 'eikonal.editor.base::typeset-object-piece-box)
       (incf piece-count))))
  (let* ((top (ink-bounds (paint-at layout 0)))
         (scrolled (ink-bounds (paint-at layout 20)))
         (other-pane (ink-bounds (paint-at layout 0))))
    (check "L5 版面里有多片公式盒" (>= piece-count 2) piece-count)
    (check "未滚动时版面有墨" (not (null top)) top)
    (check "滚动 20px 后仍有墨" (not (null scrolled)) scrolled)
    (check "滚动使墨迹整体下移（顶边约 +20）"
           (and top scrolled
                (<= (abs (- (- (second scrolled) (second top)) 20)) 2))
           (list :top top :scrolled scrolled))
    (check "同一版面画到第二个窗格结果一致" (equal top other-pane)
           (list :top top :other other-pane))))

(report-audit :label "L5 滚动/多窗格")
(unless (eq :ok (report-audit :label "L5 滚动/多窗格"))
  (uiop:quit 1))
(format t "~&@@@ L5-SCROLL-OK~%")
(finish-output)
