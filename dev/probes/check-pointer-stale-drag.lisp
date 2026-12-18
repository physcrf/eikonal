;;; check-pointer-stale-drag.lisp --- 滚轮/悬停不能把残留的拖选锚点拉成选区。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-pointer-stale-drag.lisp
;;;
;;; 用户 2026-12-18 报「只是滚动，没有按 shift，选区有时自己打开」。松手事件丢失
;;; （例如拖动在窗外结束）时 drag-anchor 会留到下一次交互；随后滚轮滚动/悬停产生的
;;; 无按键 motion 会把旧锚点拉成选区。这里直接模拟「按下后没有收到 release」：
;;; OS 按键态是 0，下一次 motion 必须作废锚点，而不是拉选区。
;;; Manual probe, not a gate.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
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
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames ".scratch/pointer-stale-state/" (uiop:getcwd))))
(ensure-directories-exist (uiop:getenv "EIKONAL_STATE_DIR"))
(defparameter *page* (merge-pathnames ".scratch/pointer-stale-page.eikon" (uiop:getcwd)))
(with-open-file (out *page* :direction :output :if-exists :supersede)
  (format out "(preamble :version 1 :style :generic :title \"pointer stale drag\")~%")
  (format out "(document~%")
  (dotimes (i 30)
    (format out "  (block :paragraph (list \"paragraph ~d: quick brown fox.\"))~%" i))
  (format out "  )~%"))

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-open-stale-page :command-table global-table)
    ((path 'string))
  (open-path path))
(cl:in-package #:cl-user)

(defun pane-state ()
  (eikonal.editor.platform::editor-call-on-frame
   *frame*
   (lambda ()
     (let* ((pane (eikonal.editor.base:editor-window *frame*))
            (session (and pane
                          (eikonal.editor.surface:document-surface-session pane)))
            (state (and session (eikonal.base:session-view-state session))))
       (list :pane pane
             :drag-anchor (and pane
                               (eikonal.editor.surface:document-surface-drag-anchor
                                pane))
             :selection-active (and session
                                    (eikonal.focus:cursor-selection-active-p
                                     (eikonal.base:session-focus-cursor session)))
             :selection (and state (eikonal.base::view-state-selection state))
             :scroll (and state (eikonal.base:view-state-scroll state)))))
   :seconds 20))

(defun pane-native-point (pane x y)
  (multiple-value-bind (nx ny)
      (eikonal.clim:transform-position
       (eikonal.clim:sheet-native-transformation pane) x y)
    (values (round nx) (round ny))))

(defun push-pointer (pane type x y &key (button 1))
  (let ((mirror (or (eikonal.clim:sheet-direct-mirror pane)
                    (eikonal.clim:sheet-direct-mirror
                     (eikonal.clim:frame-top-level-sheet
                      (eikonal.clim:pane-frame pane))))))
    (ecase type
      (:motion
       (funcall (or (eikonal.editor.platform::%sdl-backend-function
                     "PUSH-MOUSE-MOTION-EVENT" mirror)
                    (error "This image has no SDL pointer backend."))
                mirror x y))
      ((:down :up)
       (funcall (or (eikonal.editor.platform::%sdl-backend-function
                     "PUSH-MOUSE-BUTTON-EVENT" mirror)
                    (error "This image has no SDL pointer backend."))
                mirror (ecase type (:down :mousebuttondown) (:up :mousebuttonup))
                x y :button button))
      (:wheel
       (funcall (or (eikonal.editor.platform::%sdl-backend-function
                     "PUSH-MOUSE-WHEEL-EVENT" mirror)
                    (error "This image has no SDL wheel backend."))
                mirror x y :delta-x 0.0 :delta-y -1.0)))))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "pointer stale drag probe"))
       (check "离屏 editor frame 起来"
              (wait-until (lambda ()
                            (and *frame*
                                 (eikonal.editor.api:editor-window *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame*
        (list 'eikonal.editor.base::com-probe-open-stale-page
              (namestring *page*)))
       (sleep 1.5)
       (let* ((pane (getf (pane-state) :pane)))
         (multiple-value-bind (x1 y1) (pane-native-point pane 100 100)
           (multiple-value-bind (x2 y2) (pane-native-point pane 160 120)
             ;; 按下后不发 release：模拟「松手事件丢了」，锚点留在 pane 上。
             (push-pointer pane :motion x1 y1)
             (push-pointer pane :down x1 y1)
             (sleep 0.5)
             (check "按下后锚点已记录"
                    (getf (pane-state) :drag-anchor)
                    (getf (pane-state) :drag-anchor))
             ;; 无按键 motion（滚轮后的悬停/重画也会合成这种事件）不能拉选区。
             (push-pointer pane :motion x2 y2)
             (sleep 0.5)
             (let ((after (pane-state)))
               (check "无按键 motion 丢掉残留锚点"
                      (null (getf after :drag-anchor)))
               (check "无按键 motion 不打开选区"
                      (and (null (getf after :selection))
                           (not (getf after :selection-active)))
                      (format nil "selection=~s active=~s"
                              (getf after :selection)
                              (getf after :selection-active))))
             ;; 滚轮仍然能滚动，且不打开选区。
             (push-pointer pane :wheel x2 y2)
             (sleep 0.5)
             (let ((after (pane-state)))
               (check "滚轮仍然滚动"
                      (and (getf after :scroll)
                           (plusp (getf after :scroll)))
                      (format nil "scroll=~s" (getf after :scroll)))
               (check "滚轮不打开选区"
                      (and (null (getf after :selection))
                           (not (getf after :selection-active)))))
             ;; 收尾：补发 release，避免测试进程留下悬空的 pressed 状态。
             (push-pointer pane :up x2 y2)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ POINTER-STALE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ POINTER-STALE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ POINTER-STALE-FAILED~%") (uiop:quit 1)))
