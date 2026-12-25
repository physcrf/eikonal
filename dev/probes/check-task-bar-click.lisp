;;; check-task-bar-click.lisp --- clicking the todo task bar must not open the input.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-task-bar-click.lisp
;;;
;;; 用户 2026-12-25：思考中，出现待办任务条时点它，输入框会自动浮出来，这是 bug。
;;; 任务条是只读显示，点击不展开输入框；无任务条时的输入卡片留白点击仍走 :type。
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-task-bar-click-~a/" (random 1000000)))
(setf (uiop:getenv "DEEPSEEK_API_KEY") "task-bar-click-probe")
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
(defvar *out* nil)
(defvar *error* nil)
(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-probe-task-bar-click :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (composer (eikonal.editor.chat::frame-chat-composer frame))
             (session (eikonal.editor.chat::frame-chat-session frame))
             (todo-status
               (list :todos (list (list :content "第一条待办" :status :in-progress)
                                  (list :content "第二条待办" :status :pending))
                     :goal nil :plan nil)))
        (labels ((set-status (status)
                   (setf (eikonal.editor.chat::frame-chat-status-cache frame)
                         (list :time (get-internal-real-time)
                               :session session
                               :status status)))
                 (click ()
                   (eikonal.clim:handle-event
                    composer
                    (make-instance 'eikonal.clim:pointer-button-press-event
                                   :sheet composer :x 20 :y 10
                                   :button eikonal.clim:+pointer-left-button+
                                   :modifier-state 0))))
          (set-status todo-status)
          (eikonal.editor.chat::chat-composer-set-expanded frame nil)
          (sleep 0.1)
          (let ((visible (eikonal.editor.chat::chat-task-bar-visible-p frame :peek t))
                (expanded-before
                  (eikonal.editor.chat::frame-chat-composer-expanded-p frame)))
            (click)
            (sleep 0.1)
            (let ((expanded-after
                    (eikonal.editor.chat::frame-chat-composer-expanded-p frame)))
              (set-status nil)
              (click)
              (sleep 0.1)
              (setf cl-user::*out*
                    (list :visible visible
                          :expanded-before expanded-before
                          :expanded-after expanded-after
                          :expanded-no-task
                          (eikonal.editor.chat::frame-chat-composer-expanded-p frame)))))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "eikonal task bar click probe"))
       (unless (and (wait-until (lambda ()
                                  (and *frame* (eikonal.editor.api:editor-window *frame*))))
                    (wait-until (lambda () (eikonal.clim:frame-process *frame*))))
         (error "editor frame did not start"))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-task-bar-click))
       (wait-until (lambda () (or *out* *error*)) :seconds 30)
       (when *error* (error *error*))
       (check "点击待办任务条不会展开输入框"
              (and (getf *out* :visible)
                   (null (getf *out* :expanded-before))
                   (null (getf *out* :expanded-after)))
              (format nil "visible=~s before=~s after=~s"
                      (getf *out* :visible)
                      (getf *out* :expanded-before)
                      (getf *out* :expanded-after)))
       (check "没有任务条时点输入卡片仍走 :type 展开"
              (eq t (getf *out* :expanded-no-task))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 任务条点击探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
