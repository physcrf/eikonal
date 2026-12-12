;;; check-clim-projection.lisp --- CG6.2: projection pane lifecycle on a fake view.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-clim-projection.lisp
;;;
;;; The fake "list view" is 10 rows with one optional row and a caret.  It uses
;;; only CLIM's projection generics (revision/layout/content/caret/draw/
;;; hit-test/position-region/ensure-visible) plus the CG6.1 damage queue; no
;;; eikonal document/cursor types are involved.
;;;
;;; Manual probe, not a gate.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)

;;; --- the fake list view ---------------------------------------------------

(defclass fake-list-pane (eikonal.clim:projection-pane-mixin
                          eikonal.clim:application-pane)
  ((rows :initform 10 :accessor fake-rows)
   (optional-row :initform 4 :accessor fake-optional-row)
   (revision :initform :v1 :accessor fake-revision)
   (caret-row :initform 2 :accessor fake-caret-row)
   (layout-calls :initform 0 :accessor fake-layout-calls)
   (draw-calls :initform 0 :accessor fake-draw-calls)
   (draw-regions :initform nil :accessor fake-draw-regions)
   (layout-width :initform nil :accessor fake-layout-width)
   (layout-height :initform nil :accessor fake-layout-height)))

(defparameter +fake-row-height+ 18)

(defun fake-row-count (pane)
  (if (fake-optional-row pane) (fake-rows pane) (1- (fake-rows pane))))

(defun fake-row-rect (pane row)
  (eikonal.clim:make-rectangle* 0 (* row +fake-row-height+)
                                160 (* (1+ row) +fake-row-height+)))

(defmethod eikonal.clim:projection-revision ((pane fake-list-pane))
  (fake-revision pane))

