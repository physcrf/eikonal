;;; check-multi-frame-focus.lisp --- FM1.3：多 frame 只有 OS-active 收键。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-multi-frame-focus.lisp
;;;
;;; 起两个离屏 editor frame（同一个 frame manager），分别给它们发 focus-gained；
;;; 断言另一个 frame 被标 :inactive、自己 :active。只验状态路由，不验真实 WM。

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

(defvar *frame-a* nil)
(defvar *frame-b* nil)
(defvar *process-a* nil)
(defvar *process-b* nil)
(defvar *states* (make-hash-table :test #'eq))
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-frame-focus :command-table global-table) ()
  (setf cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (sheet (eikonal.clim:frame-top-level-sheet frame)))
        (eikonal.clim:handle-event
         sheet
         (make-instance 'eikonal.clim.extensions:window-manager-focus-event
                        :sheet sheet))
        (setf (gethash frame cl-user::*states*)
              (eikonal.focus:frame-focus-state frame)))
    (error (condition)
      (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(defun make-probe-frame (slot name)
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf (symbol-value slot) (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level (symbol-value slot)))
   :name name))

(unwind-protect
     (progn
       (setf *process-a* (make-probe-frame '*frame-a* "multi-frame a")
             *process-b* (make-probe-frame '*frame-b* "multi-frame b"))
       (check "两个离屏 editor frame 都起来"
              (and (wait-until (lambda () (and *frame-a*
                                               (eikonal.editor.api:editor-window *frame-a*))))
                   (wait-until (lambda () (and *frame-b*
                                               (eikonal.editor.api:editor-window *frame-b*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame-a*)))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame-b*)))
                   ;; adopt-frame 可能晚于 editor-window；等 enabled。
                   (wait-until (lambda () (eq (ignore-errors (eikonal.clim:frame-state *frame-a*))
                                              :enabled)))
                   (wait-until (lambda () (eq (ignore-errors (eikonal.clim:frame-state *frame-b*))
                                              :enabled)))))
       (check "两个 frame 都进了 eikonal frame registry"
              (wait-until
               (lambda ()
                 (and (member *frame-a* eikonal.editor.base::*eikonal-frames*)
                      (member *frame-b* eikonal.editor.base::*eikonal-frames*))))
              (format nil "registry=~d"
                      (length eikonal.editor.base::*eikonal-frames*)))
       ;; A 获得 OS 焦点。
       (eikonal.clim:execute-frame-command
        *frame-a* '(eikonal.editor.base::com-probe-frame-focus))
       (wait-until (lambda () (gethash *frame-a* *states*)))
       (check "A 获得焦点后 A 是 :active"
              (eq :active (gethash *frame-a* *states*)))
       (check "A 获得焦点后 B 被标 :inactive"
              (eq :inactive (eikonal.focus:frame-focus-state *frame-b*)))
       ;; B 获得 OS 焦点。
       (eikonal.clim:execute-frame-command
        *frame-b* '(eikonal.editor.base::com-probe-frame-focus))
       (wait-until (lambda () (gethash *frame-b* *states*)))
       (check "B 获得焦点后 B 是 :active"
              (eq :active (gethash *frame-b* *states*)))
       (check "B 获得焦点后 A 被标 :inactive"
              (eq :inactive (eikonal.focus:frame-focus-state *frame-a*)))
       (check "没有探针错误" (null *error*) (and *error* (princ-to-string *error*)))
       ;; frame-exit 后从 registry 摘掉。
       (eikonal.clim:frame-exit *frame-b*)
       (sleep 0.2)
       (check "frame-exit 后从 registry 摘掉"
              (not (member *frame-b* eikonal.editor.base::*eikonal-frames*))))
  (ignore-errors (eikonal.clim:frame-exit *frame-a*))
  (ignore-errors (eikonal.clim:frame-exit *frame-b*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process-a*))
  (ignore-errors (eikonal.clim.sys:destroy-process *process-b*)))

(format t "~&@@@ MULTI-FRAME-FOCUS：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ MULTI-FRAME-FOCUS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ MULTI-FRAME-FOCUS-FAILED~%") (uiop:quit 1)))
