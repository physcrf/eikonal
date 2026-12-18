;;; check-math-text-host-font.lisp --- MF2.2: \text follows the host text face.
;;;
;;;   sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-math-text-host-font.lisp
;;;
;;; Structural checks: \text characters carry the host-text flag and keep the
;;; math font's optical size for the script ratio.  Rendering checks: the same
;;; formula painted under two different host families changes for \text but
;;; not for \mathrm; with *TEXT-HOST-FONT-P* NIL the Computer Modern reference
;;; mode is pixel-identical across host families.

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.math" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun walk-host-chars (box function)
  (labels ((walk (node)
             (when node
               (when (and (eq (eikonal.math.typesetting:n-type node) :char)
                          (eikonal.math.typesetting:n-host-text node))
                 (funcall function node))
               (when (eikonal.math.typesetting:n-list node)
                 (loop for child = (eikonal.math.typesetting:n-list node)
                       then (eikonal.math.typesetting:n-link child)
                       while child do (walk child)))
               (when (eikonal.math.typesetting:n-new-hlist node)
                 (walk (eikonal.math.typesetting:n-new-hlist node))))))
    (walk box)))

(defun host-flag-counts (formula)
  (let ((host 0) (total 0))
    (labels ((walk (node)
               (when node
                 (when (eq (eikonal.math.typesetting:n-type node) :char)
                   (incf total)
                   (when (eikonal.math.typesetting:n-host-text node)
                     (incf host)))
                 (when (eikonal.math.typesetting:n-list node)
                   (loop for child = (eikonal.math.typesetting:n-list node)
                         then (eikonal.math.typesetting:n-link child)
                         while child do (walk child)))
                 (when (eikonal.math.typesetting:n-new-hlist node)
                   (walk (eikonal.math.typesetting:n-new-hlist node))))))
      (walk (eikonal.math:formula-box formula)))
    (values host total)))

(defun formula (source &key (style :display))
  (eikonal.math:make-math-formula
   (eikonal.math:latex-string->node source) :style style))

(defun draw-formula (formula family &key (host t))
  (let ((canvas
          (eikonal.clim.raster-image:with-output-to-rgba-pattern
              (stream :width 240 :height 90)
            (eikonal.clim:draw-rectangle* stream 0 0 240 90
                                           :ink (eikonal.clim:make-rgb-color 1 1 1))
            (let ((eikonal.math::*text-host-font-p* host))
              (eikonal.clim:with-drawing-options
                  (stream :text-style
                          (eikonal.clim:make-text-style family :roman 30))
                (eikonal.editor.api:draw-inline-object formula stream 10 60 0))))))
    (eikonal.clim.extensions:pattern-array canvas)))

(let* ((text-display (formula "\\text{Hi 2026!}"))
       (text-inline (formula "\\text{Hi 2026!}" :style :inline))
       (rm-display (formula "\\mathrm{Hi 2026!}"))
       (rm-inline (formula "\\mathrm{Hi 2026!}" :style :inline))
       (mixed (formula "x=\\text{Hi}" :style :inline))
       (script (formula "x^{\\text{Hi}}" :style :inline))
       (script2 (formula "x^{y^{\\text{Hi}}}" :style :inline)))
  (multiple-value-bind (host total) (host-flag-counts text-display)
    (check "\\text 字符全部带 host-text 标记" (and (= host 8) (= total 8))
           (format nil "host=~d total=~d" host total)))
  (multiple-value-bind (host total) (host-flag-counts rm-display)
    (check "\\mathrm 不跟随宿主字体" (and (zerop host) (= total 8))
           (format nil "host=~d total=~d" host total)))
  (multiple-value-bind (host total) (host-flag-counts mixed)
    (check "混合公式只标记 \\text 部分" (and (= host 2) (= total 4))
           (format nil "host=~d total=~d" host total)))
  (let ((sizes nil) (host 0))
    (walk-host-chars (eikonal.math:formula-box script)
                     (lambda (node)
                       (incf host)
                       (push (eikonal.math.typesetting:math-font-size
                              (eikonal.math.typesetting:n-font node))
                             sizes)))
    (check "script 里的 \\text 用更小的光学字号"
           (and (= host 2) (every (lambda (size) (= size 458752)) sizes))
           (format nil "host=~d sizes=~s" host sizes)))
  (let ((sizes nil) (host 0))
    (walk-host-chars (eikonal.math:formula-box script2)
                     (lambda (node)
                       (incf host)
                       (push (eikonal.math.typesetting:math-font-size
                              (eikonal.math.typesetting:n-font node))
                             sizes)))
    (check "scriptscript 里的 \\text 用 5pt 光学字号"
           (and (= host 2) (every (lambda (size) (= size 327680)) sizes))
           (format nil "host=~d sizes=~s" host sizes)))
  (check "\\text 在 display 公式跟随宿主字体"
         (not (equalp (draw-formula text-display :serif)
                      (draw-formula text-display :sans-serif))))
  (check "\\text 在 inline 公式跟随宿主字体"
         (not (equalp (draw-formula text-inline :serif)
                      (draw-formula text-inline :sans-serif))))
  (check "script 里的 \\text 也跟随宿主字体"
         (not (equalp (draw-formula script :serif)
                      (draw-formula script :sans-serif))))
  (check "scriptscript 里的 \\text 也跟随宿主字体"
         (not (equalp (draw-formula script2 :serif)
                      (draw-formula script2 :sans-serif))))
  (check "\\mathrm 在两种宿主字体下像素一致"
         (equalp (draw-formula rm-display :serif)
                 (draw-formula rm-display :sans-serif))
         "display")
  (check "inline \\mathrm 在两种宿主字体下像素一致"
         (equalp (draw-formula rm-inline :serif)
                 (draw-formula rm-inline :sans-serif))
         "inline")
  (check "关闭 host 字体后 \\text 回到 CM 基准（两种宿主字体像素一致）"
         (equalp (draw-formula text-display :serif :host nil)
                 (draw-formula text-display :sans-serif :host nil))))

(format t "~&@@@ \\text host font：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ MATH-TEXT-HOST-FONT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ MATH-TEXT-HOST-FONT-FAILED~%") (uiop:quit 1)))
