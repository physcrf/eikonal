;;; 消息的略缩：**语言中立**地判断「这条消息该不该默认折成一行」、那一行写什么，以及
;;; **两个正式回答之间的一串东西怎么并成一个折叠块**（这一步不在界面层，无窗也能验）。
;;;
;;; 为什么在这一层：面板默认不画长正文，是为了让启动（以及回合里每来一条新消息时的整段
;;; 重画）不必去排几十万字符。判断与摘要文本放这儿，GUI 只负责画那个框、管展开状态 ——
;;; 于是无窗审计（历史上的 check-chat-fold；该审计已删）能直接验规则，不必开窗。
;;;
;;; 规则（2026-10-15 用户重申「中间叙述不折叠，也不放进折叠框」）：
;;;
;;;   1. **助手写的一切正文都整段铺开**：正式回答（助手那一步没有工具调用的 `:text`，FINAL-P）
;;;      与**中间叙述**（同一个 role/kind 但 FINAL-P NIL）都不折、也不并进过程块 —— 那是模型
;;;      写给用户看的说明，折起来就看不见了；
;;;   2. **你的消息与模型提问照旧整段显示**：你要看见自己问了什么，模型的选项框也得看得见
;;;      （它根本不是消息，见 QUESTIONS.LISP）；用户那条怎么长都不折；
;;;   3. **要折的只有过程噪音**：思考、工具调用、工具结果 —— 相邻的要折项并成**一个**框、
;;;      报个总账（CHAT-TRANSCRIPT-ITEMS / CHAT-PROCESS-GROUP-SUMMARY），点开才一条条看；
;;;   4. **报错、打断、系统消息不折**（DSH 默认把 turn-error 当独立节点，不进过程块）：它们
;;;      整段显示，也把过程串截断；一串要折的内容里含报错时，界面把框画成红色（见 GUI 的
;;;      CHAT-FOLD-ITEM-INK）。
;;;
;;; **回合跑着时也折，只是先不并串**（用户 2026-10-13 改的口径）：回合还在跑
;;; （`CHAT-SESSION-STATE` 是 `:RUNNING`）时，这一层把每条都看成**不可并串**（`running` 为
;;; 真直接 NIL）；界面据此不并串 —— 每条过程各自成一项、由 GUI 的 CHAT-DRAW-ITEM 各折成
;;; **自己那一行**摘要，收尾那一下才并成最终那一条总账。例外是**同一工具的调用与结果**：
;;; 跑着时也先配成一条（`CHAT-MERGE-TOOL-RESULTS`），否则面板上同一个 bash 会出现两行。
;;; 这一层用 `:RUNNING` 关键字表达，界面把会话状态翻成它（见 GUI 的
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
是同一对 role/kind，但明确标成不是正式回答。**它不决定折不折**（用户 2026-10-15 要「中间
叙述不折叠，也不放进折叠框」）：两者都整段铺开，折的只有思考 / 工具调用 / 工具结果（见
CHAT-MESSAGE-DEFAULT-FOLD-P）。这个判据留着，是因为 DSH 那边正式回答是 answer 锚点、中间
叙述属过程窗口，界面与摘要还要认得出两者。"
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
    (:error "处理失败")
    (:interrupt "已停止")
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

