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
  (ql:quickload "second-climacs-clim" :silent t))
(defun dump (rows)
  (format t "~&@@@ ~a 行~%" (length rows))
  (dolist (row rows)
    (format t "~&@@@   ~a..~a 宽 ~a = ~s~%"
            (second-climacs-clim-view-fundamental::row-start row)
            (second-climacs-clim-view-fundamental::row-end row)
            (second-climacs-clim-view-fundamental::row-width row)
            (mapcar (lambda (g) (list (second-climacs-clim-view-fundamental::segment-start g)
                                      (second-climacs-clim-view-fundamental::segment-end g)
                                      (second-climacs-clim-view-fundamental::segment-x g)
                                      (second-climacs-clim-view-fundamental::segment-width g)))
                    (second-climacs-clim-view-fundamental::row-segments row)))))
(let* ((contents (vector #\a #\b #\c 'obj #\d #\e #\f))
       (s1 (second-climacs-clim-view-fundamental::%make-segment
            :kind :text :start 0 :end 3 :x 0 :width 23
            :ascent 12 :descent 3 :string "abc" :offsets #(0 8 16 23)))
       (s2 (second-climacs-clim-view-fundamental::%make-segment
            :kind :object :start 3 :end 4 :x 23 :width 30
            :ascent 20 :descent 0 :object 'obj))
       (s3 (second-climacs-clim-view-fundamental::%make-segment
            :kind :text :start 4 :end 7 :x 53 :width 20
            :ascent 12 :descent 3 :string "def" :offsets #(0 8 16 20))))
  (format t "~&@@@ wrap 900~%")
  (dump (second-climacs-clim-view-fundamental::wrap-segments
         (list s1 s2 s3) contents 900))
  (format t "~&@@@ wrap 30~%")
  (dump (second-climacs-clim-view-fundamental::wrap-segments
         (list s1 s2 s3) contents 30))
  (format t "~&@@@ wrap nil~%")
  (dump (second-climacs-clim-view-fundamental::wrap-segments
         (list s1 s2 s3) contents nil)))
(format t "~&@@@ DONE~%")
