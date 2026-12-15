;;; design-tokens.lisp --- T1: one place for spacing/type/measure/radius values.
;;;
;;; Values are UNITLESS design units (multiples of 4 px, relative type ratios,
;;; character measure, radii) so eikonal.base does not depend on the GUI's
;;; *UI-SCALE*.  GUI code multiplies pixel units with DESIGN-PX (editor.base,
;;; ui-scale.lisp); typesetting reads the ratios directly.  A theme may still
;;; override any consumer through its existing theme data; tokens are defaults.
(in-package #:eikonal.base)

;;; Spacing: multiples of 4, scaled by the GUI at draw time.
(defparameter +space-unit+ 4)
(defparameter +space-1+ 4)
(defparameter +space-2+ 8)
(defparameter +space-3+ 12)
(defparameter +space-4+ 16)
(defparameter +space-6+ 24)
(defparameter +space-8+ 32)

;;; Type: ratios to the body size.  The heading ramp is a list of
;;; (LEVEL . RATIO) so style.lisp reads one table; T2 changes the values
;;; (doc 1.50/1.30/1.15) without touching the consumer.
(defparameter +type-caption+ 0.78)
(defparameter +type-small+ 0.88)
(defparameter +type-body+ 1.0)
(defparameter +type-h3+ 1.15)
(defparameter +type-h2+ 1.30)
(defparameter +type-h1+ 1.50)
(defparameter +type-heading-ratios+
  '((1 . 1.50) (2 . 1.30) (3 . 1.15) (4 . 1.02) (5 . 1.01))
  "Document/book heading ramp (T2); chat uses +TYPE-HEADING-RATIOS-CHAT+.")

(defparameter +type-heading-ratios-chat+
  '((1 . 1.15) (2 . 1.08) (3 . 1.04) (4 . 1.02) (5 . 1.01))
  "Chat heading ramp: restrained; a chat is not a book.")

;;; Measure, radius, hairline.
(defparameter +measure-doc+ 68)
(defparameter +radius-bubble+ 12)
(defparameter +radius-card+ 8)
(defparameter +hairline+ 1)
;;; Chrome/layout dimensions (base pixels at UI scale 1.0).  Keeping them here
;;; lets gui.lisp stop writing (ROUND (* N *UI-SCALE*)) by hand.
(defparameter +chat-column-min+ 360)
(defparameter +editor-column-min+ 320)
(defparameter +chat-panel-base-width+ 560)
(defparameter +narrow-window-threshold+ 660)
(defparameter +status-icon-size+ 22)
(defparameter +status-dot-size+ 7)
(defparameter +chrome-side-pad+ 10)
;;; Dired info overlay (T1 fourth surface).
(defparameter +dired-pad+ 16)
(defparameter +dired-gap+ 28)
(defparameter +dired-two-column-threshold+ 720)
(defparameter +dired-row-height+ 26)
(defparameter +dired-icon-size+ 18)
(defparameter +chrome-gap+ 8)

(defparameter +paragraph-gap-ratio+ 0.5)
(defparameter +display-skip-ratio+ 1.0)
