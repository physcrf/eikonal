;;; check-resize-caret.lisp --- FM1.5：resize 后 caret/IME 锚点按新布局重算。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-resize-caret.lisp
;;;
;;; 输入一长行让它在窄窗里换行；把 frame 从 1120x910 缩到 640x480，caret rect 与
;;; editor state 的 IME 锚点必须重算，不能留旧坐标。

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

(defvar *frame* nil)
(defvar *process* nil)
(defvar *before* nil)
(defvar *after* nil)
(defvar *font* nil)
(defvar *theme* nil)
(defvar *dpi* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun push-key (key-name &key character)
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                  :x 0 :y 0 :modifier-state 0
                  :key-name key-name :key-character character)))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-resize-setup :command-table global-table) ()
  (setf cl-user::*error* nil)
  (handler-case
      (let ((frame eikonal.clim:*application-frame*))
        (set-editor-visible frame t :refresh-panes nil)
        (eikonal.clim:layout-frame frame 1120 910)
        (relayout-frame frame)
        (eikonal.editor.surface:focus-frame-on frame :editor)
        t)
    (error (condition) (setf cl-user::*error* condition))))

(defun probe-snapshot (frame)
  (let* ((pane (focus-target-caret-pane
                (eikonal.editor.surface:focus-target frame)))
         (rect (and pane (eikonal.editor.surface::document-surface-caret-rect pane)))
         (ime (getf (eikonal.editor.platform:platform-ui-state
                     frame :records nil :trace 0)
                    :ime)))
    (list :caret (and rect
                      (multiple-value-list
                       (eikonal.clim:bounding-rectangle* rect)))
          :ime (getf ime :rect))))

(define-internal-command (com-probe-resize-capture-before :command-table global-table) ()
  (setf cl-user::*error* nil)
  (handler-case
      (setf cl-user::*before*
            (probe-snapshot eikonal.clim:*application-frame*))
    (error (condition) (setf cl-user::*error* condition))))

(define-internal-command (com-probe-resize-capture-after :command-table global-table) ()
  (setf cl-user::*error* nil)
  (handler-case
      (let ((frame eikonal.clim:*application-frame*))
        (eikonal.clim:layout-frame frame 640 480)
        (relayout-frame frame)
        (eikonal.clim:redisplay-frame-panes frame :force-p t)
        (setf cl-user::*after* (probe-snapshot frame)))
    (error (condition) (setf cl-user::*error* condition))))

(define-internal-command (com-probe-font-change :command-table global-table) ()
  (setf cl-user::*error* nil)
  (handler-case
      (let ((frame eikonal.clim:*application-frame*))
        (eikonal.editor.base::set-window-font-profile
         :prose (frame-main-surface-pane frame))
        (eikonal.clim:redisplay-frame-panes frame :force-p t)
        (setf cl-user::*font* (probe-snapshot frame)))
    (error (condition) (setf cl-user::*error* condition))))
(define-internal-command (com-probe-theme-change :command-table global-table) ()
  (setf cl-user::*error* nil)
  (handler-case
      (let ((frame eikonal.clim:*application-frame*))
        (let* ((size (eikonal.appearance:app-value-resolved
                      :body-font-size nil :phase :layout))
               (new-size (if (= size 30) 18 30))
               (padding (eikonal.appearance:app-value-resolved
                         :body-padding nil :phase :layout))
               (new-padding (if (= padding 48) 16 48)))
          (eikonal.appearance:set-theme-appearance
           (list :body-font-size new-size :body-padding new-padding)))
        (eikonal.clim:redisplay-frame-panes frame :force-p t)
        (setf cl-user::*theme* (probe-snapshot frame)))
    (error (condition) (setf cl-user::*error* condition))))
(define-internal-command (com-probe-dpi-change :command-table global-table) ()
  (setf cl-user::*error* nil)
  (handler-case
      (let ((frame eikonal.clim:*application-frame*))
        (eikonal.editor.base::set-window-font-profile
         nil (eikonal.editor.base:frame-main-surface-pane frame))
        (eikonal.editor.base::refresh-ui-scale 1.5)
        (eikonal.clim:redisplay-frame-panes frame :force-p t)
        (setf cl-user::*dpi* (probe-snapshot frame)))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "resize-caret probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-resize-setup))
       (dotimes (index 120)
         (declare (ignore index))
         (push-key :x :character #\x)
         (sleep 0.005))
       (sleep 0.3)
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-resize-capture-before))
       (wait-until (lambda () (or *before* *error*)))
       (setf *after* nil)
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-resize-capture-after))
       (wait-until (lambda () (or *after* *error*)))
       (setf *font* nil)
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-font-change))
       (wait-until (lambda () (or *font* *error*)))
       (setf *theme* nil)
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-theme-change))
       (wait-until (lambda () (or *theme* *error*)))
       (setf *dpi* nil)
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-dpi-change))
       (wait-until (lambda () (or *dpi* *error*)))
       (if *error*
           (check "resize 探针没报错" nil (princ-to-string *error*))
           (progn
             (check "初始 caret rect 有效" (getf *before* :caret)
                    (format nil "~s" *before*))
             (check "缩小后 caret rect 有效" (getf *after* :caret)
                    (format nil "~s" *after*))
             (check "换字体后 caret rect 有效" (getf *font* :caret))
             (check "主题 body-font-size 后 caret rect 有效" (getf *theme* :caret))
             (check "DPI 1.5 后 caret rect 有效" (getf *dpi* :caret))
             (check "DPI 1.5 后 IME 锚点重算"
                    (and (getf *dpi* :ime)
                         (not (equal (getf *theme* :ime)
                                     (getf *dpi* :ime))))
                    (format nil "theme=~s dpi=~s"
                            (getf *theme* :ime) (getf *dpi* :ime)))
             (check "主题 body-font-size 后 IME 锚点重算"
                    (and (getf *theme* :ime)
                         (not (equal (getf *font* :ime)
                                     (getf *theme* :ime))))
                    (format nil "font=~s theme=~s"
                            (getf *font* :ime) (getf *theme* :ime)))
             (check "换字体后 IME 锚点重算"
                    (and (getf *font* :ime)
                         (not (equal (getf *after* :ime)
                                     (getf *font* :ime))))
                    (format nil "after=~s font=~s"
                            (getf *after* :ime) (getf *font* :ime)))
             (check "缩小后 IME 锚点重算"
                    (and (getf *after* :ime)
                         (not (equal (getf *before* :ime)
                                     (getf *after* :ime))))
                    (format nil "before=~s after=~s"
                            (getf *before* :ime) (getf *after* :ime)))))
       (check "resize 探针没有 *error*" (null *error*)
              (and *error* (princ-to-string *error*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ RESIZE-CARET：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ RESIZE-CARET-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ RESIZE-CARET-FAILED~%") (uiop:quit 1)))
