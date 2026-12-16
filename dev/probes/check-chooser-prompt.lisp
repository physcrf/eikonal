;;; check-chooser-prompt.lisp --- NY1.1: chooser-pane 消费 prompt-session 的适配。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-chooser-prompt.lisp
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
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

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *state* nil)
(defvar *result* nil)
(defvar *cancelled* nil)

(defun call-on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame *frame* thunk :seconds 60))

(defun key-event (key-name &optional character)
  (make-instance 'eikonal.clim:key-press-event
                 :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                 :x 0 :y 0 :modifier-state 0
                 :key-name key-name :key-character character))

(defun press (state key-name &optional character)
  (eikonal.editor.base::chooser-pane-key-press state (key-event key-name character)))

(defparameter *items*
  (list (list :label "A" :value :a) (list :label "B" :value :b)
        (list :label "C" :value :c)))

(defun start-frame ()
  (setf *process*
        (eikonal.clim.sys:make-process
         (lambda ()
           (setf *frame* (eikonal.editor.api:make-editor-frame))
           (eikonal.clim:run-frame-top-level *frame*))
         :name "chooser prompt probe"))
  (and (wait-until (lambda () (and *frame*
                                   (eikonal.editor.api:editor-window *frame*))))
       (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))

(defun open-chooser (&key (default-index 0) multi-select filter-p)
  (setf *result* :unset *cancelled* :unset)
  (call-on-frame
   (lambda ()
     (setf *state*
           (eikonal.editor.base::choose-from-list
            *items*
            :eyebrow "测试" :title "选一个"
            :default-index default-index
            :multi-select multi-select
            :filter-p filter-p
            :callback
            (lambda (value cancelled)
              (setf *result* value *cancelled* cancelled))))))
  *state*)

(unwind-protect
     (progn
       (check "offline editor frame 起来" (start-frame))
       (when *frame*
         (let* ((state (open-chooser :default-index 0 :filter-p t))
                (session (eikonal.editor.base::chooser-pane-state-session state)))
           (check "chooser 持有 prompt-session" (eikonal.editor.base:prompt-session-p session))
           (check "session 初始 3 条 suggestions"
                  (= 3 (length (eikonal.editor.base:prompt-session-suggestions session))))
           (call-on-frame (lambda () (press state :down)))
           (check "移动后 session 当前项跟随"
                  (equal :b
                         (eikonal.editor.base:suggestion-value
                          (eikonal.editor.base:prompt-session-current-suggestion
                           session))))
           (call-on-frame (lambda () (press state nil #\B)))
           (check "输入进入 session"
                  (string= "B" (eikonal.editor.base:prompt-session-input session)))
           (check "session 过滤到 B"
                  (= 1 (length (eikonal.editor.base:prompt-session-suggestions session))))
           (check "picker 显示 session 的过滤结果"
                  (= 1 (eikonal.focus:picker-row-count
                        (eikonal.editor.base::chooser-pane-state-picker state))))
           (check "过滤后当前项是 B"
                  (equal :b
                         (eikonal.editor.base::chooser-item-value
                          (eikonal.editor.base::chooser-pane-current-item state))))
           (call-on-frame (lambda () (press state :escape))))
         ;; 多选：marks 在 state 与 session 两边同步，过滤后身份仍在。
         (let ((state (open-chooser :multi-select t :default-index 0)))
           (call-on-frame (lambda ()
                            (press state :space #\Space)
                            (press state :down)
                            (press state :space #\Space)))
           (let ((session (eikonal.editor.base::chooser-pane-state-session state)))
             (check "state 与 session 都有两个 marks"
                    (and (equal '(0 1)
                                (eikonal.editor.base::chooser-pane-state-marks state))
                         (= 2 (length (eikonal.editor.base:prompt-session-marks
                                       session)))))
             (call-on-frame (lambda () (press state nil #\B)))
             (check "mark 在过滤后保留在 session"
                    (equal '(:a :b)
                           (eikonal.editor.base:prompt-session-marked-values
                            session)))
             (call-on-frame (lambda () (press state :return #\Return)))
             (check "多选结果仍按条目顺序"
                    (and (equal '(:a :b) *result*) (null *cancelled*)))))
         ;; 多选但没有打 marks：保持现有返回 NIL 的语义。
         (let ((state (open-chooser :multi-select t :default-index 0)))
           (call-on-frame (lambda () (press state :return #\Return)))
           (check "多选空 marks 仍返回 NIL"
                  (and (null *result*) (null *cancelled*))))))
  (when *frame* (ignore-errors (eikonal.clim:frame-exit *frame*)))
  (when *process* (ignore-errors (eikonal.clim.sys::destroy-process *process*))))

(format t "~&@@@ 检查：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
