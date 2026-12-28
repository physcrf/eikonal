;;; check-tabs-help-full.lisp --- TB1 标签条在帮助整窗（快路径）上隐藏、退出后恢复。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-tabs-help-full.lisp
;;;
;;; 手动探针，不进 make test。帮助从「只有聊天列」打开时走 fast full-window 布局；
;;; 该布局期间标签条不占高度，q 的定时恢复把 help-full 清掉、标签条回来。帮助页本身
;;; 在正常入口是普通只读页面，本探针的检查数包含它进入标签表。
(cl:in-package #:cl-user)
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "DEEPSEEK_API_KEY") "help-full-probe")
(let ((n (random 1000000)))
  (setf (uiop:getenv "EIKONAL_STATE_DIR") (format nil "/tmp/eikonal-help-full-state-~a/" n)))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))
(defvar *frame* nil)
(defvar *checks* 0) (defvar *failures* 0) (defvar *probe-output* *standard-output*)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) (finish-output))
(defun wait-until (p) (loop repeat 2000 until (funcall p) do (sleep 0.01)) (funcall p))
(defparameter *dir* (merge-pathnames (format nil "eikonal-help-full-files-~d/" (random 1000000)) (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*) (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)
(defun write-text (name text)
  (with-open-file (o (merge-pathnames name *dir*) :direction :output :if-exists :supersede :external-format :utf-8)
    (write-string text o)))
(defun tabs () (eikonal.editor.base::frame-tabs *frame*))
(defun bar-height ()
  (ignore-errors (round (eikonal.clim:bounding-rectangle-height
                         (eikonal.editor.base::frame-tab-bar *frame*)))))
(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda () (setf *frame* (eikonal.editor.api:make-editor-frame))
            (eikonal.clim:run-frame-top-level *frame*))
   :name "help full probe"))
(unwind-protect
     (progn
       (write-text "one.txt" "one")
       (write-text "two.txt" "two")
       (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
       (wait-until (lambda () (eikonal.clim:frame-process *frame*)))
       (sleep 0.3)
       ;; phase 1: open tabs, hide editor, open help (fast full-window path)
       (let ((result
               (eikonal.editor.platform:editor-call-on-frame
                *frame*
                (lambda ()
                  (let ((*standard-output* *probe-output*))
                    (let ((eikonal.clim:*application-frame* *frame*))
                      (eikonal.editor.base:set-editor-visible *frame* t)
                      (eikonal.editor.base::open-path (namestring (merge-pathnames "one.txt" *dir*)))
                      (eikonal.editor.base::open-path (namestring (merge-pathnames "two.txt" *dir*)))
                      (sleep 0.1)
                      (let* ((before (length (tabs)))
                             (buffer (eikonal.base:session-document
                                      (eikonal.editor.surface:document-surface-session
                                       (eikonal.editor.api:frame-main-surface-pane *frame*)))))
                        (eikonal.editor.base:set-editor-visible *frame* nil)
                        (sleep 0.1)
                        (eikonal.editor.base::help-show-mode buffer)
                        (sleep 0.2)
                        (list :before before
                              :tabs (length (tabs))
                              :help-full (eikonal.editor.base::frame-help-full-window-p *frame*)
                              :bar (eikonal.editor.base::tab-bar-visible-p *frame*)
                              :height (bar-height))))))
                :seconds 90)))
         (check "帮助整窗进入 help-full 状态" (getf result :help-full))
         (check "帮助整窗时标签条隐藏且高度 0"
                (and (not (getf result :bar)) (zerop (getf result :height)))
                (format nil "help-full=~s bar=~s h=~s"
                        (getf result :help-full) (getf result :bar) (getf result :height)))
         (check "帮助整窗仍可把帮助页登记为页面" (> (getf result :tabs) (getf result :before)))
         (setf cl-user::*help-before* (getf result :before)))
       ;; phase 2: q schedules layout restoration on a timer
       (eikonal.editor.platform:editor-call-on-frame
        *frame* (lambda () (let ((eikonal.clim:*application-frame* *frame*)
                                  (*standard-output* *probe-output*))
                              (eikonal.editor.base::com-help-quit)))
        :seconds 30)
       (sleep 1.0)
       ;; phase 3: layout should be restored; editor can be shown again
       (eikonal.editor.platform:editor-call-on-frame
        *frame*
        (lambda ()
          (let ((eikonal.clim:*application-frame* *frame*)
                (*standard-output* *probe-output*))
            (eikonal.editor.base:set-editor-visible *frame* t)
            (sleep 0.1)
            (check "退出帮助整窗后 help-full 清除"
                   (not (eikonal.editor.base::frame-help-full-window-p *frame*)))
            (check "退出帮助整窗后恢复标签条"
                   (and (eikonal.editor.base::tab-bar-visible-p *frame*)
                        (> (bar-height) 0)))
            (check "退出帮助整窗后回到原标签表"
                   (= (length (tabs)) cl-user::*help-before*))))
        :seconds 30))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (uiop:delete-directory-tree *dir* :validate t)))
(format t "~&@@@ 帮助整窗探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
