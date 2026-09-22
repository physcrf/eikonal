;;; Package definition.

(defpackage #:eikonal.mcclim.sdl2 (:nicknames #:mcclim-sdl2)
  (:use #:clim-lisp #:clim #:clime #:climb)
  (:local-nicknames (#:alx #:alexandria)
                    (#:tch #:lparallel.queue)))
(in-package #:mcclim-sdl2)
