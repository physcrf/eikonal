;;;; check-ungrafted-caret-width.lisp
;;; 未 graft 的文档面板上量光标宽度，不能把「Sheet ... is not grafted」记进错误收件箱
;;; （信息栏显示「错误 1」的来源：启动时状态栏先于文档面板 graft 就问光标行）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-ungrafted-caret-width.lisp
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-case
    (handler-bind ((warning #'muffle-warning))
      (ql:quickload "eikonal.editor" :silent t)
      (ql:quickload "eikonal.eikon" :silent t))
  (error (e)
    (format t "~&@@@ ERROR-LOAD: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))
    (uiop:quit 1)))

(eikonal.base:define-mode probe-ungrafted-mode
    (:description "Probe ungrafted caret width" :lighter "PUG"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-ungrafted-mode))
  '(:text.edit :selection :copy :block.edit :block.heading :block.heading.numbered))

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *failed* nil)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (push (list name detail) *failed*))
  (format t "~&@@@ ~:[FAIL~;ok  ~] ~a~@[ | ~a~]~%" ok name detail))

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun make-probe-document ()
  (eikonal.eikon::make-eikon-document
   :fields '(("title" . "T"))
   :nodes (list (eikonal.document:make-text-run "Alpha body one goes here."))))

(defun run ()
  (let* ((document (make-probe-document))
         (session (eikonal.base:make-document-session
                   document :backend :tree :mode probe-ungrafted-mode))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "ungrafted caret probe")))
    (unwind-protect
         (let* ((pane (wait-until
                       (lambda ()
                         (let ((pane (eikonal.editor.base::document-editor-editor-pane frame)))
                           (and pane
                                (eikonal.clim:sheet-grafted-p pane)
                                pane)))
                       :seconds 10))
                (parent (and pane (eikonal.clim:sheet-parent pane))))
           (check "frame/session 就绪" (and pane parent) nil)
           (when (and pane parent)
             ;; 把文档面板从图里摘下来：正是启动时「还没 graft」的状态。
             (eikonal.clim:sheet-disown-child parent pane)
             (sleep 0.1)
             (check "面板已脱离 graft" (not (eikonal.clim:sheet-grafted-p pane)))
             (let* ((before (eikonal.conditions:error-inbox-count))
                    (width (eikonal.editor.surface:document-surface-blank-caret-width
                            pane 12 4))
                    (after (eikonal.conditions:error-inbox-count))
                    (cap (round (* 16
                                   eikonal.editor.surface:*document-surface-blank-caret-width-ratio*))))
               (check "未 graft 时不在错误收件箱记条目" (= before after)
                      (format nil "before=~d after=~d" before after))
               (check "未 graft 时退回行高比例兜底宽度" (= width cap)
                      (format nil "width=~d cap=~d" width cap)))))
      (ignore-errors (eikonal.clim:frame-exit frame)))))

(handler-case (run)
  (error (e)
    (incf *failures*)
    (format t "~&@@@ ERROR: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))))

(format t "~&@@@ UNGRAFTED-CARET：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(dolist (f (reverse *failed*))
  (format t "~&@@@ 失败：~a | ~a~%" (first f) (second f)))
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ UNGRAFTED-CARET-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ UNGRAFTED-CARET-FAILED~%") (uiop:quit 1)))
