;;; 消息的略缩：**语言中立**地判断「这条消息该不该默认折成一行」、那一行写什么，以及
;;; **两个正式回答之间的一串东西怎么并成一个折叠块**（这一步不在界面层，无窗也能验）。
;;;
;;; 为什么在这一层：面板默认不画长正文，是为了让启动（以及回合里每来一条新消息时的整段
;;; 重画）不必去排几十万字符。判断与摘要文本放这儿，GUI 只负责画那个框、管展开状态 ——
;;; 于是无窗审计（dev/audits/check-chat-fold.lisp）能直接验规则，不必开窗。
;;;
;;; 规则（2026-10-13 用户改成「中间叙述不折叠」）：
;;;
;;;   1. **助手写的正文一律整段铺开**：正式回答（助手那一步没有工具调用的 `:text`，FINAL-P）
;;;      与**中间叙述**（模型在两步工具调用之间写的那句话，同一个 role/kind 但 FINAL-P NIL）
;;;      都留着 —— 用户 2026-10-13 明确要「中间叙述不折叠」，因为那是模型写给用户看的说明，
;;;      折进过程块就看不见了；
;;;   2. **你的消息与模型提问照旧整段显示**：你要看见自己问了什么，模型的选项框也得看得见
;;;      （它根本不是消息，见 QUESTIONS.LISP）；用户那条怎么长都不折；
;;;   3. **其余的一切都要折**：思考、工具调用、工具结果、报错、打断、系统消息 —— **一律折**；
;;;      相邻的要折项并成**一个**框、报个总账（CHAT-TRANSCRIPT-ITEMS /
;;;      CHAT-PROCESS-GROUP-SUMMARY，例如「过程：思考 3 · 工具结果 2」），点开才一条条看；
;;;   4. 报错不例外：它也在「其余」里，照样并进折叠块（用户 2026-10-12 明确要的）。整块若
;;;      含报错，界面把框画成红色（见 GUI 的 CHAT-FOLD-ITEM-INK），摘要里也点得出「工具报错」
;;;      「出错」。
;;;
;;; **回合跑着时也折，只是先不并串**（用户 2026-10-13 改的口径）：原来是「跑着时一条都不
;;; 折、整段铺开」，再改成「还是要折，只是不折成最终那一条；思考框留一行滚动」。于是回合
;;; 还在跑（`CHAT-SESSION-STATE` 是 `:RUNNING`）时，规则 1–4 照旧 —— 助手正文照旧整段铺开，
;;; 要折的过程内容各自折成**自己那一行**摘要，但**不**并成一串总账（规则 3 的并串留到收尾
;;; 之后）：跑着时面板上是一列一行高的过程行（思考 / 工具调用 / 工具结果各一行），再配 GUI
;;; 那侧固定一行的实时思考框（CHAT-DRAW-LIVE-REASONING）；回合收尾那一下才并成最终那一条
;;; 总账。这一层用 `:RUNNING` 关键字表达，界面把会话状态翻成它（见 GUI 的
;;; DISPLAY-CHAT-TRANSCRIPT）。
;;;
;;; 展开状态不在这里：那是界面的东西（面板按项记，见 GUI 那侧）。这里只回答
;;; 「默认折不折」「那一行摘要写什么」「哪几条并成一项」。
(cl:in-package #:eikonal.chat)

;;; ---------------------------------------------------------------------------
;;; 正文的（行数 字数）
;;; ---------------------------------------------------------------------------

(defun chat-text-fold-size (text)
  "一段正文去掉两端空白后的（行数 字数），返回两个值。

两端空白去掉再数：模型常常把整段包在一串换行里，不去掉的话一个字的正文也会显示成
「3 行」。空正文（或全是空白）是 0 行 0 字。合并一串内容时要把各条加起来，所以先在这里
把两个数拿出来（见 CHAT-PROCESS-GROUP-SUMMARY）。"
  (let ((trimmed (string-trim '(#\Newline #\Return #\Space #\Tab) text)))
    (values (if (zerop (length trimmed)) 0 (1+ (count #\Newline trimmed)))
            (length trimmed))))

(defun chat-text-fold-summary (text)
  "一段正文的略缩说法：「N 行 / M 字」（数法见 CHAT-TEXT-FOLD-SIZE）。"
  (multiple-value-bind (lines chars) (chat-text-fold-size text)
    (format nil "~d 行 / ~d 字" lines chars)))

;;; ---------------------------------------------------------------------------
;;; 这条是不是正式回答、要不要折、那一行写什么
;;; ---------------------------------------------------------------------------

(defun chat-message-final-answer-p (message)
  "这条消息是不是**一次正式回答**：助手那一步没有工具调用的 `:text`。

后端在收尾时把它标出来（CHAT-MESSAGE 的 FINAL-P）；中间叙述（模型在工具调用之间写的那句）
是同一对 role/kind，但明确标成不是正式回答。**2026-10-13 起两者都不折**（用户要「中间叙述
不折叠」），所以这个判定不再决定折不折（见 CHAT-MESSAGE-DEFAULT-FOLD-P）；留着是为了别的
消费者还能认出「哪一条才是这一回合的正式回答」。"
  (and (chat-message-final-p message)
       (eq (chat-message-role message) :assistant)
       (eq (chat-message-kind message) :text)))

(defun chat-message-fold-label (message)
  "这条消息在略缩摘要里叫什么 —— 摘要一行要能看出它是哪种消息。

工具那两种分得最细（工具调用 / 工具结果 / 工具报错），因为它们形状最不一样；助手的
`:text` 走到这里一定是**中间叙述**（2026-10-13 起它不折，所以实际画面上不会再出现这个
标签，留个说法只是为了让 CHAT-MESSAGE-FOLD-SUMMARY 在任何输入下都造得出字符串）；用户
那条怎么都不折，同样只是兜底。"
  (case (chat-message-kind message)
    (:reasoning "思考")
    (:tool-call "工具调用")
    (:tool-result (if (chat-message-error-p message) "工具报错" "工具结果"))
    (:question "问题")
    (:error "出错")
    (:interrupt "打断")
    (t (case (chat-message-role message)
         (:user "你的消息")
         (:system "系统消息")
         (t "中间叙述")))))

(defun chat-message-fold-summary (message)
  "一条要略缩的消息的**一行摘要**（不含箭头，也不含耗时那类提示；那些由界面决定怎么画）。
例如「工具结果：12 行 / 3456 字」。

这一层只造字符串，不碰 CLIM、不画画。**耗时**（CHAT-MESSAGE-DURATION）也不在这里 ——
它是一条消息自己的秒数，由算出它的后端填、由界面决定格式，摘要里塞进去只会让「认得出是
哪一种消息」这件事变糊。"
  (format nil "~a：~a"
          (chat-message-fold-label message)
          (chat-text-fold-summary (chat-message-text message))))

;;; ---------------------------------------------------------------------------
;;; 一条过程行怎么露面：图标与标题（照 dsh web 的笔法）
;;; ---------------------------------------------------------------------------
;;;
;;; 面板把「两个正式回答之间」的过程画成一块折叠块（见 CHAT-TRANSCRIPT-ITEMS），块里
;;; 每一行长什么样由这里决定：**哪个图标 + 什么标题 + 一行摘要**。dsh web 那边每一行是
;;; 「[图标] 标题 · 摘要 [chevron]」（工具名决定图标与标题：Bash、读取、Grep、编辑、
;;; 写入……）。这一层只说「哪一档图标、标题是什么」，图标本身由界面画（见 GUI 的
;;; CHAT-CATEGORY-GLYPH / CHAT-CATEGORY-ICON-STRING）；于是无窗审计也能把这张对应表钉死。

(defun chat-message-tool-name (message)
  "这条工具行用的是哪个工具（后端给的名字）；不知道就从正文开头认回来。

后端新写的消息把名字放在 CHAT-MESSAGE 的 `%TOOL-NAME` 上；**旧会话**（以及只经假后端的
那种）没有这一格，而工具调用那条的正文是「名字 参数」（见 DSH 后端的
TRANSCRIPT-ROW-MESSAGE），所以从第一个空白前截一段就是名字。工具结果的正文是结果本身，
认不出名字，给 NIL。"
  (let ((name (%chat-message-tool-name message)))
    (if (and (stringp name) (plusp (length name)))
        name
        (when (eq (chat-message-kind message) :tool-call)
          (let* ((text (chat-message-text message))
                 (end (position-if (lambda (char)
                                     (member char '(#\Space #\Tab #\Newline #\Return)))
                                   text)))
            (when (and end (plusp end))
              (subseq text 0 end)))))))

(defun chat-tool-display-category (tool-name)
  "工具名 → 展示档（图标 + 标题）。认不出的（含 NIL）算 `:generic`。

档位照 dsh web 的工具行分类（见其 TOOL_VARIANTS）：搜索（grep/glob/web_search）、读取
（read/read_image/web_fetch/查看类）、终端（bash/pwsh）、编辑（edit/write）、代码
（run_code）。各档共用一种图标：搜索是放大镜、读取是文稿、终端是提示符、编辑是铅笔、
代码是 λ。"
  (cond
    ((null tool-name) :generic)
    ((member tool-name '("grep" "glob" "web_search") :test #'string-equal) :search)
    ((member tool-name '("read" "read_image" "web_fetch"
                         "cordis_package_inspect" "cordis_runtime_inspect")
             :test #'string-equal)
     :browse)
    ((member tool-name '("bash" "pwsh") :test #'string-equal) :terminal)
    ((member tool-name '("edit" "write") :test #'string-equal) :edit)
    ((member tool-name '("run_code") :test #'string-equal) :code)
    (t :generic)))

(defun chat-message-display-category (message)
  "这条消息那行前面画哪个图标：`:think` / `:search` / `:browse` / `:terminal` /
`:edit` / `:code` / `:generic`。

推理是 `:think`（dsh web 的 IconThinkOutline）；工具调用与工具结果按工具名分档（见
CHAT-TOOL-DISPLAY-CATEGORY）；别的（中间叙述、系统、错误、打断）是 `:generic`。"
  (case (chat-message-kind message)
    (:reasoning :think)
    ((:tool-call :tool-result) (chat-tool-display-category (chat-message-tool-name message)))
    (t :generic)))

(defparameter +chat-tool-display-titles+
  '(("grep" . "Grep")
    ("glob" . "Glob")
    ("web_search" . "网页搜索")
    ("web_fetch" . "网页获取")
    ("read" . "读取")
    ("read_image" . "读取图片")
    ("bash" . "Bash")
    ("pwsh" . "Pwsh")
    ("edit" . "编辑")
    ("write" . "写入")
    ("run_code" . "代码")
    ("cordis_package_inspect" . "查看")
    ("cordis_runtime_inspect" . "查看")
    ("cordis_run" . "运行 Cordis 插件")
    ("cordis_stop" . "停止 Cordis 插件")
    ("cordis_undefine" . "移除 Cordis 插件"))
  "工具名 → 行标题（照 dsh web 的 TOOL_TITLE_KEYS 那几张表）。认不出的走 `工具调用`。")

(defun chat-tool-display-title (tool-name)
  "工具名那一行的标题（认不出给 `工具调用`）。"
  (or (cdr (assoc tool-name +chat-tool-display-titles+ :test #'string-equal))
      "工具调用"))

(defun chat-message-display-title (message)
  "这条过程行的标题：推理写「思考」；工具行按工具名给（Bash / 读取 / 编辑……）；别的
按它原来的说法（中间叙述 / 出错 / 打断……，见 CHAT-MESSAGE-FOLD-LABEL）。"
  (case (chat-message-kind message)
    (:reasoning "思考")
    ((:tool-call :tool-result) (chat-tool-display-title (chat-message-tool-name message)))
    (t (chat-message-fold-label message))))

(defun chat-message-default-fold-p (message &key running)
  "这条消息要不要**默认**折成一行摘要。

规则见文件头：**助手写的正文一律整段铺开** —— 正式回答（FINAL-P）与中间叙述都不折（用户
2026-10-13 要「中间叙述不折叠」）；**你的消息与模型提问照旧整段显示**；其余的一切 —— 思考、
工具调用、工具结果、报错、打断、系统消息 —— 一律折。这里只回答「默认折不折」；**展开状态
是界面按项记的**，不在这一层。

RUNNING 留着只为接口兼容（旧脚本按它调用）：2026-10-13 改口径之后，**跑着时折哪些与收尾
后完全一样**，跑着与收尾的区别只在**并串**（见 CHAT-TRANSCRIPT-ITEMS）。"
  (declare (ignore running))
  (cond
    ;; 你的消息：你要看见自己问了什么（再长也不折）。
    ((eq (chat-message-role message) :user) nil)
    ;; 模型提问：选项框/问题正文得看得见（它通常不是一条消息，但留着这条兜底）。
    ((eq (chat-message-kind message) :question) nil)
    ;; 助手写的正文（正式回答与中间叙述）：整段铺开。中间叙述是模型写给用户看的说明，
    ;; 折进过程块就看不见了（用户 2026-10-13 明确要的）。
    ((and (eq (chat-message-role message) :assistant)
          (eq (chat-message-kind message) :text))
     nil)
    ;; 其余全是过程噪音：折。
    (t t)))

(defun chat-message-foldable-p (message &key running)
  "这条消息是不是**要折的项**（并成一个折叠块的元素）—— 就是 CHAT-MESSAGE-DEFAULT-FOLD-P。
单列一个名字是因为 CHAT-TRANSCRIPT-ITEMS 读起来是「把可折的相邻项并起来」。RUNNING 见
CHAT-MESSAGE-DEFAULT-FOLD-P（只影响并串那一步，不影响折不折）。"
  (chat-message-default-fold-p message :running running))

(defun chat-message-process-p (message &key running)
  "旧名字；现在等同于 CHAT-MESSAGE-FOLDABLE-P（规则已从「只并过程内容」扩大成「并所有
要折的东西」，见文件头）。留着只为不弄坏旧脚本。"
  (chat-message-foldable-p message :running running))

;;; ---------------------------------------------------------------------------
;;; 助手正文之间的那一串过程内容并成一个折叠块
;;; ---------------------------------------------------------------------------
;;;
;;; 助手两次写话之间往往夹着十几条东西（思考、工具调用、工具结果、报错）。一条一个折叠框
;;; 时，十几行摘要照样把面板占满，那一段还是看不清。所以把**相邻的、要折的**消息并成一项，
;;; 界面只画一个框、报个总账（见 CHAT-PROCESS-GROUP-SUMMARY）；点开才一条条看。助手正文
;;; （正式回答与中间叙述，见 CHAT-MESSAGE-DEFAULT-FOLD-P）不折，于是它自然把串截断成几段。
;;; 这一层只负责切项与写摘要，展开状态仍在界面按项记。

(defun chat-transcript-items (messages &key running)
  "把 MESSAGES 切成面板要画的**项**，返回一个列表，元素有两种：

  - 一条消息（消息对象本身）—— 不折的（助手正文、你的消息、模型提问），或者单独一条
    要折的东西（一个框照旧）；
  - 一个消息列表 —— **相邻的**要折的东西并成的一项，按时间顺序。

相邻的要折的东西并成一项正是「助手两段正文之间的过程内容合成一个折叠块」；助手正文
（含中间叙述，见 CHAT-MESSAGE-DEFAULT-FOLD-P）不折，于是它把串截断 —— 这是用户
2026-10-13 要的「中间叙述不折叠」。单独一条不包成列表，是为了让「一个回合只有一条思考」
这种最常见的形状与原来一个消息一个框时**逐字节一样**（摘要也还是「思考：N 行 / M 字」）。

RUNNING（回合跑着）为真时**折、但不并串**（用户 2026-10-13 改的口径）：每条要折的消息
各成一项，面板于是画成一列一行高的过程行；收尾（不带 `:RUNNING`）才回到上面的并串规则，
把助手两段正文之间的那些行并成最终那一条总账。"
  (let ((items '())
        (run '()))
    (labels ((flush ()
               (when run
                 (push (if (null (rest run)) (first run) (nreverse run)) items)
                 (setf run '()))))
      (dolist (message messages)
        (cond
          ;; 不折的：照旧自己一项，并把前面攒的串落下来。
          ((not (chat-message-foldable-p message :running running))
           (flush)
           (push message items))
          ;; 跑着：要折的也各自一项（先不并串）。
          (running (push message items))
          ;; 收尾后：相邻的要折项攒起来并串。
          (t (push message run))))
      ;; 收尾这一下必须在 LABELS 的作用域里：串一直连到消息表末尾时（很常见，回合常以
      ;; 工具结果收尾）就靠它落成最后一项。
      (flush))
    (nreverse items)))

(defun chat-process-kind-label (message)
  "一串过程内容报总账时，这条算哪一类（工具结果不分对错，都并进「工具结果」一档）。"
  (case (chat-message-kind message)
    (:reasoning "思考")
    (:tool-call "工具调用")
    (:tool-result "工具结果")
    (t (chat-message-fold-label message))))

(defun chat-process-group-summary (messages)
  "一串要折的内容（不止一条）的一行摘要，照 dsh web 的笔法报个总账，例如
「过程：思考 3 · 工具调用 2 · 工具结果 2」。

只给一条就照它自己的说法（与一个消息一个框时一致）；不止一条才报总账：按**种类**数条数
（思考 / 工具调用 / 工具结果 / 中间叙述 / 出错 / 打断 …，按第一次出现的顺序写）。**不报
行数与字数**：dsh web 那行只报「N 次工具调用 · N 条消息」这种规模，行数/字数由每一条
自己的摘要说（见 CHAT-MESSAGE-FOLD-SUMMARY）。

前缀给读者一个「这是什么」：全是工具行时写「工具」，别的一律「过程」。"
  (if (null (rest messages))
      (chat-message-fold-summary (first messages))
      (let ((order '())
            (counts (make-hash-table :test #'equal))
            (tool-only t))
        (dolist (message messages)
          (let ((label (chat-process-kind-label message)))
            (unless (gethash label counts)
              (push label order))
            (incf (gethash label counts 0)))
          (unless (member (chat-message-kind message) '(:tool-call :tool-result))
            (setf tool-only nil)))
        (format nil "~a：~{~a~^ · ~}"
                (if tool-only "工具" "过程")
                (loop for label in (nreverse order)
                      collect (format nil "~a ~d" label (gethash label counts)))))))
