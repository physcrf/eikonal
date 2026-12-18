;;; check-chat-append-cost.lisp --- CG2.2 baseline: transcript append cost.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chat-append-cost.lisp
;;;
;;; Appends one message at 50 and at 200 messages and reports the wall time of
;;; the whole refresh, the layout time inside it (document-surface instrumentation)
;;; and the number of output records left in the transcript history.
;;;
;;; Why this exists: CG2.2 (CG1.4) wants message-level reuse across frames.  Before
;;; changing the record lifecycle we need the current numbers, and this probe
;;; catches the pathological regressions (a naive per-message UPDATING-OUTPUT
;;; inside the existing clear-and-rerecord path made one append ~1.5s).
;;;
;;; Manual probe, not a gate; the time assertions are sanity ceilings only.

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

(defvar *frame* nil) (defvar *process* nil) (defvar *out* nil) (defvar *error* nil)
(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(defun probe-ms (start)
  (/ (* 1000.0 (- (get-internal-real-time) start))
     internal-time-units-per-second))

(defun probe-percentile (values p)
  (let ((sorted (sort (copy-list values) #'<)))
    (nth (min (1- (length sorted))
              (round (* p (1- (length sorted)))))
         sorted)))

(defun probe-refresh-append (frame session times)
  (declare (ignore frame session))
  (let ((times (nreverse times)))
    (list :times times
          :p50 (probe-percentile (mapcar #'first times) 0.5)
          :max (reduce #'max times :key #'first))))

(define-internal-command (com-probe-chat-append-cost :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (session (eikonal.editor.chat::frame-chat-session frame))
             (pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame))
             (results '()))
        (eikonal.editor.chat:enable-chat-transcript-surface frame)
        (dotimes (i 50)
          (eikonal.chat:chat-append-message
           session :assistant
           (format nil "message ~d with enough body text to wrap onto a second line in the chat column" i)))
        (eikonal.editor.chat:refresh-chat-transcript frame :follow t :immediate t)
        (sleep 0.2)
        (push (probe-refresh-append
               frame session
               (loop repeat 5
                     collect (let ((start (get-internal-real-time)))
                               (eikonal.chat:chat-append-message
                                session :assistant "append at 50")
                               (let ((eikonal.editor.surface::*document-surface-refresh-instrumentation* t))
                                 (eikonal.editor.chat:refresh-chat-transcript frame :follow t :immediate t)
                                 (list (probe-ms start)
                                       eikonal.editor.surface::*document-surface-last-layout-ms*
                                       eikonal.editor.surface::*document-surface-last-clear-ms*
                                       eikonal.editor.surface::*document-surface-last-record-ms*
                                       eikonal.editor.surface::*document-surface-last-replay-ms*)))))
              results)
        (dotimes (i 150)
          (eikonal.chat:chat-append-message
           session :assistant
           (format nil "bulk ~d with enough body text to wrap onto a second line in the chat column" i)))
        (eikonal.editor.chat:refresh-chat-transcript frame :follow t :immediate t)
        (sleep 0.3)
        (push (probe-refresh-append
               frame session
               (loop repeat 5
                     collect (let ((start (get-internal-real-time)))
                               (eikonal.chat:chat-append-message
                                session :assistant "append at 200")
                               (let ((eikonal.editor.surface::*document-surface-refresh-instrumentation* t))
                                 (eikonal.editor.chat:refresh-chat-transcript frame :follow t :immediate t)
                                 (list (probe-ms start)
                                       eikonal.editor.surface::*document-surface-last-layout-ms*
                                       eikonal.editor.surface::*document-surface-last-clear-ms*
                                       eikonal.editor.surface::*document-surface-last-record-ms*
                                       eikonal.editor.surface::*document-surface-last-replay-ms*)))))
              results)
        (let ((records 0))
          (eikonal.clim:map-over-output-records
           (lambda (record) (declare (ignore record)) (incf records))
           (eikonal.clim:stream-output-history pane))
          (setf cl-user::*out*
                (list :runs (nreverse results) :records records))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda () (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*)) :name "chat append cost"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-chat-append-cost))
       (wait-until (lambda () (or *out* *error*)) :seconds 120)
       (check "聊天追加测量无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (when *out*
         (let ((runs (getf *out* :runs)))
           (format t "~&@@@ 追加耗时（50 条, total/layout/clear/record/replay）: ~s~%"
                   (getf (first runs) :times))
           (format t "~&@@@ 追加耗时（200 条, total/layout/clear/record/replay）: ~s~%"
                   (getf (second runs) :times))
           (check "50 条时追加 p50 有数且低于 1s"
                  (and (first runs)
                       (numberp (getf (first runs) :p50))
                       (< (getf (first runs) :p50) 1000)))
           (check "200 条时追加 p50 有数且低于 1s"
                  (and (second runs)
                       (numberp (getf (second runs) :p50))
                       (< (getf (second runs) :p50) 1000)))
           (check "转录输出历史非空" (plusp (getf *out* :records))
                  (format nil "records=~d" (getf *out* :records))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 聊天追加耗时：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ CHAT-APPEND-COST-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CHAT-APPEND-COST-FAILED~%") (uiop:quit 1)))
