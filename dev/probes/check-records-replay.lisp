;;; check-records-replay.lisp --- CG1.3: opt-in whole-tree record replay.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-records-replay.lisp
;;;
;;; With *DOCUMENT-SURFACE-RECORD-PATH* true, DOCUMENT-SURFACE-REFRESH records
;;; the display into the stream history (record t/draw nil) and replays it; the
;;; screenshot must match the direct scene path and the history must be non-empty.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.markdown" :silent t))

(defvar *checks* 0) (defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defvar *frame* nil) (defvar *process* nil) (defvar *error* nil) (defvar *count* 0) (defvar *presentations* 0) (defvar *updating* 0)
(defparameter *document-path*
  (format nil "/tmp/eikonal-records-replay-~d.md" (random 1000000)))
(with-open-file (out *document-path* :direction :output :if-exists :supersede)
  (format out "# Records replay probe~%~%```lisp~%(+ 1 2)~%```~%~%tail~%"))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-records-replay :command-table global-table) ()
  (setf cl-user::*error* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path cl-user::*document-path*)
        (let ((pane (eikonal.editor.api:editor-window eikonal.clim:*application-frame*)))
          (let ((eikonal.editor.surface::*document-surface-record-path* nil))
            (eikonal.editor.surface:document-surface-refresh
             eikonal.clim:*application-frame*))
          (eikonal.editor.platform::frame-screenshot
           eikonal.clim:*application-frame*
           :path "/home/crf/.quicklisp/local-projects/.scratch/records-scene.png")
          (let ((eikonal.editor.surface::*document-surface-record-path* t))
            (eikonal.editor.surface:document-surface-refresh
             eikonal.clim:*application-frame*)
            (eikonal.editor.platform::frame-screenshot
             eikonal.clim:*application-frame*
             :path "/home/crf/.quicklisp/local-projects/.scratch/records-replay.png")
            (let ((n 0) (p 0) (u 0))
              (eikonal.clim:map-over-output-records
               (lambda (record)
                 (incf n)
                 (when (typep record 'eikonal.clim:presentation) (incf p))
                 (when (typep record 'eikonal.clim:standard-updating-output-record)
                   (incf u)))
               (eikonal.clim:stream-output-history pane))
              (setf cl-user::*count* n cl-user::*presentations* p
                    cl-user::*updating* u)))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))
(defun pixel-diff (a b)
  (let* ((out (uiop:run-program (list "compare" "-metric" "AE" a b "null:")
                                :output :string :error-output :output
                                :ignore-error-status t))
         (text (string-trim '(#\Space #\Tab #\Newline) out)))
    (parse-integer (subseq text 0 (or (position #\Space text) (length text))))))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "records replay probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-records-replay))
       (wait-until (lambda () (or (plusp *count*) *error*)) :seconds 5)
       (if *error*
           (check "record path 没有报错" nil (princ-to-string *error*))
           (progn
             (check "record path 的 history 非空" (plusp *count*)
                    (format nil "records=~s" *count*))
             (check "record path 含 UPDATING-OUTPUT 记录"
                    (plusp *updating*)
                    (format nil "updating=~s" *updating*))
             (check "record path 含 CLIM presentation 记录"
                    (plusp *presentations*)
                    (format nil "presentations=~s" *presentations*))
             (let ((diff (pixel-diff
                          "/home/crf/.quicklisp/local-projects/.scratch/records-scene.png"
                          "/home/crf/.quicklisp/local-projects/.scratch/records-replay.png")))
               (check "record replay 与 scene 像素近似一致（AE ≤ 3000）"
                      (<= diff 3000) (format nil "diff=~s" diff))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ RECORDS-REPLAY：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ RECORDS-REPLAY-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ RECORDS-REPLAY-FAILED~%") (uiop:quit 1)))
