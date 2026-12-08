;;; RD1 scene 回归探针（手动，不进 make test）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-rd1-scene.lisp
;;;
;;; RD1.5 之后 scene 是 surface 唯一的绘制路径（旧 record/replay 已删），所以这里
;;; 不再和旧路径比，而是查 scene 自己的性质：同一状态重画确定、滚动后内容变化且
;;; 能滚回原样、presentation 段完整、随机点击稳定、expose 重画不炸、刷新耗时。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load #P"/home/crf/.quicklisp/local-projects/eikonal/dev/bootstrap.lisp")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "~&@@@ 失败 ~a~@[  ~a~]~%" name detail))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defun percentile (values p)
  (let* ((sorted (sort (copy-list values) #'<))
         (index (min (1- (length sorted))
                     (max 0 (floor (* p (length sorted)))))))
    (nth index sorted)))

(defun pixel-difference (a b)
  "两张快照不同的像素数；尺寸不同给 NIL。"
  (let ((width (getf a :width))
        (height (getf a :height)))
    (unless (and (= width (getf b :width))
                 (= height (getf b :height)))
      (return-from pixel-difference nil))
    (let ((pa (getf a :pixels))
          (pb (getf b :pixels))
          (different 0)
          (min-x nil) (min-y nil) (max-x nil) (max-y nil)
          (first nil))
      (dotimes (y height)
        (dotimes (x width)
          (unless (= (aref pa y x) (aref pb y x))
            (incf different)
            (unless first (setf first (list x y)))
            (setf min-x (if min-x (min min-x x) x)
                  min-y (if min-y (min min-y y) y)
                  max-x (if max-x (max max-x x) x)
                  max-y (if max-y (max max-y y) y)))))
      (values different first
              (and min-x (list min-x min-y max-x max-y))))))

(defparameter *dir* (merge-pathnames "eikonal-rd1-scene/" (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)
(defparameter *path* (merge-pathnames "scene.txt" *dir*))
(with-open-file (out *path* :direction :output :if-exists :supersede
                          :external-format :utf-8)
  (dotimes (i 120)
    (format out "~d ~a~%"
            (1+ i)
            (if (evenp i)
                "The quick brown fox jumps over the lazy dog; scene regression probe."
                "中文段落：版面、选区、光标与滚动都走同一份 scene。"))))

(defparameter *frame* nil)

(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal rd1 scene probe"))

(defun on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame
   *frame*
   (lambda ()
     (handler-bind ((error (lambda (condition)
                             (format t "~&@@@ 探针内部错误：~a~%" condition)
                             (sb-debug:print-backtrace :count 25))))
       (funcall thunk)))
   :seconds 20))

(defun pane ()
  (eikonal.editor.api:frame-main-surface-pane *frame*))

(defun snapshot (surface)
  (let ((segments (eikonal.editor.base::pane-presentation-segments surface)))
    (list :pixels (eikonal.editor.platform::%copy-frame-mirror *frame*)
          :segments (length segments)
          :shapes (mapcar (lambda (segment)
                            (list (first segment)
                                  (third segment) (fourth segment)
                                  (fifth segment) (sixth segment)))
                          segments))))

(defun refresh-and-copy (surface)
  (eikonal.editor.surface:document-surface-refresh surface)
  (sleep 0.1)
  (snapshot surface))

(unwind-protect
     (progn
       (check "离屏 frame 起来了"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes *frame*))))))
       (sleep 0.3)
       (let ((eikonal.clim:*application-frame* *frame*))
         (eikonal.editor.api:open-path (namestring *path*)))
       (sleep 0.5)
       (check "打开了文本页"
              (let* ((surface (pane))
                     (session (and surface
                                   (eikonal.editor.api:document-surface-session surface)))
                     (document (and session
                                    (eikonal.editor.api:session-document session))))
                (and document
                     (search "中文段落" (eikonal.base:buffer-text document)))))
       (let ((a nil) (b nil) (c nil))
         (setf a (on-frame (lambda () (refresh-and-copy (pane)))))
         (setf b (on-frame
                  (lambda ()
                    (let* ((surface (pane))
                           (session (eikonal.editor.api:document-surface-session surface))
                           (state (eikonal.base:session-view-state session)))
                      (setf (eikonal.base:view-state-scroll state) 240)
                      (refresh-and-copy surface)))))
         (setf c (on-frame
                  (lambda ()
                    (let* ((surface (pane))
                           (session (eikonal.editor.api:document-surface-session surface))
                           (state (eikonal.base:session-view-state session)))
                      (setf (eikonal.base:view-state-scroll state) 0)
                      (refresh-and-copy surface)))))
         (check "scene 有 presentation 段" (plusp (getf a :segments))
                (getf a :segments))
         (let ((scroll-diff (pixel-difference (getf a :pixels) (getf b :pixels))))
           (check "滚动 240px 后画面确实变了"
                  (and scroll-diff (plusp scroll-diff))
                  scroll-diff))
         (check "滚动后 presentation 段变化"
                (not (equal (getf a :shapes) (getf b :shapes))))
         (let ((back-diff (pixel-difference (getf a :pixels) (getf c :pixels))))
           (check "滚回原处逐像素复原（容差：1 条扫描线）"
                  (and back-diff (<= back-diff 64))
                  back-diff)))
       ;; expose：对整块 pane 调 handle-repaint，画面与段数不变。
       (let ((a nil) (d nil))
         (setf a (on-frame (lambda () (refresh-and-copy (pane)))))
         (setf d (on-frame
                  (lambda ()
                    (let ((surface (pane)))
                      (eikonal.clim:handle-repaint surface eikonal.clim:+everywhere+)
                      (sleep 0.1)
                      (snapshot surface)))))
         (multiple-value-bind (diff first bbox)
             (pixel-difference (getf a :pixels) (getf d :pixels))
           (check "expose 重画后画面一致（容差：1 条扫描线）"
                  (and diff (<= diff 64))
                  (format nil "~d px，首个 ~s，bbox ~s" diff first bbox)))
         (check "expose 后 presentation 段一致"
                (= (getf a :segments) (getf d :segments))))
       ;; 随机点击命中稳定（scene 不参与命中，防的是 layout/坐标被重画改坏）。
       (let* ((surface (pane))
              (layout (eikonal.editor.surface:document-surface-layout surface))
              (w (round (eikonal.clim:bounding-rectangle-width surface)))
              (h (round (eikonal.clim:bounding-rectangle-height surface)))
              (seed 20261130)
              (mismatch 0))
         (dotimes (i 100)
           (setf seed (mod (+ (* seed 1103515245) 12345) 2147483648))
           (let* ((x (mod seed (max 1 w)))
                  (y (mod (floor seed 7) (max 1 h)))
                  (position
                    (multiple-value-list
                     (eikonal.editor.surface:document-surface-position-at-pixel
                      surface layout x y)))
                  (again
                    (multiple-value-list
                     (eikonal.editor.surface:document-surface-position-at-pixel
                      surface layout x y))))
             (unless (equal position again)
               (incf mismatch))))
         (check "随机点命中稳定（100 点）" (zerop mismatch) mismatch))
       ;; 计时：5 次整块刷新，报告 p50/p95；p95 判据沿用 RD1.2/1.3 的 25ms。
       (let ((samples
               (on-frame
                (lambda ()
                  (let ((surface (pane))
                        (samples '()))
                    (let ((eikonal.editor.surface:*document-surface-refresh-instrumentation* t))
                      (dotimes (i 5)
                        (eikonal.editor.surface:document-surface-refresh surface)
                        (push eikonal.editor.surface:*document-surface-last-refresh-ms*
                              samples)))
                    samples)))))
         (let ((p50 (percentile samples 0.5))
               (p95 (percentile samples 0.95)))
           (format t "~&@@@ scene 整帧刷新：p50 ~ams / p95 ~ams（5 次）~%" p50 p95)
           (check "scene 整帧刷新 p95 ≤ 25ms" (<= p95 25) p95))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors
      (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:disown-frame
                    (eikonal.clim:frame-manager *frame*) *frame*)))
  (ignore-errors (uiop:delete-directory-tree *dir* :validate t)))

(format t "~&@@@ RD1 scene 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ RD1-SCENE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ RD1-SCENE-FAILED~%") (uiop:quit 1)))
