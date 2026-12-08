;;; check-task-bar-buttons.lisp --- CG1.6: task-bar actions are icon-button panes.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-task-bar-buttons.lisp
;;;
;;; Calls the composer's sync with fake action regions and clears them again.
;;; CHAT-COMPOSER-PANE is now an OVERLAY-PANE, so extra children are allowed.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0) (defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defvar *frame* nil) (defvar *process* nil) (defvar *result* nil) (defvar *error* nil)
(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-task-buttons :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*result* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (composer (eikonal.editor.chat::frame-chat-composer frame))
             (regions (list (list 10 10 34 34 :pause)
                            (list 40 10 64 34 :edit)
                            (list 70 10 94 34 :clear))))
        (eikonal.editor.chat::chat-composer-sync-task-buttons composer regions)
        (let* ((buttons (eikonal.editor.chat::chat-composer-task-buttons composer))
               (first (first buttons)))
          (setf cl-user::*result*
                (list :count (length buttons)
                      :actions (mapcar #'eikonal.editor.chat::chat-task-action-button-action buttons)
                      :parent (and first (eq (eikonal.clim:sheet-parent first) composer))
                      :overlay (typep composer 'eikonal.clim:overlay-pane))))
        (eikonal.editor.chat::chat-composer-sync-task-buttons composer nil)
        (setf cl-user::*result*
              (append cl-user::*result*
                      (list :after-clear
                            (length (eikonal.editor.chat::chat-composer-task-buttons composer))
                            :done t))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "task-bar-buttons probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-task-buttons))
       (wait-until (lambda () (or (getf *result* :done) *error*)) :seconds 5)
       (if *error*
           (check "任务条按钮探测无错误" nil (format nil "~a / ~s" *error* (type-of *error*)))
           (progn
             (check "composer 是 overlay-pane" (getf *result* :overlay))
             (check "创建 3 个动作按钮" (= 3 (getf *result* :count))
                    (format nil "~s" *result*))
             (check "动作是 pause/edit/clear"
                    (equal '(:pause :edit :clear) (getf *result* :actions)))
             (check "按钮是 composer 子窗格" (getf *result* :parent))
             (check "清空后按钮归零" (zerop (or (getf *result* :after-clear) -1))
                    (format nil "~s" *result*)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ TASK-BAR-BUTTONS：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ TASK-BAR-BUTTONS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ TASK-BAR-BUTTONS-FAILED~%") (uiop:quit 1)))
