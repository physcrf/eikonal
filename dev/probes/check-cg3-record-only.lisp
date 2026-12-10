;;; check-cg3-record-only.lisp --- CG3.2: record-only document surface.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-cg3-record-only.lisp
;;;
;;; Opens the math-heavy MND page, measures full refresh / 40px scroll, counts
;;; records/presentations, and screenshots top/end.  Manual probe, not a gate.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.markdown" :silent t))

(defvar *checks* 0) (defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defvar *frame* nil) (defvar *process* nil) (defvar *out* nil) (defvar *error* nil)
(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defparameter *doc* "/home/crf/Nutstore/Notes/sf/mnd.eikon")

(cl:in-package #:eikonal.editor.base)
(defun probe-ms (start)
  (/ (* 1000.0 (- (get-internal-real-time) start))
     internal-time-units-per-second))
(defun probe-percentile (values p)
  (let ((sorted (sort (copy-list values) #'<)))
    (nth (min (1- (length sorted)) (round (* p (1- (length sorted))))) sorted)))
(defun probe-count-records (pane)
  (let ((n 0) (p 0))
    (labels ((walk (record)
               (incf n)
               (when (typep record 'eikonal.clim:presentation) (incf p))
               (eikonal.clim:map-over-output-records #'walk record)))
      (walk (eikonal.clim:stream-output-history pane)))
    (list n p)))

(define-internal-command (com-probe-cg3-record-only :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*out* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path cl-user::*doc*)
        (sleep 1.0)
        (let* ((frame eikonal.clim:*application-frame*)
               (pane (eikonal.editor.base:frame-main-surface-pane frame))
               (layout (eikonal.editor.surface:document-surface-layout pane))
               (refresh '()) (scroll '()))
          (eikonal.editor.surface:document-surface-refresh pane)
          (eikonal.editor.platform::frame-screenshot
           frame :path "/home/crf/.quicklisp/local-projects/.scratch/cg3-record-a.png")
          (dotimes (i 6)
            (let ((start (get-internal-real-time)))
              (let ((eikonal.editor.surface::*document-surface-refresh-instrumentation* t))
                (eikonal.editor.surface:document-surface-refresh pane))
              (push (probe-ms start) refresh))
            (let ((start (get-internal-real-time)))
              (let ((eikonal.editor.surface::*document-surface-refresh-instrumentation* t))
                (eikonal.editor.surface:document-surface-scroll pane 40))
              (push (probe-ms start) scroll)))
          (eikonal.editor.surface:document-surface-scroll-to pane 0)
          (eikonal.editor.surface:document-surface-refresh pane)
          (eikonal.editor.platform::frame-screenshot
           frame :path "/home/crf/.quicklisp/local-projects/.scratch/cg3-record-top.png")
          (eikonal.editor.surface:document-surface-scroll-to pane 999999)
          (eikonal.editor.surface:document-surface-refresh pane)
          (eikonal.editor.platform::frame-screenshot
           frame :path "/home/crf/.quicklisp/local-projects/.scratch/cg3-record-end.png")
          (setf cl-user::*out*
                (list :layout-p (and layout t)
                      :records (probe-count-records pane)
                      :refresh-p50 (probe-percentile refresh 0.5)
                      :refresh-p95 (probe-percentile refresh 0.95)
                      :scroll-p50 (probe-percentile scroll 0.5)
                      :scroll-p95 (probe-percentile scroll 0.95)
                      :segments (length (eikonal.editor.base:pane-presentation-segments pane))))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda () (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*)) :name "cg3 record only"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-cg3-record-only))
       (wait-until (lambda () (or *out* *error*)) :seconds 120)
       (check "mnd record-only 无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (when *out*
         (format t "~&@@@ ~s~%" *out*)
         (check "history has records" (plusp (first (getf *out* :records))))
         (check "history has presentations" (plusp (second (getf *out* :records))))
         (check "presentation segment cache non-empty" (plusp (getf *out* :segments)))
         (check "refresh p95 < 500ms" (< (getf *out* :refresh-p95) 500)
                (format nil "p95=~,1f" (getf *out* :refresh-p95)))
         (check "scroll p95 < 500ms" (< (getf *out* :scroll-p95) 500)
                (format nil "p95=~,1f" (getf *out* :scroll-p95)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ CG3-RECORD-ONLY：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ CG3-RECORD-ONLY-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CG3-RECORD-ONLY-FAILED~%") (uiop:quit 1)))
