;;; check-block-click-translator.lisp --- CG1.5: block presentation left-click.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-block-click-translator.lisp
;;;
;;; Opens a markdown file, forces the record path so the block has a CLIM
;;; presentation, queues a left-button press at its bbox, and checks that the
;;; translator runs the ordinary document click (caret moves from 0).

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
(defparameter *doc* (format nil "/tmp/eikonal-block-click-~d.md" (random 1000000)))
(with-open-file (o *doc* :direction :output :if-exists :supersede)
  (format o "hello~%~%```~%code here~%```~%~%tail~%"))
(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-block-click :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*out* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path cl-user::*doc*)
        (let* ((frame eikonal.clim:*application-frame*)
               (pane (eikonal.editor.api:editor-window frame)))
          (let ((eikonal.editor.surface::*document-surface-record-path* t))
            (eikonal.editor.surface:document-surface-refresh frame))
          (let ((before (eikonal.editor.surface:document-surface-caret pane))
                (presentation nil))
            (eikonal.clim:map-over-output-records
             (lambda (record)
               (when (typep record 'eikonal.clim:presentation)
                 (setf presentation record)))
             (eikonal.clim:stream-output-history pane))
            (when presentation
              (multiple-value-bind (x1 y1 x2 y2)
                  (eikonal.clim:bounding-rectangle* presentation)
                (eikonal.clim:queue-event
                 pane (make-instance 'eikonal.clim:pointer-button-press-event
                                     :sheet pane
                                     :x (round (+ x1 x2) 2)
                                     :y (round (+ y1 y2) 2)
                                     :button eikonal.clim:+pointer-left-button+
                                     :modifier-state 0))))
            (setf cl-user::*out*
                  (list :presentation (not (null presentation))
                        :before (and before
                                     (eikonal.document:document-position-index before)))))))
    (error (condition) (setf cl-user::*error* condition))))
(define-internal-command (com-probe-block-click-after :command-table global-table) ()
  (let* ((pane (eikonal.editor.api:editor-window eikonal.clim:*application-frame*))
         (after (eikonal.editor.surface:document-surface-caret pane)))
    (setf cl-user::*out*
          (append cl-user::*out*
                  (list :after (and after
                                    (eikonal.document:document-position-index after)))))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "block-click probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-block-click))
       (wait-until (lambda () *out*) :seconds 5)
       (sleep 0.6)
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-block-click-after))
       (wait-until (lambda () (getf *out* :after)) :seconds 5)
       (if *error*
           (check "块点击探测无错误" nil (princ-to-string *error*))
           (progn
             (check "找到块 presentation" (getf *out* :presentation)
                    (format nil "~s" *out*))
             (check "点击前 caret 在 0" (eql 0 (getf *out* :before)))
             (check "点击后 caret 移动（translator 生效）"
                    (and (getf *out* :after)
                         (/= (getf *out* :after) (getf *out* :before)))
                    (format nil "~s" *out*)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (delete-file *doc*)))

(format t "~&@@@ BLOCK-CLICK：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ BLOCK-CLICK-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ BLOCK-CLICK-FAILED~%") (uiop:quit 1)))
