;;; LD1.5 现场 restart 探针（手动，不进 make test）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-live-restart.lisp
;;;
;;; 命令边界提供 :RETRY/:CONTINUE/:SKIP/:ABORT。这里用一条「第一次失败、第二次
;;; 成功」的命令验证：execute-command :recovery :retry 会在同一条命令上重跑，
;;; 并把新结果带回；:skip 返回 :cancelled。
(cl:in-package #:cl-user)
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defvar *attempts* 0)
(eikonal.editor.base:define-user-command
    (live-restart-use-value-probe :name "Live restart use-value probe"
                                  :command-table eikonal.editor.base:global-table
                                  :safety :read
                                  :approval :never
                                  :undo-group nil
                                  :agent-callable :no)
    ()
  "Always fail; the command boundary :use-value restart supplies NIL."
  (error "probe use-value failure"))
(eikonal.editor.base:define-user-command
    (live-restart-probe :name "Live restart probe"
                            :command-table eikonal.editor.base:global-table
                            :safety :read
                            :approval :never
                            :undo-group nil
                            :agent-callable :no)
    ()
  "Fail on the first attempt, succeed afterwards."
  (incf *attempts*)
  (when (= *attempts* 1)
    (error "probe first attempt"))
  :second-attempt)

(defvar *frame* nil)
(defvar *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal live-restart probe"))

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defun on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame
   *frame* thunk :seconds 20))

(unwind-protect
     (progn
       (check "离屏 frame 起来了"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes *frame*))))))
       (sleep 0.3)
       (let ((outcome (on-frame
                       (lambda ()
                         (let ((eikonal.clim:*application-frame* *frame*))
                           (eikonal.editor.base:execute-command
                            *frame* 'live-restart-probe))))))
         (check "第一次失败" (eq (eikonal.editor.base:command-outcome-status outcome) :failed))
         (check "恢复项含 retry"
                (find :retry (eikonal.editor.base:command-outcome-recoveries outcome)
                      :key (lambda (entry) (getf entry :name))))
         (check "恢复项含 use-value 且 retry 不重复"
                (and (find :use-value (eikonal.editor.base:command-outcome-recoveries outcome)
                           :key (lambda (entry) (getf entry :name)))
                     (= 1 (count :retry
                                 (eikonal.editor.base:command-outcome-recoveries outcome)
                                 :key (lambda (entry) (getf entry :name))))
                     t))
         (check "第一次尝试计数 1" (= 1 *attempts*)))
       (let ((outcome (on-frame
                       (lambda ()
                         (let ((eikonal.clim:*application-frame* *frame*))
                           (eikonal.editor.base:execute-command
                            *frame* 'live-restart-probe
                            :recovery :retry))))))
         (check "补丁后 retry 成功"
                (eq (eikonal.editor.base:command-outcome-status outcome) :ok))
         (check "retry 返回新值"
                (eq (eikonal.editor.base:command-outcome-value outcome) :second-attempt))
         (check "第二次尝试计数 2" (= 2 *attempts*)))
       (let ((outcome (on-frame
                       (lambda ()
                         (let ((eikonal.clim:*application-frame* *frame*))
                           (eikonal.editor.base:execute-command
                            *frame* 'live-restart-use-value-probe
                            :recovery :use-value))))))
         (check "命令边界 :use-value 可继续"
                (and (eq (eikonal.editor.base:command-outcome-status outcome) :ok)
                     (null (eikonal.editor.base:command-outcome-value outcome))
                     t))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors
      (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:disown-frame
                    (eikonal.clim:frame-manager *frame*) *frame*))))

(format t "~&@@@ live restart 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
