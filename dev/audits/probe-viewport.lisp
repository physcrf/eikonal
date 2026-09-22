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
(defun box (region)
  (ignore-errors
   (eikonal.clim:with-bounding-rectangle* (x1 y1 x2 y2) region
     (list x1 y1 x2 y2))))
(eikonal.mcclim.raster.image:with-output-to-rgba-pattern (s :width 900 :height 300)
  (format t "~&@@@ stream 自身 = ~s~%" (box (eikonal.clim:pane-viewport-region s)))
  (format t "~&@@@ 父 sheet = ~s（~a）~%" (box (eikonal.clim:pane-viewport-region (eikonal.clim:sheet-parent s)))
          (type-of (eikonal.clim:sheet-parent s)))
  (format t "~&@@@ sheet-region = ~s~%" (box (eikonal.clim:sheet-region s))))
(format t "~&@@@ DONE~%")
