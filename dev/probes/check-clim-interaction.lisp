;;; check-clim-interaction.lisp --- CG6.4: transient interaction targets.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-clim-interaction.lisp
;;;
;;; A target is opaque to CLIM: type/value/region/capabilities/revision plus an
;;; optional presentation.  Routing order is presentation translator first
;;; (a link inside text is not stolen by the text), then the pane's gesture
;;; handler, then :PASSTHROUGH.  No frame is needed for the routing checks.
;;;
;;; Manual probe, not a gate.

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

(defclass route-probe ()
  ((handled :initform nil :accessor probe-handled)))

(defmethod eikonal.clim:dispatch-target-gesture ((pane route-probe)
                                                 target gesture)
  (push (list (eikonal.clim:interaction-target-type target) gesture)
        (probe-handled pane))
  (if (eq gesture :left-press) :handled :passthrough))

(defclass hit-probe ()
  ((target :initarg :target :initform nil :accessor probe-target)))

(defmethod eikonal.clim:projection-hit-test ((pane hit-probe) x y)
  (let ((target (probe-target pane)))
    (when (and target
               (multiple-value-bind (x1 y1 x2 y2)
                   (eikonal.clim:bounding-rectangle*
                    (eikonal.clim:interaction-target-region target))
                 (and (<= x1 x x2) (<= y1 y y2))))
      target)))

(let* ((region (eikonal.clim:make-bounding-rectangle 10 20 40 30))
       (target (eikonal.clim:make-interaction-target
                :type :gap :value 7 :region region
                :capabilities '(:move :select) :revision 3))
       (presentation-target (eikonal.clim:make-interaction-target
                             :type :link :value "link" :region region
                             :presentation :a-presentation))
       (pane (make-instance 'route-probe))
       (hit (make-instance 'hit-probe :target target)))
  (check "target 是 opaque 的 type/value/region"
         (and (eq (eikonal.clim:interaction-target-type target) :gap)
              (eql (eikonal.clim:interaction-target-value target) 7)
              (eikonal.clim:region-equal
               (eikonal.clim:interaction-target-region target) region)))
  (check "target 带 capabilities/revision"
         (and (equal (eikonal.clim:interaction-target-capabilities target)
                     '(:move :select))
              (= (eikonal.clim:interaction-target-revision target) 3)))
  (check "默认 DISPATCH-TARGET-GESTURE 是 :PASSTHROUGH"
         (eq (eikonal.clim:dispatch-target-gesture
              nil target :left-press)
             :passthrough))
  (check "pane 的 gesture 处理器被调用"
         (eq (eikonal.clim:dispatch-interaction-target
              pane target :left-press)
             :handled))
  (check "未处理的手势回 :PASSTHROUGH"
         (eq (eikonal.clim:dispatch-interaction-target
              pane target :wheel)
             :passthrough))
  (check "没有 target 时回 :PASSTHROUGH"
         (eq (eikonal.clim:dispatch-interaction-target
              pane nil :left-press)
             :passthrough))
  (check "PROJECTION-HIT-TEST 命中返回 target"
         (eq (eikonal.clim:interaction-target-at hit 20 25) target))
  (check "PROJECTION-HIT-TEST 未命中返回 NIL"
         (null (eikonal.clim:interaction-target-at hit 0 0)))
  (setf (probe-handled pane) nil)
  (check "带 presentation 的 target 优先走 translator"
         (eq (eikonal.clim:dispatch-interaction-target
              pane presentation-target :left-press)
             :presentation))
  (check "带 presentation 时不调用 pane 的 gesture 处理器"
         (null (probe-handled pane)))
  ;; The routing order is the "link inside text" rule: even a pane that would
  ;; handle :LEFT-PRESS must yield to the presentation.
  (check "文本里的链接：presentation 优先于文本 target"
         (and (eq (eikonal.clim:dispatch-interaction-target
                   pane presentation-target :left-press)
                  :presentation)
              (eq (eikonal.clim:dispatch-interaction-target
                   pane target :left-press)
                  :handled))))

(format t "~&@@@ CLIM interaction：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ CLIM-INTERACTION-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CLIM-INTERACTION-FAILED~%") (uiop:quit 1)))
