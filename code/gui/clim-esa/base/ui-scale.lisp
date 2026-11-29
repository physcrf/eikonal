;;; 字号源头：*ui-scale* / *font-size* / *default-text-style*；窗格的文字样式、高度和
;;; 初始窗口尺寸都从这里取。T8d-3：text-pane 类已删除，只留这些常量。
(cl:in-package #:eikonal.editor.base)

;;; The single place to change how large the editor looks.  Every pane derives
;;; its text style (and its height) from this, and GUI.LISP derives the initial
;;; window size from it as well.
;;;
;;; The number is a size in device pixels, not points, so on a high-DPI display
;;; it looks considerably smaller than the same number would in a desktop
;;; toolkit - this display reports ~175 DPI.  CLIM's +font-sizes+ table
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
;;;
;;; 2026-11-02: the default scale came down to 0.7.  The layout was authored at
;;; the old 125%-display appearance, and nothing here reads the desktop scale:
;;; every size below is an absolute pixel count, so on a 125% desktop the
;;; compositor magnified the 26 px body and the 1600x1300 window by another 1.25
;;; and the window no longer fit the (now smaller) screen.  At 100% the same
;;; numbers were just large next to the rest of the desktop.  0.8 (a 21 px body,
;;; a 1280x1040 window) was the first step and still read large; 0.7 is an 18 px
;;; body and a 1120x910 window.
;;;
;;; EIKONAL_UI_SCALE overrides the default (1.0 restores the literal 26 px and
;;; 1600x1300, 0.8 the previous step).  It has to be in the environment of the
;;; process, before the system loads - the constants below and the ones in
;;; GUI.LISP / CHAT.LISP are all computed at load time.
(defparameter *default-ui-scale* 0.7
  "The layout scale when EIKONAL_UI_SCALE is unset.

0.7 is an 18 px body and a 1120x910 window; 0.8 was the previous step
(21 px / 1280x1040) and 1.0 the literal 26 px / 1600x1300 from before.")

(defun ui-scale-from-environment ()
  "The layout scale from EIKONAL_UI_SCALE, or *DEFAULT-UI-SCALE* when unusable.

The value is read as a Lisp real (\"0.8\", \"4/5\", \"1.25\").  It must be
positive and no larger than 8: it multiplies every pixel constant of the
frame, so a typo should not turn into a 10000 pixel window.  Reader
evaluation is off, so the value can't do anything but name a number."
  (let ((text (uiop:getenv "EIKONAL_UI_SCALE")))
    (if (or (null text) (zerop (length text)))
        *default-ui-scale*
        (let ((value (let ((*read-eval* nil))
                       (handler-case (read-from-string text)
                         (error () nil)))))
          (cond ((and (realp value) (plusp value) (<= value 8))
                 (let ((scale (coerce value 'single-float)))
                   ;; *STANDARD-OUTPUT* is muted while ASDF loads a system
                   ;; (RUN.LISP quickloads with :SILENT T), so report the value
                   ;; where the other loader notes go and it stays visible.
                   (format *error-output*
                           "~&=== UI-SCALE: ~a (EIKONAL_UI_SCALE) ===~%" scale)
                   (finish-output *error-output*)
                   scale))
                (t
                 (format *error-output*
                         "~&!!! EIKONAL_UI_SCALE=~s 不是 (0, 8] 里的数，按 ~a 处理~%"
                         text *default-ui-scale*)
                 (finish-output *error-output*)
                 *default-ui-scale*))))))

(defparameter *ui-scale* (ui-scale-from-environment)
  "Global layout scale, from EIKONAL_UI_SCALE (default *DEFAULT-UI-SCALE*).

The pixel-sized constants in GUI.LISP / CHAT.LISP / CHAT-ICONS.LISP multiply
by it; 0.7 is the current default (18 px body, 1120x910 window), 0.8 the
step before (21 px / 1280x1040), 1.0 the literal 26 px / 1600x1300.")

(defparameter *font-size* (max 8 (round (* 26 *ui-scale*))))

(defparameter *default-text-style*
  (eikonal.clim:make-text-style :fix :roman *font-size*))

;;; ---------------------------------------------------------------------------
;;; 界面文字（chrome）：状态栏、顶栏、标签、统计行
;;; ---------------------------------------------------------------------------
;;;
;;; 和正文分两档：正文是等宽网格（motion-table 靠逐字等宽定位），界面文字是比例
;;; 无衬线（:UI，见 ui-font.lisp）。比例字看起来比同号的等宽字小，所以按正文的
;;; 0.77 倍取，14 px @0.7；不要为了「大一点」把它拉到正文字号，那会让底栏与顶栏
;;; 比正文还抢眼。

(defparameter *ui-font-size* (max 10 (round (* 20 *ui-scale*))))

(defparameter *ui-text-style*
  (eikonal.clim:make-text-style :ui :roman *ui-font-size*))

(defparameter *ui-bold-text-style*
  (eikonal.clim:make-text-style :ui :bold *ui-font-size*))
