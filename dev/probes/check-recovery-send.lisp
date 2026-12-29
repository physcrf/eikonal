;;; check-recovery-send.lisp --- HN1.2 end-to-end chat recovery.
;;;
;;;   sbcl --non-interactive --disable-debugger --load dev/probes/check-recovery-send.lisp
;;;
;;; Drives the real chat backend with a scripted adapter:
;;;   - a provider failure is offered the RETRY-MODEL-REQUEST restart, the
;;;     answerer selects it, the request succeeds, and the session records the
;;;     decision as `:turn/recovery';
;;;   - a repair turn whose step budget is exhausted with EIKONAL_BUDGET_CONTINUE=0
;;;     is offered CONTINUE-TURN, selected from the compute-restarts choices, and
;;;     finishes in the same turn.
;;;
;;; No model and no network.
(cl:in-package #:cl-user)

(defparameter *root*
  (merge-pathnames "../../" (uiop:pathname-directory-pathname *load-truename*)))
(defparameter *state*
  (merge-pathnames "eikonal-recovery-send-probe/" (uiop:temporary-directory)))
(defparameter *workspace* (merge-pathnames "workspace/" *state*))
(defparameter *workspace-repair* (merge-pathnames "workspace-repair/" *state*))

(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *workspace*)
(ensure-directories-exist *workspace-repair*)

(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
      (uiop:getenv "EIKONAL_RUN") "0"
      (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*)
      (uiop:getenv "DSH_HOME") (namestring (merge-pathnames "dsh/" *state*))
      (uiop:getenv "EIKONAL_BUDGET_CONTINUE") "0"
      (uiop:getenv "EIKONAL_REPAIR_MAX_STEPS") "1")
(sb-posix:unsetenv "EIKONAL_REPAIR_MAX_TOKENS")
(sb-posix:unsetenv "EIKONAL_REPAIR_MAX_WALL_MS")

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

(defclass failing-once-adapter (eikonal.harness.native.llm:llm-adapter)
  ((calls :initform 0 :accessor failing-once-adapter-calls)
   (failures :initarg :failures :initform 1 :accessor failing-once-adapter-failures)))

(defmethod eikonal.harness.native.llm:adapter-stream
    ((adapter failing-once-adapter) options &key on-chunk)
  (declare (ignore options on-chunk))
  (incf (failing-once-adapter-calls adapter))
  (when (plusp (failing-once-adapter-failures adapter))
    (decf (failing-once-adapter-failures adapter))
    (error "probe provider failure"))
  (vector (list :type :block-start :index 0 :block-type :text)
          (list :type :text-delta :index 0 :text "OK")
          (list :type :block-end :index 0 :block (list :type :text :text "OK"))
          (list :type :usage :usage (list :input-tokens 1 :output-tokens 1))
          (list :type :finish :reason (list :kind :stop))))

(defclass step-adapter (eikonal.harness.native.llm:llm-adapter)
  ((calls :initform 0 :accessor step-adapter-calls)))

(defmethod eikonal.harness.native.llm:adapter-stream
    ((adapter step-adapter) options &key on-chunk)
  (declare (ignore options on-chunk))
  (incf (step-adapter-calls adapter))
  (if (= (step-adapter-calls adapter) 1)
      (let ((arguments "{\"pattern\":\"*\"}"))
        (vector (list :type :block-start :index 0 :block-type :tool-call)
                (list :type :tool-call-delta :index 0
                      :id "c1" :name "glob" :arguments-delta arguments)
                (list :type :block-end :index 0
                      :block (list :type :tool-call :id "c1" :name "glob"
                                   :arguments arguments))
                (list :type :usage :usage (list :input-tokens 1 :output-tokens 1))
                (list :type :finish :reason (list :kind :tool-calls))))
      (vector (list :type :block-start :index 0 :block-type :text)
              (list :type :text-delta :index 0 :text "done")
              (list :type :block-end :index 0 :block (list :type :text :text "done"))
              (list :type :usage :usage (list :input-tokens 1 :output-tokens 1))
              (list :type :finish :reason (list :kind :stop)))))

(defun choosing-answerer (prefix asked)
  "An answerer that records REQUEST in ASKED and selects the option whose
label starts with PREFIX."
  (lambda (request session abort-p)
    (declare (ignore session abort-p))
    (setf (car asked) (list request))
    (let* ((questions (getf request :questions))
           (question (aref questions 0))
           (option (find-if (lambda (option)
                              (search prefix (getf option :label)))
                            (getf question :options))))
      (check "提问选项里有预期的选择"
             (not (null option))
             (format nil "options=~s"
                     (map 'list (lambda (o) (getf o :label))
                          (getf question :options))))
      (list :answers
            (vector (list :id (getf question :id)
                          :selected (vector (getf option :label))))))))

(defun harness-events (backend session)
  "The harness session events behind chat SESSION."
  (let* ((agent (gethash session
                         (eikonal.chat.harness:harness.chat.backend.agents backend)))
         (harness-session (eikonal.harness.api.values:agent-session agent)))
    (eikonal.harness.api.values:session-events harness-session)))

(defun recovery-event (backend session)
  (find :turn/recovery (harness-events backend session)
        :key (lambda (event)
               (eikonal.harness.api.values:event-type event))))

(defun harness-event-types (backend session)
  (map 'list (lambda (event) (eikonal.harness.api.values:event-type event))
       (harness-events backend session)))

;;; --- model request failure: retry from the offered restart -----------------

(let* ((backend (make-instance 'eikonal.chat.harness:harness.chat.backend
                               :action-space :runtime-dev
                               :config-overrides (list :provider "scenario"
                                                       :model "scenario")))
       (session (eikonal.chat:make-chat-session
                 :anchor (namestring *workspace*) :backend backend))
       (asked (list nil)))
  (unwind-protect
       (progn
         (eikonal.chat:chat-backend-open backend session)
         (let* ((deployment
                  (eikonal.chat.harness::ensure-harness-deployment
                   backend session :hold nil))
                (ctx (getf deployment :ctx))
                (adapter (make-instance 'failing-once-adapter)))
           (eikonal.harness.native.llm:llm-register-adapter
            ctx (list "scenario") adapter)
           (let ((eikonal.chat:*user-question-answerer*
                   (choosing-answerer "重试模型请求" asked)))
             (eikonal.chat:chat-backend-send
              backend session "say OK"
              :on-message (lambda (message) (declare (ignore message)))))
           ;; Session-title generation may use the same route; count only the
           ;; turn's own requests.
           (let ((title-requests
                   (count :session/title-llm-request
                          (harness-event-types backend session))))
             (check "模型失败：适配器被重试（回合内两次请求）"
                    (= 2 (- (failing-once-adapter-calls adapter)
                            title-requests))
                    (format nil "calls=~a title=~a"
                            (failing-once-adapter-calls adapter)
                            title-requests)))
           (let* ((request (car (car asked)))
                  (question (and request
                                 (aref (getf request :questions) 0)))
                  (option (and question
                               (find-if
                                (lambda (option)
                                  (search "重试模型请求" (getf option :label)))
                                (getf question :options)))))
             (check "模型失败：提问请求能画成面板卡片"
                    (let ((text (eikonal.editor.chat:question-card-text request)))
                      (and (stringp text)
                           (search "模型请求失败" text)
                           t))
                    (and request
                         (eikonal.editor.chat:question-card-text request)))
             (check "模型失败：面板能读出两个选项"
                    (equal '("重试模型请求" "结束回合（按失败收尾）")
                           (eikonal.editor.chat:option-labels question)))
             (check "模型失败：选项描述来自 harness 的 restart report"
                    (and option
                         (search "Retry the model request from the top of the llm/stream waterfall."
                                 (or (getf option :description) ""))
                         t)
                    (and option (getf option :description))))
           (let ((event (recovery-event backend session)))
             (check "模型失败：session 记下 RETRY-MODEL-REQUEST"
                    (and event
                         (equal "model-request"
                                (getf (eikonal.harness.api.values:event-data event)
                                      :kind))
                         (equal "RETRY-MODEL-REQUEST"
                                (getf (eikonal.harness.api.values:event-data event)
                                      :decision))
                         t)
                    (and event (eikonal.harness.api.values:event-data event))))))
    (ignore-errors (eikonal.chat:chat-backend-shutdown backend))))

;;; --- budget exhaustion: continue from the offered restart ------------------

(let* ((backend (make-instance 'eikonal.chat.harness:harness.chat.backend
                               :action-space :repair
                               :config-overrides (list :provider "scenario"
                                                       :model "scenario")))
       (session (eikonal.chat:make-chat-session
                 :anchor (namestring *workspace-repair*) :backend backend))
       (asked (list nil)))
  (unwind-protect
       (progn
         (eikonal.chat:chat-backend-open backend session)
         (let* ((deployment
                  (eikonal.chat.harness::ensure-harness-deployment
                   backend session :hold nil))
                (ctx (getf deployment :ctx))
                (adapter (make-instance 'step-adapter)))
           (eikonal.harness.native.llm:llm-register-adapter
            ctx (list "scenario") adapter)
           (let ((eikonal.chat:*user-question-answerer*
                   (choosing-answerer "继续本回合" asked)))
             (eikonal.chat:chat-backend-send
              backend session "say OK"))
           (check "预算：续跑后运行了两个 step"
                  (= 2 (count :step/start
                              (harness-event-types backend session)))
                  (format nil "calls=~a steps=~a"
                          (step-adapter-calls adapter)
                          (count :step/start
                                 (harness-event-types backend session))))
           (let* ((request (car (car asked)))
                  (question (and request
                                 (aref (getf request :questions) 0)))
                  (option (and question
                               (find-if
                                (lambda (option)
                                  (search "继续本回合" (getf option :label)))
                                (getf question :options)))))
             (check "预算：提问请求能画成面板卡片"
                    (let ((text (eikonal.editor.chat:question-card-text request)))
                      (and (stringp text)
                           (search "回合预算已用尽" text)
                           t))
                    (and request
                         (eikonal.editor.chat:question-card-text request)))
             (check "预算：面板能读出两个选项"
                    (equal '("继续本回合（再加 20 步，新上限 21）"
                             "结束回合（保持预算耗尽）")
                           (eikonal.editor.chat:option-labels question)))
             (check "预算：选项描述来自 harness 的 restart report"
                    (and option
                         (search "Continue the turn past its exhausted budget."
                                 (or (getf option :description) ""))
                         t)
                    (and option (getf option :description))))
           (let ((event (recovery-event backend session)))
             (check "预算：session 记下 CONTINUE-TURN"
                    (and event
                         (equal "turn-budget"
                                (getf (eikonal.harness.api.values:event-data event)
                                      :kind))
                         (equal "CONTINUE-TURN"
                                (getf (eikonal.harness.api.values:event-data event)
                                      :decision))
                         t)
                    (and event (eikonal.harness.api.values:event-data event))))))
    (ignore-errors (eikonal.chat:chat-backend-shutdown backend))))

(ignore-errors (uiop:delete-directory-tree *state* :validate t))

(format t "~&@@@ 恢复发送：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
