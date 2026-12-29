;;;; check-chat-stream-cancel.lisp --- HA1.4 offscreen GUI stream/cancel evidence.
;;;;
;;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;;     --load dev/probes/check-chat-stream-cancel.lisp
;;;;
;;;; Creates an offscreen editor frame and a real harness chat backend wired to a
;;;; scripted "scenario" adapter (no model, no network).  A prompt is sent through
;;;; the chat GUI; the adapter streams a partial answer and then waits to be
;;;; aborted.  The probe checks:
;;;;   - the live answer is visible in the chat session while the turn runs;
;;;;   - the live pane expands and has a non-zero height;
;;;;   - `com-chat-interrupt` is accepted and the turn ends as :aborted (:user);
;;;;   - the chat session returns to :idle with an :interrupt message;
;;;;   - the adapter runs on the agent's own runner thread (HN1.5);
;;;;   - the live pane collapses after the turn.
;;;; Screenshots of the streaming and cancelled states are written under
;;;; .scratch/chat-stream-cancel-shots/.
;;;;
;;;; Manual probe; not part of `make test`.
(cl:in-package #:cl-user)

(defparameter *root*
  (merge-pathnames "../../" (uiop:pathname-directory-pathname *load-truename*)))
(defparameter *state* (merge-pathnames ".scratch/chat-stream-cancel/" *root*))
(defparameter *workspace* (merge-pathnames "workspace/" *state*))
(defparameter *shot-dir* (merge-pathnames ".scratch/chat-stream-cancel-shots/" *root*))

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*))
(setf (uiop:getenv "DSH_HOME") (namestring (merge-pathnames "dsh/" *state*)))
(setf (uiop:getenv "EIKONAL_BUDGET_CONTINUE") "0")

(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *workspace*)
(ensure-directories-exist *shot-dir*)

