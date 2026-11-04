;;; 审计 21：消息的默认略缩（code/chat/fold.lisp）—— 判断与摘要文本，**无窗**。
;;;
;;; 用户 2026-10-15 重申「中间叙述不折叠，也不放进折叠框」：面板上**助手写的一切正文**
;;; （正式回答与中间叙述）都整段铺开；要折的只有过程噪音 —— 思考、工具调用、工具结果；
;;; 报错、打断、系统消息也不折（DSH 默认把 turn-error 当独立节点）；你的消息与模型提问
;;; 照旧整段显示；回合一跑着也折、只是先不并串（见第 7 条）。
;;;
;;; 这一份把规则钉死（无窗、只加载 EIKONAL.CHAT）：
;;;
;;;   1. FINAL-P 的默认与判定：助手 `:text` 默认是正式回答；中间叙述显式 NIL；但两者都
;;;      不折（2026-10-15 起 FINAL-P 不再决定折不折）；
;;;   2. 折哪些：**过程噪音**折 —— 思考、工具调用、工具结果；助手正文（正式回答与中间
;;;      叙述）、你的消息、模型提问、出错 / 打断 / 系统消息不折；
;;;   3. 摘要按种类认出是哪一种，行数与字数与 CHAT-TEXT-FOLD-SUMMARY 一致（两端空白不算）；
;;;   4. 消息自己的耗时（CHAT-MESSAGE-DURATION）：默认 NIL、能造能补、**不进摘要字符串**；
;;;   5. **相邻的要折的东西并成一个折叠块**（CHAT-TRANSCRIPT-ITEMS / CHAT-PROCESS-GROUP-SUMMARY）：
;;;      助手正文（含中间叙述）/ 你的消息 / 模型提问 / 出错 / 打断 / 系统消息把串截断，
;;;      其余相邻的要折项并起来；合并后那一行报个总账；
;;;   6. **一条过程行怎么露面**（照 dsh web 的工具行）：工具名从 %TOOL-NAME 或正文认、
;;;      档位（图标）与标题按工具名分、总账里的分类；实时思考那个槽（第 7 节）：
;;;      追加、读回、清空。
;;;   7. **回合跑着时（:RUNNING）也折、只是先不并串**（用户 2026-10-13 改的口径）：
;;;      `CHAT-MESSAGE-DEFAULT-FOLD-P` 传 `:RUNNING` 时返回 NIL（不并串），可界面
;;;      `CHAT-DRAW-ITEM` 仍把每条过程各自折成一行；区别只在 `CHAT-TRANSCRIPT-ITEMS`
;;;      不并串 —— 收尾（不带 `:RUNNING`）才并成最终那一条总账。**同一工具的调用与结果**
;;;      跑着时也配成一条（用户 2026-11-04 要一个 bash，不要 bash + bash 结果）；画出来
;;;      的样子在有窗探针（dev/repl/probe-chat-transcript-pane.lisp）里。
;;;
;;; 「画出来与点得中」那一半要真窗口，在 dev/repl/probe-chat-transcript-pane.lisp 里；思考框那套
;;; 单独在 dev/audits/check-chat-reasoning.lisp；实时分片那条 dsh 回路在
;;; dev/audits/check-chat-live-reasoning.lisp。
;;;
;;;   sbcl --non-interactive --load check-chat-fold.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))
(defun message (kind text &key (role :assistant) error-p final-p final-p-given-p
                              tool-name)
  "造一条消息。FINAL-P-GIVEN-P 为真才把 FINAL-P 显式传下去（否则用 MAKE-CHAT-MESSAGE
自己的默认，好验默认是什么）。"
  (if final-p-given-p
      (eikonal.chat:make-chat-message role text :kind kind :error-p (and error-p t)
                                            :final-p (and final-p t)
                                            :tool-name tool-name)
      (eikonal.chat:make-chat-message role text :kind kind :error-p (and error-p t)
                                            :tool-name tool-name)))

(defun fold-p (kind text &key (role :assistant) error-p final-p final-p-given-p)
  "按默认规则问这条折不该折。"
  (eikonal.chat:chat-message-default-fold-p
   (message kind text :role role :error-p error-p
                        :final-p final-p :final-p-given-p final-p-given-p)))

(defun repeat-char (char count)
  (make-string count :initial-element char))

