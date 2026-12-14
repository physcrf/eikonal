;;; check-key-repeat-coalesce.lisp --- SDL 自动重复的 keydown 不能无限堆积。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-key-repeat-coalesce.lisp
;;;
;;; 用户 2026-12-14「光标移动……松手之后还可能滑行」。frame 线程被一条命令/一次重画
;;; 占住时，SDL 线程仍会不断把按住方向键产生的 repeat keydown 放进 CLIM 事件队列；
;;; 手松开后队列里剩下的重复键继续移动光标，看起来就是滑行。这里在 frame 线程里
;;; 塞 10 个 repeat keydown、睡半秒让 SDL 线程全部排进队列，再数队列里同键的
;;; key-press：只应留下一个（其余被丢弃），不能是 10 个。
;;;
;;; 手动探针，不进 make test。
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
(defvar *out* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(defun probe-key-press-count (frame key-name)
  (let* ((sheet (eikonal.clim:frame-top-level-sheet frame))
         (queue (eikonal.clim:sheet-event-queue sheet)))
    (count-if (lambda (event)
                (and (typep event 'eikonal.clim:key-press-event)
                     (eql (eikonal.clim:keyboard-event-key-name event) key-name)))
              (eikonal.clim:queue-head queue))))

(define-internal-command (com-probe-key-repeat :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (sheet (eikonal.clim:frame-top-level-sheet frame))
             (mirror (eikonal.clim:sheet-direct-mirror sheet))
             (scancode (eikonal.sdl2:scancode-key-to-value :scancode-down))
             (keycode (eikonal.sdl2:get-key-from-scancode scancode)))
        (let ((before (probe-key-press-count frame :down)))
          (dotimes (i 10)
            (eikonal.clim.sdl2::%push-key mirror :keydown keycode scancode 0 1 1))
          ;; Let the SDL loop consume the pushed events while the frame thread is busy.
          (sleep 0.5)
          (let ((after (probe-key-press-count frame :down)))
            (setf cl-user::*out*
                  (list :before before :after after :delta (- after before))))))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "key repeat coalesce probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                           '(eikonal.editor.base::com-probe-key-repeat))
       (wait-until (lambda () (or *out* *error*)) :seconds 30)
       (check "repeat 探测无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (when *out*
         (format t "~&@@@ repeat keydown 排队：前 ~d 后 ~d（增 ~d）~%"
                 (getf *out* :before) (getf *out* :after) (getf *out* :delta))
         (check "同一键的 repeat keydown 在队列里至多留一个"
                (<= (getf *out* :delta) 1)
                (format nil "增量 ~d" (getf *out* :delta)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 键盘 repeat 合并探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
