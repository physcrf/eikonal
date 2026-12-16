;;; G4 活 frame 红队（离屏，但走真实 frame/渲染路径）：
;;;   坏页面、5MB 文本、正常页面各开一次，之后 frame 仍能编辑。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-red-team-live.lisp
;;;   make red-team-live
(cl:in-package #:cl-user)
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&~:[FAIL~;PASS~] ~a~@[  ~a~]~%" ok name detail))

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defparameter *dir* (merge-pathnames "eikonal-red-live/" (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defparameter *bad-page* (merge-pathnames "bad.eikon" *dir*))
(defparameter *huge-text* (merge-pathnames "huge.txt" *dir*))
(defparameter *good-text* (merge-pathnames "good.txt" *dir*))

(with-open-file (out *bad-page* :direction :output :if-exists :supersede
                              :external-format :utf-8)
  (write-string "(preamble :version 1 :requires () :title \"bad\")\n(eikonal.base:document \"unclosed\n" out))
(with-open-file (out *huge-text* :direction :output :if-exists :supersede
                              :external-format :utf-8)
  (dotimes (i 100000) (write-line "0123456789012345678901234567890123456789" out)))
(with-open-file (out *good-text* :direction :output :if-exists :supersede
                              :external-format :utf-8)
  (write-string "hello" out))

(defparameter *frame* nil)
(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal red-team live"))

(defun frame-alive-p ()
  (and *frame*
       (eq :enabled (ignore-errors (eikonal.clim:frame-state *frame*)))
       (ignore-errors (eikonal.clim:frame-panes *frame*))))

(defun surface-session ()
  (let* ((surface (eikonal.editor.api:frame-main-surface-pane *frame*))
         (session (and surface (eikonal.editor.api:document-surface-session surface))))
    session))

(unwind-protect
     (progn
       (check "离屏 frame 起来了" (wait-until #'frame-alive-p))
       ;; 1) 坏页面：打开会报错/占位，但 frame 必须活着。
       (let ((eikonal.clim:*application-frame* *frame*))
         (ignore-errors (eikonal.editor.api:open-path (namestring *bad-page*))))
       (sleep 0.3)
       (check "坏页面之后 frame 仍活着" (wait-until #'frame-alive-p))
       ;; 2) 5MB 文本：打开不能拖死 frame。
       (let ((start (get-internal-real-time)))
         (let ((eikonal.clim:*application-frame* *frame*))
           (ignore-errors (eikonal.editor.api:open-path (namestring *huge-text*))))
         (format t "~&5MB open took ~dms~%"
                 (round (* 1000 (/ (- (get-internal-real-time) start)
                                   internal-time-units-per-second)))))
       (sleep 0.3)
       (check "5MB 文本之后 frame 仍活着" (wait-until #'frame-alive-p))
       ;; 3) 正常编辑仍可用。
       (let ((eikonal.clim:*application-frame* *frame*))
         (eikonal.editor.api:open-path (namestring *good-text*)))
       (sleep 0.3)
       (let ((session (surface-session)))
         (when session
           (let ((eikonal.clim:*application-frame* *frame*))
             (eikonal.editor.api:session-edit
              session :insert-text
              :nodes (list (eikonal.document:make-text-run "!")))))
         (check "正常页面仍可编辑"
                (and session
                     (equal "hello!"
                            (eikonal.base:buffer-text
                             (eikonal.editor.api:session-document session)))))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:disown-frame
                    (eikonal.clim:frame-manager *frame*) *frame*)))
  (ignore-errors (uiop:delete-directory-tree *dir* :validate t)))

(format t "~&@@@ G4-LIVE checks=~d failures=~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
