;;; check-clim-focus-api.lisp --- CG6.5: public sheet/input focus routing.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-clim-focus-api.lisp
;;;
;;; Activate/deactivate are thread-safe, current-input-focus reads the port,
;;; and deactivating a sheet that does not own the focus never steals it.
;;; *input-context* is not touched.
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

(eikonal.clim:define-application-frame focus-probe () ()
  (:panes (left (eikonal.clim:make-pane 'eikonal.clim:application-pane
                                        :width 120 :height 80))
          (right (eikonal.clim:make-pane 'eikonal.clim:application-pane
                                         :width 120 :height 80)))
  (:layouts (default (eikonal.clim:horizontally () left right))))

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame*
                      (eikonal.clim:make-application-frame 'focus-probe))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "focus api probe frame"))
       (check "离屏 frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.clim:frame-process *frame*))))
                   (progn (sleep 0.4) t)))
       (let* ((left (eikonal.clim:find-pane-named *frame* 'left))
              (right (eikonal.clim:find-pane-named *frame* 'right))
              (context eikonal.clim.internals::*input-context*))
         (check "find-pane-named 找到两个窗格" (and left right))
         (check "ACTIVATE-SHEET-INPUT-FOCUS 指向 LEFT"
                (progn
                  (eikonal.clim:activate-sheet-input-focus left)
                  (eq (eikonal.clim:current-input-focus *frame*) left)))
         (check "ACTIVATE 返回旧的焦点 sheet"
                (let ((old (eikonal.clim:activate-sheet-input-focus right)))
                  (and (eq old left)
                       (eq (eikonal.clim:current-input-focus *frame*) right))))
         (check "DEACTIVATE 一个不拥有焦点的 sheet 不抢焦点"
                (progn
                  (eikonal.clim:deactivate-sheet-input-focus left)
                  (eq (eikonal.clim:current-input-focus *frame*) right)))
         (check "DEACTIVATE 拥有焦点的 sheet 清空"
                (and (eikonal.clim:deactivate-sheet-input-focus right)
                     (null (eikonal.clim:current-input-focus *frame*))))
         (check "focus API 不改 *input-context*"
                (eq context eikonal.clim.internals::*input-context*))
         ;; Re-activate from a worker thread: the port lock makes it safe.
         (let ((worker (eikonal.clim.sys:make-process
                        (lambda ()
                          (eikonal.clim:activate-sheet-input-focus left))
                        :name "focus api worker")))
           (eikonal.clim.sys:join-process worker))
         (check "worker 线程也能激活焦点"
                (eq (eikonal.clim:current-input-focus *frame*) left))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ CLIM focus api：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ CLIM-FOCUS-API-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CLIM-FOCUS-API-FAILED~%") (uiop:quit 1)))
