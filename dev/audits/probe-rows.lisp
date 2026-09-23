;;; 探针（audits）：不开窗量「文本 + 行内对象」一行的折行结果 —— 打印显示行数、
;;; 度量缓存的 wrap 键、以及每个显示行与 segment 的范围/宽高。
;;;   sbcl --non-interactive --load probe-rows.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(load (merge-pathnames "setup.lisp"
                       (merge-pathnames ".quicklisp/" (user-homedir-pathname))))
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
(defun make-buffer ()
  (let* ((buffer (eikonal.base:make-empty-standard-buffer))
         (cursor (eikonal.text.editing:point buffer)))
    (with-input-from-string (s "abcdef")
      (eikonal.base:fill-buffer-from-stream cursor s))
    (setf (eikonal.cluffer:cursor-position cursor) 3)
    (eikonal.cluffer:insert-item cursor (eikonal.clim.base:make-box-object
                                 :width 30 :height 20 :ascent 20 :name "box"))
    buffer))
(eikonal.mcclim.raster.image:with-output-to-rgba-pattern (stream :width 900 :height 300)
  (let* ((buffer (make-buffer))
         (syntax-view (make-instance 'eikonal.syntax.fundamental:view
                                     :buffer buffer))
         (view (eikonal.clim.base:make-climacs-clim-view syntax-view))
         (record (eikonal.clim.base:output-history view)))
    (reinitialize-instance record :stream stream)
    (setf (eikonal.clim:stream-default-view stream) view)
    (eikonal.base:update-view-from-analyzer syntax-view record)
    (format t "~&@@@ wrap 宽度 = ~s~%"
            (eikonal.clim.view.fundamental::stream-wrap-width stream))
    (let* ((contents (eikonal.clim.view.fundamental::contents-of-line record 0))
           (layout (eikonal.clim.view.fundamental::line-layout-for
                    record stream 0 contents)))
      (format t "~&@@@ 行数 = ~a~%"
              (length (eikonal.clim.view.fundamental::line-layout-rows layout)))
      (format t "~&@@@ 缓存 key 的 wrap = ~s~%"
              (first (car (gethash 0 (eikonal.clim.view.fundamental::metric-table record)))))
      (format t "~&@@@ 未换行的 segments = ~s~%"
              (mapcar (lambda (g)
                        (list (eikonal.clim.view.fundamental::segment-kind g)
                              (eikonal.clim.view.fundamental::segment-start g)
                              (eikonal.clim.view.fundamental::segment-end g)
                              (eikonal.clim.view.fundamental::segment-x g)
                              (eikonal.clim.view.fundamental::segment-width g)))
                      (eikonal.clim.view.fundamental::line-layout-segments layout)))
      (dolist (row (eikonal.clim.view.fundamental::line-layout-rows layout))
        (format t "~&@@@   row items ~a..~a 宽 ~a 高 ~a~%"
                (eikonal.clim.view.fundamental::row-start row)
                (eikonal.clim.view.fundamental::row-end row)
                (eikonal.clim.view.fundamental::row-width row)
                (+ (eikonal.clim.view.fundamental::row-ascent row)
                   (eikonal.clim.view.fundamental::row-descent row)))
        (dolist (g (eikonal.clim.view.fundamental::row-segments row))
          (format t "~&@@@      seg ~a ~a..~a x=~a w=~a offsets=~s~%"
                  (eikonal.clim.view.fundamental::segment-kind g)
                  (eikonal.clim.view.fundamental::segment-start g)
                  (eikonal.clim.view.fundamental::segment-end g)
                  (eikonal.clim.view.fundamental::segment-x g)
                  (eikonal.clim.view.fundamental::segment-width g)
                  (eikonal.clim.view.fundamental::segment-offsets g)))))))
(format t "~&@@@ DONE~%")
