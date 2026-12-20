;;; HARNESS-RUNTIME-SNAPSHOT --- EM3 S1: 每回合的运行时事实。
;;;
;;; EM1 的 v5 跑通同一条 bug fixture 用了 88 次调用，其中吃活 image 的只有 3 次；
;;; 其余是模型自己用 bash/read/lisp-inspect 去问「image 是什么状态、工具面有哪些、
;;; 上次探针绿没绿」。这些事实每次都在变，又每次都一样地要问一遍。
;;;
;;; 这一段把它们在**每回合第一次装配 prompt 时**取一次，写成有界的一小段：
;;;
;;;   image      boot mode / hot / drift / loads / verified（来自 IMAGE-IDENTITY）
;;;   tools      当前动作空间的允许集（来自 agent 的 action-space 记录）
;;;   last probe 最近一次 run-probe 的 PASS/FAIL、耗时、@@@ 摘要（工具侧记下）
;;;   last test  最近一次 run-test 的计数（工具侧记下）
;;;   frame      window/sheet/focus/overflow（来自活窗口的 :scene；取不到就省略）
;;;
;;; 为什么不在 `app:eikonal-surface' 里：那一段已经给 image/页面/窗格/记录层，而且
;;; **每步**装配；这里只补它没有的验证事实，并按 (agent, turn) 缓存，一步只多一次
;;; scene 查询。两段都保持「取不到就省略，不抛错」。
;;;
;;; 边界：文本上限 +RUNTIME-SNAPSHOT-MAX-CHARS+，取数有 1.5s 超时；prompt 变长不是
;;; 解决行为问题的办法，所以这里只写事实，不写规则（规则在 harness-mode-prompt）。
(cl:in-package #:eikonal.chat.harness)

(defparameter +runtime-snapshot-section+ "eikonal:runtime-snapshot"
  "system-prompt 里这一段的名字。")

(defparameter +runtime-snapshot-max-chars+ 1200
  "快照的硬上限（字符，不是 token）；超过就截断并标 `[truncated]'。")

(defparameter +runtime-snapshot-scene-timeout+ 1.5
  "活窗口 :scene 查询的秒级超时；prompt 装配不能被一个忙 frame 卡住。")

