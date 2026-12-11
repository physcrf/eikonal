;;; check-caret-spelling.lisp --- 同一个缝隙的两种拼法（2026-12-11）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-caret-spelling.lisp
;;;
;;; 文档协议里 `(text-run, len)` 与「下一个缝隙」是同一个缝隙
;;; （`DOCUMENT-POSITION-CANONICAL` 会折叠）。GUI 的
;;; `CANONICAL-DOCUMENT-POSITION` 却保留 `(i, len)` 原样，于是 view state 里
;;; 同一个缝隙有两种拼法：`(0,3)` 和 `(1,0)`。
;;;
;;; 这条探针只问一件事：**把光标放到这两种拼法上，屏幕和后续移动是否一样？**
;;; 一样 = 拼法只是内部表示，不影响用户；不一样 = 「同一个位置、不同表现」，
;;; 就是用户 2026-12-11 报的方向键不对称。
;;;
;;; 手动探针，不进 make test。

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

(defun snapshot (pane)
  (let ((caret (eikonal.editor.surface:document-surface-caret pane))
        (rect (eikonal.editor.surface:document-surface-caret-rect pane)))
    (list :index (eikonal.document:document-position-index caret)
          :offset (eikonal.document:document-position-offset caret)
          :side (eikonal.editor.surface:document-surface-caret-affinity pane)
          :box (when rect
                 (multiple-value-bind (x1 y1 x2 y2)
                     (eikonal.clim:bounding-rectangle* rect)
                   (mapcar #'round (list x1 y1 x2 y2)))))))

(defun probe ()
  (let* ((buffer (eikonal.base:make-text-buffer-from-string (format nil "abc~%def~%")))
         (session (eikonal.base:make-buffer-document-session buffer))
         (frame (eikonal.editor.surface:open-document-session session :title "caret spelling")))
    (unwind-protect
         (progn
           (check "surface 就绪"
                  (wait-until
                   (lambda ()
                     (let ((pane (eikonal.editor.base::document-editor-editor-pane frame)))
                       (and pane (eikonal.editor.surface:document-surface-layout pane))))))
           (let* ((pane (eikonal.editor.base::document-editor-editor-pane frame))
                  (doc (eikonal.base:session-document
                        (eikonal.editor.surface:document-surface-session pane)))
                  (run-end (eikonal.document:make-document-position 0 3))
                  (next-gap (eikonal.document:make-document-position 1 0)))
             ;; 协议说这两个是同一个缝隙。
             (check "文档协议：run-end 与下一个缝隙的规范拼法相同"
                    (eikonal.document:position=
                     (eikonal.document:document-position-canonical doc run-end)
                     (eikonal.document:document-position-canonical doc next-gap))
                    (format nil "canon(run-end)=~s"
                            (let ((c (eikonal.document:document-position-canonical
                                      doc run-end)))
                              (list (eikonal.document:document-position-index c)
                                    (eikonal.document:document-position-offset c)))))
             ;; 2026-12-11：BASE 的公开入口也必须折成规范拼法，不能只有 GUI 的
             ;; GOTO-POSITION 在折。
             (eikonal.base:session-set-caret
              (eikonal.editor.surface:document-surface-session pane) run-end)
             (check "session-set-caret 直接入口也折成规范拼法"
                    (eikonal.document:position=
                     (eikonal.editor.surface:document-surface-caret pane)
                     (eikonal.document:document-position-canonical doc run-end)))
             (flet ((place (position)
                      (eikonal.editor.surface:document-surface-goto-position
                       pane position)))
               (place run-end)
               (let ((from-run-end (snapshot pane)))
                 (place next-gap)
                 (let ((from-next-gap (snapshot pane)))
                   (check "两种拼法存进 view state 后仍是同一个值"
                          (equalp from-run-end from-next-gap)
                          (format nil "run-end=~s next-gap=~s"
                                  from-run-end from-next-gap))
                   ;; 从两种拼法各按一次右键：目的地必须相同。
                   (place run-end)
                   (eikonal.editor.surface:document-surface-move-caret pane :right)
                   (let ((right-from-run-end (snapshot pane)))
                     (place next-gap)
                     (eikonal.editor.surface:document-surface-move-caret pane :right)
                     (let ((right-from-next-gap (snapshot pane)))
                       (check "同一缝隙按右键到同一个地方"
                              (equalp right-from-run-end right-from-next-gap)
                              (format nil "run-end=~s next-gap=~s"
                                      right-from-run-end right-from-next-gap))))
                   ;; 各按一次左键：必须回到同一个（同一个）缝隙。
                   (place next-gap)
                   (eikonal.editor.surface:document-surface-move-caret pane :left)
                   (let ((left-from-next-gap (snapshot pane)))
                     (place run-end)
                     (eikonal.editor.surface:document-surface-move-caret pane :left)
                     (let ((left-from-run-end (snapshot pane)))
                       (check "同一缝隙按左键到同一个地方"
                              (equalp left-from-run-end left-from-next-gap)
                              (format nil "run-end=~s next-gap=~s"
                                      left-from-run-end left-from-next-gap)))))))))
      (ignore-errors (eikonal.clim:frame-exit frame))
      (sleep 0.3))))

(probe)

(format t "~&@@@ 光标拼法探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ CARET-SPELLING-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CARET-SPELLING-FAILED~%") (uiop:quit 1)))
