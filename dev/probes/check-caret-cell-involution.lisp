;;; check-caret-cell-involution.lisp --- 光标格：同一屏幕格只能有一个状态（2026-12-11）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-caret-cell-involution.lisp
;;;
;;; 用户 2026-12-11：「按左键往左、按右键往右，到同一个位置时候行为可能不一致；
;;; 上下键也有同样问题。到同一个位置，光标就应该是同样的表现。」
;;;
;;; 这条探针不猜「像不像」，只查三条可证伪的性质：
;;;
;;;   1. **同一屏幕格只有一个状态**：沿右键走一遍，把每个停点按光标矩形分组；
;;;      同一矩形出现两个不同 (文档位置, 侧) 就是「看起来同一个光标、行为不同」。
;;;   2. **左右互逆**：右键走 N 步，再左键走 N 步，第 i 步的状态必须回到第 i 个
;;;      （位置、侧、前缀、矩形都相同）。
;;;   3. **上下互逆**：每个可达停点，上一步再下一步（或下再上）必须回到原状态。
;;;
;;; 手动探针，不进 make test。红是信息：它说明光标模型把「屏幕格」和「文档缝隙」
;;; 混成了一件事。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defparameter +probe-text+
  ;; 短到整篇都在视口里：滚动会改变所有行的 y，把「同一屏幕格」的分组搅乱。
  (format nil "alpha beta gamma~%line two~%line three~%"))

