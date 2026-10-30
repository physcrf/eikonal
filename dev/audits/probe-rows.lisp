;;; 探针（audits）：不开窗量「文本 + 行内对象」一行的折行结果 —— 打印显示行数、
;;; 度量缓存的 wrap 键、以及每个显示行与 segment 的范围/宽高。
;;;   sbcl --non-interactive --load probe-rows.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))
(defun make-buffer ()
  (let* ((buffer (eikonal.base:make-empty-standard-buffer))
         (cursor (eikonal.text.editing:point buffer)))
    (with-input-from-string (s "abcdef")
      (eikonal.base:fill-buffer-from-stream cursor s))
    (setf (eikonal.cluffer:cursor-position cursor) 3)
    (eikonal.cluffer:insert-item cursor (eikonal.editor.base:make-box-object
                                 :width 30 :height 20 :ascent 20 :name "box"))
    buffer))
(eikonal.clim.raster-image:with-output-to-rgba-pattern (stream :width 900 :height 300)
  (let* ((buffer (make-buffer))
         (syntax-view (make-instance 'eikonal.editor.base:line-cache-view
                                     :buffer buffer))
         (view (eikonal.editor.base:make-eikonal.clim.view syntax-view))
         (record (eikonal.editor.base:output-history view)))
    (reinitialize-instance record :stream stream)
    (setf (eikonal.clim:stream-default-view stream) view)
    (eikonal.base:update-view-from-analyzer syntax-view record)
    (format t "~&@@@ wrap 宽度 = ~s~%"
            (eikonal.editor.fundamental-view::stream-wrap-width stream))
    (let* ((contents (eikonal.editor.fundamental-view::contents-of-line record 0))
           (layout (eikonal.editor.fundamental-view::line-layout-for
                    record stream 0 contents)))
      (format t "~&@@@ 行数 = ~a~%"
              (length (eikonal.editor.fundamental-view::line-layout-rows layout)))
      (format t "~&@@@ 缓存 key 的 wrap = ~s~%"
              (first (car (gethash 0 (eikonal.editor.fundamental-view::metric-table record)))))
      (format t "~&@@@ 未换行的 segments = ~s~%"
              (mapcar (lambda (g)
                        (list (eikonal.editor.fundamental-view::segment-kind g)
                              (eikonal.editor.fundamental-view::segment-start g)
                              (eikonal.editor.fundamental-view::segment-end g)
                              (eikonal.editor.fundamental-view::segment-x g)
                              (eikonal.editor.fundamental-view::segment-width g)))
                      (eikonal.editor.fundamental-view::line-layout-segments layout)))
      (dolist (row (eikonal.editor.fundamental-view::line-layout-rows layout))
        (format t "~&@@@   row items ~a..~a 宽 ~a 高 ~a~%"
                (eikonal.editor.fundamental-view::row-start row)
                (eikonal.editor.fundamental-view::row-end row)
                (eikonal.editor.fundamental-view::row-width row)
                (+ (eikonal.editor.fundamental-view::row-ascent row)
                   (eikonal.editor.fundamental-view::row-descent row)))
        (dolist (g (eikonal.editor.fundamental-view::row-segments row))
          (format t "~&@@@      seg ~a ~a..~a x=~a w=~a offsets=~s~%"
                  (eikonal.editor.fundamental-view::segment-kind g)
                  (eikonal.editor.fundamental-view::segment-start g)
                  (eikonal.editor.fundamental-view::segment-end g)
                  (eikonal.editor.fundamental-view::segment-x g)
                  (eikonal.editor.fundamental-view::segment-width g)
                  (eikonal.editor.fundamental-view::segment-offsets g)))))))
(format t "~&@@@ DONE~%")
