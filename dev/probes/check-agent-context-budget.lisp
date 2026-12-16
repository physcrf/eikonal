;;; check-agent-context-budget.lisp --- the agent is told its real context budget.
;;;
;;;   sbcl --non-interactive --disable-debugger --load dev/probes/check-agent-context-budget.lisp
;;;
;;; The failing Eikonal session at 2026-12-16 guessed a ~200k context limit and ended
;;; its turn with a ticket instead of applying a located fix.  This probe pins the
;;; corrective contract:
;;;   - the runtime snapshot reports the real window and usage, not a guessed budget;
;;;   - the self-development prompt says compaction is automatic and a ticket is not
;;;     a fix once the cause is located.
(cl:in-package #:cl-user)

(defparameter *root*
  (merge-pathnames "../../" (uiop:pathname-directory-pathname *load-truename*)))
(defparameter *state*
  (merge-pathnames "eikonal-agent-context-budget-probe/" (uiop:temporary-directory)))
(defparameter *workspace* (merge-pathnames "workspace/" *state*))
(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *workspace*)

(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
      (uiop:getenv "EIKONAL_RUN") "0"
      (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*)
      (uiop:getenv "DSH_HOME") (namestring (merge-pathnames "dsh/" *state*)))

(load (merge-pathnames "dev/bootstrap.lisp" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defclass capture-adapter (eikonal.harness.native.llm:llm-adapter)
  ((last-options :initform nil :accessor capture-adapter-last-options)))

(defmethod eikonal.harness.native.llm:adapter-stream
    ((adapter capture-adapter) options &key on-chunk)
  (declare (ignore on-chunk))
  (setf (capture-adapter-last-options adapter) options)
  (vector (list :type :block-start :index 0 :block-type :text)
          (list :type :text-delta :index 0 :text "OK")
          (list :type :block-end :index 0 :block (list :type :text :text "OK"))
          (list :type :usage :usage (list :input-tokens 1 :output-tokens 1))
          (list :type :finish :reason (list :kind :stop))))

(defun message-text (message)
  (let ((content (eikonal.harness.native.llm:message-content message)))
    (with-output-to-string (out)
      (loop for block across content
            do (let ((text (getf block :text)))
                 (when (stringp text) (write-string text out)))))))

(defun system-text (options)
  (let ((messages (getf options :messages)))
    (or (loop for message across messages
              when (eq (eikonal.harness.native.llm:message-role message) :system)
                return (message-text message))
        "")))

(defun prompt-has (needle prompt)
  (and (search needle prompt) t))

;;; --- prompt contract ---
(let* ((dev (format nil "~{~a~%~%~}" (eikonal.chat.harness::mode-prompt-texts
                                      :runtime-dev)))
       (standard (format nil "~{~a~%~%~}"
                         (eikonal.chat.harness::mode-prompt-texts :standard)))
       (editor-read (format nil "~{~a~%~%~}"
                            (eikonal.chat.harness::mode-prompt-texts :editor-read))))
  (check "self-dev prompt 给出真实上下文预算规则"
         (and (prompt-has "Context budget is reported, not guessed" dev)
              (prompt-has "Automatic compaction may prune older context" dev)
              (prompt-has "Do not end the turn or ask to continue" dev)))
  (check "self-dev prompt 明确 ticket/定位不是修复"
         (and (prompt-has "a ticket, a localization, or a plan is not a fix" dev)
              (prompt-has "apply the minimal edit and run the acceptance check" dev)))
  (check "standard prompt 也有上下文规则但不带自开发 ticket 约束"
         (and (prompt-has "Context budget is reported, not guessed" standard)
              (null (search "a ticket, a localization, or a plan is not a fix"
                            standard))))
  (check "read-only prompt 不被告知去改代码"
         (and (null (search "Context budget is reported, not guessed" editor-read))
              (null (search "apply the minimal edit" editor-read)))))

;;; --- runtime snapshot reports the window and the previous request's usage ---
(let* ((backend (make-instance 'eikonal.chat.harness:harness.chat.backend
                               :action-space :runtime-dev
                               :config-overrides (list :provider "scenario"
                                                       :model "scenario")))
       (session (eikonal.chat:make-chat-session
                 :anchor (namestring *workspace*) :backend backend)))
  (unwind-protect
       (progn
         (eikonal.chat:chat-backend-open backend session)
         (let* ((deployment
                  (eikonal.chat.harness::ensure-harness-deployment
                   backend session :hold nil))
                (ctx (getf deployment :ctx))
                (adapter (make-instance 'capture-adapter)))
           (eikonal.harness.native.llm:llm-register-adapter
            ctx (list "scenario") adapter)
           (eikonal.chat:chat-backend-send backend session "say OK")
           (let* ((agent (gethash session
                                  (eikonal.chat.harness:harness.chat.backend.agents
                                   backend)))
                  (harness-session
                    (eikonal.harness.api.values:agent-session agent)))
             ;; The scenario adapter does not report a route context window; add
             ;; the same :request/context event a real provider emits.
             (eikonal.harness.api.values:session-append
              harness-session :request/context
              (list :provider "scenario" :model "scenario"
                    :context-window 1000000))
             (check "快照从会话事件读出窗口和上一条用量"
                    (let ((line (eikonal.chat.harness::%snapshot-context-line agent)))
                      (and line
                           (search "context used " line)
                           (search "/1000000" line)
                           (search " left)" line)
                           t))
                    (eikonal.chat.harness::%snapshot-context-line agent))
             (eikonal.chat:chat-backend-send backend session "say OK again")
             (let* ((prompt (system-text (capture-adapter-last-options adapter)))
                    (context-line
                      (loop for line in (uiop:split-string prompt
                                                           :separator '(#\Newline))
                            when (search "- context " line)
                              do (return line))))
               (check "snapshot 报告真实窗口/用量，而不是未知预算"
                      (and context-line
                           (search "context used " context-line)
                           (search " left)" context-line))
                      context-line)
               (check "snapshot 仍以 Runtime snapshot 开头"
                      (prompt-has "Runtime snapshot:" prompt))
               (check "context 行在快照内并占据顶部"
                      (let ((snapshot (search "Runtime snapshot:" prompt))
                            (context (or (search "- context " prompt) -1)))
                        (and snapshot context (< snapshot context) t)))))))
    (ignore-errors (eikonal.chat:chat-backend-shutdown backend))
    (ignore-errors (eikonal.chat:chat-backend-close backend session))))

(ignore-errors (uiop:delete-directory-tree *state* :validate t))
(format t "~&@@@ AGENT-CONTEXT-BUDGET：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