(load (merge-pathnames "dev/bootstrap.lisp" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0) (defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defun wait-until (predicate &key (seconds 60))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defclass streaming-cancel-adapter (eikonal.harness.native.llm:llm-adapter)
  ((started :initform nil :accessor streaming-cancel-adapter-started)
   (finished :initform nil :accessor streaming-cancel-adapter-finished)
   (aborted :initform nil :accessor streaming-cancel-adapter-aborted)
   (thread :initform nil :accessor streaming-cancel-adapter-thread)))

(defmethod eikonal.harness.native.llm:adapter-stream
    ((adapter streaming-cancel-adapter) options &key on-chunk)
  (let ((signal (getf options :signal)))
    (setf (streaming-cancel-adapter-thread adapter)
          (eikonal.harness.threads:current-thread))
    (when on-chunk
      (funcall on-chunk (list :type :block-start :index 0 :block-type :text))
      (funcall on-chunk (list :type :text-delta :index 0
                              :text "streamed partial answer")))
    (setf (streaming-cancel-adapter-started adapter) t)
    (loop repeat 400
          until (and signal (eikonal.harness.util.timeout:abort-signal-aborted-p signal))
          do (sleep 0.05))
    (setf (streaming-cancel-adapter-finished adapter) t)
    (if (and signal (eikonal.harness.util.timeout:abort-signal-aborted-p signal))
        (progn (setf (streaming-cancel-adapter-aborted adapter) t) (vector))
        (progn
          (when on-chunk
            (funcall on-chunk (list :type :text-delta :index 0 :text " (timeout)"))
            (funcall on-chunk (list :type :block-end :index 0
                                    :block (list :type :text :text "streamed partial answer (timeout)")))
            (funcall on-chunk (list :type :usage :usage (list :input-tokens 1 :output-tokens 1)))
            (funcall on-chunk (list :type :finish :reason (list :kind :stop))))
          (vector)))))

(defvar *frame* nil) (defvar *process* nil)
(defvar *backend* nil) (defvar *session* nil) (defvar *adapter* nil)
(defvar *setup-error* nil) (defvar *setup-done* nil) (defvar *send-result* :unset)
(defvar *session-state-before-send* :unset) (defvar *shot-count* 0) (defvar *shots* '())
(defvar *shot-done* nil)

(defun harness-events (backend session)
  (let* ((agent (gethash session (eikonal.chat.harness:harness.chat.backend.agents backend)))
         (hsession (eikonal.harness.api.values:agent-session agent)))
    (eikonal.harness.api.values:session-events hsession)))

(cl:in-package #:eikonal.editor.base)

(defun probe-shot-path ()
  (format nil "~astream-~d.png" cl-user::*shot-dir* (incf cl-user::*shot-count*)))

(eikonal.editor.base:define-internal-command (com-probe-chat-stream-start
                                               :command-table global-table) ()
  (setf cl-user::*setup-error* nil)
  (handler-case
      (progn
        (let* ((frame eikonal.clim:*application-frame*)
               (backend (make-instance 'eikonal.chat.harness:harness.chat.backend
                                       :action-space :runtime-dev
                                       :config-overrides (list :provider "scenario"
                                                               :model "scenario")))
               (session (eikonal.chat:make-chat-session
                         :anchor (namestring cl-user::*workspace*) :backend backend))
               (adapter (make-instance 'cl-user::streaming-cancel-adapter)))
          (eikonal.chat:chat-backend-open backend session)
          (let* ((deployment (eikonal.chat.harness::ensure-harness-deployment
                              backend session :hold nil))
                 (ctx (getf deployment :ctx)))
            (eikonal.harness.native.llm:llm-register-adapter ctx (list "scenario") adapter))
          (setf cl-user::*backend* backend
                cl-user::*session* session
                cl-user::*adapter* adapter)
          (set-chat-visible frame t)
          (eikonal.editor.chat:show-chat-session frame session)
          (let ((eikonal.editor.chat::*chat-live-relayout-guard* t))
            (eikonal.editor.chat::chat-live-set-shown frame t))
          (let ((buffer (eikonal.editor.chat::frame-chat-input-buffer frame)))
            (setf cl-user::*session-state-before-send*
                  (eikonal.chat:chat-session-state session))
            (setf cl-user::*send-result*
                  (if buffer
                      (progn
                        (eikonal.editor.chat::chat-input-set-text buffer "stream and cancel" frame)
                        (eikonal.editor.chat::chat-input-send frame))
                      (eikonal.editor.chat::send-chat-message frame "stream and cancel")))))
        (setf cl-user::*setup-done* t))
    (error (condition)
      (setf cl-user::*setup-error* condition
            cl-user::*setup-done* t))))

(eikonal.editor.base:define-internal-command (com-probe-chat-stream-shot
                                               :command-table global-table) ()
  (let* ((frame eikonal.clim:*application-frame*)
         (path (probe-shot-path)))
    (let ((eikonal.editor.chat::*chat-live-relayout-guard* t))
      (eikonal.editor.chat::chat-live-relayout frame))
    (eikonal.editor.chat::refresh-chat-live-pane frame)
    (let ((pane (eikonal.editor.chat::frame-chat-live-pane frame)))
      (when pane (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))
    (sleep 0.2)
    (eikonal.editor.platform::frame-screenshot frame :path path :format :png)
    (push path cl-user::*shots*)
    (setf cl-user::*shot-done* t)
    path))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "chat stream cancel probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (check "chat app 可见"
              (wait-until (lambda () (eikonal.editor.base:frame-chat-visible-p *frame*))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-chat-stream-start))
       (check "setup 完成"
              (wait-until (lambda () *setup-done*)))
       (check "setup 无错误"
              (not *setup-error*)
              (format nil "error=~s send=~s state-before=~s"
                      (and *setup-error* (princ-to-string *setup-error*))
                      *send-result* *session-state-before-send*))
       (check "adapter 开始流式输出"
              (wait-until (lambda () (and *adapter*
                                          (streaming-cancel-adapter-started *adapter*)))))
       (check "流式期间 live answer 可见"
              (wait-until (lambda ()
                            (and *session*
                                 (search "streamed partial answer"
                                         (eikonal.chat:chat-session-live-answer *session*))))))
       (check "离屏 live pane 展开"
              (wait-until (lambda () (eikonal.editor.chat::frame-chat-live-shown-p *frame*))))
       (setf *shot-done* nil)
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-chat-stream-shot))
       (check "流式截图写出"
              (and (wait-until (lambda () *shot-done*))
                   (not (null *shots*))
                   (probe-file (first *shots*)))
              (format nil "shot=~s" (first *shots*)))
       (let ((pane (eikonal.editor.chat::frame-chat-live-pane *frame*)))
         (check "live pane 有非零高度"
                (and pane (wait-until (lambda () (plusp (eikonal.clim:bounding-rectangle-height pane))) :seconds 5))
                (format nil "height=~s" (and pane (eikonal.clim:bounding-rectangle-height pane)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.chat::com-chat-interrupt))
       (check "取消后会话回到 idle"
              (wait-until (lambda () (and *session*
                                          (eq (eikonal.chat:chat-session-state *session*) :idle)))))
       (check "取消后 live pane 收起到空闲"
              (wait-until (lambda ()
                            (or (not (eikonal.editor.chat::frame-chat-live-shown-p *frame*))
                                (string= "" (eikonal.chat:chat-session-live-answer *session*))))))
       (check "会话有中断说明"
              (and *session*
                   (loop for message in (eikonal.chat:chat-session-messages *session*)
                         thereis (eq (eikonal.chat:chat-message-kind message) :interrupt))))
       (check "adapter 收到 abort 并结束"
              (and *adapter*
                   (streaming-cancel-adapter-aborted *adapter*)
                   (streaming-cancel-adapter-finished *adapter*)))
       (let* ((events (harness-events *backend* *session*))
              (ends (loop for event across events
                          when (eq (eikonal.harness.api.values:event-type event) :turn/end)
                            collect event)))
         (check "harness 回合以 aborted 结束"
                (loop for event in ends
                      for data = (eikonal.harness.api.values:event-data event)
                      thereis (eq (getf (getf data :reason) :kind) :aborted))
                (format nil "ends=~s"
                        (mapcar (lambda (event)
                                  (getf (eikonal.harness.api.values:event-data event) :reason))
                                ends))))
       (let ((agent (and *session* *backend*
                         (gethash *session*
                                  (eikonal.chat.harness:harness.chat.backend.agents *backend*)))))
         (check "adapter 在 agent runner 线程上"
                (and agent *adapter*
                     (eikonal.harness.native.agent-loop:find-agent-runner agent)
                     (eq (eikonal.harness.native.agent-loop:agent-runner-thread
                          (eikonal.harness.native.agent-loop:find-agent-runner agent))
                         (streaming-cancel-adapter-thread *adapter*)))))
       (setf *shot-done* nil)
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-chat-stream-shot))
       (check "取消后截图写出"
              (and (wait-until (lambda () *shot-done*))
                   (>= (length *shots*) 2)
                   (probe-file (first *shots*)))
              (format nil "shots=~s" *shots*)))
  (when *backend*
    (ignore-errors (eikonal.chat:chat-backend-shutdown *backend*)))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (uiop:delete-directory-tree *state* :validate t)))

(format t "~&@@@ GUI chat stream cancel: checks=~d failures=~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
