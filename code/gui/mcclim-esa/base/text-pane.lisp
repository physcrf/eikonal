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
;;; (silex/drawing/text-style.lisp) uses :TINY 11, :VERY-SMALL 13, :SMALL 15,
;;; :NORMAL 18, :LARGE 23, :VERY-LARGE 26, :HUGE 31, but any number works.
;;;
;;; 26 is the size of the Emacs it is used next to (Doom: JetBrains Mono, pixel
;;; size 26, a 16x35 cell - per (font-info (frame-parameter nil 'font))).  At
;;; 26 px DejaVu Sans Mono, the :FIX :ROMAN face, has the same cap and x height
;;; as JetBrains Mono (18.95/14.22 px vs 18.98/14.30 px); only the line height
;;; is tighter (DejaVu 30 px, JetBrains Mono 35 px).
;;;
;;; 2026-10-16: the :FIX body font became Noto Sans Mono CJK SC (see
;;; cjk-font.lisp) and this size was left at 26.  Noto Mono's Latin is
;;; half-width (a 13 px cell at 26), narrower than DejaVu's, so the cells no
;;; longer line up with the Emacs beside it.  Ask before changing it: this one
;;; number feeds the body, the line height and the initial window size.
;;; The layout is authored at the old 125%-display appearance.  The font/UI-scale
;;; experiment was reverted on 2026-10-19; the scale hook stays at 1.0 because the
;;; layout constants in GUI.LISP / CHAT.LISP still multiply by it, so 1.0
;;; reproduces the literal 26 px / 1600x1300 sizes exactly.
(defparameter *ui-scale* 1.0
  "Global layout scale.  Fixed at 1.0 after the font experiment was reverted.

The pixel-sized constants in GUI.LISP / CHAT.LISP / CHAT-ICONS.LISP still
multiply by it; 1.0 is the original 26 px body and 1600x1300 window.")

(defparameter *font-size* (max 8 (round (* 26 *ui-scale*))))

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
