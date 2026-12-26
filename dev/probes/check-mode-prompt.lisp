;;; check-mode-prompt.lisp --- EM1 S1: the eikonal mode prompt is installed.
;;;
;;;   sbcl --non-interactive --disable-debugger --load dev/probes/check-mode-prompt.lisp
;;;
;;; Boots one standard deployment without a window, creates an agent through the
;;; chat backend, runs one scripted turn, and reads the system prompt the model
;;; would receive.  It asserts:
;;;   - the global `DeepSeek Harness' identity is shadowed, not merely followed
;;;     by a persona;
;;;   - routing / evidence / self-hosting sections are present once each and in
;;;     that order before the tool guidance;
;;;   - the default persona no longer repeats the routing list.
;;;
;;; No model and no network: the adapter replays one text answer.
(cl:in-package #:cl-user)

(defparameter *root*
  (merge-pathnames "../../" (uiop:pathname-directory-pathname *load-truename*)))
(defparameter *state*
  (merge-pathnames "eikonal-mode-prompt-probe/" (uiop:temporary-directory)))
(defparameter *workspace*
  (merge-pathnames "workspace/" *state*))
(defparameter *workspace-repair*
  (merge-pathnames "workspace-repair/" *state*))
(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *workspace*)
(ensure-directories-exist *workspace-repair*)

(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
      (uiop:getenv "EIKONAL_RUN") "0"
      (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*)
      (uiop:getenv "DSH_HOME") (namestring (merge-pathnames "dsh/" *state*)))

(load (merge-pathnames "dev/bootstrap.lisp" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(sb-posix:unsetenv "EIKONAL_REPAIR_MAX_STEPS")
(sb-posix:unsetenv "EIKONAL_REPAIR_MAX_TOKENS")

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

(defun count-occurrences (needle haystack)
  (loop with start = 0
        for at = (search needle haystack :start2 start)
        while at
        do (setf start (+ at (length needle)))
        count 1))

(let* ((backend (make-instance 'eikonal.chat.harness:harness.chat.backend
                               :action-space :runtime-dev
                               :config-overrides (list :provider "scenario"
                                                       :model "scenario")))
       (session (eikonal.chat:make-chat-session
                 :anchor (namestring *workspace*) :backend backend)))
  (unwind-protect
       (progn
         (eikonal.chat:chat-backend-open backend session)
         (check "首回合前状态栏默认身份是 eikonal工程师"
                (equal "eikonal工程师"
                       (getf (eikonal.chat:chat-backend-status backend session)
                             :identity)))
         (let* ((deployment
                  (eikonal.chat.harness::ensure-harness-deployment backend session :hold nil))
                (ctx (getf deployment :ctx))
                (adapter (make-instance 'capture-adapter)))
           (eikonal.harness.native.llm:llm-register-adapter ctx (list "scenario") adapter)
           (eikonal.chat:chat-backend-send backend session "say OK")
           (let* ((options (capture-adapter-last-options adapter))
                  (prompt (system-text options)))
             (format t "~&@@@ prompt length: ~d~%" (length prompt))
             (check "身份不再说 DeepSeek Harness"
                    (null (search "You are an AI agent powered by DeepSeek Harness" prompt)))
             (check "身份是 Eikonal 的 agent"
                    (and (search "You are Eikonal's agent" prompt) t))
             (check "Eikonal 工程师 persona 还在"
                    (and (search "You are an Eikonal engineer developing the Eikonal editor itself"
                                 prompt)
                         t))
             (check "routing 段只出现一次"
                    (= 1 (count-occurrences "Route by question type" prompt)))
             (check "evidence 段只出现一次"
                    (= 1 (count-occurrences "Before you say a bug is fixed" prompt)))
             (check "self-hosting 段只出现一次"
                    (= 1 (count-occurrences "You are editing the running image" prompt)))
             (check "旧 persona 的 routing 清单已删"
                    (null (search "For the agent's tool surface, call" prompt)))
             (check "instrumentation 段只出现一次"
                    (= 1 (count-occurrences "Instrumentation is not a second project"
                                            prompt)))
             (check "禁止临时诊断脚本（含 /tmp）"
                    (and (search "Never create or edit a scratch file" prompt) t)
                    (and (search "including under /tmp" prompt) t))
             (check "40 次调用是「不能复现」的预算，不是「修不好」"
                    (and (search "cannot be reproduced after 40 tool calls" prompt) t))
             (check "40 次调用不再让人「停下并汇报」"
                    (and (search "do not stop or end the turn" prompt) t)
                    (and (null (search "stop and report what you know" prompt)) t))
             (check "repair 不再说 patch one cause, and stop"
                    (null (search "patch one cause, and stop" prompt)))
             (let ((identity (search "You are Eikonal's agent" prompt))
                   (routing (search "Route by question type" prompt))
                   (evidence (search "Before you say a bug is fixed" prompt))
                   (hosting (search "You are editing the running image" prompt))
                   (tool-read (search "Use the read tool" prompt)))
               (check "四段顺序：identity < routing < evidence < self-hosting < tool guidance"
                      (and identity routing evidence hosting tool-read
                           (< identity routing evidence hosting tool-read))
                      (format nil "~s" (list identity routing evidence hosting tool-read))))
             (check "prompt 里没有重复的 identity 段"
                    (= 1 (count-occurrences "You are Eikonal's agent" prompt))))))
    (ignore-errors (eikonal.chat:chat-backend-shutdown backend))
    (ignore-errors (eikonal.chat:chat-backend-close backend session))))

;;; --- :repair is a real mode: prompt stop rule + narrow platform surface ----
(let* ((backend (make-instance 'eikonal.chat.harness:harness.chat.backend
                               :action-space :repair
                               :config-overrides (list :provider "scenario"
                                                       :model "scenario")))
       (session (eikonal.chat:make-chat-session
                 :anchor (namestring *workspace-repair*) :backend backend)))
  (unwind-protect
       (progn
         (eikonal.chat:chat-backend-open backend session)
         (let* ((deployment
                  (eikonal.chat.harness::ensure-harness-deployment backend session :hold nil))
                (ctx (getf deployment :ctx))
                (adapter (make-instance 'capture-adapter)))
           (eikonal.harness.native.llm:llm-register-adapter ctx (list "scenario") adapter)
           (eikonal.chat:chat-backend-send backend session "say OK")
           (let* ((prompt (system-text (capture-adapter-last-options adapter)))
                  (agent (gethash session
                                  (eikonal.chat.harness:harness.chat.backend.agents backend))))
             (check "repair prompt 有停手规则"
                    (and (search "Repair mode: fix one reported bug" prompt) t))
             (check "repair prompt 仍有 evidence 段"
                    (and (search "Before you say a bug is fixed" prompt) t))
             (check "repair 的「失败一次」不是「不能复现」"
                    (and (search "A failed fix is not a failure to reproduce" prompt) t))
             (check "repair 允许 run-test"
                    (and agent
                         (eikonal.chat.harness::action-space-tool-allowed-p
                          agent "run-test")))
             (check "repair 允许 run-probe"
                    (and agent
                         (eikonal.chat.harness::action-space-tool-allowed-p
                          agent "run-probe")))
             (check "repair 拒绝 lisp-build"
                    (and agent
                         (not (eikonal.chat.harness::action-space-tool-allowed-p
                               agent "lisp-build"))))
             (check "repair 拒绝 eval"
                    (and agent
                         (not (eikonal.chat.harness::action-space-tool-allowed-p
                               agent "eval"))))
             (check "repair 允许 repair-verify（EM3 S2）"
                    (and agent
                         (eikonal.chat.harness::action-space-tool-allowed-p
                          agent "repair-verify")))
             (check "repair-verify 已注册到可见工具面"
                    (and agent
                         (member "repair-verify"
                                 (eikonal.chat.harness::agent-visible-tool-names agent)
                                 :test #'equal)))
             (check "顺序 workflow 工具来自 harness 并可见"
                    (and agent
                         (member "workflow"
                                 (eikonal.chat.harness::agent-visible-tool-names agent)
                                 :test #'equal)))
             (check "runtime-snapshot 段在 prompt 里（EM3 S1）"
                    (and (search "Runtime snapshot:" prompt) t))
             (check "snapshot 列出 repair 的允许集"
                    (and (search "tools repair:" prompt) t))
             (check "repair 默认预算 40 steps / 5 分钟一段 / token cap off"
                    (equal (eikonal.chat.harness::repair-turn-budgets :repair)
                           '(:max-steps 40 :max-tokens nil :max-wall-ms 300000)))
             (check "runtime-dev 不设预算"
                    (null (eikonal.chat.harness::repair-turn-budgets :runtime-dev))))))
    (ignore-errors (eikonal.chat:chat-backend-shutdown backend))
    (ignore-errors (eikonal.chat:chat-backend-close backend session))))

;;; --- every action space gets prompt text that matches its tool surface ----
(dolist (mode '(:runtime-dev :runtime-dev-lite :standard :repair :document
                :editor-read :editor-act :runtime-read))
  (let* ((texts (eikonal.chat.harness::mode-prompt-texts mode))
         (prompt (format nil "~{~a~%~%~}" texts)))
    (check (list mode :four-sections) (= 4 (length texts)))
    (when (member mode '(:runtime-dev :runtime-dev-lite :standard :repair
                         :editor-act :document))
      (check (format nil "~a prompt 说明 page-set-node 改页面内容" mode)
             (and (search "page-set-node" prompt) t)))
    (cond
      ((eq mode :runtime-dev-lite)
       (check "lite prompt 说明 run-test/run-probe 不可用"
              (and (search "run-test, run-probe, repair-verify" prompt) t))
       (check "lite prompt 不再给 run-test 调用示例"
              (null (search "run-test {mode" prompt))))
      ((eq mode :runtime-dev)
       (check "runtime-dev prompt 仍给完整验收路由"
              (and (search "run-test {mode" prompt) t)))
      ((eq mode :standard)
       (check "standard prompt 是日常工作路由"
              (and (search "Work on the user's everyday task" prompt)
                   (search "lisp-eval" prompt)
                   (search "This is not the self-development bug workflow"
                           prompt)
                   (null (search "Before you say a bug is fixed" prompt)))))
      ((eq mode :repair)
       (check "repair prompt 仍有停手规则"
              (and (search "Repair mode: fix one reported bug" prompt) t)))
      ((eq mode :document)
       (check "document prompt 仍是文档助手"
              (and (search "You are Eikonal's document assistant" prompt) t)))
      ((eq mode :editor-act)
       (check "editor-act prompt 不提 Lisp 写工具调用"
              (and (null (search "lisp-eval {" prompt))
                   (null (search "lisp-source {" prompt))
                   (search "no lisp-* tools" prompt) t)))
      ((eq mode :editor-read)
       (check "editor-read prompt 是只读路由"
              (and (search "Read-only editor access" prompt)
                   (null (search "editor-act {" prompt))
                   (null (search "lisp-eval" prompt)) t)))
      ((eq mode :runtime-read)
       (check "runtime-read prompt 是只读镜像路由"
              (and (search "Read-only live-image access" prompt)
                   (null (search "lisp-eval {" prompt))
                   (null (search "lisp-load {" prompt)) t))))))

;;; --- EM3 S1: the snapshot records the last probe/test and stays bounded ----
(let ((pass-output (format nil "probe x.lisp (timeout 300s)~%  @@@ 通过 a~%  @@@ EXIT:0~%"))
      (fail-output (format nil "probe x.lisp (timeout 300s)~%  @@@ 失败 b  detail~%  @@@ EXIT:1~%"))
      (no-exit (format nil "probe x.lisp~%  @@@ 通过 a~%")))
  (check "探针判定：EXIT:0 且无失败行 = 通过"
         (eikonal.chat.harness::%probe-pass-p pass-output))
  (check "探针判定：失败行 = 失败"
         (not (eikonal.chat.harness::%probe-pass-p fail-output)))
  (check "探针判定：没有 EXIT 行不算通过"
         (not (eikonal.chat.harness::%probe-pass-p no-exit)))
  (eikonal.chat.harness::record-runtime-snapshot-probe
   "check-em3-fixture.lisp" pass-output 1234 :rev "HEAD")
  (let ((text (eikonal.chat.harness::runtime-snapshot-text (list :turn 1234567))))
    (check "snapshot 记下 last probe 的名字/结论/耗时"
           (and (search "last probe check-em3-fixture.lisp PASS" text)
                (search "1234ms" text)
                (search "@@@ EXIT:0" text) t)
           (format nil "~s" text))
    (check "snapshot 以 Runtime snapshot 开头"
           (and (search "Runtime snapshot:" text) t))
    (check "snapshot 有长度上限"
           (<= (length text) 1300) (format nil "length=~d" (length text))))
  (check "snapshot 截断保住整行并标 truncated"
         (let ((bounded (eikonal.chat.harness::%snapshot-bounded
                         (with-output-to-string (out)
                           (dotimes (i 200) (format out "- line ~d ~a~%" i (make-string 20 :initial-element #\x)))))))
           (and (<= (length bounded) 1300)
                (search "[truncated]" bounded)
                t))))

;;; --- 预算用完自动续跑（2026-12-14）：纯函数 + 发送层的 :around 必须存在 ----
(unwind-protect
     (progn
       (sb-posix:unsetenv "EIKONAL_BUDGET_CONTINUE")
       (check "默认最多续跑 2 回合"
              (= 2 (eikonal.chat.harness::budget-continue-limit)))
       (setf (uiop:getenv "EIKONAL_BUDGET_CONTINUE") "0")
       (check "=0 关掉续跑（旧行为）"
              (zerop (eikonal.chat.harness::budget-continue-limit)))
       (setf (uiop:getenv "EIKONAL_BUDGET_CONTINUE") "5")
       (check "=N 改上限"
              (= 5 (eikonal.chat.harness::budget-continue-limit)))
       (setf (uiop:getenv "EIKONAL_BUDGET_CONTINUE") "abc")
       (check "写坏报错，不静默回默认"
              (handler-case
                  (progn (eikonal.chat.harness::budget-continue-limit) nil)
                (error () t))))
  (sb-posix:unsetenv "EIKONAL_BUDGET_CONTINUE"))

(check "预算收尾才续跑"
       (and (eikonal.harness.boot.turn::budget-continue-p 0 2 '(:kind :budget))
            (not (eikonal.harness.boot.turn::budget-continue-p 2 2 '(:kind :budget)))
            (not (eikonal.harness.boot.turn::budget-continue-p 0 2 '(:kind :completed)))
            (not (eikonal.harness.boot.turn::budget-continue-p 0 0 '(:kind :budget)))))
(check "续跑策略在 harness 的 turn 层"
       (and (fboundp 'eikonal.harness.boot.turn:run-turn)
            (fboundp 'eikonal.harness.boot.turn::budget-continue-p)
            t))

(ignore-errors (uiop:delete-directory-tree *state* :validate t))

(format t "~&@@@ MODE-PROMPT：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
