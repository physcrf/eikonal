;;; 平台命令调用审计（E2）：真实 frame 上的白名单、拒绝与撤销组。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-platform-command.lisp
;;;
;;; 只看「能不能走通」与「拒绝是否明确」，不在离屏帧上断言文本编辑的像素结果。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.api" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))

(defparameter *frame* nil)

(eikonal.clim.sys:make-process
 (lambda ()
   (setf *frame* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *frame*))
 :name "platform-command-audit")

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(wait-until (lambda () (and *frame*
                            (eq (ignore-errors (eikonal.clim:frame-state *frame*))
                                :enabled))))

(defun call (name args)
  (eikonal.api:platform-call-command name args :frame *frame*))

(defun refuses-p (thunk)
  (handler-case (progn (funcall thunk) nil) (error () t)))

(check "undo 可调用" (call "undo" '()))
(check "comment-line 可调用且进撤销组"
       (eq t (getf (call "comment-line" '()) :undo-group)))
(check "uncomment-line 可调用且进撤销组"
       (eq t (getf (call "uncomment-line" '()) :undo-group)))
(check "set-mode 可调用（mode 参数被转换）"
       (string= "set-mode" (getf (call "set-mode" '("text-mode")) :command)))
(check "split-window 可调用（keyword 参数）"
       (equal '(:vertical) (getf (call "split-window" '(":vertical")) :args)))
(check "delete-other-windows 可调用" (call "delete-other-windows" '()))
(check "find-file 被白名单拒绝"
       (refuses-p (lambda () (call "find-file" '()))))
(check "set-font-size 被白名单拒绝"
       (refuses-p (lambda () (call "set-font-size" '("14")))))
(check "不存在的命令报 COMMAND_NOT_FOUND"
       (handler-case
           (progn (call "no-such-command" '()) nil)
         (error (condition)
           (search "COMMAND_NOT_FOUND" (princ-to-string condition)))))
(check "参数个数不符报 COMMAND_ARGS_MISSING"
       (handler-case
           (progn (call "set-mode" '()) nil)
         (error (condition)
           (search "COMMAND_ARGS_MISSING" (princ-to-string condition)))))

(unless (report-audit :label "平台命令")
  (uiop:quit 1))
(format t "~&@@@ PLATFORM-COMMAND-OK~%")
(finish-output)
(uiop:quit 0)
