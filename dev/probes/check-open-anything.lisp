;;; check-open-anything.lisp --- NY1.2: 多 source prompt 与默认 action。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-open-anything.lisp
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
(defvar *action-result* :unset)

(defun call-on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame *frame* thunk :seconds 60))

(defun key-event (key-name &optional character)
  (make-instance 'eikonal.clim:key-press-event
                 :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                 :x 0 :y 0 :modifier-state 0
                 :key-name key-name :key-character character))

(defun press (state key-name &optional character)
  (eikonal.editor.base::chooser-pane-key-press state (key-event key-name character)))

(defun start-frame ()
  (setf *process*
        (eikonal.clim.sys:make-process
         (lambda ()
           (setf *frame* (eikonal.editor.api:make-editor-frame))
           (eikonal.clim:run-frame-top-level *frame*))
         :name "open anything probe"))
  (and (wait-until (lambda () (and *frame*
                                   (eikonal.editor.api:editor-window *frame*))))
       (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))

(unwind-protect
     (progn
       (check "offline editor frame 起来" (start-frame))
       (when *frame*
         ;; 固定的五类 source 都在，顺序与源码一致。
         (let ((session (call-on-frame
                         (lambda ()
                           (eikonal.editor.base::make-open-anything-session
                            *frame*)))))
           (check "open-anything 有五个 source"
                  (= 5 (length (eikonal.editor.base:prompt-session-sources
                                session))))
           (check "source 顺序：files/buffers/commands/symbols/chats"
                  (equal '("Files" "Buffers" "Commands" "Symbols" "Chats")
                         (mapcar #'eikonal.editor.base:prompt-source-name
                                 (eikonal.editor.base:prompt-session-sources
                                  session))))
           (check "命令 source 有候选"
                  (plusp (length
                          (eikonal.editor.base::open-anything-command-suggestions
                           *frame*)))))
         ;; 多 source 的默认 action 跟着当前项所属 source 走。
         (let* ((s1 (eikonal.editor.base:make-prompt-source
                     :name "one" :token :one
                     :items (list (eikonal.editor.base:make-suggestion
                                   :value :a :label "A"))
                     :actions
                     (list (list :name "first"
                                 :command (lambda (values session)
                                            (declare (ignore session))
                                            (setf *action-result*
                                                  (list :first values)))))))
                (s2 (eikonal.editor.base:make-prompt-source
                     :name "two" :token :two
                     :items (list (eikonal.editor.base:make-suggestion
                                   :value :b :label "B"))
                     :actions
                     (list (list :name "second"
                                 :command (lambda (values session)
                                            (declare (ignore session))
                                            (setf *action-result*
                                                  (list :second values)))))))
                (session (eikonal.editor.base:make-prompt-session
                          :sources (list s1 s2))))
           (setf *action-result* :unset)
           (call-on-frame
            (lambda ()
              (setf *state*
                    (eikonal.editor.base::choose-from-prompt
                     session :eyebrow "Test" :title "Actions"))))
           (check "choose-from-prompt 打开"
                  (and *state*
                       (eq session
                           (eikonal.editor.base::chooser-pane-state-session
                            *state*))))
           (call-on-frame (lambda () (press *state* :down)))
           (check "当前 source 跟着条目切换"
                  (eq :two
                      (eikonal.editor.base:prompt-source-token
                       (eikonal.editor.base:prompt-session-current-source
                        session))))
           (call-on-frame (lambda () (press *state* :return #\Return)))
           (check "Enter 跑当前 source 的默认 action"
                  (equal '(:second (:b)) *action-result*))
           (check "action 提交后 overlay 关闭"
                  (null (eikonal.editor.base::overlay-z-order *frame*))))
         ;; 一个 source 有多个 action 时，Tab 选非默认 action。
         (let* ((first-action
                  (list :name "first"
                        :command (lambda (values session)
                                   (declare (ignore session))
                                   (setf *action-result* (list :first values)))))
                (second-action
                  (list :name "second"
                        :command (lambda (values session)
                                   (declare (ignore session))
                                   (setf *action-result* (list :second values)))))
                (source (eikonal.editor.base:make-prompt-source
                         :name "multi" :token :multi
                         :items (list (eikonal.editor.base:make-suggestion
                                       :value :v :label "V"))
                         :actions (list first-action second-action)))
                (session (eikonal.editor.base:make-prompt-session
                          :sources (list source))))
           (setf *action-result* :unset)
           (call-on-frame
            (lambda ()
              (setf *state*
                    (eikonal.editor.base::choose-from-prompt
                     session :eyebrow "Test" :title "Actions"))))
           (call-on-frame (lambda () (press *state* :tab)))
           (check "Tab 选中下一个 action"
                  (eq second-action
                      (eikonal.editor.base:prompt-session-selected-action
                       session)))
           (call-on-frame (lambda () (press *state* :return #\Return)))
           (check "Enter 跑选中的非默认 action"
                  (equal '(:second (:v)) *action-result*)))))
  (when *frame* (ignore-errors (eikonal.clim:frame-exit *frame*)))
  (when *process* (ignore-errors (eikonal.clim.sys::destroy-process *process*))))

(format t "~&@@@ 检查：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
