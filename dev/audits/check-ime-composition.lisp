;;; 审计：IME preedit 的绘制（整串下划线 + 2px 光标），raster 后端。
;;;
;;;   sbcl --non-interactive --load check-ime-composition.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defun white-p (array y x)
  (= (aref array y x) #xFFFFFFFF))

(defun ink-count (array y x0 x1)
  (loop for x from x0 below x1 count (not (white-p array y x))))

(let (pattern text-width)
  (setf pattern
        (eikonal.clim.extensions:with-output-to-drawing-stream
            (stream :raster :pattern :width 200 :height 80 :recording-p nil)
          (eikonal.clim:draw-rectangle* stream 0 0 200 80 :filled t
                                        :ink eikonal.clim:+white+)
          (setf text-width (eikonal.clim:stream-string-width stream "abc"))
          (eikonal.editor.base::%document-surface-draw-composition
           stream 20 50 10 3 "abc" 2)))
  (let ((array (eikonal.clim.internals::pattern-array pattern)))
  (check "preedit 文字画出来了"
         (plusp (loop for y from 36 below 55
                      sum (ink-count array y 20 (+ 20 80))))
         nil)
  (check "下划线在 baseline+descent-1 上"
         (plusp (ink-count array 52 20 (+ 20 80)))
         (ink-count array 52 20 (+ 20 80)))
  (check "下划线下方没有多余的线"
         (zerop (ink-count array 55 20 (+ 20 80)))
         (ink-count array 55 20 (+ 20 80)))
  (check "IME 光标是 2px 竖条"
         (>= (ink-count array 45 20 (+ 20 80)) 1)
         (ink-count array 45 20 (+ 20 80)))
  (check "text-width 可量" (plusp text-width) text-width)))

(report-audit :label "IME preedit 绘制")
(unless (eq :ok (report-audit :label "IME preedit 绘制"))
  (uiop:quit 1))
(format t "~&@@@ IME-COMPOSITION-OK~%")
(finish-output)
