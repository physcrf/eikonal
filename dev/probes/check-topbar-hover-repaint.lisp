;;; check-topbar-hover-repaint.lisp --- 顶栏 hover 灰底要跟状态同步画、同步清。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-topbar-hover-repaint.lisp
;;;
;;; 用户 2026-12-21：身份标签 hover 位置不准、鼠标没到就变、放上去又没灰。根因不是命中
;;; 坐标，而是 CLIM 的 SET-HIGHLIGHTED-PRESENTATION 先触发高亮重画、最后才发布
;;; FRAME-HIGHLITED-PRESENTATION；顶栏又只按 presentation 的小 damage 重画，直接绘制
;;; 的灰底会晚一拍，圆角和内边距还会留下残影。这个探针在同一 frame 回调里直接对比
;;; 镜像像素：进入身份标签、换到模式标签、离开，确认灰底出现、换位时清干净、整条
;;; 彻底恢复，且不需要任何手动 REPAINT-SHEET-REGION。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-topbar-hover-repaint-~a/" (random 1000000)))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *result* nil)

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defun find-presentation (pane type)
  (let ((found nil))
    (labels ((walk (record)
               (when (and (typep record 'eikonal.clim:presentation)
                          (eikonal.clim:presentation-subtypep
                           (eikonal.clim:presentation-type record) type))
                 (setf found record))
               (eikonal.clim:map-over-output-records #'walk record)))
      (walk (eikonal.clim:stream-output-history pane)))
    found))

(defun snapshot-diff-count (a b &optional x1 y1 x2 y2)
  (let* ((pa (getf a :pixels))
         (pb (getf b :pixels))
         (width (getf a :width))
         (height (getf a :height))
         (x1 (max 0 (or x1 0)))
         (y1 (max 0 (or y1 0)))
         (x2 (min width (or x2 width)))
         (y2 (min height (or y2 height))))
    (loop for y from y1 below y2
          sum (loop for x from x1 below x2
                    count (not (eql (aref pa y x) (aref pb y x)))))))

(defun slot-type-name (frame)
  (let ((h (eikonal.clim.internals::frame-highlited-presentation frame)))
    (and h
         (let ((r (car h)))
           (and (typep r 'eikonal.clim:presentation)
                (eikonal.clim:presentation-type-name
                 (eikonal.clim:presentation-type r)))))))

(defun padded-region (record pane pad-x pad-y)
  (multiple-value-bind (x1 y1 x2 y2) (eikonal.clim:bounding-rectangle* record)
    (let ((pw (round (eikonal.clim:bounding-rectangle-width pane)))
          (ph (round (eikonal.clim:bounding-rectangle-height pane))))
      (list (max 0 (- x1 pad-x))
            (max 0 (- y1 pad-y))
            (min pw (+ x2 pad-x))
            (min ph (+ y2 pad-y))))))

(defun pixel-different-p (a b x y)
  (not (eql (aref (getf a :pixels) y x)
            (aref (getf b :pixels) y x))))

(defun snapshot (frame)
  (eikonal.editor.platform::%copy-frame-mirror frame))

(defun hover-repaint-result (frame)
  (let* ((bar (eikonal.editor.base::frame-ai-status-bar frame))
         (identity (find-presentation bar 'eikonal.editor.base::ai-status-identity))
         (mode (find-presentation bar 'eikonal.editor.base::ai-status-mode))
         (pad-x eikonal.editor.base::+ai-status-hover-pad-x+)
         (pad-y eikonal.editor.base::+ai-status-hover-pad-y+)
         (id-region (padded-region identity bar pad-x pad-y))
         (mode-region (padded-region mode bar pad-x pad-y)))
    (eikonal.clim:unhighlight-highlighted-presentation bar)
    (eikonal.clim:repaint-sheet-region bar (eikonal.clim:sheet-region bar))
    (let* ((before (snapshot frame)))
      (eikonal.clim:set-highlighted-presentation bar identity)
      (let* ((after-id (snapshot frame))
             (id-slot (slot-type-name frame))
             (changed (snapshot-diff-count before after-id))
             (in-id (apply #'snapshot-diff-count before after-id id-region))
             (pad-painted (and (> pad-x 0)
                               (pixel-different-p before after-id
                                                   (+ (first id-region) 1)
                                                   (round (/ (+ (second id-region)
                                                               (fourth id-region)) 2))))))
        (eikonal.clim:set-highlighted-presentation bar mode)
        (let* ((after-mode (snapshot frame))
               (mode-slot (slot-type-name frame))
               (changed-mode (snapshot-diff-count before after-mode))
               (in-mode (apply #'snapshot-diff-count before after-mode mode-region))
               (id-cleared (zerop (apply #'snapshot-diff-count before after-mode id-region)))
               (mode-painted (plusp in-mode)))
          (eikonal.clim:unhighlight-highlighted-presentation bar)
          (let ((after-clear (snapshot frame)))
            (list :identity (not (null identity))
                  :mode (not (null mode))
                  :id-slot id-slot
                  :mode-slot mode-slot
                  :clear-slot (slot-type-name frame)
                  :id-changed changed
                  :id-in-region in-id
                  :id-pad-painted pad-painted
                  :mode-changed changed-mode
                  :mode-in-region in-mode
                  :mode-painted mode-painted
                  :identity-cleared id-cleared
                  :clear-diff (snapshot-diff-count before after-clear))))))))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "topbar hover repaint probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda ()
                                 (and *frame*
                                      (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (sleep 0.8)
       (setf *result*
             (eikonal.editor.platform:editor-call-on-frame
              *frame*
              (lambda () (hover-repaint-result *frame*))
              :seconds 30)))
  (when *frame* (ignore-errors (eikonal.clim:frame-exit *frame*)))
  (when *process* (ignore-errors (eikonal.clim.sys:destroy-process *process*))))

(let ((r *result*))
  (format t "~&@@@ 结果 = ~s~%" r)
  (check "身份/模式 presentation 都存在"
         (and (getf r :identity) (getf r :mode)))
  (check "SET-HIGHLIGHTED-PRESENTATION 期间就画出身份灰底"
         (and (eq (getf r :id-slot)
                  'eikonal.editor.base::ai-status-identity)
              (plusp (or (getf r :id-changed) 0))
              (plusp (or (getf r :id-in-region) 0))
              (getf r :id-pad-painted))
         (format nil "slot=~s changed=~s in-region=~s pad=~s"
                 (getf r :id-slot) (getf r :id-changed)
                 (getf r :id-in-region) (getf r :id-pad-painted)))
  (check "换到模式标签：旧身份灰底清干净，新模式灰底出现"
         (and (eq (getf r :mode-slot)
                  'eikonal.editor.base::ai-status-mode)
              (getf r :identity-cleared)
              (getf r :mode-painted)
              (= (getf r :mode-changed) (getf r :mode-in-region)))
         (format nil "slot=~s identity-cleared=~s mode-in-region=~s"
                 (getf r :mode-slot) (getf r :identity-cleared)
                 (getf r :mode-in-region)))
  (check "取消高亮后整条恢复（圆角/内边距不留残影）"
         (and (null (getf r :clear-slot))
              (zerop (getf r :clear-diff)))
         (format nil "slot=~s clear-diff=~s"
                 (getf r :clear-slot) (getf r :clear-diff))))

(format t "~&@@@ 顶栏 hover 重画探针：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
