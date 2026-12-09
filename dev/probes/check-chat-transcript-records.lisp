;;; check-chat-transcript-records.lisp --- CG1.4: transcript uses the record path.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chat-transcript-records.lisp
;;;
;;; Appends one message, refreshes the transcript (which installs the document
;;; session), then compares the record-path screenshot with the scene path.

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

(defvar *frame* nil) (defvar *process* nil) (defvar *error* nil)
(defvar *records* 0) (defvar *opted* nil)
(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))
(defun shot (path)
  (eikonal.editor.platform::frame-screenshot *frame* :path path :format :png))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-transcript-records :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*records* 0 cl-user::*opted* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (session (eikonal.editor.chat::frame-chat-session frame))
             (pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame)))
        (eikonal.chat:chat-append-message session :assistant "transcript record probe")
        (eikonal.editor.chat:refresh-chat-transcript frame :follow t)
        (setf cl-user::*opted*
              (eikonal.editor.surface::document-surface-record-path-active-p pane))
        ;; scene screenshot
        (setf (eikonal.editor.surface:document-surface-record-path-p pane) nil)
        (eikonal.editor.surface:document-surface-refresh pane)
        (cl-user::shot "/home/crf/.quicklisp/local-projects/.scratch/transcript-scene.png")
        ;; record screenshot
        (setf (eikonal.editor.surface:document-surface-record-path-p pane) t)
        (eikonal.editor.surface:document-surface-refresh pane)
        (cl-user::shot "/home/crf/.quicklisp/local-projects/.scratch/transcript-record.png")
        (let ((n 0))
          (eikonal.clim:map-over-output-records
           (lambda (record) (declare (ignore record)) (incf n))
           (eikonal.clim:stream-output-history pane))
          (setf cl-user::*records* n)))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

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
              :name "transcript records probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-transcript-records))
       (wait-until (lambda () (or (plusp *records*) *error*)) :seconds 5)
       (if *error*
           (check "transcript record path 没有报错" nil (princ-to-string *error*))
           (progn
             (check "小 transcript 自动选择 record path" *opted*)
             (check "transcript history 非空" (plusp *records*)
                    (format nil "records=~s" *records*))
             (let ((diff (pixel-diff
                          "/home/crf/.quicklisp/local-projects/.scratch/transcript-scene.png"
                          "/home/crf/.quicklisp/local-projects/.scratch/transcript-record.png")))
               (check "record/scene 截图近似一致（AE ≤ 3000）"
                      (<= diff 3000) (format nil "diff=~s" diff))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ TRANSCRIPT-RECORDS：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ TRANSCRIPT-RECORDS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ TRANSCRIPT-RECORDS-FAILED~%") (uiop:quit 1)))
