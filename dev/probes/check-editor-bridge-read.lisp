;;; check-editor-bridge-read.lisp --- CF1.4 读桥排队、超时取消与 trace。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-editor-bridge-read.lisp
;;;
;;; 以前同一 frame 的第二个读请求直接“编辑器正忙”；5/10 秒超时也没有上下文。
;;; 这里在离屏 frame 里让一个具名命令 com-probe-sleep 占住 frame 线程，然后：
;;;   1. 两个读请求排队而不是立即 BUSY；命令结束后都正确返回，队列清空；
;;;   2. 一个读请求超时（结构化 PLATFORM_BUSY，含已等待秒数与重试建议），
;;;      以后开始的请求仍正确执行、不被超时者的清理误删；
;;;   3. editor-bridge-trace / debug-report 记下超时时正在执行的命令。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload '("eikonal.editor" "eikonal.editor.api") :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defvar *frame* nil)
(defvar *process* nil)

(cl:in-package #:eikonal.editor.base)
(defvar *probe-sleep-seconds* 0.5)
(defvar *probe-sleep-started* nil)
(define-internal-command (com-probe-sleep :command-table global-table) ()
  (setf *probe-sleep-started* t)
  (sleep *probe-sleep-seconds*))
(cl:in-package #:cl-user)

(defun bridge-trace ()
  (eikonal.editor.platform:editor-bridge-trace *frame* :limit 500))

(defun trace-event (label event)
  (find-if (lambda (entry)
             (and (eq (getf entry :event) event)
                  (equal (getf entry :label) label)))
           (bridge-trace)))

(defun start-sleeper (label)
  (setf eikonal.editor.base::*probe-sleep-started* nil
        eikonal.editor.base::*probe-sleep-seconds* (if (equal label "timeout-sleeper") 0.7 0.5))
  (let ((thread
          (sb-thread:make-thread
           (lambda ()
             (handler-case
                 (list :ok (eikonal.editor.platform:editor-call-on-frame
                            *frame*
                            (lambda ()
                              (eikonal.editor.base:execute-command
                               *frame* 'eikonal.editor.base::com-probe-sleep))
                            :seconds 5 :label label))
               (error (condition) (list :error condition))))
           :name label)))
    (loop repeat 1000
          until eikonal.editor.base::*probe-sleep-started*
          do (sleep 0.005))
    thread))

(defun start-reader (label seconds)
  (sb-thread:make-thread
   (lambda ()
     (handler-case
         (list :ok (eikonal.editor.platform:editor-call-on-frame
                    *frame*
                    (lambda () (list :label label))
                    :seconds seconds :label label))
       (error (condition) (list :error condition))))
   :name label))

(defun join-result (thread)
  (sb-thread:join-thread thread))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "editor bridge read probe"))
       (check "离屏 editor frame 起来"
              (loop repeat 9000
                    until (and *frame* (eikonal.editor.api:editor-window *frame*))
                    do (sleep 0.01)
                    finally (return (and *frame*
                                         (eikonal.editor.api:editor-window *frame*)))))
       (check "frame 进入 enabled（桥可用）"
              (loop repeat 2000
                    until (eq (eikonal.clim:frame-state *frame*) :enabled)
                    do (sleep 0.01)
                    finally (return (eq (eikonal.clim:frame-state *frame*) :enabled)))
              (format nil "~s" (eikonal.clim:frame-state *frame*)))
       ;; 1) 两个读排队，不直接拒绝。
       (setf (eikonal.editor.base::frame-editor-bridge-trace *frame*) nil)
       (let* ((sleeper (start-sleeper "queue-sleeper"))
              (first-thread (start-reader "queue-first" 3))
              (first-enqueued
                (loop repeat 1000
                      for found = (trace-event "queue-first" :enqueue)
                      when found return found
                      do (sleep 0.005)))
              (second-thread (start-reader "queue-second" 3))
              (second-enqueued
                (loop repeat 1000
                      for found = (trace-event "queue-second" :enqueue)
                      when found return found
                      do (sleep 0.005)))
              (sleeper-result (join-result sleeper))
              (first-result (join-result first-thread))
              (second-result (join-result second-thread)))
         (check "读请求确实排队（队头 + 队尾深度 2）"
                (and first-enqueued second-enqueued
                     (eql 2 (getf (trace-event "queue-second" :enqueue) :depth)))
                (format nil "first=~s second=~s"
                        (trace-event "queue-first" :enqueue)
                        (trace-event "queue-second" :enqueue)))
         (check "占住 frame 的命令正常结束"
                (eq :ok (first sleeper-result))
                (format nil "~s" sleeper-result))
         (check "两个排队的读都返回正确结果"
                (and (equal (getf second-result :ok) '(:label "queue-second"))
                     (equal (getf first-result :ok) '(:label "queue-first")))
                (format nil "first=~s second=~s" first-result second-result))
         (check "队列处理完后 frame 读槽清空"
                (and (null (eikonal.editor.base::frame-editor-read *frame*))
                     (null (eikonal.editor.base::frame-editor-read-queue *frame*))))
         (check "trace 记到了请求/进入/结束"
                (and (trace-event "queue-first" :start)
                     (trace-event "queue-first" :finish)
                     (trace-event "queue-second" :start)
                     (trace-event "queue-second" :finish))))

       ;; 2) 超时者被取消，后来者不被误清；trace 有阻塞命令。
       (setf (eikonal.editor.base::frame-editor-bridge-trace *frame*) nil)
       (let* ((sleeper (start-sleeper "timeout-sleeper"))
              (timed-out-thread (start-reader "timeout-reader" 0.05))
              (timed-out (join-result timed-out-thread)))
         (check "读超时返回结构化 PLATFORM_BUSY"
                (and (getf timed-out :error)
                     (typep (getf timed-out :error)
                            'eikonal.editor.platform:editor-edit-error)
                     (equal (eikonal.editor.platform:editor-edit-error-code
                             (getf timed-out :error))
                            "PLATFORM_BUSY")
                     (search "已等待"
                             (eikonal.editor.platform:editor-edit-error-detail
                              (getf timed-out :error)))
                     (search "重试"
                             (eikonal.editor.platform:editor-edit-error-detail
                              (getf timed-out :error))))
                (format nil "~s" (getf timed-out :error)))
         ;; join 超时线程后它已经清理完，再启动后来者。
         (let* ((late-thread (start-reader "late-reader" 3))
                (late-result (join-result late-thread))
                (sleeper-result (join-result sleeper)))
           (check "sleep 命令正常结束"
                  (eq :ok (first sleeper-result))
                  (format nil "~s" sleeper-result))
           (check "超时后来者仍正常执行"
                  (equal (getf late-result :ok) '(:label "late-reader"))
                  (format nil "~s" late-result))))
       (check "trace 的超时事件指出当时阻塞命令"
              (let ((event (trace-event "timeout-reader" :timeout)))
                (and event
                     (string-equal (symbol-name (getf event :frame-command))
                                   "COM-PROBE-SLEEP")
                     (search "COM-PROBE-SLEEP" (princ-to-string event))))
              (format nil "~s" (trace-event "timeout-reader" :timeout)))
       (check "debug-report 带 editor-bridge trace"
              (let* ((report (eikonal.editor.platform:platform-debug-report *frame*))
                     (events (getf report :editor-bridge)))
                (and events (some (lambda (entry)
                                    (search "COM-PROBE-SLEEP"
                                            (princ-to-string entry)))
                                  events)))
              "platform-debug-report")
       (check "后来者处理完后读槽清空"
              (and (null (eikonal.editor.base::frame-editor-read *frame*))
                   (null (eikonal.editor.base::frame-editor-read-queue *frame*)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ EDITOR-BRIDGE-READ：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ EDITOR-BRIDGE-READ-~:[FAILED~;OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
