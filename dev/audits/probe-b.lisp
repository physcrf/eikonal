;;; 探针（audits）：用 RasterImage 离屏画布量一行 "aaaa bbbb cccc" 的 wrap 宽度与
;;; 每个 item 的宽度，并打印折行后的显示行范围 —— 查 fundamental 视图的行内度量。
;;;   sbcl --non-interactive --load probe-b.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(load (merge-pathnames "setup.lisp" (merge-pathnames ".quicklisp/" (user-homedir-pathname))))
(defparameter *workspace* #p"/home/crf/.quicklisp/local-projects/")
(defparameter *fasl* (merge-pathnames "_second-climacs-fasl/" *workspace*))
(setf asdf:*user-cache* (merge-pathnames "user-cache/" *fasl*))
(asdf:initialize-output-translations
 `(:output-translations (,(merge-pathnames "**/*.*" *workspace*)
                         ,(merge-pathnames "**/*.*" *fasl*)) :inherit-configuration))
(asdf:initialize-source-registry
 `(:source-registry (:tree ,*workspace*) :inherit-configuration))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t)
  (ql:quickload "eikonal.mcclim.raster.image" :silent t))
(eikonal.mcclim.raster.image:with-output-to-rgba-pattern (stream :width 100 :height 200)
  (let* ((buffer (eikonal.base:make-empty-standard-buffer))
         (cursor (eikonal.text.editing:point buffer)))
    (with-input-from-string (s "aaaa bbbb cccc")
      (eikonal.base:fill-buffer-from-stream cursor s))
    (let* ((syntax-view (make-instance 'eikonal.syntax.fundamental:view :buffer buffer))
           (view (eikonal.clim.base:make-climacs-clim-view syntax-view))
           (record (eikonal.clim.base:output-history view)))
      (reinitialize-instance record :stream stream)
      (setf (eikonal.clim:stream-default-view stream) view)
      (eikonal.base:update-view-from-analyzer syntax-view record)
      (format t "~&@@@ wrap 宽度 = ~s~%"
              (eikonal.clim.view.fundamental::stream-wrap-width stream))
      (let* ((contents (eikonal.clim.view.fundamental::contents-of-line record 0))
             (layout (eikonal.clim.view.fundamental::line-layout-for record stream 0 contents))
             (widths (eikonal.clim.view.fundamental::item-widths
                      (eikonal.clim.view.fundamental::line-layout-segments layout) 14)))
        (format t "~&@@@ 每个 item 宽 = ~s 总宽 = ~a~%" widths (reduce #'+ widths))
        (format t "~&@@@ 行范围 = ~s~%"
                (mapcar (lambda (row)
                          (cons (eikonal.clim.view.fundamental::row-start row)
                                (eikonal.clim.view.fundamental::row-end row)))
                        (eikonal.clim.view.fundamental::line-layout-rows layout)))))))
(format t "~&@@@ DONE~%")