;;; ---------------------------------------------------------------------------
;;; 1. 正式回答（FINAL-P）的默认与判定
;;; ---------------------------------------------------------------------------

(check "默认：助手的 text 是正式回答"
       (eikonal.chat:chat-message-final-p (message :text "这就是回答"))
       (eikonal.chat:chat-message-final-p (message :text "这就是回答")))

(check "默认：用户 / 系统的 text、以及思考/工具都不是正式回答"
       (and (not (eikonal.chat:chat-message-final-p
                  (message :text "帮我看看" :role :user)))
            (not (eikonal.chat:chat-message-final-p
                  (message :text "系统" :role :system)))
            (not (eikonal.chat:chat-message-final-p (message :reasoning "想")))
            (not (eikonal.chat:chat-message-final-p (message :tool-result "ok")))))

(check "中间叙述显式 NIL：助手的 text 也可以不是正式回答，但照旧不折、也不进折叠框"
       (let ((m (message :text "我先看看文件" :final-p nil :final-p-given-p t)))
         (and (null (eikonal.chat:chat-message-final-p m))
              (not (eikonal.chat:chat-message-default-fold-p m)))))

(check "CHAT-MESSAGE-FINAL-ANSWER-P：只看 FINAL-P + 助手 + text"
       (and (eikonal.chat:chat-message-final-answer-p (message :text "回答"))
            (not (eikonal.chat:chat-message-final-answer-p
                  (message :text "叙述" :final-p nil :final-p-given-p t)))
            (not (eikonal.chat:chat-message-final-answer-p
                  (message :text "你的" :role :user :final-p t :final-p-given-p t)))
            (not (eikonal.chat:chat-message-final-answer-p (message :reasoning "想")))))

;;; ---------------------------------------------------------------------------
;;; 2. 折哪些：助手写的正文 / 你的消息 / 模型提问不折，其余全折
;;; ---------------------------------------------------------------------------

