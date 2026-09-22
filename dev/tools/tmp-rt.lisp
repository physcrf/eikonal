(load (merge-pathnames "setup.lisp" (merge-pathnames ".quicklisp/" (user-homedir-pathname))))
(defparameter *workspace* #p"/home/crf/.quicklisp/local-projects/")
(defparameter *fasl* (merge-pathnames "_second-climacs-fasl/" *workspace*))
(setf asdf:*user-cache* (merge-pathnames "user-cache/" *fasl*))
(asdf:initialize-output-translations
 `(:output-translations (,(merge-pathnames "**/*.*" *workspace*) ,(merge-pathnames "**/*.*" *fasl*)) :inherit-configuration))
(asdf:initialize-source-registry `(:source-registry (:tree ,*workspace*) :inherit-configuration))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "second-climacs-rich-text" :silent t))
(format t "~&@@@ 载入成功~%")
(let ((object (second-climacs-rich-text:make-rich-text "bold" :ink :red)))
  (format t "~&@@@ 对象 ~s，文本 ~s，属性 ~s~%"
          object (second-climacs-rich-text:rich-text-text object)
          (second-climacs-rich-text:rich-text-attributes object))
  (format t "~&@@@ inline-object-p = ~a，presentation 类型 = ~s~%"
          (second-climacs-clim-base:inline-object-p object)
          (second-climacs-clim-base:inline-object-presentation-type object)))
(format t "~&@@@ DONE~%")
