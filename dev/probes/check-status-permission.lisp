;;; check-status-permission.lisp --- CG2.4: the status-bar permission shield is a presentation.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-status-permission.lisp
;;;
;;; Draws one permission piece into the AI status bar's output history and checks
;;; that the shield is recorded as an AI-STATUS-PERMISSION presentation with a
;;; real bounding box, and that its click command exists.
;;;
;;; Manual probe, not a gate.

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

(defvar *frame* nil) (defvar *process* nil) (defvar *out* nil) (defvar *error* nil)
(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(defun probe-permission-presentations (pane)
  "Presentations of type AI-STATUS-PERMISSION in PANE's output history."
  (let ((found '()))
    (eikonal.clim:map-over-output-records
     (lambda (record)
       (when (typep record 'eikonal.clim:presentation)
         (when (eikonal.clim:presentation-subtypep
                (eikonal.clim:presentation-type record)
                'ai-status-permission)
           (multiple-value-bind (x1 y1 x2 y2)
               (eikonal.clim:bounding-rectangle* record)
             (push (list (eikonal.clim:presentation-object record)
                         (- x2 x1) (- y2 y1) x1 y1)
                   found)))))
     (eikonal.clim:stream-output-history pane))
    (nreverse found)))

(define-internal-command (com-probe-status-permission :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (bar (frame-ai-status-bar frame))
             (piece (make-ai-status-piece
                     "工作区内修改" eikonal.clim:+gray40+
                     :icon :workspace-write
                     :icon-presentation 'ai-status-permission)))
        (eikonal.clim:window-clear bar)
        (eikonal.clim:with-output-recording-options (bar :record t :draw nil)
          (ai-status-draw-pieces bar (list piece) 12 12))
        (setf cl-user::*out*
              (list :presentations (probe-permission-presentations bar)
                    :command (fboundp 'com-ai-status-permission-info))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda () (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*)) :name "status permission"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-status-permission))
       (wait-until (lambda () (or *out* *error*)) :seconds 20)
       (check "权限图标探测无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (check "权限盾牌记录成 AI-STATUS-PERMISSION presentation"
              (and *out* (plusp (length (getf *out* :presentations))))
              (format nil "~s" (getf *out* :presentations)))
       (check "presentation 有非零包围盒"
              (and *out*
                   (let ((first (first (getf *out* :presentations))))
                     (and first (plusp (second first)) (plusp (third first)))))
              (format nil "~s" (getf *out* :presentations)))
       (check "点击命令存在" (and *out* (getf *out* :command))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 状态栏权限 presentation：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ STATUS-PERMISSION-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ STATUS-PERMISSION-FAILED~%") (uiop:quit 1)))
