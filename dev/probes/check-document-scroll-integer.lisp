;;; check-document-scroll-integer.lisp --- 滚动量必须是整数像素。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-document-scroll-integer.lisp
;;;
;;; 用户 2026-12-14 报「鼠标滚动的话，残影严重」。活镜像实测滚动量是 5640.0957 /
;;; 6167.1436 这种半像素值：DOCUMENT-SURFACE-ENSURE-CARET-VISIBLE 用像素差（Y / DRAW-Y
;;; 都是浮点）直接 SETF 滚动量，没取整；字落在非整数像素上就糊成一片，下一次整帧重画
;;; （走 DOCUMENT-SURFACE-SCROLL-VALUE 的取整读口）又恢复 —— 所以残影「很快消失」。
;;;
;;; 判据：把滚动量摆成半像素值、光标摆到视口外，调一次 ENSURE-CARET-VISIBLE，
;;; 状态里的滚动量必须还是整数。
;;;
;;; 手动探针，不进 make test。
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
(defvar *out* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 60))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-probe-scroll-integer :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (chat (eikonal.editor.chat::frame-chat-session frame))
             (pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame)))
        ;; 长转录 + 跟随到底：用户看到的那条滚动量就是这段代码算出来的。
        (eikonal.editor.chat:enable-chat-transcript-surface frame)
        (dotimes (i 200)
          (eikonal.chat:chat-append-message
           chat :assistant
           (format nil "message ~d with enough body text to wrap onto a second line in the chat column" i)))
        (eikonal.editor.chat:refresh-chat-transcript frame :follow t)
        (let* ((session (eikonal.editor.surface:document-surface-session pane))
               (state (and session (session-view-state session)))
               (document (and session (session-document session))))
          (setf cl-user::*out*
                (and state
                     (list :scroll (eikonal.base:view-state-scroll state)
                           :integerp (integerp (eikonal.base:view-state-scroll state))
                           ;; 下沿分支：半像素滚动量 + 光标在文档末尾。
                           :scroll-bottom
                           (progn
                             (setf (eikonal.base:view-state-scroll state) 3.62d0)
                             (setf (eikonal.base:view-state-caret state)
                                   (eikonal.document:document-end-position document))
                             (eikonal.editor.surface:document-surface-ensure-caret-visible pane)
                             (eikonal.base:view-state-scroll state))
                           :integerp-bottom (integerp (eikonal.base:view-state-scroll state)))))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "scroll integer probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                           '(eikonal.editor.base::com-probe-scroll-integer))
       (wait-until (lambda () (or *out* *error*)) :seconds 120)
       (check "滚动量探测无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (format t "~&@@@ 参考：跟随到底后 scroll=~a / 下沿分支后 scroll=~a~%"
               (getf *out* :scroll) (getf *out* :scroll-bottom))
       (check "跟随到底后滚动量是整数像素"
              (getf *out* :integerp)
              (format nil "scroll=~a" (getf *out* :scroll)))
       (check "跟到文档末尾写回的滚动量也是整数像素"
              (getf *out* :integerp-bottom)
              (format nil "scroll=~a" (getf *out* :scroll-bottom))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 滚动量取整探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
