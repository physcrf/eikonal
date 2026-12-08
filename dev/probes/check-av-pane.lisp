;;; check-av-pane.lisp --- CG1.2: embedded ACCEPT-VALUES-PANE is non-blocking.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-av-pane.lisp
;;;
;;; A frame pane of type ACCEPT-VALUES-PANE displays an ACCEPT field without
;;; entering a modal accepting-values loop: the display function returns, the
;;; frame command loop still executes commands, and the query holds the default.
;;; This is the host the non-blocking ASK form will use.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *value* nil)
(defvar *marker* nil)
(defvar *error* nil)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(eikonal.clim:define-command-table av-pane-probe-table)

(eikonal.clim:define-command (com-av-pane-marker :command-table av-pane-probe-table) ()
  (setf *marker* t))

(defun av-pane-display (frame pane)
  (handler-case
      (eikonal.clim.internals::accept-values-pane-displayer
       frame pane
       :displayer (lambda (f s)
                    (declare (ignore f))
                    (setf *value*
                          (eikonal.clim:accept 'string :stream s :prompt "Name: "
                                               :default "x"))))
    (error (condition)
      (setf *error* condition))))

(eikonal.clim:define-application-frame av-pane-probe () ()
  (:command-table (av-pane-probe-table))
  (:pane (eikonal.clim:make-pane 'eikonal.clim.internals::accept-values-pane
                                 :display-function 'av-pane-display
                                 :width 300 :height 200)))

(defvar *frame* nil)
(defvar *process* nil)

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
                (setf *frame* (eikonal.clim:make-application-frame 'av-pane-probe))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "av-pane probe"))
       (check "离屏 AV pane frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.clim:frame-process *frame*))))
                   (progn (sleep 0.5) t)))
       (check "displayer 返回默认值（没有模态循环）" (equal "x" *value*)
              (format nil "value=~s error=~s" *value*
                      (and *error* (princ-to-string *error*))))
       (let ((pane (eikonal.clim.internals::find-pane-of-type
                    (eikonal.clim:frame-top-level-sheet *frame*)
                    'eikonal.clim.internals::accept-values-pane)))
         (check "frame 里确实有 accept-values-pane" (not (null pane)))
         (when pane
           (check "AV pane 里创建了一个查询"
                  (= 1 (length (eikonal.clim.internals::queries pane)))
                  (format nil "queries=~s" (eikonal.clim.internals::queries pane)))))
       ;; The frame loop is free: a command queued after the form is displayed
       ;; still executes.
       (setf *marker* nil)
       (eikonal.clim:execute-frame-command *frame* '(com-av-pane-marker))
       (check "表单显示时 frame 命令循环仍在跑"
              (wait-until (lambda () *marker*) :seconds 3)))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ AV pane：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ AV-PANE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ AV-PANE-FAILED~%") (uiop:quit 1)))
