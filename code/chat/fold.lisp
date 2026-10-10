;;; 长消息的略缩：**语言中立**地判断「这条消息该不该默认折成一行」以及那一行写什么。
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
;;;      过程噪音，默认各折成一行摘要，点开才看全文；
;;;   3. 别的种类（`:text` / `:question` …）要超过 `+CHAT-FOLD-TEXT-MESSAGE-CHARS+`
;;;      （默认 2000）才折 —— 这个上限是**故意放宽**的：助手正常的一段回答不该被折，
;;;      用户要看见它。
;;;
;;; 展开状态不在这里：那是界面的东西（面板按消息对象记，见 GUI 那侧）。这里只回答
;;; 「默认折不折」与「那一行摘要写什么」。
(cl:in-package #:eikonal.chat)

(defparameter +chat-fold-text-message-chars+ 2000
  "非过程的那些种类（`:text` / `:error` / `:question` …）超过这么多**字符**才默认略缩。

**故意放宽**：助手正常的一段回答（一两千字的说明、几段代码）不该被折掉，用户要一眼看见；
只有真的是一大段正文时才折。过程性的那三种（思考 / 工具调用 / 工具结果）一律折，不看长度
（见 CHAT-MESSAGE-DEFAULT-FOLD-P）。")

(defun chat-text-fold-summary (text)
  "一段正文的略缩说法：「N 行 / M 字」。

两端空白去掉再数：模型常常把整段包在一串换行里，不去掉的话一个字的正文也会显示成
「3 行」。空正文（或全是空白）是「0 行 / 0 字」。"
  (let ((trimmed (string-trim '(#\Newline #\Return #\Space #\Tab) text)))
    (format nil "~d 行 / ~d 字"
            (if (zerop (length trimmed)) 0 (1+ (count #\Newline trimmed)))
            (length trimmed))))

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
