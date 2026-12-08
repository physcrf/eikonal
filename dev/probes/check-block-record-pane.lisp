;;; check-block-record-pane.lisp --- CG1.3: block record on a real editor pane.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-block-record-pane.lisp
;;;
;;; The document editor pane is an output-recording stream: a typeset block
;;; record can be added to its output history, traversed, replayed to the pane
;;; sheet (the painter is called) and removed again.  This is the integration
;;; step before the display function builds block records itself.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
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

(defvar *frame* nil)
(defvar *process* nil)
(defvar *result* nil)
(defvar *error* nil)

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-block-record-pane :command-table global-table) ()
  (setf cl-user::*result* nil
        cl-user::*error* nil)
  (handler-case
      (let* ((pane (eikonal.editor.api:editor-window eikonal.clim:*application-frame*))
             (recording-p (eikonal.clim:output-recording-stream-p pane))
             (history (and recording-p (eikonal.clim:stream-output-history pane)))
             (before (and history (eikonal.clim:output-record-count history)))
             (calls nil)
             (record (eikonal.typesetting.clim:make-typeset-block-record
                      (eikonal.typesetting:make-box :width 20 :height 8 :depth 2)
                      :x 0 :y 0
                      :painter (lambda (stream layout x y)
                                 (push (list stream layout x y) calls))))
             (after-add nil) (parent-p nil) (seen nil) (after-delete nil))
        (eikonal.clim:add-output-record record history)
        (setf after-add (eikonal.clim:output-record-count history)
              parent-p (eq (eikonal.clim:output-record-parent record) history))
        (eikonal.clim:map-over-output-records
         (lambda (child) (when (eq child record) (setf seen t)))
         history)
        (eikonal.clim:replay-output-record record pane)
        (eikonal.clim:delete-output-record record history)
        (setf after-delete (eikonal.clim:output-record-count history))
        (setf cl-user::*result*
              (list recording-p (not (null history)) before after-add parent-p seen
                    (length calls) after-delete)))
    (error (condition)
      (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "eikonal block record pane probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-block-record-pane))
       (wait-until (lambda () (or *result* *error*)))
       (if *error*
           (check "块记录 pane 探针没有报错" nil (princ-to-string *error*))
           (destructuring-bind (recording-p history-p before after-add parent-p seen
                                replay-calls after-delete)
               *result*
             (declare (ignore before))
             (check "document surface 是 output-recording stream" recording-p)
             (check "document surface 有 output history" history-p)
             (check "加入块记录后 history 计数 +1" (= after-add 1)
                    (format nil "after-add=~s" after-add))
             (check "块记录 parent 指向 history" parent-p)
             (check "map-over-output-records 找到块记录" seen)
             (check "replay 到真实 pane 调用 painter" (= replay-calls 1))
             (check "删除块记录后 history 计数回到 0" (= after-delete 0)
                    (format nil "after-delete=~s" after-delete)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ block record pane：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ BLOCK-RECORD-PANE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ BLOCK-RECORD-PANE-FAILED~%") (uiop:quit 1)))