(defun probe ()
  (let* ((buffer (eikonal.base:make-text-buffer-from-string +probe-text+))
         (session (eikonal.base:make-buffer-document-session buffer))
         (frame (eikonal.editor.surface:open-document-session session :title "caret cell")))
    (unwind-protect
         (progn
           (check "surface 就绪"
                  (wait-until
                   (lambda ()
                     (let ((pane (eikonal.editor.base::document-editor-editor-pane frame)))
                       (and pane (eikonal.editor.surface:document-surface-layout pane))))))
           (let* ((pane (eikonal.editor.base::document-editor-editor-pane frame))
                  (session (eikonal.editor.surface:document-surface-session pane))
                  (doc (eikonal.base:session-document session)))
             (flet ((state ()
                      (let* ((caret (eikonal.editor.surface:document-surface-caret pane))
                             (rect (eikonal.editor.surface:document-surface-caret-rect pane))
                             (scroll (or (eikonal.base:view-state-scroll
                                          (eikonal.base:session-view-state session))
                                         0)))
                        (list :index (eikonal.document:document-position-index caret)
                              :offset (eikonal.document:document-position-offset caret)
                              :path (copy-seq (eikonal.document:document-position-path caret))
                              :side (eikonal.editor.surface:document-surface-caret-affinity pane)
                              :prefix (eikonal.editor.surface:document-surface-caret-prefix pane)
                              :box (when rect
                                     (multiple-value-bind (x1 y1 x2 y2)
                                         (eikonal.clim:bounding-rectangle* rect)
                                       (mapcar #'round
                                               (list x1 (- y1 scroll) x2 (- y2 scroll))))))))
                    (press (direction)
                      (eikonal.editor.surface:document-surface-move-caret pane direction))
                    (same-state-p (a b)
                      (and (equalp (getf a :path) (getf b :path))
                           (= (getf a :index) (getf b :index))
                           (= (getf a :offset) (getf b :offset))
                           (eql (getf a :side) (getf b :side))
                           (eql (getf a :prefix) (getf b :prefix)))))
               ;; 诊断：版面行与几个缝隙的几何。
               (let* ((layout (eikonal.editor.surface:document-surface-layout pane))
                      (lines (eikonal.typesetting:layout-content-lines layout)))
                 (format t "~&--- 版面行：~%")
                 (loop for i from 0 below (length lines)
                       for line = (aref lines i)
                       for start = (eikonal.typesetting:line-box-start-position
                                    (eikonal.typesetting:content-line-line line))
                       for end = (eikonal.typesetting:line-box-end-position
                                  (eikonal.typesetting:content-line-line line))
                       do (format t "  line~2d y=~6,1f x=~6,1f start=~s end=~s~%"
                                  i
                                  (eikonal.typesetting:content-line-y line)
                                  (eikonal.typesetting:content-line-x line)
                                  (list (eikonal.document:document-position-index start)
                                        (eikonal.document:document-position-offset start))
                                  (list (eikonal.document:document-position-index end)
                                        (eikonal.document:document-position-offset end))))
                 (format t "--- 缝隙几何：~%")
                 (loop for off from 18 below 34
                       for position = (eikonal.document:make-document-position 0 off)
                       do (format t "  off~3d stop=~s cell=~s~%"
                                  off
                                  (multiple-value-list
                                   (eikonal.typesetting:layout-stop-geometry layout position))
                                  (multiple-value-list
                                   (eikonal.editor.surface:document-surface-caret-cell
                                    layout 0 off nil position)))))
               ;; 从文档起点出发，右键走一遍。
               (eikonal.editor.surface:document-surface-goto-position
                pane (eikonal.document:make-document-position 0 0))
               (let ((forward '())
                     (limit 400)
                     (stuck 0))
                 (push (state) forward)
                 (loop repeat limit
                       do (let ((before (first forward)))
                            (press :right)
                            (let ((after (state)))
                              (when (same-state-p before after)
                                (return))
                              (when (equal (getf after :box) (getf before :box))
                                (incf stuck))
                              (push after forward))))
                 (setf forward (nreverse forward))
                 (format t "~&--- 右键走了 ~d 步（屏幕格没动的 ~d 步）~%"
                         (1- (length forward)) stuck)
                 (dolist (entry forward)
                   (format t "    ~3d:~3d off=~3d side=~s box=~s~%"
                           (getf entry :index) (length (getf entry :path))
                           (getf entry :offset) (getf entry :side)
                           (getf entry :box)))

                 ;; 1. 同一屏幕格只能有一个状态。
                 (let ((groups (make-hash-table :test #'equal))
                       (ambiguous '()))
                   (dolist (entry forward)
                     (let ((key (getf entry :box)))
                       (when key
                         (push entry (gethash key groups)))))
                   (maphash (lambda (box entries)
                              (let ((states
                                      (remove-duplicates
                                       (mapcar (lambda (e)
                                                 (list (getf e :path) (getf e :index)
                                                       (getf e :offset) (getf e :side)
                                                       (getf e :prefix)))
                                               entries)
                                       :test #'equal)))
                                (when (> (length states) 1)
                                  (push (list :box box :states states) ambiguous))))
                            groups)
                   (check "同一个屏幕格只有一个状态（右键路径）"
                          (null ambiguous)
                          (format nil "~d 个歧义格，例如 ~s"
                                  (length ambiguous) (first ambiguous))))

                 ;; 2. 左右互逆。
                 (let ((mismatches '())
                       (back '()))
                   (dotimes (i (1- (length forward)))
                     (press :left)
                     (push (state) back))
                   (format t "~&FWD  ~s~%"
                           (mapcar (lambda (e)
                                     (list (getf e :index) (getf e :offset)
                                           (getf e :side) (getf e :box)))
                                   forward))
                   (format t "~&BACK ~s~%"
                           (mapcar (lambda (e)
                                     (list (getf e :index) (getf e :offset)
                                           (getf e :side)))
                                   back))
                   ;; PUSH 之后 back 是 [s0 s1 ... s_{n-1}]（最后一次左键在表头），
                   ;; 与 forward 同序；forward 的末项是左键走之前的起点，没有对应项。
                   (loop for f in (butlast forward)
                         for b in back
                         for i from 1
                         unless (same-state-p f b)
                           do (push (list :step i :forward f :back b) mismatches))
                   (check "左右互逆（右键 N 步再左键 N 步，逐状态相同）"
                          (null mismatches)
                          (format nil "~d 处不同，首例 ~s"
                                  (length mismatches) (first mismatches))))

                 ;; 3. 上下互逆。
                 (let ((mismatches '()))
                   (loop for i from 0 below (length forward) by 3
                         do (let ((base (nth i forward)))
                              (eikonal.editor.surface:document-surface-goto-position
                               pane (eikonal.document:make-document-position
                                     (getf base :index) (getf base :offset)))
                              (when (getf base :side)
                                (setf (eikonal.editor.surface:document-surface-caret-affinity
                                       pane)
                                      (getf base :side)))
                              (let ((start (state)))
                                (press :up)
                                (let ((up (state)))
                                  ;; 顶行按上是 no-op；那不算「上下互逆」的反例。
                                  (unless (same-state-p start up)
                                    (press :down)
                                    (let ((back (state)))
                                      (unless (same-state-p start back)
                                        (push (list :step i :start start :up up :back back)
                                              mismatches))))))))
                   (check "上下互逆（上一步再下一步回到原状态）"
                          (null mismatches)
                          (format nil "~d 处不同，首例 ~s"
                                  (length mismatches) (first mismatches))))))))
      (ignore-errors (eikonal.clim:frame-exit frame))
      (sleep 0.3))))

(probe)

(format t "~&@@@ 光标格互逆探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ CARET-CELL-INVOLUTION-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CARET-CELL-INVOLUTION-FAILED~%") (uiop:quit 1)))
