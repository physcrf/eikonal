(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))
(load (merge-pathnames "support.lisp" *load-truename*))

;; 不依赖真实 IME：在离屏 raster 上画一条蓝色底带，再在左端画组合串；
;; 组合串的擦底/裁剪不应把它右边（x=140）的蓝色或绿线擦掉。
(let* ((pattern
         (eikonal.clim.extensions:with-output-to-drawing-stream
             (stream :raster :pattern :width 200 :height 60)
           (eikonal.clim:draw-rectangle* stream 0 0 200 60
                                         :filled t :ink eikonal.clim:+white+)
           (eikonal.clim:draw-rectangle* stream 5 10 180 50
                                         :filled t :ink eikonal.clim:+blue+)
           (eikonal.clim:draw-rectangle* stream 140 0 145 60
                                         :filled t :ink eikonal.clim:+green+)
           (eikonal.editor.surface:%document-surface-draw-composition
            stream 10 40 10 3 "WW" 1)))
       (array (climi::pattern-array pattern))
       (blue (aref array 30 80))
       (green (aref array 10 142)))
  (check "离屏组合串不擦掉右侧蓝色"
         (= blue (aref array 30 80)))
  (check "离屏组合串不擦掉右侧绿线"
         (= green (aref array 10 142)))
  (check "组合串自己的区域已被擦底（不再是纯蓝）"
         (/= blue (aref array 35 10))))

(report-audit :label "IME 组合串 raster")
