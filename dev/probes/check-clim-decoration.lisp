;;; check-clim-decoration.lisp --- CG6.3: the pane decoration layer.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-clim-decoration.lisp
;;;
;;; A fake pane has a content painter and a decoration drawer.  The probe checks
;;; that decorations stay out of the output history, are ordered by role, that
;;; exactly one :CARET replaces the previous one, that old/new rectangles are
;;; both damaged, that content is painted before the decoration, and that a
;;; local damage only replays the intersecting decoration.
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
(defvar *record-events* nil
  "Bind to T around a direct REPAINT-SHEET-REGION so the frame thread's
own repaints do not pollute the event order under test.")

(defclass decoration-probe-pane (eikonal.clim:application-pane)
  ((events :initform nil :accessor probe-events)
   (content-regions :initform nil :accessor probe-content-regions)))

(defmethod eikonal.clim:repaint-region ((pane decoration-probe-pane) region)
  (when *record-events*
    (push (list :content (multiple-value-list
                          (eikonal.clim:bounding-rectangle* region)))
          (probe-events pane)))
  (push (multiple-value-list (eikonal.clim:bounding-rectangle* region))
        (probe-content-regions pane))
  (eikonal.clim:draw-rectangle* pane 0 0 20 20 :filled t
                                :ink eikonal.clim:+white+))

(eikonal.clim:define-application-frame decoration-probe () ()
  (:pane (eikonal.clim:make-pane 'decoration-probe-pane
                                 :width 240 :height 180)))

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun rect (x1 y1 x2 y2) (eikonal.clim:make-bounding-rectangle x1 y1 x2 y2))

(defun clear (pane)
  (setf (probe-events pane) nil
        (probe-content-regions pane) nil))

(defun my-decoration (pane role region &optional object)
  (make-instance 'eikonal.clim:decoration-record
                 :role role
                 :region region
                 :object object
                 :drawer (lambda (stream)
                           (declare (ignore stream))
                           (when *record-events*
                             (push (list :decoration role
                                         (multiple-value-list
                                          (eikonal.clim:bounding-rectangle* region)))
                                   (probe-events pane))))))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame*
                      (eikonal.clim:make-application-frame 'decoration-probe))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "decoration probe frame"))
       (check "离屏 frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.clim:frame-process *frame*))))
                   (progn (sleep 0.4) t)))
       (let* ((pane (eikonal.clim:frame-standard-output *frame*))
              (caret (my-decoration pane :caret (rect 100 40 102 58)))
              (selection (my-decoration pane :selection (rect 10 20 90 38))))
         (check "初始没有任何 decoration" (null (eikonal.clim:pane-decorations pane)))
         (eikonal.clim:note-decoration pane selection)
         (eikonal.clim:note-decoration pane caret)
         (check "decoration 按 role 排序（selection 在 caret 下）"
                (equal (mapcar #'eikonal.clim:decoration-role
                               (eikonal.clim:pane-decorations pane))
                       '(:selection :caret)))
         (check "decoration 不进内容 history"
                (zerop (eikonal.clim:output-record-count
                        (eikonal.clim:stream-output-history pane))))
         ;; Content first, then decorations.
         (clear pane)
         (let ((*record-events* t))
           (eikonal.clim:repaint-sheet-region
            pane (eikonal.clim:sheet-region pane)))
         (check "selection 在内容之前、caret 在内容之后"
                (let* ((events (reverse (probe-events pane)))
                       (content (position :content events :key #'first))
                       (selection (position :selection events :key #'second))
                       (caret (position :caret events
                                       :test (lambda (role event)
                                               (and (eq (first event) :decoration)
                                                    (eq role (second event)))))))
                  (and content selection caret
                       (< selection content)
                       (< content caret)))
                (format nil "events=~s" (probe-events pane)))
         ;; One caret per role/object: note a moved caret replaces the old one.
         (let ((caret2 (my-decoration pane :caret (rect 120 40 122 58))))
           (eikonal.clim:note-decoration pane caret2)
           (check "新的 :CARET 替换旧的，层里仍只有一条"
                  (let ((carets (remove-if-not
                                 (lambda (d)
                                   (eq (eikonal.clim:decoration-role d) :caret))
                                 (eikonal.clim:pane-decorations pane))))
                    (and (= 1 (length carets))
                         (eikonal.clim:region-equal
                          (eikonal.clim:decoration-region (first carets))
                          (rect 120 40 122 58)))))
           ;; Moving a caret damages old and new rectangles together.
           (clear pane)
           (eikonal.clim:invalidate-decoration
            pane caret2 :region (rect 140 40 142 58))
           (check "caret 移动后待画区覆盖旧/新两个矩形"
                  (multiple-value-bind (x1 y1 x2 y2)
                      (eikonal.clim:bounding-rectangle*
                       (eikonal.clim:sheet-damage-region pane))
                    (and (<= x1 120) (<= y1 40)
                         (>= x2 142) (>= y2 58)))
                  (format nil "region=~s"
                          (multiple-value-list
                           (eikonal.clim:bounding-rectangle*
                            (eikonal.clim:sheet-damage-region pane)))))
           (eikonal.clim:flush-damage *frame*)
           ;; A local repaint only replays the intersecting decoration.
           (clear pane)
           (let ((*record-events* t))
             (eikonal.clim:repaint-sheet-region pane (rect 0 100 30 130)))
           (check "局部 damage 不重放无关 decoration"
                  (null (remove-if-not
                         (lambda (event) (eq (first event) :decoration))
                         (probe-events pane)))
                  (format nil "events=~s" (probe-events pane)))
           (check "clear-decoration 后层里不再有它"
                  (progn
                    (eikonal.clim:clear-decoration pane caret2)
                    (null (remove-if-not
                           (lambda (d) (eq (eikonal.clim:decoration-role d) :caret))
                           (eikonal.clim:pane-decorations pane)))))
           (eikonal.clim:clear-pane-decorations pane)
           (check "clear-pane-decorations 清空整层"
                  (null (eikonal.clim:pane-decorations pane))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ CLIM decoration：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ CLIM-DECORATION-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CLIM-DECORATION-FAILED~%") (uiop:quit 1)))
