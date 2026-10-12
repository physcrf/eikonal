;;; 审计 21：消息的默认略缩（code/chat/fold.lisp）—— 判断与摘要文本，**无窗**。
;;;
;;; 用户 2026-10-12 把规则改成「所有正式回答之间的内容全部折叠」：面板上只有**正式回答**
;;; （助手那一步没有工具调用的 `:text`，FINAL-P）整段铺开；两个正式回答之间的一切 ——
;;; 思考、工具调用、工具结果、中间叙述、报错、打断 —— 一律折、并进**同一个**折叠块；
;;; 你的消息与模型提问照旧整段显示。
;;;
;;; 这一份把规则钉死（无窗、只加载 EIKONAL.CHAT）：
;;;
;;;   1. FINAL-P 的默认与判定：助手 `:text` 默认是正式回答；中间叙述显式 NIL；
;;;   2. 折哪些：正式回答、你的消息、模型提问不折；其余全折（含报错 —— 用户明确要的）；
;;;   3. 摘要按种类认出是哪一种，行数与字数与 CHAT-TEXT-FOLD-SUMMARY 一致（两端空白不算）；
;;;   4. 消息自己的耗时（CHAT-MESSAGE-DURATION）：默认 NIL、能造能补、**不进摘要字符串**；
;;;   5. **相邻的要折的东西并成一个折叠块**（CHAT-TRANSCRIPT-ITEMS / CHAT-PROCESS-GROUP-SUMMARY）：
;;;      正式回答 / 你的消息 / 模型提问把串截断，别的都并；合并后那一行报个总账；
;;;   6. 实时思考那个槽（CHAT-SESSION-LIVE-REASONING 一族）：追加、读回、清空。
;;;
;;; 「画出来与点得中」那一半要真窗口，在 dev/repl/probe-chat-panel.lisp 里；思考框那套
;;; 单独在 dev/audits/check-chat-reasoning.lisp；实时分片那条 dsh 回路在
;;; dev/audits/check-chat-live-reasoning.lisp。
;;;
;;;   sbcl --non-interactive --load check-chat-fold.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun message (kind text &key (role :assistant) error-p final-p final-p-given-p)
  "造一条消息。FINAL-P-GIVEN-P 为真才把 FINAL-P 显式传下去（否则用 MAKE-CHAT-MESSAGE
自己的默认，好验默认是什么）。"
  (if final-p-given-p
      (eikonal.chat:make-chat-message role text :kind kind :error-p (and error-p t)
                                            :final-p (and final-p t))
      (eikonal.chat:make-chat-message role text :kind kind :error-p (and error-p t))))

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

(check "中间叙述显式 NIL：助手的 text 也可以不是正式回答"
       (let ((m (message :text "我先看看文件" :final-p nil :final-p-given-p t)))
         (and (null (eikonal.chat:chat-message-final-p m))
              (eikonal.chat:chat-message-default-fold-p m))))

(check "CHAT-MESSAGE-FINAL-ANSWER-P：只看 FINAL-P + 助手 + text"
       (and (eikonal.chat:chat-message-final-answer-p (message :text "回答"))
            (not (eikonal.chat:chat-message-final-answer-p
                  (message :text "叙述" :final-p nil :final-p-given-p t)))
            (not (eikonal.chat:chat-message-final-answer-p
                  (message :text "你的" :role :user :final-p t :final-p-given-p t)))
            (not (eikonal.chat:chat-message-final-answer-p (message :reasoning "想")))))

;;; ---------------------------------------------------------------------------
;;; 2. 折哪些：正式回答 / 你的消息 / 模型提问不折，其余全折
;;; ---------------------------------------------------------------------------

(check "正式回答不折：再长也整段铺开"
       (and (not (fold-p :text "这就是回答，一两句话，用户要一眼看见。"))
            (not (fold-p :text (repeat-char #\x 50000)))))

(check "中间叙述折：它属于「两个正式回答之间」"
       (and (fold-p :text "我先看看文件" :final-p nil :final-p-given-p t)
            (fold-p :text (repeat-char #\x 50000) :final-p nil :final-p-given-p t)))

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

(check "出错（:error）也折：再长也折"
       (and (fold-p :error "")
            (fold-p :error "出错的一句话")
            (fold-p :error (repeat-char #\x 5000))
            (fold-p :error (repeat-char #\x 5000) :error-p t)))

(check "打断（:interrupt）也折"
       (fold-p :interrupt "这一回合被打断了。"))

(check "系统消息也折"
       (fold-p :text "系统消息" :role :system))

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
       (string= "出错：3 行 / 13 字"
                (eikonal.chat:chat-message-fold-summary
                 (message :error *three-lines*))))

(check "打断的摘要：认得出「打断」"
       (string= "打断：3 行 / 13 字"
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

(check "相邻的要折的东西并成一项：正式回答之间只占一个框（含中间叙述与报错）"
       (let ((items (eikonal.chat:chat-transcript-items
                     (list *answer1* *reasoning1* *tool-call* *tool-result*
                           *narration* *tool-error* *error* *answer2*))))
         (and (= 3 (length items))
              (eq *answer1* (first items))
              (eq *answer2* (third items))
              (equal (list *reasoning1* *tool-call* *tool-result*
                           *narration* *tool-error* *error*)
                     (second items)))))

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

(check "报错不再把串截断（与过程内容并进同一项）"
       (let* ((items (eikonal.chat:chat-transcript-items
                      (list *reasoning1* *error* *reasoning2*))))
         (and (= 1 (length items))
              (equal (list *reasoning1* *error* *reasoning2*) (first items)))))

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

(check "合并摘要：按种类数条数（含中间叙述 / 工具报错 / 出错），行数 / 字数按各条去两端空白后相加"
       (string= "过程：思考 2 · 工具调用 1 · 工具结果 1 · 中间叙述 1 · 工具报错 1 · 出错 1 · 共 7 条 / 7 行 / 22 字"
                (eikonal.chat:chat-process-group-summary
                 (list *reasoning1* *reasoning2* *tool-call* *tool-result*
                       *narration* *tool-error* *error*))))

(check "合并摘要：只带出现过的种类（没有工具调用就不写它）"
       (string= "过程：思考 2 · 共 2 条 / 2 行 / 3 字"
                (eikonal.chat:chat-process-group-summary
                 (list *reasoning1* *reasoning2*))))

(check "合并摘要：只有一条时照它自己的说法（与一个消息一个框一致）"
       (and (string= (eikonal.chat:chat-message-fold-summary *reasoning1*)
                     (eikonal.chat:chat-process-group-summary (list *reasoning1*)))
            (string= "思考：1 行 / 1 字"
                     (eikonal.chat:chat-process-group-summary (list *reasoning1*)))))

(check "合并摘要：两端空白不进总账（各条自己先 trim）"
       (string= "过程：思考 1 · 工具结果 1 · 共 2 条 / 2 行 / 4 字"
                (eikonal.chat:chat-process-group-summary
                 (list (message :reasoning (format nil "~%~%ab~%~%"))
                       (message :tool-result "  cd  ")))))

;;; ---------------------------------------------------------------------------
;;; 6. 实时思考那个槽：追加、读回、清空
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

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
