;;; B6：回合开始前 buffer 里的未保存改动，回滚后不能丢（离屏 frame）。
;;;
;;; The disk snapshot and the buffer snapshot are separate: a revert restores the
;;; file to its pre-turn disk text and the open buffer to its pre-turn text.  An
;;; unsaved edit from before the turn therefore survives in the buffer (still
;;; unsaved) while the file returns to what was on disk.
(cl:in-package #:cl-user)
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_AGENT_SOURCE_WRITE") "1"
      (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames "eikonal-checkpoint-buffer-unsaved/"
                                   (uiop:temporary-directory))))
(let ((state (uiop:ensure-directory-pathname (uiop:getenv "EIKONAL_STATE_DIR"))))
  (when (uiop:directory-exists-p state)
    (uiop:delete-directory-tree state :validate t)))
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
   :name "checkpoint unsaved-buffer probe"))

(let* ((dir (merge-pathnames "eikonal-checkpoint-buffer-unsaved-files/"
                             (uiop:temporary-directory)))
       (path (merge-pathnames "a.lisp" dir))
       (marker "; pre-existing unsaved edit"))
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
           (let ((eikonal.clim:*application-frame* *frame*))
             (eikonal.editor.api:session-edit
              session :insert-text
              :nodes (list (eikonal.document:make-text-run (concatenate 'string marker (string #\Newline))))))
           (let* ((document (eikonal.editor.api:session-document session))
                  (before-buffer (eikonal.document:document-plain-text document))
                  (revision (eikonal.document:document-revision document)))
             (check "未保存改动只在 buffer 里"
                    (and (search marker before-buffer)
                         (null (search marker (read-text path)))))
             (eikonal.editor.platform:begin-source-checkpoint-turn)
             (let ((eikonal.clim:*application-frame* *frame*))
               (eikonal.editor.platform:lisp-source-replace-form
                (namestring path)
                "(defun a () :agent-new)"
                :index-number 0
                :revision revision
                :frame *frame*
                :save t))
             (eikonal.editor.platform:end-source-checkpoint-turn)
             (check "agent 的保存落到盘上"
                    (and (search ":agent-new" (read-text path))
                         (search marker (read-text path))))
             (let ((result (eikonal.editor.platform:%revert-last-turn :frame *frame*)))
               (check "回滚了源码" (= 1 (getf result :restored)))
               (check "回滚后盘回到开回合前的磁盘内容"
                      (and (search ":old" (read-text path))
                           (null (search marker (read-text path)))
                           (null (search ":agent-new" (read-text path)))
                           t))
               (check "回滚后 buffer 回到开回合前的未保存文本"
                      (equal before-buffer
                             (eikonal.document:document-plain-text
                              (eikonal.editor.api:session-document session))))
               (let ((buffer (eikonal.editor.base::find-buffer-for-object
                              (eikonal.base:make-object path :kind :file)
                              *frame*)))
                 (check "buffer 仍是未保存状态"
                        (and buffer
                             (not (eikonal.base:buffer-file-saved-p buffer))
                             (eikonal.base:buffer-modified-p buffer))))))))
    (when (and *frame* (eikonal.clim:frame-state *frame*))
      (ignore-errors (eikonal.clim:frame-exit *frame*))
      (ignore-errors (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
    (ignore-errors (uiop:delete-directory-tree dir :validate t))))

(format t "~&@@@ B6-CHECKPOINT-BUFFER-UNSAVED checks=~d failures=~d~%"
        *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
