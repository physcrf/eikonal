;;; 审计：模型此刻正在生成的那段思考（实时框的 dsh 那一半）与正式回答的记号。
;;;
;;; 用户 2026-10-12 要「在思考的时候，折叠框实时滚动显示思考内容」。轮询那条路（读已经
;;; 落盘的派生消息）在思考期间读不到东西 —— 助手那一步要整步跑完才落盘；dsh 每来一片
;;; 就 emit 一次 `agent/assistant-stream`，EIKONAL.CHAT.HARNESS 挂一个监听把
;;; `:reasoning-delta` 折进会话的实时槽。这一份验**不开窗、不连模型**的那几件事：
;;;
;;;   1. NOTE-LIVE-REASONING-FRAME：`:start` 清空、`:reasoning-delta` 追加、别的分片不动；
;;;   2. TURN-TRANSCRIPT 给 `:text` 行的 `:FINAL`：助手这一步**没有工具调用**才是正式回答，
;;;      有工具调用的那句是**中间叙述**；
;;;   3. TRANSCRIPT-ROW-MESSAGE 把 `:FINAL` 翻成消息的 FINAL-P；
;;;   4. WATCH-LIVE-REASONING 能在真实 agent 的 scope 上挂上/摘掉（注册回传的 disposer）。
;;;
;;; 画框、尾行折行、局部重画那一半要真窗口，在 dev/repl/probe-chat-transcript-pane.lisp 里。
;;;
;;;   sbcl --non-interactive --load check-chat-live-reasoning.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))
(defun delta-frame (text)
  "一帧 `:chunk`，里面是 `:reasoning-delta`。"
  (list :type :chunk
        :chunk (list :type :reasoning-delta :index 0 :text text)))

(defun text-frame (text)
  "一帧 `:chunk`，里面是 `:text-delta`（助手正在写的回答）。"
  (list :type :chunk
        :chunk (list :type :text-delta :index 0 :text text)))

;;; ---------------------------------------------------------------------------
;;; 1. NOTE-LIVE-REASONING-FRAME：合成帧直接喂
;;; ---------------------------------------------------------------------------

(let ((session (eikonal.chat:make-chat-session)))
  (eikonal.chat.harness::note-live-reasoning-frame session (delta-frame "先"))
  (eikonal.chat.harness::note-live-reasoning-frame session (delta-frame "想一步"))
  (check "reasoning-delta 追加进会话的实时槽"
         (string= "先想一步" (eikonal.chat:chat-session-live-reasoning session))
         (format nil "~s" (eikonal.chat:chat-session-live-reasoning session)))
  (eikonal.chat.harness::note-live-reasoning-frame session (text-frame "回答甲"))
  (check "text-delta 进实时回答，不串进实时思考"
         (and (string= "先想一步" (eikonal.chat:chat-session-live-reasoning session))
              (string= "回答甲" (eikonal.chat:chat-session-live-answer session)))
         (format nil "思考=~s 回答=~s"
                 (eikonal.chat:chat-session-live-reasoning session)
                 (eikonal.chat:chat-session-live-answer session)))
  (eikonal.chat.harness::note-live-reasoning-frame session (text-frame "回答乙"))
  (check "text-delta 追加进实时回答"
         (string= "回答甲回答乙" (eikonal.chat:chat-session-live-answer session)))
  (eikonal.chat.harness::note-live-reasoning-frame
   session (list :type :start :attempt-id "a"))
  (check "新的尝试（:start）把思考与回答都清空"
         (and (string= "" (eikonal.chat:chat-session-live-reasoning session))
              (string= "" (eikonal.chat:chat-session-live-answer session))))
  (eikonal.chat.harness::note-live-reasoning-frame session (delta-frame "再看"))
  (eikonal.chat.harness::note-live-reasoning-frame session (list :type :end :outcome :ok))
  (check ":end 自己不清空（清空交给「整步落盘」那一处，见 EMIT-TURN-ROWS）"
         (string= "再看" (eikonal.chat:chat-session-live-reasoning session))))

