;;; check-deferred-history-sync.lisp --- RD6.2: retained history move is deferred.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-deferred-history-sync.lisp
;;;
;;; A scroll fast path records a pending scroll target without moving the
;;; retained output history.  A pointer hit-test (or replay) syncs it once.
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-deferred-history-~a/" (random 1000000)))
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

(defparameter *doc*
  (format nil "/tmp/eikonal-deferred-history-~a.txt" (random 1000000)))
(with-open-file (out *doc* :direction :output :if-exists :supersede)
  (dotimes (i 400)
    (format out "line ~3,'0d with enough text to scroll the editor surface.~%"
            i)))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *out* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-deferred-history :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path cl-user::*doc*)
        (sleep 0.6)
        (let* ((frame eikonal.clim:*application-frame*)
               (pane (eikonal.editor.api:editor-window frame)))
          (eikonal.editor.surface:document-surface-scroll-to pane 260)
          (sleep 0.1)
          (let ((pending-before
                  (eikonal.editor.surface::document-surface-content-pending-scroll
                   pane))
                (record-before
                  (eikonal.editor.surface::document-surface-content-record-scroll
                   pane))
                (current-before
                  (eikonal.editor.surface::document-surface-scroll-value pane)))
            ;; The hit-test entry point is the single sync point used by pointer
            ;; motion; after it the history's committed scroll must catch up.
            (eikonal.editor.surface::document-surface-cursor-at-pixel pane 40 40)
            (let ((pending-after
                    (eikonal.editor.surface::document-surface-content-pending-scroll
                     pane))
                  (record-after
                    (eikonal.editor.surface::document-surface-content-record-scroll
                     pane))
                  (current-after
                    (eikonal.editor.surface::document-surface-scroll-value pane)))
              (setf cl-user::*out*
                    (list :pending-before pending-before
                          :record-before record-before
                          :current-before current-before
                          :pending-after pending-after
                          :record-after record-after
                          :current-after current-after))))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "deferred history sync probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda ()
                                 (and *frame*
                                      (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-deferred-history))
       (wait-until (lambda () (or *out* *error*)) :seconds 30)
       (if *error*
           (check "deferred history probe 无错误" nil (princ-to-string *error*))
           (progn
             (check "滚动快路留下一笔 pending history 目标"
                    (and (getf *out* :pending-before)
                         (= (getf *out* :pending-before)
                            (getf *out* :current-before))
                         (/= (getf *out* :record-before)
                             (getf *out* :current-before)))
                    (format nil "~s" *out*))
             (check "命中前同步：pending 清零、history 记录滚动量追平"
                    (and (null (getf *out* :pending-after))
                         (= (getf *out* :record-after)
                            (getf *out* :current-after)))
                    (format nil "~s" *out*)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (delete-file *doc*)))

(format t "~&@@@ deferred history synced：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
