;;; check-recovery-policy.lisp --- HN1.2 eikonal-side recovery choices.
;;;
;;;   sbcl --non-interactive --disable-debugger --load dev/probes/check-recovery-policy.lisp
;;;
;;; Drives the chat recovery policy directly inside the dynamic extent that owns
;;; the restarts, with a fake question answerer in the place of the GUI.  It pins
;;; the eikonal-side contract: choices come from COMPUTE-RESTARTS, the selected
;;; restart becomes the policy decision, no answerer means fail-fast, and the
;;; existing automatic budget continuation still gets its turns before the
;;; person is asked.

(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&~:[FAIL~;ok  ~] ~a~@[ — ~a~]~%" ok name detail))

(defun model-decision (policy)
  "Call POLICY's model-request decision inside a RETRY-MODEL-REQUEST restart."
  (let ((outcome nil))
    (handler-bind
        ((eikonal.harness.api.values:provider-request-failed
           (lambda (condition)
             (setf outcome
                   (multiple-value-list
                    (eikonal.harness.api.values:decide-model-request-recovery
                     policy condition))))))
      (restart-case
          (progn
            (signal 'eikonal.harness.api.values:provider-request-failed
                    :provider "test" :model "test"
                    :failure '(:code "TIMEOUT" :message "probe")
                    :attempt 0)
            nil)
        (eikonal.harness.api.values:retry-model-request ()
          :report "Test retry report"
          :retried)))
    outcome))

(defun budget-decision (policy reason)
  "Call POLICY's budget decision inside a CONTINUE-TURN restart."
  (let ((outcome nil))
    (handler-bind
        ((eikonal.harness.api.values:turn-budget-exhausted
           (lambda (condition)
             (setf outcome
                   (multiple-value-list
                    (eikonal.harness.api.values:decide-turn-budget-recovery
                     policy condition))))))
      (restart-case
          (progn
            (signal 'eikonal.harness.api.values:turn-budget-exhausted
                    :agent nil :turn 1 :reason reason)
            nil)
        (eikonal.harness.api.values:continue-turn
            (&key max-steps max-tokens max-cost max-wall-ms)
          :report "Test continue report"
          (declare (ignore max-steps max-tokens max-cost max-wall-ms))
          :continued)))
    outcome))

(defun selecting-answerer (label asked)
  "An answerer that records the request in ASKED and selects LABEL."
  (lambda (request session abort-p)
    (declare (ignore session abort-p))
    (setf (car asked) (list request))
    (list :answers
          (vector (list :id (getf (aref (getf request :questions) 0) :id)
                        :selected (vector label))))))

(defun question-options (request)
  "The first question's options in REQUEST."
  (let* ((questions (getf request :questions))
         (question (aref questions 0)))
    (getf question :options)))

(defun option-with-label (request label)
  (find label (question-options request)
        :key (lambda (option) (getf option :label))
        :test #'string=))

(defun declined-p (values)
  "True when a decision returned exactly one NIL value."
  (and (= (length values) 1) (null (first values))))

;;; --- model request failure -------------------------------------------------

(let* ((asked (list nil))
       (policy (eikonal.chat.harness::make-chat-recovery-policy
                nil :auto-continue-limit 0)))
  (let ((eikonal.chat:*user-question-answerer*
          (selecting-answerer "重试模型请求" asked)))
    (let ((outcome (model-decision policy)))
      (check "模型失败：选择重试得到 :RETRY" (equal outcome '(:retry)) outcome)))
  (let ((request (car (car asked))))
    (check "模型失败：真的问了界面" (not (null request)))
    (check "模型失败：选项来自 compute-restarts 的 retry"
           (not (null (option-with-label request "重试模型请求"))))
    (let ((option (option-with-label request "重试模型请求")))
      (check "模型失败：选项描述是 restart report"
             (and option
                  (search "Test retry report"
                          (or (getf option :description) ""))
                  t))))
  (let ((eikonal.chat:*user-question-answerer*
          (selecting-answerer "结束回合（按失败收尾）" asked)))
    (check "模型失败：选择结束 → 不采用 restart"
           (declined-p (model-decision policy))))
  (let ((eikonal.chat:*user-question-answerer* nil))
    (check "模型失败：没有界面 → 默认 fail-fast"
           (declined-p (model-decision policy)))))

;;; --- turn budget exhaustion ------------------------------------------------

(let* ((asked (list nil))
       (policy (eikonal.chat.harness::make-chat-recovery-policy
                nil :auto-continue-limit 1))
       (reason '(:kind :budget :budget :max-steps :limit 40))
       (count 0)
       (answerer (lambda (request session abort-p)
                   (declare (ignore session abort-p))
                   (incf count)
                   (setf (car asked) (list request))
                   (list :answers
                         (vector (list :id "turn-recovery"
                                       :selected
                                       (vector "继续本回合（再加 20 步，新上限 60）")))))))
  (let ((eikonal.chat:*user-question-answerer* answerer))
    (check "预算：自动续跑额度内不提问"
           (declined-p (budget-decision policy reason)))
    (check "预算：额度内没有问界面" (zerop count))
    (let ((outcome (budget-decision policy reason)))
      (check "预算：额度用完问界面并给出续跑上限"
             (equal outcome '(:continue (:max-steps 60)))
             outcome))
    (check "预算：界面被调用一次" (= count 1)))
  (let* ((request (car (car asked)))
         (option (option-with-label request "继续本回合（再加 20 步，新上限 60）")))
    (check "预算：选项来自 compute-restarts 的 continue"
           (not (null option)))
    (check "预算：选项描述是 restart report"
           (and option
                (search "Test continue report"
                        (or (getf option :description) ""))
                t))))

(let* ((policy (eikonal.chat.harness::make-chat-recovery-policy
                nil :auto-continue-limit 0))
       (eikonal.chat:*user-question-answerer*
         (selecting-answerer "结束回合（保持预算耗尽）" (list nil))))
  (check "预算：选择结束 → 不采用 restart"
         (declined-p (budget-decision policy
                                      '(:kind :budget :budget :max-steps :limit 40)))))

(let ((policy (eikonal.chat.harness::make-chat-recovery-policy
               nil :auto-continue-limit 0)))
  (let ((eikonal.chat:*user-question-answerer* nil))
    (check "预算：没有界面 → 默认 fail-fast"
           (declined-p (budget-decision policy
                                        '(:kind :budget :budget :max-steps :limit 40))))))

(format t "~&@@@ 恢复策略：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
