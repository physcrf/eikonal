;;; 字号源头：*font-size* / *default-text-style*，以及文本窗格 text-pane（带左
;;; gutter 槽）；窗格的文字样式、高度和初始窗口尺寸都从这里取。
(cl:in-package #:eikonal.clim.base)

;;; The single place to change how large the editor looks.  Every pane derives
;;; its text style (and its height) from this, and GUI.LISP derives the initial
;;; window size from it as well.
;;;
;;; The number is a size in device pixels, not points, so on a high-DPI display
;;; it looks considerably smaller than the same number would in a desktop
;;; toolkit - this display reports ~175 DPI.  McCLIM's +font-sizes+ table
;;; (Silex/drawing/text-style.lisp) uses :TINY 11, :VERY-SMALL 13, :SMALL 15,
;;; :NORMAL 18, :LARGE 23, :VERY-LARGE 26, :HUGE 31, but any number works.
(defparameter *font-size* 26)

(defparameter *default-text-style*
  (eikonal.clim:make-text-style :fix :roman *font-size*))

(defclass text-pane (pane:pane-mixin
                     eikonal.clim:application-pane)
  ((%left-gutter :initarg :left-gutter :reader left-gutter))
  (:default-initargs
   :background eikonal.clim:+white+
   :text-style *default-text-style*))

(defmethod eikonal.clim:stream-output-history ((stream text-pane))
  (let ((view (eikonal.clim:stream-default-view stream)))
    (if (typep view 'climacs-clim-view)
        (output-history (eikonal.clim:stream-default-view stream))
        (call-next-method))))
