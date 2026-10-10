;;; 审计 21：长消息的默认略缩（code/chat/fold.lisp）—— 判断与摘要文本，**无窗**。
;;;
;;; 用户报：会话一长面板启动就慢，根因是**画**（288 条消息、47 万字符逐个建输出记录），
;;; 不是读盘。修法之一是让长消息默认只画一行摘要。折哪些、那一行写什么放在语言中立那一层
;;; （EIKONAL.CHAT），所以这份审计不开窗就能把规则钉住：
;;;
;;;   1. **报错不折**：`:error` 与带 error-p 的「工具报错」一律不折（要一眼看见，颜色那半
;;;      在界面层，无窗验不到）；
;;;   2. 阈值：过程性的三种（`:reasoning` / `:tool-call` / `:tool-result`）**一律折**
;;;      （不看长度 —— 思考、工具调用那行「bash {参数…}」、工具结果都是过程噪音）；
;;;      别的种类超过 2000 才折；**助手的正常回答不许被折**；
;;;   3. 正文上限可传参，边界（正好等于上限不算超、上限+1 才算）逐个数；
;;;   4. 摘要文本按种类认出是哪一种消息（工具结果 / 工具调用 / 工具报错 / 很长的正文 …），
;;;      行数与字数与 CHAT-TEXT-FOLD-SUMMARY 一致（两端空白不算）；
;;;   5. 消息自己的耗时（CHAT-MESSAGE-DURATION）：默认 NIL、能造能补、**不进摘要字符串**
;;;      （那个「2.5 秒」由界面画，见 GUI 的 CHAT-DRAW-FOLDED）。
;;;
;;; 「画出来与点得中」那一半要真窗口，在 dev/repl/probe-chat-panel.lisp 里；思考框那套
;;; 单独在 dev/audits/check-chat-reasoning.lisp。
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

(defun message (kind text &key (role :assistant) error-p)
  (eikonal.chat:make-chat-message role text :kind kind :error-p (and error-p t)))

(defun fold-p (kind text &key (role :assistant) error-p)
  "按默认上限问这条折不该折。"
  (eikonal.chat:chat-message-default-fold-p (message kind text :role role :error-p error-p)))

(defun repeat-char (char count)
  (make-string count :initial-element char))

;;; ---------------------------------------------------------------------------
;;; 1. 阈值：过程性的三种（思考/工具调用/工具结果）一律折、别的 2000
;;; ---------------------------------------------------------------------------

(defparameter *text-limit* eikonal.chat:+chat-fold-text-message-chars+)

(check "正文那个默认上限就是文档说的 2000"
       (= *text-limit* 2000)
       (format nil "正文 ~a" *text-limit*))

(check "工具调用一律折：空、短、400、401 全折（不看长度，与思考同档）"
       (and (fold-p :tool-call "")
            (fold-p :tool-call "bash {\"command\": \"ls\"}")
            (fold-p :tool-call (repeat-char #\x 400))
            (fold-p :tool-call (repeat-char #\x 401)))
       (format nil "空=~s 短=~s 400=~s 401=~s"
               (fold-p :tool-call "")
               (fold-p :tool-call "bash {\"command\": \"ls\"}")
               (fold-p :tool-call (repeat-char #\x 400))
               (fold-p :tool-call (repeat-char #\x 401))))

(check "工具结果一律折：空、很短、400、401 全折（不看长度，与思考同档）"
       (and (fold-p :tool-result "")
            (fold-p :tool-result "(no output)")
            (fold-p :tool-result (repeat-char #\x 400))
            (fold-p :tool-result (repeat-char #\x 401)))
       (format nil "空=~s 短=~s 400=~s 401=~s"
               (fold-p :tool-result "")
               (fold-p :tool-result "(no output)")
               (fold-p :tool-result (repeat-char #\x 400))
               (fold-p :tool-result (repeat-char #\x 401))))

(check "工具结果带 error-p 是「工具报错」：不折（要一眼看见）"
       (and (not (fold-p :tool-result "" :error-p t))
            (not (fold-p :tool-result "(no output)" :error-p t))
            (not (fold-p :tool-result (repeat-char #\x 5000) :error-p t))))

(check "过程性的三种都不受上限影响（传再大的上限也折）"
       (and (eikonal.chat:chat-message-default-fold-p (message :reasoning "想")
                                                     :text-limit 1000000)
            (eikonal.chat:chat-message-default-fold-p (message :tool-call "bash")
                                                     :text-limit 1000000)
            (eikonal.chat:chat-message-default-fold-p (message :tool-result "ok")
                                                     :text-limit 1000000)))

(check "正文：正好 2000 字符不折，2001 才折"
       (and (not (fold-p :text (repeat-char #\x *text-limit*)))
            (fold-p :text (repeat-char #\x (1+ *text-limit*)))))

(check "出错消息（:error）不折：再长也不折（要一眼看见）"
       (and (not (fold-p :error ""))
            (not (fold-p :error "出错的一句话"))
            (not (fold-p :error (repeat-char #\x 5000)))
            ;; 带 error-p 的 :error 同样不折
            (not (fold-p :error (repeat-char #\x 5000) :error-p t))))

(check "问题（:question）也算「别的种类」，同一档"
       (and (not (fold-p :question (repeat-char #\x *text-limit*)))
            (fold-p :question (repeat-char #\x (1+ *text-limit*)))))

(check "助手的正常回答（短的 :text）不被折"
       (not (fold-p :text "这就是回答，一两句话，用户要一眼看见。")))

(check "用户的正常提问（短的 :text）也不被折"
       (not (fold-p :text "帮我看看这段代码" :role :user)))

(check "思考一律折：一个字也折，空正文也折（照旧，不看长度）"
       (and (fold-p :reasoning "想")
            (fold-p :reasoning "")
            (fold-p :reasoning (repeat-char #\x 10))))

;;; 上限可传参：审计据此验边界，也说明规则是参数化的。
(check "上限可传参：传 20 就按它算（过程性的仍一律折）"
       (let ((text (message :text (repeat-char #\x 21)))
             (short (message :text (repeat-char #\x 19)))
             (tool (message :tool-result (repeat-char #\x 5))))
         (and (eikonal.chat:chat-message-default-fold-p text :text-limit 20)
              (not (eikonal.chat:chat-message-default-fold-p short :text-limit 20))
              (eikonal.chat:chat-message-default-fold-p tool :text-limit 20))))

;;; ---------------------------------------------------------------------------
;;; 2. 摘要文本：认得出是哪种消息，行数/字数与数法一致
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

(check "长正文的摘要：认得出是「很长的正文」"
       (string= "很长的正文：3 行 / 13 字"
                (eikonal.chat:chat-message-fold-summary
                 (message :text *three-lines*))))

(check "用户的长消息标成「你的长消息」（折掉也看得出是谁说的）"
       (string= "你的长消息：3 行 / 13 字"
                (eikonal.chat:chat-message-fold-summary
                 (message :text *three-lines* :role :user))))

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

;;; ---------------------------------------------------------------------------
;;; 3. 消息自己的耗时：折叠框上写「（2.3 秒）」的那个数
;;; ---------------------------------------------------------------------------
;;;
;;; 摘要是**认得出哪一种消息**，耗时是**这件事花了多久**，两件事分开：耗时不在摘要字符串
;;; 里（界面自己决定怎么画），摘要也不随耗时变。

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

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
