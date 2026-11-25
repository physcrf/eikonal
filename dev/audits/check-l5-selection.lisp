;;; 审计：L5 跨片选区高亮的几何（raster 后端，不依赖窗口）。
;;;
;;;   sbcl --non-interactive --load check-l5-selection.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defun make-formula ()
  (eikonal.math:make-math-formula
   (eikonal.math:seq (eikonal.math:var "a") #\+ (eikonal.math:var "b")
                     #\+ (eikonal.math:var "c") #\+ (eikonal.math:var "d"))))

(defun make-selected-state (formula)
  (let ((state (eikonal.math:ensure-formula-edit-state
                (eikonal.editor.api:make-view-state))))
    (eikonal.math::formula-select-internal-in
     state formula
     (eikonal.math::formula-internal-coordinate '(0) 0)
     :suffix)
    state))

(defun ink-array (pattern)
  (eikonal.clim.internals::pattern-array pattern))

(defun ink-bounds (pattern)
  (let* ((array (ink-array pattern))
         (height (array-dimension array 0))
         (width (array-dimension array 1))
         (min-x nil) (min-y nil) (max-x nil) (max-y nil))
    (dotimes (y height)
      (dotimes (x width)
        (unless (= (aref array y x) #xFFFFFFFF)
          (setf min-x (if min-x (min min-x x) x)
                min-y (if min-y (min min-y y) y)
                max-x (if max-x (max max-x x) x)
                max-y (if max-y (max max-y y) y)))))
    (when min-x (list min-x min-y max-x max-y))))

(defun render-selection (formula state x clip)
  (eikonal.clim.extensions:with-output-to-drawing-stream
      (stream :raster :pattern :width 220 :height 80 :recording-p nil)
    (eikonal.clim:draw-rectangle* stream 0 0 220 80 :filled t
                                  :ink eikonal.clim:+white+)
    (let* ((medium (eikonal.clim:sheet-medium stream))
           (old-clip (and medium (eikonal.clim:medium-clipping-region medium)))
           (box (eikonal.math:formula-box formula))
           (height (eikonal.math::formula-box-height box)))
      (unwind-protect
           (progn
             (when (and medium clip)
               (setf (eikonal.clim:medium-clipping-region medium)
                     (eikonal.clim:make-bounding-rectangle
                      (first clip) 0 (second clip) 80)))
             (eikonal.math::draw-formula-selection
              stream formula box x (- 50 height) 1 state))
        (when medium
          (setf (eikonal.clim:medium-clipping-region medium) old-clip))))))

(let* ((formula (make-formula))
       (state (make-selected-state formula))
       (paths (eikonal.math::formula-selection-paths state))
       (pieces (eikonal.math:formula-break-pieces formula :max-width 40))
       (x 20)
       (first-piece (first pieces))
       (second-piece (second pieces))
       (first-window (list x (+ x (eikonal.math::formula-piece-width first-piece))))
       (second-x (+ x (eikonal.math::formula-piece-x second-piece)))
       (second-window (list second-x
                            (+ second-x (eikonal.math::formula-piece-width second-piece))))
       (full (render-selection formula state x nil))
       (first (render-selection formula state x first-window))
       (second (render-selection formula state x second-window))
       (full-bounds (ink-bounds full))
       (first-bounds (ink-bounds first))
       (second-bounds (ink-bounds second)))
  (check "公式有跨子式的结构选区" (>= (length paths) 3) paths)
  (check "整条选区的底色跨过多个 piece"
         (and full-bounds (> (third full-bounds) 100))
         (list :bounds full-bounds :pieces (length pieces)))
  (check "第一个 piece 的选区底色被裁在窗口内"
         (and first-bounds
              (<= (third first-bounds) (+ (second first-window) 2)))
         (list :bounds first-bounds :window first-window))
  (check "第二个 piece 也画出了选区（跨片）"
         (and second-bounds
              (>= (first second-bounds) (- second-x 2))
              (<= (third second-bounds) (+ (second second-window) 2)))
         (list :bounds second-bounds :window second-window)))

(report-audit :label "L5 跨片选区")
(unless (eq :ok (report-audit :label "L5 跨片选区"))
  (uiop:quit 1))
(format t "~&@@@ L5-SELECTION-OK~%")
(finish-output)