;;; 1b. 实时槽变化要叫回调：界面靠它**在分片到达时**就排重画，不再只等那口钟。
(let ((seen '())
      (session (eikonal.chat:make-chat-session)))
  (eikonal.chat:chat-register-live-updated-hook
   (lambda (s kind) (push (list s kind) seen)))
  (eikonal.chat:chat-session-note-live-reasoning session "第一行")
  (check "实时思考追加会叫回调"
         (equal (list session :reasoning) (first seen))
         (format nil "~s" seen))
  (eikonal.chat:chat-session-note-live-answer session "回答")
  (check "实时回答追加会叫回调"
         (equal (list session :answer) (first seen))
         (format nil "~s" seen))
  (eikonal.chat:chat-session-clear-live-reasoning session)
  (check "清空实时思考也会叫回调"
         (equal (list session :clear-reasoning) (first seen))
         (format nil "~s" seen))
  (eikonal.chat:chat-register-live-updated-hook nil)
  (eikonal.chat:chat-session-note-live-reasoning session "摘掉之后")
  (check "摘掉回调之后不再叫"
         (equal (list session :clear-reasoning) (first seen))
         (format nil "~s" seen)))

;;; ---------------------------------------------------------------------------
;;; 2. TURN-TRANSCRIPT 的 :FINAL（有工具调用=中间叙述，没有=正式回答）
;;; ---------------------------------------------------------------------------
;;;
;;; 直接搭一份 dsh 会话：一条带 text + tool-call 的助手消息（中间叙述 + 工具调用），一条
;;; 只有 text 的助手消息（正式回答）。会话 API 是 dsh 导出的（session-create /
;;; session-append / create-assistant-message）。

(defun assistant-message (blocks)
  (eikonal.harness.llm.llm:create-assistant-message (coerce blocks 'vector) "audit" "audit"))

(defun append-assistant (session message turn step)
  (eikonal.harness.core.session:session-append
   session :assistant/message
   (list :turn turn :step step :message message :stream #())
   :surface-op :append))

(defparameter *transcript-rows*
  (ignore-errors
    (let ((session (eikonal.harness.core.session:session-create "eikonal-live-reasoning-audit")))
      (append-assistant session
                        (assistant-message (list (list :type :text :text "我先看看文件")
                                                 (list :type :tool-call :id "c1"
                                                       :name "bash" :arguments "{}")))
                        1 1)
      (append-assistant session
                        (assistant-message (list (list :type :text :text "做完了，这是回答")))
                        1 2)
      (eikonal.harness.boot.turn:turn-transcript session 0))))

(check "搭出一份 dsh 会话并读出转录行（无工具调用那句是正式回答）"
       (let ((text-rows (remove-if-not (lambda (row) (eq (getf row :kind) :text))
                                       *transcript-rows*)))
         (and (= 2 (length text-rows))
              (string= "我先看看文件" (getf (first text-rows) :text))
              (null (getf (first text-rows) :final))
              (string= "做完了，这是回答" (getf (second text-rows) :text))
              (eq t (getf (second text-rows) :final))))
       (format nil "~s" *transcript-rows*))

(check "有工具调用的那一步，工具调用行照旧在、reasoning 行照旧没有 :final"
       (let ((tool (find :tool-call *transcript-rows* :key (lambda (row) (getf row :kind)))))
         (and tool
              (string= "bash" (getf tool :name))
              (string= "{}" (getf tool :arguments))
              (null (getf tool :final)))))

;;; ---------------------------------------------------------------------------
;;; 3. TRANSCRIPT-ROW-MESSAGE 把 :FINAL 翻成 FINAL-P
;;; ---------------------------------------------------------------------------

(check "TRANSCRIPT-ROW-MESSAGE：:final t 的 text 行是正式回答"
       (eikonal.chat:chat-message-final-p
        (eikonal.chat.harness::transcript-row-message
         (list :kind :text :final t :text "回答"))))

(check "TRANSCRIPT-ROW-MESSAGE：没有 :final（或 NIL）的 text 行是中间叙述"
       (and (not (eikonal.chat:chat-message-final-p
                  (eikonal.chat.harness::transcript-row-message
                   (list :kind :text :text "我先看看"))))
            (not (eikonal.chat:chat-message-final-p
                  (eikonal.chat.harness::transcript-row-message
                   (list :kind :text :final nil :text "叙述"))))))

(check "TRANSCRIPT-ROW-MESSAGE：reasoning / tool 行照旧、没有被误标成正式回答"
       (and (not (eikonal.chat:chat-message-final-p
                  (eikonal.chat.harness::transcript-row-message
                   (list :kind :reasoning :text "想"))))
            (not (eikonal.chat:chat-message-final-p
                  (eikonal.chat.harness::transcript-row-message
                   (list :kind :tool-call :name "bash" :arguments "{}"))))
            (not (eikonal.chat:chat-message-final-p
                  (eikonal.chat.harness::transcript-row-message
                   (list :kind :tool-result :text "ok"))))))

;;; ---------------------------------------------------------------------------
;;; 4. WATCH-LIVE-REASONING：能在真实 agent 的 scope 上挂上 / 摘掉
;;; ---------------------------------------------------------------------------

(let* ((workspace #p"/tmp/eikonal-chat-audit/live-reasoning-project/")
       (_ (ensure-directories-exist workspace))
       (backend (make-instance 'eikonal.chat.harness:harness.chat.backend
                               :profile :minimal
                               :config-overrides (list :provider "scripted"
                                                       :model "scripted")))
       (session (eikonal.chat:make-chat-session :anchor workspace :backend backend)))
  (declare (ignore _))
  (eikonal.chat:chat-backend-open backend session)
  (let* ((agent (eikonal.chat.harness::backend-agent backend session))
         (disposer (and agent (eikonal.chat.harness::watch-live-reasoning agent session))))
    (check "真实 agent 的 scope 上挂得上监听（拿到 disposer）"
           (functionp disposer))
    (when (and disposer agent)
      (eikonal.harness.core.agent:emit-agent-event
       (eikonal.harness.core.agent:agent-ctx agent) agent :agent/assistant-stream
       (list :frame (delta-frame "实时一句")))
      (check "真事件送到会话的实时槽（agent scope 过滤没挡掉）"
             (string= "实时一句" (eikonal.chat:chat-session-live-reasoning session))
             (format nil "~s" (eikonal.chat:chat-session-live-reasoning session)))
      (check "摘掉监听不报错（回合收尾走的就是这一步）"
             (progn (funcall disposer) t))
      (eikonal.chat:chat-session-clear-live-reasoning session)
      (eikonal.harness.core.agent:emit-agent-event
       (eikonal.harness.core.agent:agent-ctx agent) agent :agent/assistant-stream
       (list :frame (delta-frame "摘掉之后不该进来")))
      (check "摘掉之后事件不再进实时槽"
             (string= "" (eikonal.chat:chat-session-live-reasoning session))
             (format nil "~s" (eikonal.chat:chat-session-live-reasoning session))))
    (eikonal.chat.harness:harness.chat.backend.stop backend)))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
