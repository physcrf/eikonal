;;; FACES.LISP --- default faces for the host Lisp mode (L3 first slice).
(cl:in-package #:eikonal.lisp-mode)

(theme:defface lisp-comment
  '((((background light)) (:foreground "#6a737d"))
    (((background dark)) (:foreground "#8b949e")))
  "Lisp comment (line or block).")

(theme:defface lisp-string
  '((((background light)) (:foreground "#032f62"))
    (((background dark)) (:foreground "#a5d6ff")))
  "Lisp string literal.")

(theme:defface lisp-keyword
  '((((background light)) (:foreground "#d73a49" :weight :bold))
    (((background dark)) (:foreground "#ff7b72" :weight :bold)))
  "Lisp defining/control keyword (DEFUN, LET, IF, ...).")
