;;; check-event-queue.lisp --- CG1.5: one event queue per frame hierarchy.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-event-queue.lisp
;;;
;;; STANDARD-SHEET-INPUT-MIXIN now delegates SHEET-EVENT-QUEUE to the top-level
;;; sheet, so panes in one frame share a queue (CLIM's input-context assumption).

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

(defvar *frame* nil) (defvar *process* nil) (defvar *queues* nil)
(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-event-queue :command-table global-table) ()
  (let* ((frame eikonal.clim:*application-frame*)
         (top (eikonal.clim:frame-top-level-sheet frame))
         (editor (eikonal.editor.api:editor-window frame))
         (minibuffer (eikonal.clim:frame-standard-input frame)))
    (setf cl-user::*queues*
          (list :top (eikonal.clim:sheet-event-queue top)
                :editor (eikonal.clim:sheet-event-queue editor)
                :minibuffer (eikonal.clim:sheet-event-queue minibuffer)))))
(cl:in-package #:cl-user)

(defun probe-wait (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "event-queue probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-event-queue))
       (wait-until (lambda () *queues*) :seconds 5)
       (let ((top (getf *queues* :top))
             (editor (getf *queues* :editor))
             (mini (getf *queues* :minibuffer)))
         (check "top/editor/minibuffer 共享同一个 queue"
                (and top (eq top editor) (eq top mini))
                (format nil "~s" *queues*))
         (check "editor 与 minibuffer 的 queue 相同" (eq editor mini))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ EVENT-QUEUE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ EVENT-QUEUE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ EVENT-QUEUE-FAILED~%") (uiop:quit 1)))
