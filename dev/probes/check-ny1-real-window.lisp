;;; check-ny1-real-window.lisp --- NY1.1/1.2 真实窗口探针（X11，非 offscreen）。
;;;
;;;   SDL_VIDEODRIVER=x11 DISPLAY=:0 sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-ny1-real-window.lisp
;;;
;;; 打开真实 editor frame，执行 open-anything，确认多 source 选择卡真的挂上、
;;; Esc 能关闭、焦点能恢复。不做会改文件的动作。
(cl:in-package #:cl-user)

(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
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

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defvar *frame* nil)
(defvar *process* nil)

(defun call-on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame *frame* thunk :seconds 60))

(defun find-chooser-state ()
  (call-on-frame
   (lambda ()
     (let (found)
       (labels ((walk (sheet)
                  (when (typep sheet 'eikonal.editor.base::chooser-pane)
                    (setf found
                          (eikonal.editor.base::chooser-pane-state sheet)))
                  (dolist (child (ignore-errors
                                  (eikonal.clim:sheet-children sheet)))
                    (walk child))))
         (walk (eikonal.clim:frame-top-level-sheet *frame*)))
       found))))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "NY1 real window probe"))
       (check "真实窗口 frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (when *frame*
         (let ((before (call-on-frame
                        (lambda ()
                          (eikonal.clim:port-keyboard-input-focus
                           (eikonal.clim:port *frame*))))))
           (call-on-frame
            (lambda ()
              (eikonal.clim:execute-frame-command
               *frame* '(eikonal.editor.base::open-anything))))
           (let ((state (find-chooser-state)))
             (check "open-anything 在真实窗口打开选择卡" (not (null state)))
             (check "选择卡有五个 source"
                    (and state
                         (= 5 (length
                               (eikonal.editor.base:prompt-session-sources
                                (eikonal.editor.base::chooser-pane-state-session
                                 state))))))
             (let ((event (make-instance 'eikonal.clim:key-press-event
                                         :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                                         :x 0 :y 0 :modifier-state 0
                                         :key-name :escape
                                         :key-character #\Escape)))
               (call-on-frame
                (lambda ()
                  (eikonal.editor.base::chooser-pane-key-press state event)))))
           (check "Esc 关闭后 overlay 清空"
                  (null (eikonal.editor.base::overlay-z-order *frame*)))
           (check "关闭后焦点恢复"
                  (eq before
                      (call-on-frame
                       (lambda ()
                         (eikonal.clim:port-keyboard-input-focus
                          (eikonal.clim:port *frame*)))))))))
  (when *frame* (ignore-errors (eikonal.clim:frame-exit *frame*)))
  (when *process* (ignore-errors (eikonal.clim.sys::destroy-process *process*))))

(format t "~&@@@ 检查：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
