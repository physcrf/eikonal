;;;; harness-recovery.lisp --- HN1.2: harness recovery restarts as chat choices.
;;;;
;;;; The harness signals PROVIDER-REQUEST-FAILED and TURN-BUDGET-EXHAUSTED with
;;;; restarts established at the failure site.  A turn policy is only a decision
;;;; function, so the chat host can answer it by asking the person: the restarts
;;;; active for the condition become the choices, and the chosen restart goes
;;;; back to the harness, which invokes it and records the decision.
;;;;
;;;; Budget exhaustion keeps eikonal's existing "do not stop at the budget"
;;;; behaviour: while the per-send automatic continuation quota remains, the
;;;; policy lets the turn end so RUN-TURN can start the next one.  Once that
;;;; quota is spent (or disabled with EIKONAL_BUDGET_CONTINUE=0), the person is
;;;; asked.  A deployment without a chat UI declines, which is fail-fast.

(in-package #:eikonal.chat.harness)

(defclass chat-recovery-policy (eikonal.harness.api.values:recovery-policy)
  ((delegate :initarg :delegate :reader chat-recovery-policy-delegate)
   (session :initarg :session :reader chat-recovery-policy-session)
   ;; How many automatic continuation turns RUN-TURN may still start for this
   ;; send.  The policy declines a budget restart while one is available, so
   ;; RUN-TURN's existing budget-continue loop still runs unchanged.
   (auto-continue-limit :initarg :auto-continue-limit :initform 0
                        :reader chat-recovery-policy-auto-continue-limit)
   (auto-continue-used :initform 0
                       :accessor chat-recovery-policy-auto-continue-used)
   ;; Once the UI has answered for this send, later budget signals keep asking
   ;; instead of falling back to automatic continuation.
   (ui-engaged :initform nil
               :accessor chat-recovery-policy-ui-engaged-p))
  (:documentation
   "The chat host's recovery policy.

Tool and approval decisions stay with the deployment default.  A model request
failure and a budget exhaustion are answered from the active restarts when the
chat UI can ask; without an answerer the policy declines (fail-fast)."))

(defun make-chat-recovery-policy (session &key (auto-continue-limit 0))
  "Build the chat recovery policy for one send of SESSION."
  (make-instance 'chat-recovery-policy
                 :delegate (eikonal.harness.api:default-recovery-policy)
                 :session session
                 :auto-continue-limit auto-continue-limit))

(defmethod eikonal.harness.api.values:decide-tool-recovery
    ((policy chat-recovery-policy) condition)
  (eikonal.harness.api.values:decide-tool-recovery
   (chat-recovery-policy-delegate policy) condition))

(defmethod eikonal.harness.api.values:decide-approval-recovery
    ((policy chat-recovery-policy) condition)
  (eikonal.harness.api.values:decide-approval-recovery
   (chat-recovery-policy-delegate policy) condition))

(defun recovery-restarts (condition names)
  "The restarts of CONDITION whose names are in NAMES, most recent first."
  (loop for restart in (compute-restarts condition)
        for name = (restart-name restart)
        when (and name (member (symbol-name name) names :test #'string-equal))
          collect restart))

(defun recovery-restart-description (restart)
  "The restart's own report, as the choice's description."
  ;; swallow-ok: restart 的 :report 只是选项说明；它自己出错时退回空描述，不能盖掉原始失败
  (let ((report (ignore-errors (princ-to-string restart))))
    (if (and (stringp report) (plusp (length report)))
        report
        "")))

(defun recovery-question-selection (answer)
  "The selected option label in ANSWER, or NIL."
  (let* ((answers (and answer (getf answer :answers)))
         (first (and answers (plusp (length answers)) (aref answers 0)))
         (selected (and first (getf first :selected))))
    (cond ((and (vectorp selected) (plusp (length selected))) (aref selected 0))
          ((and (listp selected) selected) (first selected))
          ((stringp selected) selected)
          (t nil))))

(defun ask-recovery-question (policy condition question choices)
  "Ask the chat UI to choose one of CHOICES for CONDITION.

CHOICES is a list of plists with `:LABEL', `:DESCRIPTION', and `:VALUE'.  The
answer is the selected choice's VALUE, or `:DECLINED' when the person answers
without choosing or the question cannot be shown.  `:UNAVAILABLE' means this
home has no answerer configured at all."
  (let ((answerer chat:*user-question-answerer*))
    (if (or (null answerer) (null choices))
        :unavailable
        (let* ((options
                 (coerce
                  (loop for choice in choices
                        collect (list :label (getf choice :label)
                                      :description (or (getf choice :description) "")))
                  'vector))
               (request
                 (list :questions
                       (vector (list :id "turn-recovery"
                                     :header "恢复选择"
                                     :question question
                                     :detail (format nil "~a" condition)
                                     :options options)))))
          (handler-case
              (let* ((answer (funcall answerer request
                                      (chat-recovery-policy-session policy)
                                      nil))
                     (selected (recovery-question-selection answer))
                     (match (and selected
                                 (find selected choices
                                       :key (lambda (choice)
                                              (getf choice :label))
                                       :test #'string=))))
                (if match
                    (getf match :value)
                    :declined))
            (error (condition)
              ; swallow-ok: 提问界面失败按用户放弃处理；不能用 UI 错误替换原始模型失败
              (declare (ignore condition))
              :declined))))))

(defun budget-recovery-extension (condition)
  "Answer (VALUES LIMITS DESCRIPTION) for continuing CONDITION's turn."
  (let* ((reason (eikonal.harness.api.values:turn-budget-exhausted-reason condition))
         (budget (getf reason :budget))
         (limit (getf reason :limit))
         (used (getf reason :used))
         (elapsed (getf reason :elapsed)))
    (case budget
      (:max-steps
       (let ((new-limit (+ (or limit 0) 20)))
         (values (list :max-steps new-limit)
                 (format nil "再加 20 步，新上限 ~a" new-limit))))
      (:max-tokens
       (let ((new-limit (+ (or used 0) 10000)))
         (values (list :max-tokens new-limit)
                 (format nil "再加 10000 tokens，新上限 ~a" new-limit))))
      (:max-wall-ms
       (let ((new-limit (+ (or elapsed 0) 60000)))
         (values (list :max-wall-ms new-limit)
                 (format nil "再加 60 秒，新上限 ~a 毫秒" new-limit))))
      (:max-cost
       (let ((new-limit (* (or used 0.0) 2.0)))
         (values (list :max-cost new-limit)
                 (format nil "成本上限加倍，新上限 ~a" new-limit))))
      (t
       (values nil "继续本回合")))))

(defmethod eikonal.harness.api.values:decide-model-request-recovery
    ((policy chat-recovery-policy) condition &optional attempt)
  (declare (ignore attempt))
  (let ((restarts (recovery-restarts condition '("RETRY-MODEL-REQUEST"))))
    (if (or (null chat:*user-question-answerer*) (null restarts))
        nil
        (case (ask-recovery-question
               policy condition
               "模型请求失败。要重试还是先结束这一回合？"
               (append
                (loop for restart in restarts
                      collect (list :label "重试模型请求"
                                    :description (recovery-restart-description restart)
                                    :value :retry))
                (list (list :label "结束回合（按失败收尾）"
                            :description "不采用 restart，保留 fail-fast 的默认结果。"
                            :value :decline))))
          (:retry :retry)
          (t nil)))))

(defmethod eikonal.harness.api.values:decide-turn-budget-recovery
    ((policy chat-recovery-policy) condition &optional attempt)
  (declare (ignore attempt))
  (cond
    ((null chat:*user-question-answerer*) nil)
    ;; Keep the existing automatic continuation in charge while this send still
    ;; has quota: declining the restart makes the turn end with :budget and
    ;; RUN-TURN starts the next segment.
    ((and (not (chat-recovery-policy-ui-engaged-p policy))
          (< (chat-recovery-policy-auto-continue-used policy)
             (chat-recovery-policy-auto-continue-limit policy)))
     (incf (chat-recovery-policy-auto-continue-used policy))
     nil)
    (t
     (setf (chat-recovery-policy-ui-engaged-p policy) t)
     (let ((restarts (recovery-restarts condition '("CONTINUE-TURN"))))
       (if (null restarts)
           nil
           (multiple-value-bind (limits description)
               (budget-recovery-extension condition)
             (case (ask-recovery-question
                    policy condition
                    "回合预算已用尽。要继续本回合还是让它结束？"
                    (append
                     (loop for restart in restarts
                           collect (list :label (format nil "继续本回合（~a）" description)
                                         :description (recovery-restart-description restart)
                                         :value :continue))
                     (list (list :label "结束回合（保持预算耗尽）"
                                 :description "不采用 restart，保留 fail-fast 的默认结果。"
                                 :value :decline))))
               (:continue (values :continue limits))
               (t nil))))))))
