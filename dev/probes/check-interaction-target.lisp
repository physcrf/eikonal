;;; check-interaction-target.lisp --- CG6.4: eikonal projection-hit-test -> target.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-interaction-target.lisp
;;;
;;; The document surface's projection hit-test returns an opaque
;;; interaction-target whose value is the focus cursor.  A plain left-press
;;; routes through DISPATCH-INTERACTION-TARGET (the click handler runs); a
;;; target carrying a presentation yields :PRESENTATION and never runs the
;;; pane gesture handler, so a link inside text keeps translator priority.
;;;
;;; Manual probe, not a gate.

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

(defparameter *doc* "/tmp/cg6-interaction-target.md")
(with-open-file (out *doc* :direction :output :if-exists :supersede)
  (format out "hello world~%second line~%third line~%"))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *out* nil)
(defvar *error* nil)

(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-probe-interaction-target :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (eikonal.editor.base::open-path cl-user::*doc*)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (eikonal.editor.api:editor-window frame)))
        (eikonal.editor.surface:document-surface-goto-position
         pane (eikonal.document:make-document-position 0 5))
        (eikonal.editor.surface:document-surface-refresh pane)
        ;; A point inside the first text line.
        (let* ((rect (eikonal.editor.surface:document-surface-caret-rect pane))
               (x (round (+ (first (multiple-value-list
                                    (eikonal.clim:bounding-rectangle* rect)))
                            60)))
               (y (round (+ (second (multiple-value-list
                                     (eikonal.clim:bounding-rectangle* rect)))
                            10)))
               (target (eikonal.clim:projection-hit-test pane x y))
               (target2 (eikonal.clim:interaction-target-at pane x y))
               (cursor (and target
                            (eikonal.clim:interaction-target-value target)))
               (presentation-target
                 (and target
                      (eikonal.clim:make-interaction-target
                       :type :link
                       :value (eikonal.clim:interaction-target-value target)
                       :region (eikonal.clim:interaction-target-region target)
                       :presentation :a-presentation)))
               (before (progn
                         (eikonal.editor.surface:document-surface-goto-position
                          pane (eikonal.document:make-document-position 0 0))
                         (eikonal.editor.surface:document-surface-refresh pane)
                         (eikonal.editor.surface:document-surface-caret pane))))
          (setf cl-user::*out*
                (list :target-p (and target (eikonal.clim:interaction-target-p target))
                      :target2-p (and target2 (eikonal.clim:interaction-target-p target2))
                      :type (and target (eikonal.clim:interaction-target-type target))
                      :cursor-p (and cursor
                                     (typep cursor 'eikonal.focus:text-cursor))
                      :region-p (and target
                                     (not (null (eikonal.clim:interaction-target-region target))))
                      :plain-result
                      (and target
                           (eikonal.clim:dispatch-interaction-target
                            pane target (list :left-press :x x :y y :shift nil)))
                      :after-plain (eikonal.editor.surface:document-surface-caret pane)
                      :before-presentation
                      (eikonal.editor.surface:document-surface-caret pane)
                      :presentation-result
                      (and presentation-target
                           (eikonal.clim:dispatch-interaction-target
                            pane presentation-target
                            (list :left-press :x x :y y :shift nil)))
                      :after-presentation (eikonal.editor.surface:document-surface-caret pane)
                      :presentation-still-target
                      (and presentation-target
                           (eikonal.clim:interaction-target-presentation
                            presentation-target))))))
    (error (condition) (setf cl-user::*error* condition))))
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
              :name "interaction target probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-interaction-target))
       (wait-until (lambda () (or *out* *error*)))
       (if *error*
           (check "命中断言没有报错" nil (princ-to-string *error*))
           (let ((out *out*))
             (check "PROJECTION-HIT-TEST 返回 interaction-target"
                    (getf out :target-p))
             (check "INTERACTION-TARGET-AT 返回同一个 target 类型"
                    (getf out :target2-p))
             (check "target 的 value 是 focus cursor"
                    (getf out :cursor-p))
             (check "target 带 pane 局部 region"
                    (getf out :region-p))
             (check "普通左键由 target 处理（:handled）"
                    (eq (getf out :plain-result) :handled)
                    (format nil "~s" (getf out :plain-result)))
             (check "带 presentation 的 target 返回 :PRESENTATION"
                    (eq (getf out :presentation-result) :presentation))
             (check "presentation target 不移动 caret"
                    (equalp (getf out :after-presentation)
                            (getf out :before-presentation)))
             (check "presentation 字段保留给 translator"
                    (getf out :presentation-still-target)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ interaction target：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