(defvar *chat-tool-presentations* (make-hash-table :test #'equalp)
  "工具名（不分大小写）→ `(:CATEGORY … :TITLE …)`，插件登记自己的工具行。

这是给**环境**用的：dsh 的插件可以带任意工具名（MCP、cordis、项目自己的），而面板的
图标/标题不该硬编码在语言中立的聊天层里。没登记的名字仍然走下面那张 dsh 默认表。
")

(defun register-chat-tool-presentation (tool-name &key category title)
  "登记 TOOL-NAME 的展示档与标题，返回登记后的 plist。

CATEGORY 是折叠行图标那一档（:search / :globe / :browse / :terminal / :edit / :code /
:checklist / :generic …）；TITLE 是行首标题。重复登记覆盖前一条。工具名按字符串比，
不分大小写。"
  (let ((entry (list :category category :title title)))
    (setf (gethash (string tool-name) *chat-tool-presentations*) entry)
    entry))

(defun chat-tool-presentation (tool-name)
  "TOOL-NAME 登记的展示信息；没有给 NIL。"
  (and tool-name
       (gethash (string tool-name) *chat-tool-presentations*)))

(defun chat-tool-display-category (tool-name)
  "工具名 → 展示档（图标 + 标题）。认不出的（含 NIL）算 `:generic`。

档位照 DSH 默认的工具行分类（`ui-tool` 的 TOOL_VARIANTS、以及 web_search / todo_write 那两条
带自己行的 keyed toolview）：搜索（grep/glob）、网页搜索（web_search —— 它另有专用行，用
globe 那一档）、读取（read/read_image/web_fetch/查看类）、终端（bash/pwsh）、编辑
（edit/write）、代码（run_code）、清单（todo_write）、别的（others）。图标本身由界面**画**
（见 GUI 的 CHAT-ICONS.LISP：照 dsh web 那套 SVG 的 16×16 线稿）。"
  (or (getf (chat-tool-presentation tool-name) :category)
      (cond
        ((null tool-name) :generic)
        ((member tool-name '("grep" "glob") :test #'string-equal) :search)
        ((member tool-name '("web_search") :test #'string-equal) :globe)
        ((member tool-name '("read" "read_image" "web_fetch"
                             "cordis_package_inspect" "cordis_runtime_inspect")
                 :test #'string-equal)
         :browse)
        ((member tool-name '("bash" "pwsh") :test #'string-equal) :terminal)
        ((member tool-name '("edit" "write") :test #'string-equal) :edit)
        ((member tool-name '("run_code") :test #'string-equal) :code)
        ((member tool-name '("todo_write") :test #'string-equal) :checklist)
        (t :generic))))

(defun chat-message-display-category (message)
  "这条消息那行前面画哪个图标：`:think` / `:search` / `:globe` / `:browse` / `:terminal` /
`:edit` / `:code` / `:checklist` / `:question` / `:generic`。

推理是 `:think`（DSH 默认的 IconThinkOutline）；工具调用与工具结果按工具名分档（见
CHAT-TOOL-DISPLAY-CATEGORY）；模型提问是 `:question`（IconQuestionOutline）；别的
（出错、打断、系统消息）是 `:generic`（DSH 默认的 others 用 Sparkle 图标）。"
  (case (chat-message-kind message)
    (:reasoning :think)
    (:question :question)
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
    ("subagent" . "子代理")
    ("subagent-fork" . "子代理（继承）")
    ("send-message" . "给子代理发消息")
    ("interrupt-agent" . "打断子代理")
    ("list-agents" . "列出子代理")
    ("workflow" . "工作流")
    ("todo_write" . "更新任务清单")
    ("cordis_package_inspect" . "查看")
    ("cordis_runtime_inspect" . "查看")
    ("cordis_run" . "运行 Cordis 插件")
    ("cordis_stop" . "停止 Cordis 插件")
    ("cordis_undefine" . "移除 Cordis 插件"))
  "工具名 → 行标题（照 dsh web 的 TOOL_TITLE_KEYS 那几张表）。认不出的走 `工具调用`。")

(defun chat-tool-display-title (tool-name)
  "工具名那一行的标题（先看插件登记，再看 dsh 默认表，认不出给 `工具调用`）。"
  (or (getf (chat-tool-presentation tool-name) :title)
      (cdr (assoc tool-name +chat-tool-display-titles+ :test #'string-equal))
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

规则照 DSH 默认（见它的 TURN-PROCESS-INDEPENDENT-KINDS 与 ChatNodeSeat 的
`processWindowReady`）：

  * **折**的只有过程噪音 —— 思考、工具调用、工具结果（那条判据里的窗口内内容）；
  * **不折**：你的消息、模型提问、**助手写的一切正文**（正式回答与中间叙述都不折，用户
    2026-10-15 明确要「中间叙述不折叠，也不放进折叠框」）、出错、打断、系统消息；
  * **回合跑着时不并串**（用户 2026-10-13 的口径）：这里返回 NIL，界面把本回合最后一条
    你的消息之后的每条过程消息各画成自己的折叠行；回合收尾才并成一条总账。RUNNING 就是
    这个开关，别把它当兼容参数忽略掉 —— 忽略了思考时就只剩一个过程组总账 + 实时思考框，
    折叠行全不见了（用户 2026-12-15 报）。

展开状态是界面按项记的，不在这一层。"
  (cond
    ;; 回合跑着：本回合最后一段过程消息各自成项，不在这一层并串。
    (running nil)
    ;; 你的消息：你要看见自己问了什么。
    ((eq (chat-message-role message) :user) nil)
    ;; 模型提问：选项框/问题正文得看得见。
    ((eq (chat-message-kind message) :question) nil)
    ;; 助手写的**一切正文**都不折：正式回答（FINAL-P）与**中间叙述**（模型在两步工具调用
    ;; 之间写的那句，同一个 role/kind 但 FINAL-P NIL）。用户 2026-10-15 明确要「中间叙述
    ;; 不折叠，也不放进折叠框」—— 那是模型写给用户看的说明，折进过程块就看不见了（文件头
    ;; 规则 1）。所以这里只看 role/kind，不再看 FINAL-P 区分两者。
    ((and (eq (chat-message-role message) :assistant)
          (eq (chat-message-kind message) :text))
     nil)
    ;; 过程噪音：折 —— 思考、工具调用、工具结果。
    ((member (chat-message-kind message) '(:reasoning :tool-call :tool-result))
     t)
    ;; 其余（出错、打断、系统消息……）照旧整段显示。
    (t nil)))

(defun chat-message-foldable-p (message &key running)
  "这条消息是不是**要折的项**（并成一个折叠块的元素）—— 就是 CHAT-MESSAGE-DEFAULT-FOLD-P。
单列一个名字是因为 CHAT-TRANSCRIPT-ITEMS 读起来是「把可折的相邻项并起来」。RUNNING 为真
时返回 NIL（本回合的过程项不并串）。"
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


(defvar *chat-merged-tool-messages* (make-hash-table :test #'eq :weakness :key
                                                     :synchronized t)
  "合并出来的工具行 → 调用那条原消息。折叠状态按原调用记：合并行每次刷新都可能换对象，
直接拿它当键，展开状态会一次都留不住。")

(defvar *chat-live-message-keys* (make-hash-table :test #'eq :weakness :key
                                                   :synchronized t)
  "实时消息对象 → 折叠状态键（`:LIVE-REASONING` / `:LIVE-ANSWER`）。实时块每次刷新
都换一个消息对象，展开状态得挂在稳定的键上。")

(defun chat-message-fold-key (message)
  "这条消息的折叠状态该记在谁身上：合并工具行记回调用那条；实时块记到稳定关键字；
其余就是自己。"
  (or (gethash message *chat-merged-tool-messages*)
      (gethash message *chat-live-message-keys*)
      message))

(defun chat-process-group-key (group)
  "过程串 GROUP 的稳定折叠 key：第一条消息的稳定身份。

流式期间合并出的工具行每次刷新都会换对象，这里经 CHAT-MESSAGE-FOLD-KEY 折回调用
那条消息；串往后长、工具结果到齐或回合收尾，key 都不变。"
  (and (consp group)
       (chat-message-fold-key (first group))))

(defun chat-merge-tool-call-and-result (call result)
  "把一次工具调用与它的结果并成一条**显示用**消息。

回合跑着时 `CHAT-TRANSCRIPT-ITEMS` 不并串，以前调用与结果各占一行（面板上就是
「bash」和「bash 结果」两行，用户 2026-11-04 报要合并成一个 bash）。这里把结果正文接在
调用正文后面，kind 仍是 `:tool-call`（标题走工具名，摘要不铺 JSON 参数），展开后命令和
输出都在。

工具名、时间戳取调用那一条；耗时是两段之和；结果报错就标在合并后的这条上。

结果那一段同时记进 `CHAT-MESSAGE-MERGED-RESULT`：折叠行拿它当摘要（参数是 JSON，不
适合），否则跑着时这一行只剩一个工具名，看上去是空的（用户 2026-11-04 报）。"
  (let ((call-duration (chat-message-duration call))
        (result-duration (chat-message-duration result)))
    (let ((merged
            (make-chat-message
             :assistant
             (format nil "~a~%~a"
                     (chat-message-text call)
                     (chat-message-text result))
             :kind :tool-call
             :error-p (chat-message-error-p result)
             :duration (cond ((and call-duration result-duration)
                              (+ call-duration result-duration))
                             (call-duration call-duration)
                             (result-duration result-duration))
             :tool-name (chat-message-tool-name call)
             :timestamp (chat-message-timestamp call))))
      (setf (chat-message-merged-result merged) (chat-message-text result))
      (setf (gethash merged *chat-merged-tool-messages*) call)
      merged)))

(defun chat-merge-tool-results (messages)
  "把 MESSAGES 里的工具调用与后面的同名结果配成一条（其余消息原样、顺序不动）。

按**先进先出**配对：一轮里有多个工具调用时，先出现的调用配先出现的结果（harness 的
结果行不带调用 id，只能按工具名与顺序认）。结果那条换成一条**空消息占位**：摊平投影
按消息个数给 `:MESSAGE` 下标，删掉它后面的消息会整体前移；空消息不产节点、只占下标。
合并后那条留在调用原来的位置。跑着时只对最后一回合调用（见 CHAT-TRANSCRIPT-ITEMS）。
"
  (let* ((items (coerce messages 'vector))
         (count (length items))
         (merged (make-hash-table))
         (pending '()))
    (loop for index from 0 below count
          for message = (aref items index)
          do (case (chat-message-kind message)
               (:tool-call
                (setf pending (append pending (list index))))
               (:tool-result
                (let* ((name (chat-message-tool-name message))
                       (position (if name
                                     (find name pending
                                           :key (lambda (call-index)
                                                  (chat-message-tool-name
                                                   (aref items call-index)))
                                           :test #'equal)
                                     (first pending))))
                  (when position
                    (setf (gethash position merged)
                          (chat-merge-tool-call-and-result
                           (aref items position) message)
                          ;; **结果那条留一个空消息占位**：摊平投影按消息个数给
                          ;; `:MESSAGE` 下标（见 CHAT-SESSION-FLAT-NODES），删掉它
                          ;; 后面的消息下标会整体前移，Tab / 复制就落到别人身上。
                          ;; 空消息不产节点、只占一个下标。
                          (gethash index merged)
                          (make-chat-message :assistant "" :kind :tool-result
                                             :tool-name (chat-message-tool-name message)))
                    (setf pending (delete position pending)))))))
    (loop for index from 0 below count
          collect (gethash index merged (aref items index)))))

(defun chat-transcript-items (messages &key running)
  "把 MESSAGES 切成面板要画的**项**，返回一个列表，元素有两种：

  - 一条消息（消息对象本身）—— 不折的（助手正文、你的消息、模型提问、出错……），或者
    单独一条要折的东西（一个框照旧）；
  - 一个消息列表 —— **相邻的**要折的东西并成的一项，按时间顺序。

相邻的要折的东西并成一项正是「助手两段正文之间的过程内容合成一个折叠块」；助手正文
（含中间叙述）不折，于是它把串截断。

**跑着时不并串**（用户 2026-10-13 的口径）：最后一条你的消息之后的每条过程消息各成
一项、由界面各折成**自己那一行**摘要；工具调用与结果照旧先合成一条（见
CHAT-MERGE-TOOL-RESULTS）。收尾才回到并串规则，把本回合的过程内容并成一条总账。更早
那些回合照旧并串；一条你的消息都没有时按「整段都是本回合」处理。

每项仍包成单条消息的组（UD3.5 的稳定 key 与块折叠模型不变）：过程组从第一条过程消息
起就存在，只是跑着时一组只有一条；跨流式结束/收尾的折叠状态仍由 CHAT-PROCESS-GROUP-KEY
按第一条消息对齐。

**分组本身交给 EIKONAL.FOLD:FOLD-GROUP-ADJACENT**：它只认「相邻 + 可折谓词」，不知道
消息语义；CHAT-MESSAGE-FOLDABLE-P 回答哪些消息属于过程噪音。"
  (let* ((split (and running
                     (position-if (lambda (message)
                                    (eq (chat-message-role message) :user))
                                  messages :from-end t)))
         (prefix (if split (subseq messages 0 (1+ split)) '()))
         (tail (if split (nthcdr (1+ split) messages) messages))
         (tail (if running (chat-merge-tool-results tail) tail)))
    (labels ((blank-p (message)
               ;; 和 MESSAGE-NODE-SESSION 的 CHAT-MESSAGE-BLANK-P 同一判据。它晚于本
               ;; 文件加载，这里只需判断空占位消息，不定义同名函数。
               (let ((text (chat-message-text message)))
                 (or (null text)
                     (zerop (length (string-trim
                                     '(#\Space #\Tab #\Newline #\Return) text))))))
             (group (items)
               (eikonal.fold:fold-group-adjacent
                items :foldable-p #'chat-message-foldable-p))
             (wrap (item)
               ;; 过程组从第一条过程项起就成立：单条可折消息也包成组（UD3.5）。
               ;; 空占位消息（合并工具结果时留下的）不能包成组，否则会冒出一个空折叠行；
               ;; 让它保持单条消息，摊平投影照样按它推进 :MESSAGE 下标。
               (if (and (not (consp item))
                        (not (blank-p item))
                        (chat-message-foldable-p item))
                   (list item)
                   item)))
      (mapcar #'wrap
              (append (group prefix)
                      (if running
                          (mapcar (lambda (message)
                                    (cond
                                      ((blank-p message) message)
                                      ((chat-message-foldable-p message)
                                       (list message))
                                      (t message)))
                                  tail)
                          (group tail)))))))

(defun chat-process-kind-label (message)
  "一串过程内容报总账时，这条算哪一类（工具结果不分对错，都并进「工具结果」一档）。

**总账文案本身已照 DSH 默认改成只报工具调用数/消息数/subagent 数**（见
CHAT-PROCESS-GROUP-SUMMARY），这个 label 只在「一组里只有一类」的旧式单条摘要里还用得到。"
  (case (chat-message-kind message)
    (:reasoning "思考")
    (:tool-call "工具调用")
    (:tool-result "工具结果")
    (t (chat-message-fold-label message))))

(defun chat-process-group-summary (messages &key usage)
  "一串要折的内容（不止一条）那一行的文案，照 DSH 默认的笔法（见它 TurnProcessNodeView 与
locales.ts 的 message.turnProcess.*）：

  `已完成 · N 次工具调用 · N 条消息 · N 个 subagent` —— **只报非零的那些**，顺序就是
  这三个；整串一个工具都没有（只有思考）写 `已思考 · N 条消息`。开头那个状态词照 dsh web
  的 turn-process 标题（`message.turnProcess.worked` / `thoughtForAWhile`），后面的计数是
  用户 2026-10-13 明确要保留的。

USAGE 是这一回合的用量一行（见 CHAT-TURN-USAGE-TEXT），给了就接在末尾 —— 用户
2026-12-05 要求「已完成」那一行直接带上这些记录；整个过程串本来就是可折叠的，所以这些
数字跟着总账一起收/展开，不再单独占一条消息。

不报行数、字数；耗时只在调用方给了 USAGE 时出现（回合那一级）。"
  (let ((suffix (and usage (format nil " · ~a" usage))))
    (if (null (rest messages))
        (let ((single (chat-message-fold-summary (first messages))))
          (if suffix (concatenate 'string single suffix) single))
        (let ((tool-calls 0)
            (tool-activity-p nil)
            (subagents 0))
        (dolist (message messages)
          (case (chat-message-kind message)
            (:tool-call (incf tool-calls) (setf tool-activity-p t))
            (:tool-result (setf tool-activity-p t))
            (:subagent (incf subagents))
            (t nil)))
        (let ((labels '()))
          (when (plusp tool-calls)
            (push (format nil "~d 次工具调用" tool-calls) labels))
          (when (plusp (length messages))
            (push (format nil "~d 条消息" (length messages)) labels))
          (when (plusp subagents)
            (push (format nil "~d 个 subagent" subagents) labels))
          (let ((status (if (or tool-activity-p (plusp subagents))
                            "已完成"
                            "已思考")))
            (if labels
                (format nil "~a · ~{~a~^ · ~}~a" status (nreverse labels) (or suffix ""))
                (concatenate 'string status (or suffix "")))))))))
