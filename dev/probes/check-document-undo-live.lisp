;;; check-document-undo-live.lisp --- EM2 P2: one edit, one undo, one redo.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-document-undo-live.lisp
;;;
;;; P2 的完成定义说「改动是一个 undo 步、旧文本可恢复」。这个探针在离屏 frame 里
;;; 打开 `.eikon`，用 editor-act 同一条 `editor-edit-in-frame` 做 lazy→sleepy，
;;; 再走用户命令 undo/redo，断言：正文变、revision 增、一次 undo 回到 lazy、
;;; redo 再变回 sleepy。
(cl:in-package #:cl-user)

(defparameter *state*
  (merge-pathnames "eikonal-document-undo-live/" (uiop:temporary-directory)))
(defparameter *page* (merge-pathnames "undo-live.eikon" *state*))
(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *page*)
(with-open-file (out *page* :direction :output :if-exists :supersede
                          :external-format :utf-8)
  (format out "(preamble :version 1 :requires () :title \"Undo live\")~%")
  (format out "(document \"The quick brown fox jumps over the lazy dog.\")~%"))

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-open :command-table global-table)
    ((path 'string))
  (open-path path))
(cl:in-package #:cl-user)

(defun page-state ()
  (eikonal.editor.platform::editor-call-on-frame
   *frame*
   (lambda ()
     (let* ((pane (eikonal.editor.base:frame-main-surface-pane *frame*))
            (session (and pane
                          (eikonal.editor.surface:document-surface-session pane)))
            (document (and session (eikonal.editor.base::session-document session))))
       (list :revision (and document
                            (eikonal.document:document-revision document))
             :text (and document
                        (eikonal.document:document-plain-text document)))))))

(defun call-command (name)
  (eikonal.editor.platform:platform-call-command name '() :frame *frame*))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "document undo live"))
       (check "离屏 editor frame 起来"
              (loop repeat 9000
                    until (and *frame* (eikonal.editor.api:editor-window *frame*))
                    do (sleep 0.01)
                    finally (return (and *frame*
                                         (eikonal.editor.api:editor-window *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* (list 'eikonal.editor.base::com-probe-open (namestring *page*)))
       (loop repeat 600
             until (let ((description
                           (ignore-errors
                             (eikonal.editor.chat:editor-page-description *frame*))))
                     (and description
                          (string= (namestring (getf description :path))
                                   (namestring *page*))))
             do (sleep 0.02))
       (sleep 0.3)
       (let* ((before (page-state))
              (revision (getf before :revision))
              (result (eikonal.editor.platform:editor-edit-in-frame
                       nil revision
                       (list (list :op :replace_text
                                   :old "lazy" :new "sleepy" :occurrence 1))
                       *frame*))
              (after-edit (page-state)))
         (format t "~&@@@ edit: ~s -> ~s~%" (getf before :revision)
                 (getf after-edit :revision))
         (check "编辑真的改了正文"
                (and (search "sleepy" (getf after-edit :text))
                     (not (search "lazy" (getf after-edit :text)))))
         (check "编辑 bump revision"
                (> (or (getf after-edit :revision) 0)
                   (or (getf before :revision) 0))
                (format nil "~a -> ~a" (getf before :revision)
                        (getf after-edit :revision)))
         (check "edit 结果带 undo 条目"
                (getf result :ops)
                (format nil "~s" (getf result :ops)))
         (call-command "undo")
         (let ((after-undo (page-state)))
           (format t "~&@@@ undo: ~s~%" (getf after-undo :revision))
           (check "一次 undo 回到 lazy"
                  (and (search "lazy" (getf after-undo :text))
                       (not (search "sleepy" (getf after-undo :text)))))
           (check "undo 也 bump revision"
                  (> (or (getf after-undo :revision) 0)
                     (or (getf after-edit :revision) 0))))
         (call-command "redo")
         (let ((after-redo (page-state)))
           (format t "~&@@@ redo: ~s~%" (getf after-redo :revision))
           (check "redo 回到 sleepy"
                  (and (search "sleepy" (getf after-redo :text))
                       (not (search "lazy" (getf after-redo :text))))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(ignore-errors (uiop:delete-directory-tree *state* :validate t))

(format t "~&@@@ DOCUMENT-UNDO-LIVE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
