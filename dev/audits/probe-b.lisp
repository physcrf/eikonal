;;; 探针（audits）：用 RasterImage 离屏画布量一行 "aaaa bbbb cccc" 的 wrap 宽度与
;;; 每个 item 的宽度，并打印折行后的显示行范围 —— 查 fundamental 视图的行内度量。
;;;   sbcl --non-interactive --load probe-b.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))
(eikonal.clim.raster-image:with-output-to-rgba-pattern (stream :width 100 :height 200)
  (let* ((buffer (eikonal.base:make-empty-standard-buffer))
         (cursor (eikonal.text.editing:point buffer)))
    (with-input-from-string (s "aaaa bbbb cccc")
      (eikonal.base:fill-buffer-from-stream cursor s))
    (let* ((syntax-view (make-instance 'eikonal.editor.base:line-cache-view :buffer buffer))
           (view (eikonal.editor.base:make-eikonal.clim.view syntax-view))
           (record (eikonal.editor.base:output-history view)))
      (reinitialize-instance record :stream stream)
      (setf (eikonal.clim:stream-default-view stream) view)
      (eikonal.base:update-view-from-analyzer syntax-view record)
      (format t "~&@@@ wrap 宽度 = ~s~%"
              (eikonal.editor.fundamental-view::stream-wrap-width stream))
      (let* ((contents (eikonal.editor.fundamental-view::contents-of-line record 0))
             (layout (eikonal.editor.fundamental-view::line-layout-for record stream 0 contents))
             (widths (eikonal.editor.fundamental-view::item-widths
                      (eikonal.editor.fundamental-view::line-layout-segments layout) 14)))
        (format t "~&@@@ 每个 item 宽 = ~s 总宽 = ~a~%" widths (reduce #'+ widths))
        (format t "~&@@@ 行范围 = ~s~%"
                (mapcar (lambda (row)
                          (cons (eikonal.editor.fundamental-view::row-start row)
                                (eikonal.editor.fundamental-view::row-end row)))
                        (eikonal.editor.fundamental-view::line-layout-rows layout)))))))
(format t "~&@@@ DONE~%")
