;;; check-small-doc-record-path.lisp --- CG1.3: small docs default to records.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-small-doc-record-path.lisp

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0) (defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defparameter *small-doc* (format nil "/tmp/eikonal-small-~d.md" (random 1000000)))
(defparameter *large-doc* (format nil "/tmp/eikonal-large-~d.md" (random 1000000)))
(with-open-file (o *small-doc* :direction :output :if-exists :supersede)
  (format o "# Small~%~%hello record path~%~%```lisp~%(+ 1 2)~%```~%"))
(with-open-file (o *large-doc* :direction :output :if-exists :supersede)
  (format o "# Large~%~%")
  (dotimes (i 120)
    (format o "paragraph ~d with enough text to exceed the small-document threshold.~%~%" i)))

(defvar *frame* nil) (defvar *process* nil) (defvar *out* nil) (defvar *error* nil)
(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)
(defun count-output-records (pane)
  (let ((n 0))
    (eikonal.clim:map-over-output-records
     (lambda (record) (declare (ignore record)) (incf n))
     (eikonal.clim:stream-output-history pane))
    n))

(define-internal-command (com-probe-small-record :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*out* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (eikonal.editor.api:editor-window frame)))
        (eikonal.editor.base::open-path cl-user::*small-doc*)
        (sleep 0.2)
        (eikonal.editor.surface:document-surface-refresh frame)
        (let ((small (count-output-records pane))
              (small-active (eikonal.editor.surface::document-surface-record-path-active-p pane)))
          (eikonal.editor.base::open-path cl-user::*large-doc*)
          (sleep 0.2)
          (eikonal.editor.surface:document-surface-refresh frame)
          (let ((large (count-output-records pane))
                (large-active (eikonal.editor.surface::document-surface-record-path-active-p pane)))
            (setf cl-user::*out* (list :small small :small-active small-active
                                       :large large :large-active large-active)))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "small-record probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-small-record))
       (wait-until (lambda () (or *out* *error*)) :seconds 8)
       (if *error*
           (check "小/大文档 record path 探测无错误" nil (princ-to-string *error*))
           (progn
             (check "小文档默认走 record 路径且有 history"
                    (and (getf *out* :small-active) (plusp (getf *out* :small)))
                    (format nil "~s" *out*))
             (check "大文档默认走 scene 路径"
                    (not (getf *out* :large-active))
                    (format nil "~s" *out*))
             ;; scene 也记 presentation（2026-12-09），所以 history 不再为空；
             ;; 记录数不再能区分两条路径（可见盒数量不同），只要求非空。
             (check "大文档的 scene history 有 presentation 记录"
                    (plusp (getf *out* :large))
                    (format nil "~s" *out*)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (delete-file *small-doc*))
  (ignore-errors (delete-file *large-doc*)))

(format t "~&@@@ SMALL-RECORD：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ SMALL-RECORD-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ SMALL-RECORD-FAILED~%") (uiop:quit 1)))
