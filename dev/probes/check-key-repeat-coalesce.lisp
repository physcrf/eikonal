;;; check-key-repeat-coalesce.lisp --- CM4.4: SDL 自动重复按计数合并，keyup 清空。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-key-repeat-coalesce.lisp
;;;
;;; 合同：
;;;   - 同一个键的 repeat keydown 在事件队列里只留一个 key-press，repeat-count 累加；
;;;   - keyup 清掉纯 repeat 事件；若事件含原始 keydown，保留一次原始按键；
;;;   - 命令层按 repeat-count 执行命令，每一步与一次一格命令相同。
;;;
;;; 用户 2026-12-14「光标移动……松手之后还可能滑行」；旧实现直接丢 repeat 事件，
;;; 慢帧时会掉移动速度。这里在 frame 线程里推开 10 个 repeat keydown，再检查计数、
;;; keyup 清理和命令执行次数。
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
(defvar *probe-repeat-counter* 0)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(defun probe-key-press-summary (frame key-name)
  (let* ((sheet (eikonal.clim:frame-top-level-sheet frame))
         (queue (eikonal.clim:sheet-event-queue sheet))
         (events (loop for event in (eikonal.clim:queue-head queue)
                       when (and (typep event 'eikonal.clim:key-press-event)
                                 (eql (eikonal.clim:keyboard-event-key-name event)
                                      key-name))
                         collect event))
         (first (first events)))
    (list :count (length events)
          :repeat (and first (eikonal.clim:key-press-event-repeat-count first))
          :auto (and first (eikonal.clim:key-press-event-auto-repeat-p first)))))

(define-internal-command (com-probe-repeat-count :command-table global-table) ()
  (incf cl-user::*probe-repeat-counter*))

(define-internal-command (com-probe-key-repeat :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (sheet (eikonal.clim:frame-top-level-sheet frame))
             (mirror (eikonal.clim:sheet-direct-mirror sheet))
             (scancode (eikonal.clim.sdl3.bindings:scancode-key-to-value
                        :scancode-down))
             (keycode (eikonal.clim.sdl3.bindings:get-key-from-scancode
                       scancode 0 1)))
        (flet ((keydown (repeat)
                 (eikonal.clim.sdl3::%push-key
                  mirror :key-down keycode scancode 0 1 repeat))
               (keyup ()
                 (eikonal.clim.sdl3::%push-key
                  mirror :key-up keycode scancode 0 0 0)))
          ;; 1. 纯 repeat 突发：只留下一个事件，计数累加；keyup 清空。
          (dotimes (i 10) (keydown 1))
          (sleep 0.5)
          (let ((burst (probe-key-press-summary frame :down)))
            (keyup)
            (sleep 0.4)
            (let ((cleared (probe-key-press-summary frame :down)))
              ;; 2. 原始 keydown + repeat：原始按键保留，keyup 后计数回到 1。
              (keydown 0)
              (dotimes (i 10) (keydown 1))
              (sleep 0.5)
              (let ((initial (probe-key-press-summary frame :down)))
                (keyup)
                (sleep 0.4)
                (let ((trimmed (probe-key-press-summary frame :down)))
                  ;; 3. 命令层按 repeat-count 展开；count 1 只执行一次。
                  (let* ((event (make-instance 'eikonal.clim:key-press-event
                                               :sheet sheet
                                               :repeat-count 5
                                               :auto-repeat-p t))
                         (eikonal.clim.esa.command-processor:*current-gesture* event)
                         (cl-user::*probe-repeat-counter* 0))
                    (eikonal.clim:execute-frame-command
                     frame (list 'eikonal.editor.base::com-probe-repeat-count))
                    (let ((five cl-user::*probe-repeat-counter*))
                      (let* ((event (make-instance 'eikonal.clim:key-press-event
                                                   :sheet sheet
                                                   :repeat-count 1
                                                   :auto-repeat-p t))
                             (eikonal.clim.esa.command-processor:*current-gesture* event)
                             (cl-user::*probe-repeat-counter* 0))
                        (eikonal.clim:execute-frame-command
                         frame (list 'eikonal.editor.base::com-probe-repeat-count))
                        (setf cl-user::*out*
                              (list :burst burst :cleared cleared
                                    :initial initial :trimmed trimmed
                                    :five five
                                    :one cl-user::*probe-repeat-counter*)))))))))))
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
         (let ((burst (getf *out* :burst))
               (cleared (getf *out* :cleared))
               (initial (getf *out* :initial))
               (trimmed (getf *out* :trimmed)))
           (format t "~&@@@ repeat burst=~s cleared=~s initial=~s trimmed=~s five=~s one=~s~%"
                   burst cleared initial trimmed
                   (getf *out* :five) (getf *out* :one))
           (check "纯 repeat：队列只留一个 key-press"
                  (= 1 (or (getf burst :count) -1))
                  (format nil "~s" burst))
           (check "纯 repeat：repeat-count 累加到 10"
                  (= 10 (or (getf burst :repeat) -1))
                  (format nil "~s" burst))
           (check "纯 repeat：auto-repeat-p 为 T"
                  (eq t (getf burst :auto))
                  (format nil "~s" burst))
           (check "keyup 清空纯 repeat 事件"
                  (zerop (or (getf cleared :count) -1))
                  (format nil "~s" cleared))
           (check "原始 keydown + repeat：仍只留一个事件"
                  (= 1 (or (getf initial :count) -1))
                  (format nil "~s" initial))
           (check "原始 keydown + repeat：repeat-count 为 11"
                  (= 11 (or (getf initial :repeat) -1))
                  (format nil "~s" initial))
           (check "原始 keydown + repeat：auto-repeat-p 为 NIL"
                  (null (getf initial :auto))
                  (format nil "~s" initial))
           (check "keyup 保留原始按键并回到 count 1"
                  (and (= 1 (or (getf trimmed :count) -1))
                       (= 1 (or (getf trimmed :repeat) -1))
                       (null (getf trimmed :auto)))
                  (format nil "~s" trimmed))
           (check "命令层按 repeat-count 执行 5 次"
                  (= 5 (or (getf *out* :five) -1))
                  (format nil "~s" (getf *out* :five)))
           (check "命令层 count 1 只执行 1 次"
                  (= 1 (or (getf *out* :one) -1))
                  (format nil "~s" (getf *out* :one))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 键盘 repeat 合并探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