(check "正式回答不折：再长也整段铺开"
       (and (not (fold-p :text "这就是回答，一两句话，用户要一眼看见。"))
            (not (fold-p :text (repeat-char #\x 50000)))))

(check "中间叙述不折、也不进折叠框：再长也整段铺开（用户 2026-10-15 明确要的）"
       (and (not (fold-p :text "我先看看文件" :final-p nil :final-p-given-p t))
            (not (fold-p :text (repeat-char #\x 50000) :final-p nil :final-p-given-p t))))

(check "你的消息不折：短的、长的都不折（你要看见自己问了什么）"
       (and (not (fold-p :text "帮我看看这段代码" :role :user))
            (not (fold-p :text (repeat-char #\x 50000) :role :user))))

(check "模型提问不折"
       (and (not (fold-p :question "午饭吃什么？"))
            (not (fold-p :question (repeat-char #\x 50000)))))

(check "思考 / 工具调用 / 工具结果一律折（不看长度）"
       (and (fold-p :reasoning "")
            (fold-p :reasoning "想")
            (fold-p :tool-call "bash {\"command\": \"ls\"}")
            (fold-p :tool-result "(no output)")))

(check "工具报错也折（用户 2026-10-12 明确要的：它也在「之间」）"
       (and (fold-p :tool-result "boom" :error-p t)
            (fold-p :tool-result (repeat-char #\x 5000) :error-p t)))

(check "出错（:error）不折（DSH 默认把 turn-error 当独立节点，不进过程块）"
       (and (not (fold-p :error ""))
            (not (fold-p :error "出错的一句话"))
            (not (fold-p :error (repeat-char #\x 5000)))
            (not (fold-p :error (repeat-char #\x 5000) :error-p t))))

(check "打断（:interrupt）不折"
       (not (fold-p :interrupt "这一回合被打断了。")))

(check "系统消息不折"
       (not (fold-p :text "系统消息" :role :system)))

(check "CHAT-MESSAGE-FOLDABLE-P 与默认判定同义（CHAT-TRANSCRIPT-ITEMS 读的就是它）"
       (let ((m (message :reasoning "想")))
         (and (eikonal.chat:chat-message-foldable-p m)
              (eikonal.chat:chat-message-default-fold-p m)
              (eikonal.chat:chat-message-process-p m))))

;;; ---------------------------------------------------------------------------
;;; 3. 摘要文本：认得出是哪种消息，行数/字数与数法一致
;;; ---------------------------------------------------------------------------

(defparameter *three-lines* (format nil "one~%two~%three"))

(check "工具结果的摘要：认得出「工具结果」，行数/字数对"
       (string= "工具结果：3 行 / 13 字"
                (eikonal.chat:chat-message-fold-summary
                 (message :tool-result *three-lines*)))
       (eikonal.chat:chat-message-fold-summary (message :tool-result *three-lines*)))

(check "工具调用的摘要：认得出「工具调用」"
       (string= "工具调用：3 行 / 13 字"
                (eikonal.chat:chat-message-fold-summary
                 (message :tool-call *three-lines*))))

(check "工具报错（工具结果 + error-p）的摘要换成「工具报错」"
       (string= "工具报错：3 行 / 13 字"
                (eikonal.chat:chat-message-fold-summary
                 (message :tool-result *three-lines* :error-p t))))

(check "中间叙述的摘要：认得出是「中间叙述」"
       (string= "中间叙述：3 行 / 13 字"
                (eikonal.chat:chat-message-fold-summary
                 (message :text *three-lines* :final-p nil :final-p-given-p t))))

(check "出错的摘要：认得出「出错」"
       (string= "处理失败：3 行 / 13 字"
                (eikonal.chat:chat-message-fold-summary
                 (message :error *three-lines*))))

(check "打断的摘要：认得出「打断」"
       (string= "已停止：3 行 / 13 字"
                (eikonal.chat:chat-message-fold-summary
                 (message :interrupt *three-lines*))))

(check "系统消息的摘要：认得出「系统消息」"
       (string= "系统消息：3 行 / 13 字"
                (eikonal.chat:chat-message-fold-summary
                 (message :text *three-lines* :role :system))))

(check "思考的摘要用「思考」前缀（与思考框那套同一个数法）"
       (string= "思考：3 行 / 13 字"
                (eikonal.chat:chat-message-fold-summary
                 (message :reasoning *three-lines*))))

(check "数法与 CHAT-TEXT-FOLD-SUMMARY 一致：两端空白不算，空正文 0 行 0 字"
       (and (string= "3 行 / 13 字" (eikonal.chat:chat-text-fold-summary *three-lines*))
            (string= "1 行 / 3 字" (eikonal.chat:chat-text-fold-summary
                                   (format nil "~%~%one~%~%")))
            (string= "0 行 / 0 字" (eikonal.chat:chat-text-fold-summary ""))
            (string= "0 行 / 0 字" (eikonal.chat:chat-text-fold-summary
                                   (format nil "   ~%  ")))))

(check "CHAT-TEXT-FOLD-SIZE 直接给出（行数 字数）两个值，数法与摘要一致"
       (multiple-value-bind (lines chars)
           (eikonal.chat:chat-text-fold-size *three-lines*)
         (and (= 3 lines) (= 13 chars)))
       (multiple-value-list (eikonal.chat:chat-text-fold-size *three-lines*)))

;;; ---------------------------------------------------------------------------
;;; 4. 消息自己的耗时：折叠框上写「（2.3 秒）」的那个数
;;; ---------------------------------------------------------------------------

(check "没有耗时的消息默认就是 NIL（旧会话、假后端）"
       (null (eikonal.chat:chat-message-duration (message :tool-result "ok"))))

(check "耗时能造出来、原样读回（工具的秒数）"
       (let ((m (eikonal.chat:make-chat-message :assistant "ok" :kind :tool-result
                                                :duration 2.5)))
         (eql 2.5 (eikonal.chat:chat-message-duration m))))

(check "耗时能事后补上（后端回合收尾才算得出来，见 DSH 的 TURN-ROW-DURATIONS）"
       (let ((m (message :tool-call "bash {}")))
         (setf (eikonal.chat:chat-message-duration m) 1.25)
         (eql 1.25 (eikonal.chat:chat-message-duration m))))

(check "摘要是认消息用哪种，不含耗时（同一个数不进字符串）"
       (let ((m (eikonal.chat:make-chat-message :assistant *three-lines*
                                                :kind :tool-result :duration 2.5)))
         (and (string= "工具结果：3 行 / 13 字"
                       (eikonal.chat:chat-message-fold-summary m))
              (null (search "2.5" (eikonal.chat:chat-message-fold-summary m))))))

;;; ---------------------------------------------------------------------------
;;; 5. 两个正式回答之间的一串东西并成一个折叠块
;;; ---------------------------------------------------------------------------

(defparameter *answer1* (message :text "第一段回答"))
(defparameter *answer2* (message :text "第二段回答"))
(defparameter *ask* (message :text "我问一句" :role :user))
(defparameter *reasoning1* (message :reasoning "想"))
(defparameter *reasoning2* (message :reasoning "再想"))
(defparameter *narration* (message :text "我先看看" :final-p nil :final-p-given-p t))
(defparameter *tool-call* (message :tool-call "bash {}"))
(defparameter *tool-result* (message :tool-result "ok"))
(defparameter *tool-error* (message :tool-result "boom" :error-p t))
(defparameter *error* (message :error "炸了"))

(check "相邻的要折的东西并成一项：中间叙述不折，把过程串在这里截断"
       (let ((items (eikonal.chat:chat-transcript-items
                     (list *answer1* *reasoning1* *tool-call* *tool-result*
                           *narration* *tool-error* *error* *answer2*))))
         (and (= 6 (length items))
              (eq *answer1* (first items))
              ;; 思考 / 工具调用 / 工具结果并成一项；中间叙述不折，于是它在这里截断。
              (equal (list *reasoning1* *tool-call* *tool-result*) (second items))
              (eq *narration* (third items))
              (eq *tool-error* (fourth items))
              (eq *error* (fifth items))
              (eq *answer2* (sixth items)))))

(check "你的消息与模型提问把串截断，自己也一项一条"
       (let ((items (eikonal.chat:chat-transcript-items
                     (list *answer1* *reasoning1* *ask* *reasoning2* *answer2*))))
         (and (= 5 (length items))
              (eq *answer1* (first items))
              (eq *reasoning1* (second items))
              (eq *ask* (third items))
              (eq *reasoning2* (fourth items))
              (eq *answer2* (fifth items))
              (notany #'consp (list (first items) (third items) (fifth items))))))

(check "一条要折的东西仍是一项：不包成单元素列表（只有一条思考时与旧形状逐字节一样）"
       (let ((items (eikonal.chat:chat-transcript-items
                     (list *answer1* *reasoning1* *answer2*))))
         (and (= 3 (length items))
              (eq *reasoning1* (second items))
              (not (consp (second items))))))

(check "报错把串截断（DSH 默认：它是独立节点，不并进过程块）"
       (let* ((items (eikonal.chat:chat-transcript-items
                      (list *reasoning1* *error* *reasoning2*))))
         (and (= 3 (length items))
              (eq *reasoning1* (first items))
              (eq *error* (second items))
              (eq *reasoning2* (third items)))))

(check "没有要折的东西时一项一条、顺序不变"
       (let ((items (eikonal.chat:chat-transcript-items (list *answer1* *answer2*))))
         (and (equal (list *answer1* *answer2*) items)
              (notany #'consp items))))

(check "整段都是要折的东西就并成一项"
       (let ((items (eikonal.chat:chat-transcript-items
                     (list *reasoning1* *reasoning2* *tool-call*))))
         (and (= 1 (length items))
              (equal (list *reasoning1* *reasoning2* *tool-call*)
                     (first items)))))

(check "空消息列表还是空"
       (null (eikonal.chat:chat-transcript-items '())))

(check "CHAT-TRANSCRIPT-ITEMS 直接复用 EIKONAL.FOLD:FOLD-GROUP-ADJACENT"
       (let ((messages (list *answer1* *reasoning1* *tool-call* *narration*
                             *tool-result* *answer2*)))
         (equal (eikonal.chat:chat-transcript-items messages)
                (eikonal.fold:fold-group-adjacent
                 messages :foldable-p #'eikonal.chat:chat-message-foldable-p))))

;;; ---------------------------------------------------------------------------
;;; 5c. 回合跑着时（:RUNNING）也折、只是先不并串：每条过程各占一行，收尾后才并成一条
;;; ---------------------------------------------------------------------------
;;;
;;; 用户 2026-10-13 改的口径（先是「跑着时不折、整段铺开」，再改成「还是要折，只是不折成
;;; 最终那一条；思考框留一行滚动」）：跑着时 CHAT-MESSAGE-DEFAULT-FOLD-P 传 :RUNNING 返回
;;; NIL，于是 CHAT-TRANSCRIPT-ITEMS **不并串**（各成一项）；界面 CHAT-DRAW-ITEM 对单项仍
;;; 按默认规则折成一行，所以画面上是一列一行高的过程行。工具调用与它的结果例外：跑着时
;;; 也并成一条（CHAT-MERGE-TOOL-RESULTS）。收尾（不带 :RUNNING）才并成一条
;;; 总账。规则在语言中立这一层（界面把 CHAT-SESSION-STATE 是 :RUNNING 翻成 :RUNNING
;;; 关键字），画出来的样子在有窗探针里验（dev/repl/probe-chat-transcript-pane.lisp）。

(check "跑着时判据返回 NIL（不并串；渲染仍各自折一行，见有窗探针）"
       (and (not (eikonal.chat:chat-message-default-fold-p *reasoning1* :running t))
            (not (eikonal.chat:chat-message-default-fold-p *tool-call* :running t))
            (not (eikonal.chat:chat-message-default-fold-p *narration* :running t))
            (not (eikonal.chat:chat-message-default-fold-p *error* :running t))
            (not (eikonal.chat:chat-message-default-fold-p *tool-error* :running t))))

(check "跑着时正式回答 / 你的消息本来就不折，照旧"
       (and (not (eikonal.chat:chat-message-default-fold-p *answer1* :running t))
            (not (eikonal.chat:chat-message-default-fold-p *ask* :running t))))

(check "跑着时不并串，但同一工具的调用与结果并成一条（一个 bash，不是 bash + bash 结果）"
       (let* ((items (eikonal.chat:chat-transcript-items
                      (list *answer1* *reasoning1* *tool-call* *tool-result* *answer2*)
                      :running t))
              (visible (remove-if #'eikonal.chat:chat-message-blank-p items))
              (pair (third visible)))
         (and (= 4 (length visible))
              (eq *answer1* (first visible))
              (eq *reasoning1* (second visible))
              (eq *answer2* (fourth visible))
              (notany #'consp visible)
              (eq (eikonal.chat:chat-message-kind pair) :tool-call)
              (string= "bash {}
ok" (eikonal.chat:chat-message-text pair))
              (not (eq pair *tool-call*))
              (not (eq pair *tool-result*))
              ;; 展开状态记回原调用：合并行每次刷新都可能换对象。
              (eq *tool-call* (eikonal.chat:chat-message-fold-key pair)))))

(check "跑着时多个工具调用按先进先出配对（两个 bash 各配各的结果）"
       (let* ((call-1 (message :tool-call "bash one" :tool-name "bash"))
              (call-2 (message :tool-call "bash two" :tool-name "bash"))
              (result-1 (message :tool-result "out one" :tool-name "bash"))
              (result-2 (message :tool-result "out two" :tool-name "bash"))
              (items (eikonal.chat:chat-transcript-items
                      (list *ask* call-1 call-2 result-1 result-2)
                      :running t))
              (visible (remove-if #'eikonal.chat:chat-message-blank-p items)))
         (and (= 3 (length visible))
              (eq *ask* (first visible))
              (string= "bash one
out one" (eikonal.chat:chat-message-text (second visible)))
              (string= "bash two
out two" (eikonal.chat:chat-message-text (third visible))))))

(check "跑着时不并串**只限最后一回合**：更早那些回合照旧并串（历史不再被铺成几千行）"
       ;; 用户 2026-10-15 报「回车之后卡顿」的根因之一：跑着时旧口径把**整段历史**都拆成
       ;; 单项，2926 条消息的会话一次重画要建 2926 项（实测 1.7~2.5 秒）；其实更早的回合
       ;; 收尾时早就并成总账了，重画不该再拆开。这里钉住：你那条消息**之前**的过程噪音并成
       ;; 一项，之后的各成一项。
       (let ((items (eikonal.chat:chat-transcript-items
                     (list *reasoning1* *tool-call* *tool-result*
                           *ask* *reasoning2* *tool-error*)
                     :running t)))
         (and (= 4 (length items))
              (equal (list *reasoning1* *tool-call* *tool-result*) (first items))
              (eq *ask* (second items))
              (eq *reasoning2* (third items))
              (eq *tool-error* (fourth items))
              (notany #'consp (cdr items)))))

(check "跑着时一条你的消息都没有：整段都算本回合，全不并串（照旧）"
       (let ((items (eikonal.chat:chat-transcript-items
                     (list *reasoning1* *tool-call* *reasoning2*) :running t)))
         (and (= 3 (length items))
              (equal (list *reasoning1* *tool-call* *reasoning2*) items)
              (notany #'consp items))))

(check "收尾（没有 :RUNNING）才并串：与跑着时的切法不同"
       (let ((running (eikonal.chat:chat-transcript-items
                       (list *reasoning1* *tool-call* *reasoning2*) :running t))
             (idle (eikonal.chat:chat-transcript-items
                    (list *reasoning1* *tool-call* *reasoning2*))))
         (and (= 3 (length running))
              (notany #'consp running)
              (= 1 (length idle))
              (consp (first idle)))))

(check "跑着时 CHAT-MESSAGE-FOLDABLE-P / -PROCESS-P 也说不折（旧名字一起走）"
       (and (not (eikonal.chat:chat-message-foldable-p *reasoning1* :running t))
            (not (eikonal.chat:chat-message-process-p *reasoning1* :running t))))

(check "跑着时只有一条思考也照样那一项就是它自己（不包单元素列表）"
       (let ((items (eikonal.chat:chat-transcript-items (list *reasoning1*)
                                                        :running t)))
         (and (equal (list *reasoning1*) items)
              (not (consp (first items))))))

(check "合并摘要：状态词 + 工具调用数 / 消息数 / subagent 数（照 DSH 默认的组行文案）"
       (string= "已完成 · 1 次工具调用 · 7 条消息"
                (eikonal.chat:chat-process-group-summary
                 (list *reasoning1* *reasoning2* *tool-call* *tool-result*
                       *narration* *tool-error* *error*))))

(check "合并摘要：没有工具调用时写「已思考」+ 消息数（不再按种类罗列）"
       (string= "已思考 · 2 条消息"
                (eikonal.chat:chat-process-group-summary
                 (list *reasoning1* *reasoning2*))))

(check "合并摘要：工具行那串写状态词 + 次数与条数（不再有「工具：」前缀）"
       (string= "已完成 · 1 次工具调用 · 2 条消息"
                (eikonal.chat:chat-process-group-summary
                 (list *tool-call* *tool-result*))))

(check "合并摘要：只有一条时照它自己的说法（与一个消息一个框一致）"
       (and (string= (eikonal.chat:chat-message-fold-summary *reasoning1*)
                     (eikonal.chat:chat-process-group-summary (list *reasoning1*)))
            (string= "思考：1 行 / 1 字"
                     (eikonal.chat:chat-process-group-summary (list *reasoning1*)))))

(check "合并摘要：不报行数 / 字数 / 耗时（DSH 默认那行只有状态词 + 计数）"
       (string= "已完成 · 2 条消息"
                (eikonal.chat:chat-process-group-summary
                 (list (message :reasoning (format nil "~%~%ab~%~%"))
                       (message :tool-result "  cd  ")))))

;;; ---------------------------------------------------------------------------
;;; 5b. 一条过程行怎么露面：工具名、档位（图标）、标题（照 dsh web 的工具行）
;;; ---------------------------------------------------------------------------

(check "工具名：后端写在 %TOOL-NAME 上的直接用"
       (let ((m (eikonal.chat:make-chat-message :assistant "随便" :kind :tool-call
                                                :tool-name "bash")))
         (string= "bash" (eikonal.chat:chat-message-tool-name m))))

(check "工具名：旧会话没有那一格时从正文开头认回来（工具调用那行是「名字 参数」）"
       (and (string= "read" (eikonal.chat:chat-message-tool-name
                            (message :tool-call "read {\"file_path\": \"a.txt\"}")))
            (string= "bash" (eikonal.chat:chat-message-tool-name
                             (message :tool-call "bash {\"command\": \"ls\"}")))))

(check "工具名：工具结果的正文是结果本身，认不出名字（旧会话给 NIL，新会话靠 %TOOL-NAME）"
       (null (eikonal.chat:chat-message-tool-name (message :tool-result "ok"))))

(check "档位：搜索 / 网页搜索 / 读取 / 终端 / 编辑 / 代码 / 清单 各按 DSH 默认的 TOOL_VARIANTS 分"
       (and (eq :search (eikonal.chat:chat-tool-display-category "grep"))
            (eq :search (eikonal.chat:chat-tool-display-category "glob"))
            ;; web_search 另有专用行（Globe 那一档），不并进 search。
            (eq :globe (eikonal.chat:chat-tool-display-category "web_search"))
            (eq :browse (eikonal.chat:chat-tool-display-category "read"))
            (eq :browse (eikonal.chat:chat-tool-display-category "read_image"))
            (eq :browse (eikonal.chat:chat-tool-display-category "web_fetch"))
            (eq :browse (eikonal.chat:chat-tool-display-category "cordis_package_inspect"))
            (eq :terminal (eikonal.chat:chat-tool-display-category "bash"))
            (eq :terminal (eikonal.chat:chat-tool-display-category "pwsh"))
            (eq :edit (eikonal.chat:chat-tool-display-category "edit"))
            (eq :edit (eikonal.chat:chat-tool-display-category "write"))
            (eq :code (eikonal.chat:chat-tool-display-category "run_code"))
            ;; todo_write 在 dsh web 另有专用行（Checklist 那一档）。
            (eq :checklist (eikonal.chat:chat-tool-display-category "todo_write"))))

(check "档位：认不出的工具与没有名字都算 :generic"
       (and (eq :generic (eikonal.chat:chat-tool-display-category "mystery_tool"))
            (eq :generic (eikonal.chat:chat-tool-display-category nil))))

(check "标题：按工具名给（照 dsh web 的 TOOL_TITLE_KEYS），认不出给「工具调用」"
       (and (string= "Grep" (eikonal.chat:chat-tool-display-title "grep"))
            (string= "读取" (eikonal.chat:chat-tool-display-title "read"))
            (string= "读取图片" (eikonal.chat:chat-tool-display-title "read_image"))
            (string= "Bash" (eikonal.chat:chat-tool-display-title "bash"))
            (string= "写入" (eikonal.chat:chat-tool-display-title "write"))
            (string= "代码" (eikonal.chat:chat-tool-display-title "run_code"))
            (string= "查看" (eikonal.chat:chat-tool-display-title "cordis_runtime_inspect"))
            (string= "运行 Cordis 插件" (eikonal.chat:chat-tool-display-title "cordis_run"))
            (string= "工具调用" (eikonal.chat:chat-tool-display-title "mystery_tool"))))

(check "这条消息那行画哪个图标：思考是 :think，工具行按工具名，别的 :generic"
       (and (eq :think (eikonal.chat:chat-message-display-category
                        (message :reasoning "想")))
            (eq :terminal (eikonal.chat:chat-message-display-category
                           (eikonal.chat:make-chat-message :assistant "bash {}"
                                                           :kind :tool-call
                                                           :tool-name "bash")))
            (eq :generic (eikonal.chat:chat-message-display-category
                          (message :error "炸了")))))

(check "这条消息那行的标题：思考写「思考」，工具行按工具名，出错写「处理失败」"
       (and (string= "思考" (eikonal.chat:chat-message-display-title
                            (message :reasoning "想")))
            (string= "Bash" (eikonal.chat:chat-message-display-title
                             (eikonal.chat:make-chat-message :assistant "bash {}"
                                                             :kind :tool-call
                                                             :tool-name "bash")))
            (string= "处理失败" (eikonal.chat:chat-message-display-title
                             (message :error "炸了")))))

(check "总账里的分类：工具报错不分对错，仍并进「工具结果」一档"
       (and (string= "工具结果" (eikonal.chat:chat-process-kind-label *tool-result*))
            (string= "工具结果" (eikonal.chat:chat-process-kind-label *tool-error*))
            (string= "思考" (eikonal.chat:chat-process-kind-label *reasoning1*))
            (string= "中间叙述" (eikonal.chat:chat-process-kind-label *narration*))))

;;; ---------------------------------------------------------------------------
;;; 7. 实时思考那个槽：追加、读回、清空
;;; ---------------------------------------------------------------------------

(let ((session (eikonal.chat:make-chat-session)))
  (check "实时思考一开始是空串（不是 NIL）"
         (and (stringp (eikonal.chat:chat-session-live-reasoning session))
              (zerop (length (eikonal.chat:chat-session-live-reasoning session)))))
  (check "按分片追加：读回拼好的整段"
         (progn
           (eikonal.chat:chat-session-note-live-reasoning session "先")
           (eikonal.chat:chat-session-note-live-reasoning session "想一步")
           (string= "先想一步" (eikonal.chat:chat-session-live-reasoning session))))
  (check "空分片 / NIL 不改变内容"
         (progn
           (eikonal.chat:chat-session-note-live-reasoning session "")
           (eikonal.chat:chat-session-note-live-reasoning session nil)
           (string= "先想一步" (eikonal.chat:chat-session-live-reasoning session))))
  (check "清空之后又是空串"
         (and (eikonal.chat:chat-session-clear-live-reasoning session)
              (string= "" (eikonal.chat:chat-session-live-reasoning session))))
  (check "没有会话时读给空串、写不炸"
         (and (string= "" (eikonal.chat:chat-session-live-reasoning nil))
              (string= "" (eikonal.chat:chat-session-note-live-reasoning nil "x")))))

;;; ---------------------------------------------------------------------------
;;; Q1-A1 升级候选第 7 条（2026-11-05）：过程串在 document 投影里的属性
;;;
;;; `CHAT-TRANSCRIPT-ITEMS` 只说明「怎么分项」；绘制层认的是摊平投影上的
;;; `:GROUP` / `:GROUP-MEMBER` / `:GROUP-OPEN` / `:GROUP-HEADER` / `:MESSAGE-FIRST` /
;;; `:AFTER-SUMMARY`。这里把 6 条消息真的投影成 document，两种折叠状态各断言一遍。
;;; ---------------------------------------------------------------------------

(defun fold-attr (node key)
  (getf (eikonal.document:node-attributes node) key))

(defun flat-nodes-of (session)
  (let ((document (eikonal.chat:chat-session-document session :flat t)))
    (loop for index from 0 below (eikonal.document:document-node-count document)
          collect (eikonal.document:document-node-at document index))))

(let* ((session (eikonal.chat:make-chat-session))
       (collapsed (progn
                    (eikonal.chat:chat-append-message session :user "q")
                    (eikonal.chat:chat-append-message session :assistant "think"
                                                      :kind :reasoning :final-p nil)
                    (eikonal.chat:chat-append-message session :assistant "call"
                                                      :kind :tool-call :final-p nil
                                                      :tool-name "bash")
                    (eikonal.chat:chat-append-message session :assistant "out"
                                                      :kind :tool-result :final-p nil
                                                      :tool-name "bash")
                    (eikonal.chat:chat-append-message session :assistant "answer"
                                                      :kind :text :final-p t)
                    (flat-nodes-of session)))
       (expanded (let ((eikonal.chat:*group-expanded-p* (lambda (messages)
                                                                                                                  t)))
                   (flat-nodes-of session))))
  (check "折叠：投影里没有 :GROUP-MEMBER（成员行不铺开）"
         (null (find :group-member collapsed :key (lambda (node) (fold-attr node :group-member)))))
  (check "折叠：过程串那一行带 :MESSAGE-FIRST，归属组里第一条消息（下标 1）"
         (let ((node (find 1 collapsed :key (lambda (node) (fold-attr node :message)))))
           (and node (fold-attr node :message-first))))
  (check "折叠：紧跟总账的助手正文第一行带 :AFTER-SUMMARY"
         (let ((node (find 4 collapsed :key (lambda (node) (fold-attr node :message)))))
           (and node (fold-attr node :after-summary))))
  (check "折叠与展开都保留正文：投影文本里能搜到 answer"
         (let ((document (eikonal.chat:chat-session-document session :flat t)))
           (search "answer" (eikonal.document:document-plain-text document))))
  (check "展开：过程串成员行都带 :GROUP-MEMBER"
         (let ((members (remove-if-not (lambda (node) (fold-attr node :group-member))
                                       expanded)))
           (and members
                (every (lambda (node) (member (fold-attr node :message) '(1 2 3)))
                       members))))
  (check "展开：总账抬头带 :GROUP / :GROUP-OPEN / :GROUP-HEADER，成员行不带"
         (let* ((headers (remove-if-not (lambda (node) (fold-attr node :group-header))
                                        expanded))
                (members (remove-if-not (lambda (node) (fold-attr node :group-member))
                                        expanded)))
           (and headers
                (every (lambda (node)
                         (and (fold-attr node :group)
                              (fold-attr node :group-open)))
                       headers)
                (null (find-if (lambda (node) (fold-attr node :group-header))
                               members)))))
  (check "展开比折叠多节点（成员行真的铺开了）"
         (> (length expanded) (length collapsed))
         (format nil "~d > ~d" (length expanded) (length collapsed))))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