(defvar *last-probe-result* nil
  "最近一次 run-probe 的结果：(:name :pass :elapsed-ms :rev :lines :at)。

工具侧写、prompt 侧读。只有事实，不是验收证据；证据仍要 finish/verify。")

(defvar *last-test-result* nil
  "最近一次 run-test 的结果：(:mode :status :tests :failures :duration-ms :at)。")

(defvar *runtime-snapshot-cache* (make-hash-table :test #'eq :weakness :key)
  "agent -> (:turn TURN :text TEXT)：同一回合只取一次运行时事实。

system prompt 是**每步**装配的；不快照缓存的话，一个 40 步的回合会问 40 次 scene。")

(defvar *runtime-snapshot-lock* (bt:make-lock "eikonal runtime snapshot")
  "护缓存与 last-probe/last-test；工具线程与 prompt 线程不同。")

;;; ---------------------------------------------------------------------------
;;; 工具侧记账
;;; ---------------------------------------------------------------------------

(defun %probe-pass-p (text)
  "TEXT 里的探针是否通过：最后一处 `@@@ EXIT:0' 且没有 `@@@ 失败'/FAILED 行。

退出码是 shell 补的（`%PROBE-SHELL' 的 `@@@ EXIT:%d'），所以即使探针自己忘了打印
结论也能判；`@@@ 失败' 是探针自己的断言行，两条都要看。"
  (when (stringp text)
    (let* ((lines (uiop:split-string text :separator '(#\Newline)))
           (exit (loop for line in lines
                       when (search "@@@ EXIT:" line)
                         do (return (parse-integer line
                                                   :start (+ (search "@@@ EXIT:" line)
                                                             (length "@@@ EXIT:"))
                                                   :junk-allowed t)))))
      (and (eql exit 0)
           (notany (lambda (line)
                     (or (search "@@@ 失败" line)
                         (and (search "@@@" line) (search "FAILED" line))))
                   lines)))))

(defun record-runtime-snapshot-probe (name text elapsed-ms &key rev)
  "记下这次 run-probe 的名字、原始输出、耗时和 revision。

TEXT 是 %RUN-DEV-PROBE 的渲染结果（含 `@@@' 行）；这里只留 `@@@' 行，防止整份
日志被下一回合的 prompt 再消费一遍。"
  (let ((lines (mapcar (lambda (line) (string-trim " " line))
                      (remove-if-not (lambda (line) (search "@@@" line))
                                     (uiop:split-string (or text "")
                                                        :separator '(#\Newline))))))
    (bt:with-lock-held (*runtime-snapshot-lock*)
      (setf *last-probe-result*
            (list :name name
                  :pass (%probe-pass-p text)
                  :elapsed-ms elapsed-ms
                  :rev rev
                  :lines (last lines (min 3 (length lines)))
                  :at (get-universal-time))))
    nil))

(defun record-runtime-snapshot-test (row)
  "记下 run-test 的结果 ROW；只留计数，不留整份输出。"
  (when row
    (bt:with-lock-held (*runtime-snapshot-lock*)
      (setf *last-test-result*
            (list :mode (getf row :mode)
                  :status (getf row :status)
                  :tests (getf row :tests)
                  :failures (getf row :failures)
                  :duration-ms (getf row :duration-ms)
                  :at (get-universal-time))))
    nil))

;;; ---------------------------------------------------------------------------
;;; Prompt 侧取数
;;; ---------------------------------------------------------------------------

(defun %snapshot-platform-call (name &rest args)
  "按名字调一个平台函数（可能是导出/内部符号），不在就 NIL。

和 HARNESS-SURFACE 一样用符号查找：`eikonal.chat.harness` 也装在没加载 editor 的
裸 harness image 里，那里没有 EIKONAL.EDITOR.PLATFORM。"
  (let* ((package (find-package "EIKONAL.EDITOR.PLATFORM"))
         (symbol (and package (find-symbol name package))))
    (and symbol (fboundp symbol) (apply (symbol-function symbol) args))))

(defun %snapshot-image-line ()
  "image 身份的一行；没有平台（或还没冷启动）时 NIL。"
  (let ((image (%snapshot-platform-call "IMAGE-IDENTITY")))
    (when image
      (let* ((drift (let ((value (getf image :drift)))
                      (if (integerp value) value 0)))
             (loads (let ((value (getf image :load-generation)))
                      (if (integerp value) value 0)))
             (hot (or (plusp drift) (plusp loads))))
        (format nil "image mode=~a hot=~:[no~;yes~] drift=~a loads=~a~:[~; unverified~]"
                (or (getf image :boot-mode) "?")
                hot drift loads
                (and hot (getf image :unverified-p)))))))

(defun %snapshot-tools-line (agent)
  "当前 agent 的动作空间与允许的平台工具名；没有记录时 NIL。"
  (when agent
    (let ((record (bt:with-lock-held (*agent-action-spaces-lock*)
                    (gethash agent *agent-action-spaces*))))
      (when record
        (format nil "tools ~a: ~{~a~^, ~}"
                (action-space-name (getf record :mode))
                (getf record :allowed))))))

(defun %snapshot-probe-line ()
  "最近一次 run-probe 的一行；没有就 NIL。"
  (bt:with-lock-held (*runtime-snapshot-lock*)
    (let ((result *last-probe-result*))
      (when result
        (format nil "last probe ~a ~a ~@[(~dms~@[ ~a~])~]~@[ ~{~a~^; ~}~]"
                (or (getf result :name) "?")
                (if (getf result :pass) "PASS" "FAIL")
                (getf result :elapsed-ms)
                (getf result :rev)
                (getf result :lines))))))

(defun %snapshot-test-line ()
  "最近一次 run-test 的一行；没有就 NIL。"
  (bt:with-lock-held (*runtime-snapshot-lock*)
    (let ((result *last-test-result*))
      (when result
        (format nil "last test ~a ~a ~@[~d tests, ~d failures~]~@[ (~dms)~]"
                (or (getf result :mode) "?")
                (or (getf result :status) "?")
                (getf result :tests)
                (getf result :failures)
                (getf result :duration-ms))))))

(defun event-usage-sample (event)
  "一条事件里报的用量样本；没有就 NIL。

口径与 harness token-meter 的 `%USAGE-OF' 一致：`assistant/message' 自己带 `:usage'
就用它，否则（message 或 attempt）取 `:stream' 里最后一个 `:usage' 分片。"
  (let ((type (eikonal.harness.api.values:event-type event))
        (data (eikonal.harness.api.values:event-data event)))
    (cond
      ((and (eq type :assistant/message) (member :usage data))
       (getf data :usage))
      ((or (eq type :assistant/message) (eq type :assistant/attempt))
       (let ((chunk (eikonal.harness.api.values:last-assistant-stream-chunk
                     (getf data :stream) :usage)))
         (when chunk (getf chunk :usage))))
      (t nil))))

(defun usage-prompt-tokens (sample)
  "一条用量样本的 prompt 侧 token（输入 + 缓存读 + 缓存写），都没有就给 NIL。"
  (let ((input (getf sample :input-tokens))
        (output (getf sample :output-tokens))
        (total (getf sample :total-tokens)))
    (if (and total output (>= total output))
        (- total output)
        (and input
             (+ input
                (or (getf sample :cache-read-tokens) 0)
                (or (getf sample :cache-write-tokens) 0))))))

(defun %snapshot-context-line (agent)
  "AGENT 最近一次请求的上下文占用和窗口；读不到就给 NIL。

读的是 harness session 事件里的 `:request/context'（窗口）和最后一条
`:assistant/message' / `:assistant/attempt' 的 usage（prompt 侧 token）。窗口在会话
生命周期里通常只上报一次，所以找**全部历史**里的最后一条，不是只在当前回合找。
这条事实必须每步更新：同回合内上下文一直在涨，缓存旧值会让模型继续猜剩余预算。"
  (when agent
    (handler-case
        (let* ((session (eikonal.harness.api.values:agent-session agent))
               (events (and session
                            (eikonal.harness.api.values:session-events session))))
          (when events
            (let ((sample nil)
                  (window nil))
              (loop for event across events
                    do (let ((usage (event-usage-sample event)))
                         (when usage (setf sample usage)))
                       (when (eq (eikonal.harness.api.values:event-type event)
                                 :request/context)
                         (let ((value
                                 (getf (eikonal.harness.api.values:event-data event)
                                       :context-window)))
                           (when (and (integerp value) (plusp value))
                             (setf window value)))))
              (let ((used (and sample (usage-prompt-tokens sample))))
                (cond
                  ((and window used)
                   (let ((percent (min 100 (round (* 100 used) window)))
                         (remaining (max 0 (- window used))))
                     (format nil "context used ~d/~d (~d%, ~d left)"
                             used window percent remaining)))
                  (window
                   (format nil "context window ~d (used unknown)" window))
                  (t nil))))))
      (condition () nil))))

(defun %snapshot-scene (agent)
  "活窗口的 :scene；没有 bridge/超时/出错时 NIL（不拖垮装配）。"
  ; swallow-ok: 运行时快照的 session 探测回落
  (let* ((session (and agent (ignore-errors (chat-session-of-agent agent)))))
    (when (and session (chat:editor-bridge-active-p))
      (handler-case
          (sb-ext:with-timeout +runtime-snapshot-scene-timeout+
            (chat:editor-query :scene '() session))
        (condition () nil)))))

(defun %snapshot-frame-line (scene)
  "window/sheet/focus/overflow 一行；SCENE 缺字段就省略。"
  (when scene
    (let* ((window (getf scene :window))
           (frame (getf scene :frame))
           (sheet (getf frame :sheet))
           (focus (getf scene :focus))
           (width (getf window :width))
           (height (getf window :height)))
      (when (and width height)
        (format nil "frame ~ax~a~@[ sheet ~ax~a~]~@[ focus ~a~] overflow=~:[none~;~a~]"
                width height
                (getf sheet :width) (getf sheet :height)
                (getf focus :kind)
                (getf frame :overflow)
                (if (getf frame :overflow) "yes" "no"))))))

(defun %snapshot-bounded (text)
  "把快照截到 +RUNTIME-SNAPSHOT-MAX-CHARS+，并保证仍以整行结束。"
  (if (or (null text) (<= (length text) +runtime-snapshot-max-chars+))
      text
      (let* ((cut (subseq text 0 +runtime-snapshot-max-chars+))
             (newline (position #\Newline cut :from-end t)))
        (concatenate 'string
                     (if newline (subseq cut 0 newline) cut)
                     (string #\Newline) "[truncated]"))))

(defun %snapshot-render (context-line lines)
  "把每一步都变的 CONTEXT-LINE 和按回合缓存的 LINES 合成一段有界快照。"
  (let ((all (remove nil (cons context-line lines))))
    (if all
        (%snapshot-bounded
         (with-output-to-string (out)
           (write-string "Runtime snapshot:" out)
           (terpri out)
           (dolist (line all)
             (format out "- ~a~%" line))))
        "")))

(defun runtime-snapshot-text (context)
  "这一回合的运行时快照；每段取不到就省略，绝不抛错。

CONTEXT 是 system prompt 的装配 plist（`:AGENT' / `:TURN' / `:STEP'）。按
(agent, turn) 缓存其余事实：第一步取数，同回合后续步骤复用；上下文占用单独
每步读会话事件（它随步增长，缓存会让模型误判预算）。没有 turn 的装配（审计/直接
调用）不缓存，也不查 scene。"
  (handler-case
      (let* ((agent (getf context :agent))
             (turn (getf context :turn))
             (key (and agent turn))
             (context-line (%snapshot-context-line agent))
             (cached (and key
                          (bt:with-lock-held (*runtime-snapshot-lock*)
                            (gethash agent *runtime-snapshot-cache*)))))
        (if (and cached (equal (getf cached :turn) turn))
            (%snapshot-render context-line (getf cached :lines))
            (let* ((scene (and turn (%snapshot-scene agent)))
                   (lines (remove nil (list (%snapshot-image-line)
                                            (%snapshot-tools-line agent)
                                            (%snapshot-probe-line)
                                            (%snapshot-test-line)
                                            (%snapshot-frame-line scene)))))
              (when key
                (bt:with-lock-held (*runtime-snapshot-lock*)
                  (setf (gethash agent *runtime-snapshot-cache*)
                        (list :turn turn :lines lines))))
              (%snapshot-render context-line lines))))
    (condition () nil)))
