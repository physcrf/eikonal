;;; 离屏冒烟（GT1，2026-11-30）：开一个 offscreen frame，打开/编辑/撤销/存盘。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/smoke.lisp
;;;   make smoke
;;;
;;; 这是 `make test` 之外唯一需要窗口栈的检查；不进日常回路，但容器冷启动
;;; （dev/bootstrap-container.sh）和恢复演练（dev/restore-drill.sh）用得到。
;;; 判据：frame 起得来；纯文本缓冲区能开、能插入、能撤销、能写回盘上。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
;; 冒烟不写用户缓存；沙箱里 ~/.cache 只读。
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "~&@@@ 失败 ~a~@[  ~a~]~%" name detail))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defparameter *dir* (merge-pathnames "eikonal-smoke/" (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)
(defparameter *path* (merge-pathnames "smoke.txt" *dir*))
(with-open-file (out *path* :direction :output :if-exists :supersede
                          :external-format :utf-8)
  (write-string "hello" out))

(defparameter *frame* nil)

(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal smoke"))

(defun document-text (document)
  (cond ((typep document 'eikonal.base:buffer)
         (eikonal.base:buffer-text document))
        (t (eikonal.document:document-plain-text document))))

(unwind-protect
     (progn
       (check "离屏 frame 起来了"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes *frame*))))))
       (sleep 0.3)
       (let ((eikonal.clim:*application-frame* *frame*))
         (eikonal.editor.api:open-path (namestring *path*)))
       (sleep 0.3)
       (let* ((surface (eikonal.editor.api:frame-main-surface-pane *frame*))
              (session (and surface
                            (eikonal.editor.api:document-surface-session surface)))
              (document (and session (eikonal.editor.api:session-document session))))
         (check "打开了纯文本缓冲区"
                (and document (equal "hello" (document-text document))))
         (when session
           (let ((eikonal.clim:*application-frame* *frame*))
             (eikonal.editor.api:session-edit
              session :insert-text
              :nodes (list (eikonal.document:make-text-run "!"))))
           (check "插入走 session-edit"
                  (equal "hello!" (document-text document)))
           (eikonal.editor.api:session-undo session)
           (check "撤销复原正文" (equal "hello" (document-text document)))
           (eikonal.editor.api:session-redo session)
           (eikonal.editor.api:session-edit
            session :insert-text
            :nodes (list (eikonal.document:make-text-run "?")))
           (eikonal.base:document-save document)
           (check "存回盘上"
                  (with-open-file (in *path* :external-format :utf-8)
                    (equal "hello!?" (read-line in)))))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors
      (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:disown-frame
                    (eikonal.clim:frame-manager *frame*) *frame*)))
  (ignore-errors (uiop:delete-directory-tree *dir* :validate t)))

(format t "~&@@@ 冒烟检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ SMOKE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ SMOKE-FAILED~%") (uiop:quit 1)))
