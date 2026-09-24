(cl:in-package #:eikonal.esclados.frame)

(defclass frame-mixin (cmd:command-processor)
  ((%windows :accessor windows)))

(defmethod present-buffer ((esclados frame-mixin))
  (first (buffers esclados)))

(defmethod present-window ((esclados frame-mixin))
  (first (windows esclados)))

(defmethod cmd:command-table ((frame frame-mixin))
  (find-applicable-command-table frame))

;; Defaults for non-ESCLADOS-frames.
(defmethod cmd:recordingp ((frame eikonal.clim:application-frame))
  nil)

(defmethod cmd:executingp ((frame eikonal.clim:application-frame))
  nil)

(defmethod cmd:recorded-keys ((frame eikonal.clim:application-frame))
  nil)

(defmethod cmd:remaining-keys ((frame eikonal.clim:application-frame))
  nil)

(defmethod minibuffer ((eikonal.clim:application-frame frame-mixin))
  (eikonal.clim:frame-standard-input eikonal.clim:application-frame))

(defmethod eikonal.clim:redisplay-frame-panes :around
    ((frame frame-mixin) &key force-p)
  (declare (ignore force-p))
  (when (null (cmd:remaining-keys frame))
    (setf (cmd:executingp frame) nil)
    (call-next-method)))

(defmethod eikonal.clim:execute-frame-command :after ((frame frame-mixin) command)
  ;; FIXME: I'm not sure that we want to do this for commands sent
  ;; from other threads; we almost certainly don't want to do it twice
  ;; in such cases...
  ;;
  ;; PRESENT-WINDOW is NIL while the frame has no current window - after the last
  ;; buffer has been closed, or early in the layout.  There is then no pane to
  ;; remember the command on, and (SETF PREVIOUS-COMMAND) has no method for NIL:
  ;; this used to signal NO-APPLICABLE-METHOD on the frame's own thread, which
  ;; cannot enter the debugger, and the window stayed frozen for good.
  (let ((pane (present-window frame)))
    (when pane
      (setf (pane:previous-command pane) command))))

(defmethod eikonal.clim:execute-frame-command :around ((frame frame-mixin) command)
  (declare (ignore command))
  (call-next-method)
  (when (eq frame eikonal.clim:*application-frame*)
    (eikonal.clim:redisplay-frame-panes frame)))

(defgeneric find-applicable-command-table (frame)
  (:documentation "Return the command table object that commands
on `frame' should be found in."))

(defmethod find-applicable-command-table ((frame frame-mixin))
  (pane:command-table (car (windows frame))))

;;; For convenience.

(define-symbol-macro applicable-command-table
    (find-applicable-command-table eikonal.clim:*application-frame*))
