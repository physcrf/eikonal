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
  (let* ((buffer (second-climacs-base:make-empty-standard-buffer))
         (cursor (text.editing:point buffer)))
    (with-input-from-string (s "abcdef")
      (second-climacs-base:fill-buffer-from-stream cursor s))
    (setf (cluffer:cursor-position cursor) 3)
    (cluffer:insert-item cursor (second-climacs-clim-base:make-box-object
                                 :width 30 :height 20 :ascent 20 :name "box"))
    buffer))
(mcclim-raster-image:with-output-to-rgba-pattern (stream :width 900 :height 300)
  (let* ((buffer (make-buffer))
         (syntax-view (make-instance 'second-climacs-syntax-fundamental:view
                                     :buffer buffer))
         (view (second-climacs-clim-base:make-climacs-clim-view syntax-view))
         (record (second-climacs-clim-base:output-history view)))
    (reinitialize-instance record :stream stream)
    (setf (clim:stream-default-view stream) view)
    (second-climacs-base:update-view-from-analyzer syntax-view record)
    (format t "~&@@@ wrap 宽度 = ~s~%"
            (second-climacs-clim-view-fundamental::stream-wrap-width stream))
    (let* ((contents (second-climacs-clim-view-fundamental::contents-of-line record 0))
           (layout (second-climacs-clim-view-fundamental::line-layout-for
                    record stream 0 contents)))
      (format t "~&@@@ 行数 = ~a~%"
              (length (second-climacs-clim-view-fundamental::line-layout-rows layout)))
      (format t "~&@@@ 缓存 key 的 wrap = ~s~%"
              (first (car (gethash 0 (second-climacs-clim-view-fundamental::metric-table record)))))
      (format t "~&@@@ 未换行的 segments = ~s~%"
              (mapcar (lambda (g)
                        (list (second-climacs-clim-view-fundamental::segment-kind g)
                              (second-climacs-clim-view-fundamental::segment-start g)
                              (second-climacs-clim-view-fundamental::segment-end g)
                              (second-climacs-clim-view-fundamental::segment-x g)
                              (second-climacs-clim-view-fundamental::segment-width g)))
                      (second-climacs-clim-view-fundamental::line-layout-segments layout)))
      (dolist (row (second-climacs-clim-view-fundamental::line-layout-rows layout))
        (format t "~&@@@   row items ~a..~a 宽 ~a 高 ~a~%"
                (second-climacs-clim-view-fundamental::row-start row)
                (second-climacs-clim-view-fundamental::row-end row)
                (second-climacs-clim-view-fundamental::row-width row)
                (+ (second-climacs-clim-view-fundamental::row-ascent row)
                   (second-climacs-clim-view-fundamental::row-descent row)))
        (dolist (g (second-climacs-clim-view-fundamental::row-segments row))
          (format t "~&@@@      seg ~a ~a..~a x=~a w=~a offsets=~s~%"
                  (second-climacs-clim-view-fundamental::segment-kind g)
                  (second-climacs-clim-view-fundamental::segment-start g)
                  (second-climacs-clim-view-fundamental::segment-end g)
                  (second-climacs-clim-view-fundamental::segment-x g)
                  (second-climacs-clim-view-fundamental::segment-width g)
                  (second-climacs-clim-view-fundamental::segment-offsets g)))))))
(format t "~&@@@ DONE~%")
