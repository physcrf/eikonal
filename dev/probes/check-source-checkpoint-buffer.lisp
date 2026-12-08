;;; B6：回滚后打开的缓冲区也刷新（离屏 frame）。
(cl:in-package #:cl-user)
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames "eikonal-checkpoint-buffer/"
                                   (uiop:temporary-directory))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&~:[FAIL~;PASS~] ~a~@[  ~a~]~%" ok name detail))
(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 200)) until (funcall predicate) do (sleep 0.005))
  (funcall predicate))
(defun write-text (path text)
  (eikonal.file-io:call-with-atomic-output-file
   path (lambda (out) (write-string text out))))
(defun read-text (path)
  (with-open-file (in path :external-format :utf-8)
    (with-output-to-string (out)
      (let ((chunk (make-string 4096)))
        (loop for count = (read-sequence chunk in)
              while (plusp count)
              do (write-string chunk out :end count))))))

(defparameter *frame* nil)
(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "checkpoint buffer probe"))

(let* ((dir (merge-pathnames "eikonal-checkpoint-buffer-files/"
                             (uiop:temporary-directory)))
       (path (merge-pathnames "a.lisp" dir)))
  (ensure-directories-exist path)
  (write-text path (format nil "(defun a () :old)~%"))
  (unwind-protect
       (progn
         (check "离屏 frame 起来了"
                (and (wait-until (lambda () (and *frame*
                                                  (eikonal.editor.api:editor-window *frame*))))
                     (wait-until (lambda () (ignore-errors
                                              (eikonal.clim:frame-panes *frame*))))))
         (sleep 0.5)
         (let ((eikonal.clim:*application-frame* *frame*))
           (eikonal.editor.api:open-path (namestring path)))
         (sleep 0.3)
         (let* ((surface (eikonal.editor.api:frame-main-surface-pane *frame*))
                (session (and surface (eikonal.editor.api:document-surface-session surface))))
           (check "文件已打开" (not (null session)))
           (eikonal.editor.platform:begin-source-checkpoint-turn)
           (eikonal.editor.platform:record-source-checkpoint path)
           (let ((eikonal.clim:*application-frame* *frame*))
             (eikonal.editor.api:session-edit
              session :insert-text
              :nodes (list (eikonal.document:make-text-run "X"))))
           (eikonal.editor.platform:end-source-checkpoint-turn)
           (check "缓冲区已改"
                  (not (equal (read-text path)
                              (eikonal.document:document-plain-text
                               (eikonal.editor.api:session-document session)))))
           (let* ((result (eikonal.editor.platform:%revert-last-turn :frame *frame*))
                  (count (getf result :restored))
                  (refreshed (getf result :refreshed)))
             (check "回滚了一个文件" (= 1 count))
             (check "刷新了一个缓冲区" (= 1 refreshed)))
           (check "盘上恢复旧内容" (search ":old" (read-text path)))
           (check "打开的缓冲区也恢复"
                  (and (search ":old"
                               (eikonal.document:document-plain-text
                                (eikonal.editor.api:session-document session)))
                       (equal (read-text path)
                              (eikonal.document:document-plain-text
                               (eikonal.editor.api:session-document session)))))))
    (when (and *frame* (eikonal.clim:frame-state *frame*))
      (ignore-errors (eikonal.clim:frame-exit *frame*))
      (ignore-errors (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
    (ignore-errors (uiop:delete-directory-tree dir :validate t))))

(format t "~&@@@ B6-CHECKPOINT-BUFFER checks=~d failures=~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