(defmethod eikonal.clim:projection-layout ((pane fake-list-pane) width height)
  (incf (fake-layout-calls pane))
  (setf (fake-layout-width pane) width
        (fake-layout-height pane) height)
  (let ((rects '()))
    (dotimes (row (fake-row-count pane))
      (push (fake-row-rect pane row) rects))
    (nreverse rects)))

(defmethod eikonal.clim:projection-content-region ((pane fake-list-pane))
  (eikonal.clim:make-rectangle* 0 0 160 (* (fake-row-count pane) +fake-row-height+)))

(defmethod eikonal.clim:projection-caret-region ((pane fake-list-pane))
  (fake-row-rect pane (fake-caret-row pane)))

(defmethod eikonal.clim:projection-draw ((pane fake-list-pane) region)
  (incf (fake-draw-calls pane))
  (push (multiple-value-list (eikonal.clim:bounding-rectangle* region))
        (fake-draw-regions pane))
  ;; Draw only rows that intersect REGION (the medium clip is installed by the
  ;; damage queue, this is just the fake view's own cheap filter).
  (multiple-value-bind (x1 y1 x2 y2) (eikonal.clim:bounding-rectangle* region)
    (declare (ignore x1 x2))
    (dotimes (row (fake-row-count pane))
      (let* ((top (* row +fake-row-height+))
             (bottom (+ top +fake-row-height+)))
        (when (and (< top y2) (> bottom y1))
          (eikonal.clim:draw-text* pane (format nil "row ~d" row) 4 (+ top 13)))))))

(defmethod eikonal.clim:projection-hit-test ((pane fake-list-pane) x y)
  (declare (ignore x))
  (let ((row (floor y +fake-row-height+)))
    (when (< -1 row (fake-row-count pane))
      ;; Opaque target: type + value + pane-local region.
      (list :row row (fake-row-rect pane row)))))

(defmethod eikonal.clim:projection-position-region ((pane fake-list-pane) position)
  (when (and (integerp position)
             (< -1 position (fake-row-count pane)))
    (fake-row-rect pane position)))

(defmethod eikonal.clim:projection-ensure-visible ((pane fake-list-pane) position)
  (let ((region (eikonal.clim:projection-position-region pane position))
        (view (eikonal.clim:sheet-region pane)))
    (when region
      (multiple-value-bind (cx1 cy1 cx2 cy2)
          (eikonal.clim:bounding-rectangle* region)
        (declare (ignore cx2))
        (multiple-value-bind (vx1 vy1 vx2 vy2)
            (eikonal.clim:bounding-rectangle* view)
          (declare (ignore vx1 vx2))
          (cond ((< cy1 vy1) (values 0 (- cy1 vy1)))
                ((> cy2 vy2) (values 0 (- cy2 vy2)))
                (t (values 0 0))))))))

(eikonal.clim:define-application-frame projection-probe () ()
  (:pane (eikonal.clim:make-pane 'fake-list-pane :width 200 :height 160)))

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun repaint (pane)
  (eikonal.clim:damage-sheet pane (eikonal.clim:sheet-region pane)
                            :source :projection-probe)
  (eikonal.clim:flush-damage (eikonal.clim:pane-frame pane)))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame*
                      (eikonal.clim:make-application-frame 'projection-probe))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "projection probe frame"))
       (check "离屏 frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.clim:frame-process *frame*))))
                   (progn (sleep 0.4) t)))
       (let ((pane (eikonal.clim:frame-standard-output *frame*)))
         ;; The frame thread may have already drawn once; start fresh counters.
         (setf (fake-layout-calls pane) 0
               (fake-draw-calls pane) 0
               (fake-draw-regions pane) nil)
         (repaint pane)
         (check "首次重画复用 frame 首帧的 layout（不重排）"
                (= 0 (fake-layout-calls pane))
                (format nil "layout=~s" (fake-layout-calls pane)))
         (check "首次重画：draw 被调用一次" (= 1 (fake-draw-calls pane))
                (format nil "draw=~s" (fake-draw-calls pane)))
         (check "layout 收到 pane 的宽高"
                (and (plusp (or (fake-layout-width pane) 0))
                     (plusp (or (fake-layout-height pane) 0)))
                (format nil "~sx~s" (fake-layout-width pane) (fake-layout-height pane)))
         (check "content region 是 pane 局部矩形"
                (eikonal.clim:region-equal
                 (eikonal.clim:projection-content-region pane)
                 (eikonal.clim:make-rectangle* 0 0 160 180)))
         (check "caret region 是 pane 局部矩形"
                (eikonal.clim:region-equal
                 (eikonal.clim:projection-caret-region pane)
                 (fake-row-rect pane 2)))
         (check "hit-test 命中第 3 行"
                (let ((target (eikonal.clim:projection-hit-test pane 10 45)))
                  (and (eq (first target) :row)
                       (= (second target) 2)
                       (eikonal.clim:region-equal
                        (third target) (fake-row-rect pane 2))))
                (format nil "~s" (eikonal.clim:projection-hit-test pane 10 45)))
         (check "位置 7 的 region 是第 8 行"
                (eikonal.clim:region-equal
                 (eikonal.clim:projection-position-region pane 7)
                 (fake-row-rect pane 7)))
         (check "ensure-visible 不会直接把滚动写回来"
                (multiple-value-bind (dx dy)
                    (eikonal.clim:projection-ensure-visible pane 9)
                  (and (zerop dx) (numberp dy))))
         ;; Same revision: one more damage is a direct clipped draw, no layout.
         (repaint pane)
         (check "revision 不变时不重排" (= 0 (fake-layout-calls pane))
                (format nil "layout=~s" (fake-layout-calls pane)))
         (check "revision 不变时仍重画 damage 区" (= 2 (fake-draw-calls pane))
                (format nil "draw=~s" (fake-draw-calls pane)))
         (check "draw 收到的区受 damage 裁剪"
                (let ((region (first (fake-draw-regions pane))))
                  (and region
                       (<= (first region) 1) (<= (second region) 1)
                       (>= (third region) 199) (>= (fourth region) 159)))
                (format nil "region=~s" (first (fake-draw-regions pane))))
         ;; A small damage region reaches DRAW clipped to that rectangle.
         (eikonal.clim:damage-sheet pane
                                   (eikonal.clim:make-rectangle* 10 36 150 54))
         (eikonal.clim:flush-damage (eikonal.clim:pane-frame pane))
         (check "局部 damage 只把那一块交给 DRAW"
                (let ((region (first (fake-draw-regions pane))))
                  (and region
                       (<= (first region) 9) (<= (second region) 35)
                       (>= (third region) 151) (>= (fourth region) 55)
                       (<= (first region) 10) (<= (second region) 36)
                       (>= (third region) 150) (>= (fourth region) 54)))
                (format nil "region=~s" (first (fake-draw-regions pane))))
         ;; Revision changes: layout again.
         (setf (fake-revision pane) :v2)
         (repaint pane)
         (check "revision 变化时重排一次" (= 1 (fake-layout-calls pane))
                (format nil "layout=~s" (fake-layout-calls pane)))
         (check "revision 变化时再画一次" (= 4 (fake-draw-calls pane)))
         ;; Optional row removed: content/caret/hit-test follow the new count.
         (setf (fake-optional-row pane) nil)
         (setf (fake-revision pane) :v3)
         (repaint pane)
         (check "可选行去掉后 content region 缩短"
                (eikonal.clim:region-equal
                 (eikonal.clim:projection-content-region pane)
                 (eikonal.clim:make-rectangle* 0 0 160 162)))
         (check "可选行去掉后 hit-test 越界返回 NIL"
                (null (eikonal.clim:projection-hit-test pane 10 170)))
         ;; RESIZE clears the layout cache; the same revision must relayout.
         (eikonal.clim:resize-sheet pane 180 150)
         (setf (fake-layout-calls pane) 0)
         (repaint pane)
         (check "resize 之后同一 revision 也重排"
                (= 1 (fake-layout-calls pane))
                (format nil "layout=~s" (fake-layout-calls pane)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ CLIM projection：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ CLIM-PROJECTION-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CLIM-PROJECTION-FAILED~%") (uiop:quit 1)))
