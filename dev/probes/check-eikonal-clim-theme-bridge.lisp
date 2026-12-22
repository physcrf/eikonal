;;; check-eikonal-clim-theme-bridge.lisp --- CL3.3: eikonal theme -> CLIM theme.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-eikonal-clim-theme-bridge.lisp
;;;
;;; Enabling an eikonal theme must install a CLIM theme on the frame/port whose
;;; semantic colors match the active faces.  Manual probe, not a gate.
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-clim-bridge-~a/" (random 1000000)))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defun color-equal-p (first second)
  (and first second
       (equal (multiple-value-list (eikonal.clim:color-rgb first))
              (multiple-value-list (eikonal.clim:color-rgb second)))))

(defvar *frame* nil)
(defvar *process* nil)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "eikonal clim theme bridge probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until
                    (lambda ()
                      (and *frame*
                           (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (let ((pane (eikonal.editor.api:editor-window *frame*)))
         (check "默认已装 eikonal 派生的 CLIM 主题"
                (eikonal.clim:theme-p (eikonal.clim:current-theme pane)))
         (dolist (name '(:eikonal-dark :eikonal-contrast :eikonal-light))
           (eikonal.editor.platform:editor-call-on-frame
            *frame*
            (lambda () (eikonal.theme:load-theme name))
            :seconds 60)
           (sleep 0.3)
           (let ((theme (eikonal.clim:current-theme pane)))
             (check (format nil "~a：surface 跟随 eikonal 默认底色" name)
                    (color-equal-p (eikonal.clim:theme-value theme :surface)
                                   (eikonal.theme:face-background-ink
                                    :default nil)))
             (check (format nil "~a：text 跟随 eikonal 默认前景" name)
                    (color-equal-p (eikonal.clim:theme-value theme :text)
                                   (eikonal.theme:face-ink
                                    :default :foreground nil)))
             (check (format nil "~a：text-style 令牌是当前 UI 样式" name)
                    (equal (eikonal.clim:theme-value theme :text-style)
                           eikonal.editor.base::*ui-text-style*)))))
       (let ((pane (eikonal.editor.api:editor-window *frame*)))
         (check "port 上也装了同一套 CLIM 主题"
                (eq (eikonal.clim:current-theme pane)
                    (eikonal.clim.internals::port-theme
                     (eikonal.clim:port pane))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ eikonal->CLIM 主题桥：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ EIKONAL-CLIM-THEME-BRIDGE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ EIKONAL-CLIM-THEME-BRIDGE-FAILED~%") (uiop:quit 1)))
