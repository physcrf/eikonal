;;; 长消息的略缩：**语言中立**地判断「这条消息该不该默认折成一行」、那一行写什么，以及
;;; **一串连续的过程内容怎么并成一个折叠块**（这一步不在界面层，无窗也能验）。
;;;
;;; 为什么在这一层：面板默认不画长正文，是为了让启动（以及回合里每来一条新消息时的整段
;;; 重画）不必去排几十万字符。判断与摘要文本放这儿，GUI 只负责画那个框、管展开状态 ——
;;; 于是无窗审计（dev/audits/check-chat-fold.lisp）能直接验规则，不必开窗。
;;;
;;; 规则（TEXT-LIMIT 可传参，见 CHAT-MESSAGE-DEFAULT-FOLD-P）：
;;;
;;;   1. **报错一律不折**：`:error` 那种、以及带 ERROR-P 的「工具报错」都不折 —— 出错的
;;;      正文要一眼看见，不能藏在「N 行 / M 字」的摘要后面（颜色那一半在界面层，见 GUI 的
;;;      CHAT-MESSAGE-INK）；
;;;   2. 其余过程性的三种 —— `:reasoning`、`:tool-call`、`:tool-result` **一律折**（不看
;;;      长度）：思考、工具调用（一行「bash {参数…}」）、工具结果都是「模型跑了什么」的
;;;      过程噪音，默认折成一行摘要，点开才看全文；
;;;   3. 别的种类（`:text` / `:question` …）要超过 `+CHAT-FOLD-TEXT-MESSAGE-CHARS+`
;;;      （默认 2000）才折 —— 这个上限是**故意放宽**的：助手正常的一段回答不该被折，
;;;      用户要看见它；
;;;   4. **相邻的过程内容并成一个折叠块**（CHAT-TRANSCRIPT-ITEMS / CHAT-PROCESS-GROUP-SUMMARY）：
;;;      两个回答之间可能夹着思考、工具调用、工具结果十几条，各画一行摘要也照样把面板占满；
;;;      并成**一个**框、报个总账（「过程：思考 3 · 工具结果 2 · 共 5 条 / 88 行 / 12345 字」），
;;;      点开才一条条看。出错那条不参与合并（规则 1），于是把过程串截成两段。
;;;
;;; 展开状态不在这里：那是界面的东西（面板按消息对象记，见 GUI 那侧）。这里只回答
;;; 「默认折不折」「那一行摘要写什么」「哪几条并成一项」。
(cl:in-package #:eikonal.chat)

(defparameter +chat-fold-text-message-chars+ 2000
  "非过程的那些种类（`:text` / `:error` / `:question` …）超过这么多**字符**才默认略缩。

**故意放宽**：助手正常的一段回答（一两千字的说明、几段代码）不该被折掉，用户要一眼看见；
只有真的是一大段正文时才折。过程性的那三种（思考 / 工具调用 / 工具结果）一律折，不看长度
（见 CHAT-MESSAGE-DEFAULT-FOLD-P）。")

(defun chat-text-fold-size (text)
  "一段正文去掉两端空白后的（行数 字数），返回两个值。

两端空白去掉再数：模型常常把整段包在一串换行里，不去掉的话一个字的正文也会显示成
「3 行」。空正文（或全是空白）是 0 行 0 字。合并过程串时要把各条加起来，所以先在这里
把两个数拿出来（见 CHAT-PROCESS-GROUP-SUMMARY）。"
  (let ((trimmed (string-trim '(#\Newline #\Return #\Space #\Tab) text)))
    (values (if (zerop (length trimmed)) 0 (1+ (count #\Newline trimmed)))
            (length trimmed))))

(defun chat-text-fold-summary (text)
  "一段正文的略缩说法：「N 行 / M 字」（数法见 CHAT-TEXT-FOLD-SIZE）。"
  (multiple-value-bind (lines chars) (chat-text-fold-size text)
    (format nil "~d 行 / ~d 字" lines chars)))

(defun chat-message-fold-label (message)
  "这条消息在略缩摘要里叫什么 —— 摘要一行要能看出它是哪种消息。

工具那两种分得最细（工具调用 / 工具结果 / 工具报错），因为它们形状最不一样；正文按角色
再分「你的长消息」与「很长的正文」，折掉正文时不至于连是谁说的都看不出来。"
  (case (chat-message-kind message)
    (:reasoning "思考")
    (:tool-call "工具调用")
    (:tool-result (if (chat-message-error-p message) "工具报错" "工具结果"))
    (:question "问题")
    (:error "出错")
    (:interrupt "打断")
    (t (case (chat-message-role message)
         (:user "你的长消息")
         (:system "系统消息")
         (t "很长的正文")))))

(defun chat-message-fold-summary (message)
  "一条要略缩的消息的**一行摘要**（不含箭头，也不含耗时那类提示；那些由界面决定怎么画）。
例如「工具结果：12 行 / 3456 字」。

这一层只造字符串，不碰 CLIM、不画画。**耗时**（CHAT-MESSAGE-DURATION）也不在这里 ——
它是一条消息自己的秒数，由算出它的后端填、由界面决定格式，摘要里塞进去只会让「认得出是
哪一种消息」这件事变糊。"
  (format nil "~a：~a"
          (chat-message-fold-label message)
          (chat-text-fold-summary (chat-message-text message))))

(defun chat-message-default-fold-p (message &key (text-limit +chat-fold-text-message-chars+))
  "这条消息要不要**默认**折成一行摘要。

规则见文件头：**报错一律不折**（`:error` 那种，以及带 ERROR-P 的「工具报错」—— 出错的正文
要一眼看见，不能藏在摘要后面）；其余过程性的三种（`:reasoning` / `:tool-call` / `:tool-result`）
一律折（不看长度）；别的种类超过 TEXT-LIMIT 才折。TEXT-LIMIT 可传参，审计据此验边界。

这里只回答「默认折不折」；**展开状态是界面按消息对象记的**，不在这一层。"
  (cond
    ;; 报错不折：出错的正文要一眼看见，不能藏在摘要后面。
    ((or (eq (chat-message-kind message) :error)
         (chat-message-error-p message))
     nil)
    ((member (chat-message-kind message) '(:reasoning :tool-call :tool-result))
     t)
    (t (> (length (chat-message-text message)) text-limit))))

;;; ---------------------------------------------------------------------------
;;; 一串过程内容并成一个折叠块
;;; ---------------------------------------------------------------------------
;;;
;;; 两个回答之间往往夹着十几条过程内容（思考、工具调用、工具结果）。一条一个折叠框时，
;;; 十几行摘要照样把面板占满，「回答与回答之间」那一段还是看不清。所以把**相邻**的过程
;;; 内容并成一项，界面只画一个框、报个总账（见 CHAT-PROCESS-GROUP-SUMMARY）；点开才一条条
;;; 看。这一层只负责切项与写摘要，展开状态仍在界面按消息对象记。

(defun chat-message-process-p (message)
  "这条消息是不是「过程内容」：`:reasoning` / `:tool-call` / `:tool-result` 三种。

**出错的工具结果不算**：它出自 CHAT-MESSAGE-DEFAULT-FOLD-P 的「报错一律不折」，照旧整段
显示（那条要一眼看见），于是也把一串过程内容截成两段。"
  (and (member (chat-message-kind message) '(:reasoning :tool-call :tool-result))
       (not (chat-message-error-p message))))

(defun chat-transcript-items (messages)
  "把 MESSAGES 切成面板要画的**项**，返回一个列表，元素有两种：

  - 一条消息（消息对象本身）—— 不参与合并的，或者单独一条过程内容（一个框照旧）；
  - 一个消息列表 —— **相邻的**过程内容并成的一项，按时间顺序。

相邻的过程内容并成一项正是「两个正式回答之间的过程内容合成一个折叠块」；单独一条不包成
列表，是为了让「一个回合只有一条思考」这种最常见的形状与原来一个消息一个框时**逐字节
一样**（摘要也还是「思考：N 行 / M 字」）。"
  (let ((items '())
        (run '()))
    (labels ((flush ()
               (when run
                 (push (if (null (rest run)) (first run) (nreverse run)) items)
                 (setf run '()))))
      (dolist (message messages)
        (if (chat-message-process-p message)
            (push message run)
            (progn (flush) (push message items))))
      ;; 收尾这一下必须在 LABELS 的作用域里：串一直连到消息表末尾时（很常见，回合常以
      ;; 工具结果收尾）就靠它落成最后一项。
      (flush))
    (nreverse items)))

(defun chat-process-group-summary (messages)
  "一串过程内容（不止一条）的一行摘要，例如
「过程：思考 3 · 工具结果 2 · 共 5 条 / 88 行 / 12345 字」。

只给一条就照它自己的说法（与一个消息一个框时一致）；不止一条才报总账：按种类数条数
（思考 / 工具调用 / 工具结果），再把各条的「N 行 / M 字」加起来（数法见
CHAT-TEXT-FOLD-SIZE，两端空白不算）。"
  (if (null (rest messages))
      (chat-message-fold-summary (first messages))
      (let ((reasoning 0) (tool-call 0) (tool-result 0) (lines 0) (chars 0))
        (dolist (message messages)
          (case (chat-message-kind message)
            (:reasoning (incf reasoning))
            (:tool-call (incf tool-call))
            (:tool-result (incf tool-result)))
          (multiple-value-bind (message-lines message-chars)
              (chat-text-fold-size (chat-message-text message))
            (incf lines message-lines)
            (incf chars message-chars)))
        (format nil "过程：~{~a~^ · ~} · 共 ~d 条 / ~d 行 / ~d 字"
                (remove nil
                        (list (and (plusp reasoning) (format nil "思考 ~d" reasoning))
                              (and (plusp tool-call) (format nil "工具调用 ~d" tool-call))
                              (and (plusp tool-result) (format nil "工具结果 ~d" tool-result))))
                (length messages)
                lines
                chars))))
