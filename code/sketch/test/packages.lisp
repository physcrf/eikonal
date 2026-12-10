;;;; eikonal.sketch 的测试包。
(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.sketch.tests
  (:use #:common-lisp #:fiveam)
  (:local-nicknames (#:sketch #:eikonal.sketch)
                    (#:clim #:eikonal.clim)
                    (#:raster #:eikonal.clim.raster-image))
  (:export #:run-sketch-tests
           #:sketch-tests))
