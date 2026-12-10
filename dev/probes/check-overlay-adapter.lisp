;;; check-overlay-adapter.lisp --- CG4.3: viewport overlay stays an adapter.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-overlay-adapter.lisp
;;;
;;; The choice card keeps the OVERLAY-PAINTER adapter instead of a separate pane:
;;; the transcript surface is :DISPLAY-TIME T, so a sibling pane would flicker
;;; when the surface repaints.  This probe locks the adapter contract: the overlay
;;; is painted on every refresh, after the retained content replay, and it adds no
;;; records to the output history.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)
(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defun record-count (pane)
  (let ((n 0))
    (labels ((walk (record) (incf n) (eikonal.clim:map-over-output-records #'walk record)))
      (walk (eikonal.clim:stream-output-history pane)))
    n))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *calls* 0)
(defvar *result* nil)

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-overlay :command-table global-table) ()
  (setf cl-user::*calls* 0 cl-user::*result* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (frame-main-surface-pane frame))
             (before (cl-user::record-count pane)))
        (setf (document-surface-overlay-painter pane)
              (lambda (stream layout draw-y scroll pane-height)
                (declare (ignore layout draw-y scroll pane-height))
                (incf cl-user::*calls*)
                (eikonal.clim:draw-rectangle* stream 4 4 24 24 :filled t
                                              :ink eikonal.clim:+black+)))
        ;; 先落一帧，把正文/光标记录都建好，再取基线。
        (document-surface-refresh pane)
        (let ((baseline (cl-user::record-count pane)))
          (unwind-protect
               (progn
                 (document-surface-refresh pane)
                 (document-surface-refresh pane)
                 (setf cl-user::*result*
                       (list :before before
                             :baseline baseline
                             :after (cl-user::record-count pane)
                             :calls cl-user::*calls*)))
            (setf (document-surface-overlay-painter pane) nil)
            (document-surface-refresh pane))))
    (error (condition) (setf cl-user::*result* (list :error (princ-to-string condition))))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "overlay adapter"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-overlay))
       (wait-until (lambda () *result*) :seconds 30)
       (if (and *result* (eq (first *result*) :error))
           (check "overlay 探针没有报错" nil (second *result*))
           (progn
             (format t "~&@@@ ~s~%" *result*)
             (check "overlay 每次都画" (>= (getf *result* :calls) 2)
                    (format nil "calls=~d" (getf *result* :calls)))
             (check "overlay 不往 history 加记录"
                    (= (getf *result* :baseline) (getf *result* :after))
                    (format nil "~d -> ~d" (getf *result* :baseline)
                            (getf *result* :after))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ OVERLAY-ADAPTER：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ OVERLAY-ADAPTER-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ OVERLAY-ADAPTER-FAILED~%") (uiop:quit 1)))
