;;; run-turn.lisp --- one model turn through the eikonal chat backend.
;;;
;;;   EM1_WORKSPACE=/tmp/ws EM1_PROMPT_FILE=/tmp/prompt.txt EM1_MODE=repair \
;;;   EM1_OUT=/tmp/result.json sbcl --non-interactive --disable-debugger \
;;;     --load dev/agent-eval/bugfix/run-turn.lisp
;;;
;;; This is the model-level half of the EM1 bug-fix eval: it boots one offscreen
;;; eikonal frame, opens one chat session on EM1_WORKSPACE, sends the prompt, and
;;; writes the turn's tool calls, errors, tokens and messages as JSON.  It does
;;; not judge the task; the runner runs the fixture's check afterwards.
;;;
;;; Credentials: the backend reads DEEPSEEK_API_KEY from the environment, like
;;; the real editor.  The runner is responsible for providing it; this file
;;; never prints it.
(cl:in-package #:cl-user)

(defun env (name &optional default)
  (let ((value (uiop:getenv name)))
    (if (and value (plusp (length value))) value default)))

(defparameter *root*
  (if (env "EM1_ROOT")
      (uiop:ensure-directory-pathname (env "EM1_ROOT"))
      (merge-pathnames "../../../" (uiop:pathname-directory-pathname *load-truename*))))

(defparameter *em1-workspace* (env "EM1_WORKSPACE"))
(defparameter *out* (env "EM1_OUT"))
(defparameter *mode-name* (env "EM1_MODE" "repair"))
(defparameter *page* (env "EM1_PAGE"))
(defparameter *timeout* (or (ignore-errors (parse-integer (env "EM1_TIMEOUT" "600")))
                            600))
(defparameter *task* (env "EM1_TASK" "unknown"))
(defparameter *reasoning-effort* (env "EM1_REASONING_EFFORT"))
(defparameter *read-max-bytes*
  (let ((text (env "EM1_READ_MAX_BYTES")))
    (and text (plusp (length text)) (parse-integer text))))
(defparameter *pruner-policy*
  (let ((text (env "EM1_PRUNER")))
    (when (and text (plusp (length text)))
      (destructuring-bind (threshold head tail)
          (mapcar #'parse-integer (uiop:split-string text :separator ","))
        (list :threshold-chars threshold :head-chars head :tail-chars tail)))))
(defparameter *script* (env "EM1_SCRIPT"))
(defparameter *state* (or (env "EM1_STATE")
                          (namestring (merge-pathnames "em1-turn-state/"
                                                       (uiop:temporary-directory)))))
(defparameter *resume* (let ((value (env "EM1_RESUME")))
                         (and value (member value '("1" "true" "yes")
                                            :test #'string-equal))))
(defparameter *keep-state* (let ((value (env "EM1_KEEP_STATE")))
                             (and value (member value '("1" "true" "yes")
                                                :test #'string-equal))))

(unless *em1-workspace* (error "EM1_WORKSPACE is required"))
(unless *out* (error "EM1_OUT is required"))
(let ((state-dir (uiop:ensure-directory-pathname *state*)))
  (unless *keep-state*
    (when (uiop:directory-exists-p state-dir)
      (uiop:delete-directory-tree state-dir :validate t)))
  (ensure-directories-exist state-dir))

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "DSH_PERMISSION_MODE") (or (env "EM1_PERMISSION") "danger-full-access")
      (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
      (uiop:getenv "EIKONAL_RUN") "0"
      (uiop:getenv "EIKONAL_STATE_DIR") *state*
      (uiop:getenv "DSH_HOME") (or (env "EM1_DSH_HOME")
                                   (namestring (merge-pathnames "dsh/" *state*))))

;; A real-regression fixture needs an isolated source workspace: the checkout
;; under test is EM1_ROOT, while the sibling checkouts (harness/clim) live in a
;; separate directory that does not contain the main eikonal checkout.
(let ((eval-workspace (env "EM1_EVAL_WORKSPACE")))
  (when eval-workspace
    (setf (uiop:getenv "EIKONAL_WORKSPACE") eval-workspace)))

(load (merge-pathnames "dev/bootstrap.lisp" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.math" :silent t)
  (ql:quickload "eikonal.image" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(defclass scripted-adapter (eikonal.harness.native.llm:llm-adapter) ())

(defmethod eikonal.harness.native.llm:adapter-stream
    ((adapter scripted-adapter) options &key on-chunk)
  (declare (ignore adapter options on-chunk))
  (vector (list :type :block-start :index 0 :block-type :text)
          (list :type :text-delta :index 0 :text "SCRIPTED-OK")
          (list :type :block-end :index 0
                :block (list :type :text :text "SCRIPTED-OK"))
          (list :type :usage :usage (list :input-tokens 1 :output-tokens 1))
          (list :type :finish :reason (list :kind :stop))))

(defun mode-keyword (name)
  (intern (string-upcase (substitute #\- #\_ name)) :keyword))

(defun prompt-text ()
  (let ((file (env "EM1_PROMPT_FILE")))
    (if file
        (uiop:read-file-string file)
        (or (env "EM1_PROMPT") ""))))

(defun now-ms ()
  (round (* 1000 (/ (- (get-internal-real-time) *start*) internal-time-units-per-second))))

(defvar *start* (get-internal-real-time))
(defvar *exit-status* 0)

(defparameter *frame* nil)
(defparameter *frame-process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "em1 eval frame"))

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(unless (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
  (error "the offscreen frame did not start"))
(sleep 0.3)
;; Optional document task: open PAGE before the chat bridge/turn, so the
;; :document mode and its document-context section see a real page.
(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-eval-open :command-table global-table)
    ((path 'string))
  (open-path path))
(cl:in-package #:cl-user)

(when *page*
  (eikonal.clim:execute-frame-command
   *frame* (list 'eikonal.editor.base::com-eval-open (namestring *page*)))
  (unless (wait-until
           (lambda ()
             (let ((description
                     (ignore-errors
                       (eikonal.editor.chat:editor-page-description *frame*))))
               (and description
                    (let ((path (getf description :path)))
                      (and path (string= (namestring path) (namestring *page*)))))))
           :seconds 20)
    (error "the page ~a did not open" *page*))
  (sleep 0.3))

(setf eikonal.chat:*editor-bridge*
      (eikonal.editor.base::editor-bridge-for-frame *frame*))

;; Headless eval: the editor's approval panel has no human.  Stand in for
;; "allow once" so a turn that asks does not wait forever; the eval is about the
;; agent's choices, not the approval UI.
(defun auto-approve-answer (&rest arguments)
  "Headless stand-in for the editor's allow-once panel."
  (declare (ignore arguments))
  (list :answers (vector (list :selected (vector "允许一次")))))

(setf eikonal.chat:*user-question-answerer* #'auto-approve-answer)

(defun event-plist (event)
  (list :type (string-downcase (symbol-name (eikonal.harness.native.session:event-type event)))
        :data (eikonal.harness.native.session:event-data event)))

(defun turn-steps (events)
  (loop for event across events
        count (eq (eikonal.harness.native.session:event-type event) :step/start)))

(defun usage-tokens (events)
  (loop for event across events
        for data = (eikonal.harness.native.session:event-data event)
        when (and (eq (eikonal.harness.native.session:event-type event)
                      :assistant/message)
                  (getf data :usage))
          sum (+ (or (getf (getf data :usage) :input-tokens) 0)
                 (or (getf (getf data :usage) :output-tokens) 0))))

(defun usage-rows (events)
  "One row per assistant message: the token usage the provider reported.

DeepSeek reports prompt cache hits separately.  USAGE-TOKENS only adds input +
output, so these rows show whether the per-step prompt/schema constants are being
billed or served from cache.
"
  (loop for event across events
        for data = (eikonal.harness.native.session:event-data event)
        when (and (eq (eikonal.harness.native.session:event-type event)
                      :assistant/message)
                  (getf data :usage))
          collect (let ((usage (getf data :usage)))
                    (list :input (or (getf usage :input-tokens) 0)
                          :output (or (getf usage :output-tokens) 0)
                          :cache-read (or (getf usage :cache-read-tokens) 0)
                          :cache-write (or (getf usage :cache-write-tokens) 0)))))

(defun usage-totals (rows)
  (list :input (reduce #'+ rows :key (lambda (row) (getf row :input)) :initial-value 0)
        :output (reduce #'+ rows :key (lambda (row) (getf row :output)) :initial-value 0)
        :cache-read (reduce #'+ rows :key (lambda (row) (getf row :cache-read)) :initial-value 0)
        :cache-write (reduce #'+ rows :key (lambda (row) (getf row :cache-write)) :initial-value 0)))

(defun collect (agent session status turn-messages &optional error-text)
  (let* ((events (and agent
                      (eikonal.harness.native.session:session-events
                       (eikonal.harness.api.values:agent-session agent)
                       0 nil :decode t)))
         (tools '())
         (tool-calls '())
         (tool-errors 0)
         (turn-end nil))
    (when events
      (loop for event across events
            for type = (eikonal.harness.native.session:event-type event)
            for data = (eikonal.harness.native.session:event-data event)
            do (cond
                 ((eq type :tool/call)
                  (let ((name (princ-to-string (getf data :name)))
                        (arguments (getf data :arguments)))
                    (push name tools)
                    (push (list :name name
                                :arguments (let ((text (if (stringp arguments)
                                                           arguments
                                                           (princ-to-string arguments))))
                                             (if (> (length text) 4000)
                                                 (subseq text 0 4000)
                                                 text)))
                          tool-calls)))
                 ((eq type :tool/result)
                  (when (getf (getf data :message) :is-error)
                    (incf tool-errors)))
                 ((eq type :turn/end)
                  (setf turn-end (getf data :reason))))))
    (list :task *task*
          :mode (string-downcase (symbol-name (mode-keyword *mode-name*)))
          :workspace (namestring (uiop:ensure-directory-pathname *em1-workspace*))
          :status status
          :error error-text
          :elapsed-ms (now-ms)
          :tokens (if events (usage-tokens events) 0)
          :usage-rows (if events (coerce (usage-rows events) 'vector) #())
          :usage-totals (if events (usage-totals (usage-rows events)) '())
          :steps (if events (turn-steps events) 0)
          :tool-count (length tools)
          :tools (coerce (nreverse tools) 'vector)
          :tool-calls (coerce (nreverse tool-calls) 'vector)
          :tool-errors tool-errors
          :turn-end turn-end
          :messages
          (coerce
           (loop for message in turn-messages
                 collect (list :role (string-downcase
                                      (symbol-name (eikonal.chat:chat-message-role message)))
                               :kind (let ((kind (eikonal.chat:chat-message-kind message)))
                                       (if kind
                                           (string-downcase (symbol-name kind))
                                           "text"))
                               :text (or (eikonal.chat:chat-message-text message) "")))
           'vector))))

(let* ((mode (mode-keyword *mode-name*))
       (backend (make-instance 'eikonal.chat.harness:harness.chat.backend
                               :action-space mode
                               :config-overrides
                               (if *script*
                                   (list :provider "scenario" :model "scenario")
                                   (let ((provider (env "EM1_PROVIDER"))
                                         (model (env "EM1_MODEL")))
                                     (append (when provider (list :provider provider))
                                             (when model (list :model model))
                                             (when *read-max-bytes*
                                               (list :read-max-bytes *read-max-bytes*))
                                             (when *pruner-policy*
                                               (list :tool-result-pruner-policy
                                                     *pruner-policy*)))))))
       (anchor (uiop:ensure-directory-pathname *em1-workspace*))
       (session (progn
                  (when (or *resume* *keep-state*)
                    (ignore-errors (eikonal.chat:chat-store-load)))
                  (if *resume*
                      (or (eikonal.chat:find-chat-session anchor)
                          (eikonal.chat:make-chat-session
                           :anchor (namestring anchor) :backend backend))
                      (eikonal.chat:make-chat-session
                       :anchor (namestring anchor) :backend backend))))
       (status :completed)
       (error-text nil)
       (turn-messages nil)
       (agent nil))
  (when (and *resume* session)
    (setf (eikonal.chat:chat-session-backend session) backend))
  ;; The driver creates/restores the chat session directly (not through the
  ;; editor's chat-send path), so register it explicitly: chat-store-save only
  ;; persists registered sessions, and the harness backend session id lives on
  ;; this chat session.  Without this an image restart opened a brand-new chat
  ;; session with no backend id, so the model lost the previous turn.
  (eikonal.chat:register-chat-session session)
  (unwind-protect
       (progn
         (eikonal.chat:chat-backend-open backend session)
         ;; Opening the session must not leave the frame's UI answerer in place.
         (setf eikonal.chat:*user-question-answerer* #'auto-approve-answer)
         (when *script*
           (let* ((deployment
                    (eikonal.chat.harness::ensure-harness-deployment
                     backend session :hold nil))
                  (ctx (getf deployment :ctx)))
             (eikonal.harness.native.llm:llm-register-adapter
              ctx (list "scenario") (make-instance 'scripted-adapter))))
         (setf agent (gethash session (eikonal.chat.harness:harness.chat.backend.agents backend)))
         ;; EM3 experiment: the backend opens agents without an explicit reasoning
         ;; effort, so the provider default (declared "high" in the catalog) is
         ;; used.  Set it on the agent's option plist before the first turn; the
         ;; slot is reader-only, hence SLOT-VALUE.
         (when (and agent *reasoning-effort*)
           (setf (slot-value agent 'eikonal.harness.native.agent::options)
                 (list* :reasoning-effort *reasoning-effort*
                        (eikonal.harness.native.agent:agent-options agent))))
         (handler-case
             (sb-ext:with-timeout *timeout*
               (setf turn-messages
                     (eikonal.chat:chat-backend-send backend session (prompt-text))))
           (sb-ext:timeout ()
             (setf status :timeout
                   error-text (format nil "turn exceeded ~ds" *timeout*))
             (ignore-errors (eikonal.chat:chat-backend-interrupt backend session))
             (sleep 1))
           (error (condition)
             (setf status :error
                   error-text (princ-to-string condition))))
         (let ((result (collect agent session (string-downcase (symbol-name status))
                                turn-messages error-text)))
           (setf *exit-status* (if (eq status :error) 1 0))
           (with-open-file (stream *out* :direction :output :if-exists :supersede
                                        :if-does-not-exist :create
                                        :external-format :utf-8)
             (write-string (eikonal.harness.util.json:json-stringify result) stream)
             (terpri stream))))
    (ignore-errors (eikonal.chat:chat-backend-shutdown backend))
    (ignore-errors (eikonal.chat:chat-backend-close backend session))
    (ignore-errors (eikonal.chat:chat-store-save))
    (unless *keep-state*
      (ignore-errors (uiop:delete-directory-tree
                      (uiop:ensure-directory-pathname *state*) :validate t)))))

(uiop:quit *exit-status*)
