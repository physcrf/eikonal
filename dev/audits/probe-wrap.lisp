;;; 探针（audits）：拿三种手造 segment 直接调 wrap-segments，在宽 900 / 30 / nil 下
;;; 打印折行结果 —— 不经过窗口，单独验证折行算法。
;;;   sbcl --non-interactive --load probe-wrap.lisp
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
  (ql:quickload "eikonal.clim" :silent t))
(defun dump (rows)
  (format t "~&@@@ ~a 行~%" (length rows))
  (dolist (row rows)
    (format t "~&@@@   ~a..~a 宽 ~a = ~s~%"
            (eikonal.clim.view.fundamental::row-start row)
            (eikonal.clim.view.fundamental::row-end row)
            (eikonal.clim.view.fundamental::row-width row)
            (mapcar (lambda (g) (list (eikonal.clim.view.fundamental::segment-start g)
                                      (eikonal.clim.view.fundamental::segment-end g)
                                      (eikonal.clim.view.fundamental::segment-x g)
                                      (eikonal.clim.view.fundamental::segment-width g)))
                    (eikonal.clim.view.fundamental::row-segments row)))))
(let* ((contents (vector #\a #\b #\c 'obj #\d #\e #\f))
       (s1 (eikonal.clim.view.fundamental::%make-segment
            :kind :text :start 0 :end 3 :x 0 :width 23
            :ascent 12 :descent 3 :string "abc" :offsets #(0 8 16 23)))
       (s2 (eikonal.clim.view.fundamental::%make-segment
            :kind :object :start 3 :end 4 :x 23 :width 30
            :ascent 20 :descent 0 :object 'obj))
       (s3 (eikonal.clim.view.fundamental::%make-segment
            :kind :text :start 4 :end 7 :x 53 :width 20
            :ascent 12 :descent 3 :string "def" :offsets #(0 8 16 20))))
  (format t "~&@@@ wrap 900~%")
  (dump (eikonal.clim.view.fundamental::wrap-segments
         (list s1 s2 s3) contents 900))
  (format t "~&@@@ wrap 30~%")
  (dump (eikonal.clim.view.fundamental::wrap-segments
         (list s1 s2 s3) contents 30))
  (format t "~&@@@ wrap nil~%")
  (dump (eikonal.clim.view.fundamental::wrap-segments
         (list s1 s2 s3) contents nil)))
(format t "~&@@@ DONE~%")
