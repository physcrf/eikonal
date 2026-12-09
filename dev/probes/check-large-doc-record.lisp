;;; check-large-doc-record.lisp --- CG2.3: record vs scene on a large document.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-large-doc-record.lisp
;;;
;;; Builds a synthetic ~1MB markdown document, then measures the full refresh and
;;; a 40px scroll step in both the record path and the scene path.  The numbers
;;; decide whether the small-document record cutoff can be removed (CG2.3).
;;;
;;; Manual probe, not a gate; the assertions are sanity ceilings only.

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

(defparameter *doc*
  (format nil "/tmp/eikonal-large-record-~d.md" (random 1000000)))
(with-open-file (out *doc* :direction :output :if-exists :supersede)
  (dotimes (i 2000)
    (format out "## Section ~d~%~%" i)
    (format out "Paragraph ~d 混合中英文 with enough text to wrap across the editor width and exercise the line breaking engine. 数字 ~d 与标点，测试 CJK 与拉丁字符混排的断行路径。~%~%"
            i i)
    (format out "- item one ~d~%- item two with a longer body that also wraps somewhere in the middle of the line~%- item three~%~%"
            i)
    (format out "```lisp~%(defun probe-~d (x) (+ x ~d))~%```~%~%" i i)))

(cl:in-package #:eikonal.editor.base)
(defun probe-ms (start)
  (/ (* 1000.0 (- (get-internal-real-time) start))
     internal-time-units-per-second))
(defun probe-percentile (values p)
  (let ((sorted (sort (copy-list values) #'<)))
    (nth (min (1- (length sorted)) (round (* p (1- (length sorted))))) sorted)))

(define-internal-command (com-probe-large-record :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path cl-user::*doc*)
        (sleep 1.0)
        (let* ((frame eikonal.clim:*application-frame*)
               (pane (eikonal.editor.api:editor-window frame))
               (results '())
               (size (with-open-file (in cl-user::*doc*)
                       (file-length in))))
          (flet ((measure (mode)
                   (setf (eikonal.editor.surface:document-surface-record-path-p pane)
                         (eq mode :record))
                   (eikonal.editor.surface:document-surface-refresh pane)
                   (sleep 0.2)
                   (let ((refresh '()) (scroll '()))
                     (dotimes (i 8)
                       (let ((start (get-internal-real-time)))
                         (let ((eikonal.editor.surface::*document-surface-refresh-instrumentation* t))
                           (eikonal.editor.surface:document-surface-refresh pane))
                         (push (probe-ms start) refresh))
                       (let ((start (get-internal-real-time)))
                         (let ((eikonal.editor.surface::*document-surface-refresh-instrumentation* t))
                           (eikonal.editor.surface:document-surface-scroll pane 40)
                           (eikonal.editor.surface:document-surface-refresh pane))
                         (push (probe-ms start) scroll)))
                     (list :mode mode
                           :refresh-p50 (probe-percentile refresh 0.5)
                           :refresh-p95 (probe-percentile refresh 0.95)
                           :scroll-p50 (probe-percentile scroll 0.5)
                           :scroll-p95 (probe-percentile scroll 0.95)))))
            (push (measure :record) results)
            (push (measure :scene) results)
            (setf cl-user::*out*
                  (list :size size
                        :record-path-active
                        (eikonal.editor.surface::document-surface-record-path-active-p pane)
                        :runs (nreverse results))))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda () (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*)) :name "large record"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-large-record))
       (wait-until (lambda () (or *out* *error*)) :seconds 120)
       (check "大文档测量无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (when *out*
         (format t "~&@@@ 文档大小 ~d bytes: ~s~%" (getf *out* :size) (getf *out* :runs))
         (dolist (run (getf *out* :runs))
           (check (format nil "~a 路径刷新 p95 有数" (getf run :mode))
                  (and (numberp (getf run :refresh-p95))
                       (< (getf run :refresh-p95) 500))
                  (format nil "refresh p50=~,1f p95=~,1f scroll p50=~,1f p95=~,1f"
                          (getf run :refresh-p50) (getf run :refresh-p95)
                          (getf run :scroll-p50) (getf run :scroll-p95))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 大文档 record/scene：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ LARGE-DOC-RECORD-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ LARGE-DOC-RECORD-FAILED~%") (uiop:quit 1)))
