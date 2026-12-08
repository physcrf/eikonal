;;; 2026-11-02 LF1：本文件保留问题卡片/选择框的渲染；
;;; frame 线程读答案、队列推进与 answerer 入口见 QUESTIONS-ASK.LISP。
;;; 模型向人提问：把问题写进对话面板，选项在面板上摆成一个**选择框**，↑/↓ 移动、回车确认
;;; （见 CHAT.LISP 末尾的钩子一节与 CODE/CHAT/DSH 的问答一节）。
;;;
;;; 两件不同的事，分在两个线程上：
;;;
;;;   * **回合线程**（后端跑一个回合的那个）在 ANSWER-USER-QUESTIONS 里等着。它不能自己
;;;     读键 —— 键是**整个 frame 共享**的那串事件，读它的是命令循环（同 CHAT.LISP 里
;;;     READ-MINIBUFFER-LINE 那段注释）。
;;;   * **frame 线程**跑 COM-ANSWER-USER-QUESTION：把问题写进对话面板、选项框跟着画出来
;;;     （CHAT-DRAW-QUESTION-CHOICE，由面板的显示函数接在整段对话后面画），↑/↓ 挪高亮、
;;;     回车交答案，读完把答案放进 PENDING-QUESTION，再叫醒等着的那个线程。
;;;
;;; 交接靠 frame 的 USER-QUESTION 槽 + 轮询：从别的线程调 EXECUTE-FRAME-COMMAND 会**排队**
;;; （GUI.LISP 的 primary method 只在「就是本线程」时才同步跑），所以把它当成「请 frame
;;; 线程去问」的入口正合适。等待是轮询而不是条件变量 —— 一次问答唯一的超时来源是用户在
;;; 那儿想很久，轮询睡得着，条件变量还得处理跨线程通知与窗口消失两种唤醒。
;;;
;;; **界面在哪儿写**：问题整段写进对话面板那条 :QUESTION 消息（CHAT-APPEND-MESSAGE）——
;;; 标题、细节、选项整段都看得见；选择框接在面板最后面，**框里第一行就是这一问的问题**
;;; （带它的 header），用法提示只留在最下面的迷你缓冲那一行，样子是：
;;;
;;;     【午饭】午饭吃什么？
;;;     ▸ 1. 面
;;;       2. 饭
;;;         （高亮那一项的说明，有才写）
;;;       自己写…
;;;
;;; 高亮那一行蓝字加粗，多选打勾的行带 `[×]`/`[ ]`。「自己写…」那一行回车后回到
;;; READ-MINIBUFFER-LINE（本树里读自由文本的唯一一条路）；一问**没有选项**时不出框，直接
;;; 读一行（与从前一模一样）。
(cl:in-package #:eikonal.editor.chat)

;;; ---------------------------------------------------------------------------
;;; 会话 → 窗口
;;; ---------------------------------------------------------------------------
;;;
;;; 问答请求里只有 agent；后端反查出会话（DSH 的 SESSION-OF-AGENT），界面再按会话找窗口。
;;; 会话到窗口那张表（`*CHAT-SESSION-FRAMES*`）在 SEND-CHAT-MESSAGE 里登记（见 CHAT.LISP），
;;; 一个会话只可能有一个窗口正在跑它的回合；认不出会话时回落到**最近用过的那扇**窗口。

(defun resolve-question-frame (session)
  "这一问该问哪扇窗口：按 SESSION 找，找不到就最近那扇；都没有给 NIL。"
  (or (and session
           (eikonal.clim.sys:with-lock-held (eikonal.editor.chat:*chat-registry-lock*)
             (gethash session eikonal.editor.chat:*chat-session-frames*)))
      eikonal.editor.chat:*last-chat-frame*))

;;; ---------------------------------------------------------------------------
;;; 一个问题、一次问答
;;; ---------------------------------------------------------------------------

(defstruct (pending-question (:constructor %make-pending-question (request &optional (session nil))))
  "正在问人的那一问：请求、答案、取消标志，以及**选择框的当前状态**。

  * REQUEST —— 后端交过来的整份请求（一问或多问）；
  * ANSWER —— 读完的答案 plist（回合线程按它走）；
  * CANCELLED-P —— 人按了 Esc（与「答了空答案」是两件事）；
  * CHOICE —— 正在画的那个选择框的状态（QUESTION-CHOICE 结构）。面板的显示函数按它
    决定画不画框、高亮在哪一行；一问没问完之前一直有值，问完清掉（于是框自然收起）；
  * ABORTED-P —— 回合那边已经不等了（超时、打断、窗口关掉）。选择框读键时每 0.2 秒
    看一次这个标志，看到就收起；否则模型早走了，界面还停在模态框里吃键。"
  (request nil :read-only t)
  ;; 提问的会话（不一定是 frame 当前显示的那条）：卡片要写回它，不能写进用户后来
  ;; 切过去的另一条对话（2026-11-16 全量审查）。
  (session nil :read-only t)
  (answer nil)
  (cancelled-p nil)
  (aborted-p nil)
  (choice nil))

(defun option-labels (question)
  "QUESTION 的选项标签，一个字符串列表。"
  (loop for option across (or (getf question :options) #())
        collect (getf option :label)))

;;; ---------------------------------------------------------------------------
;;; 推荐项：**标签里的约定**，不是协议字段（2026-12-07）
;;; ---------------------------------------------------------------------------
;;;
;;; dsh web 的 QuestionComposer（parseRecommendedLabel）就是这么认的：标签末尾写
;;; `(recommended)` / `（推荐）`，显示时把那截拆掉，答回去的**仍是原标签**。
;;; 那边还有两条规则，这里照抄：
;;;
;;;   * **单选只认第一项**（`labels.slice(0, 1)`）—— 一条单选里「推荐」只能有一个，
;;;     否则高亮该停在哪就没有定义了；
;;;   * **多选把推荐项预先打勾**（e2e 用例「preselects every recommended option and
;;;     submits them unchanged」）。
;;;
;;; 为什么不做成 option 的字段：dsh 的 tool-ask-user 测试明确断言 options 里**没有**
;;; recommended 字段（tool-ask-user.spec.ts:208），标签约定是唯一跨端可用的载体。

(defparameter +recommended-suffixes+
  '("(recommended)" "（recommended）" "(推荐)" "（推荐）")
  "标签末尾的推荐后缀，大小写不敏感（`(Recommended)` 也认）。")

(defun parse-recommended-label (label)
  "把标签末尾的推荐约定拆成 (显示标签 推荐吗)。

  两端空白一并吃掉：`允许一次（推荐）` → `允许一次` / T。**纯函数**。"
  (let ((trimmed (string-right-trim '(#\Space #\Tab) label)))
    (dolist (suffix +recommended-suffixes+)
      (let ((start (- (length trimmed) (length suffix))))
        (when (and (plusp start)
                   (string-equal suffix trimmed :start2 start))
          (return-from parse-recommended-label
            (values (string-right-trim '(#\Space #\Tab)
                                       (subseq trimmed 0 start))
                    t)))))
    (values trimmed nil)))

(defun recommended-option-indices (question)
  "哪些选项下标算「推荐」：单选只看第一项，多选看全部（同 dsh web）。**纯函数**。"
  (let* ((labels (option-labels question))
         (multi (getf question :multi-select))
         (limit (if multi (length labels) (min 1 (length labels)))))
    (loop for index from 0 below limit
          when (nth-value 1 (parse-recommended-label (nth index labels)))
            collect index)))

(defun parse-question-answer (line option-labels &key (multi-select-p nil))
  "把人在迷你缓冲里敲的一行解析成 (值 自定义文本)：值是要选中的标签列表。

  * 全是数字（空白或逗号分开）且在范围内 → 选那些标签（单选只取第一个）；
  * 空行 → 什么都不选（NIL）；
  * 别的 → 当作**自己写的答案**（值 NIL、自定义文本是那一行）。

**纯函数**，审计直接验。范围外的数字算「自己写的答案」—— 人敲 `9` 而只有三个选项时，
把它当成一段正文比当成错误更不容易让人白敲一遍。

面板上的选择框（下面那一段）是主要的选法；这一条现在留给「自己写…」那一行 —— 人接着在
迷你缓冲里敲字，敲数字照样按老规矩当选项选。"
  (let ((line (string-trim '(#\Space #\Tab #\Return #\Newline) line)))
    (if (zerop (length line))
        (values '() nil)
        (let* ((tokens (remove "" (uiop:split-string line :separator '(#\Space #\Tab #\,))
                               :test #'string=))
               (indices (mapcar (lambda (token)
                                  (with-noted-errors () (parse-integer token)))
                                tokens)))
          (if (and indices
                   (every #'integerp indices)
                   (every (lambda (index) (<= 1 index (length option-labels))) indices))
              (values (if multi-select-p
                          (remove-duplicates (mapcar (lambda (index)
                                                       (nth (1- index) option-labels))
                                                     indices)
                                             :test #'string=)
                          (list (nth (1- (first indices)) option-labels)))
                      nil)
              (values '() line))))))

(defun question-card-text (request)
  "面板上那一条 :QUESTION 消息的正文：**只写问题与细节，不列选项**（用户 2026-11-16）。

选项由紧接着的选择框负责（`QUESTION-CHOICE-ROWS`）；把同一份选项再抄进正文，等于让
回复正文把提问整个念一遍 —— 与 dsh web 的口径相反。答完由用户那条消息（`QUESTION-ANSWER-TEXT`）
留下选了什么。"
  (with-output-to-string (stream)
    (loop for question across (getf request :questions)
          for index from 1
          do (format stream "~d) ~@[【~a】~]~a~@[~%~a~]~%"
                     index
                     (getf question :header)
                     (getf question :question)
                     (getf question :detail))
             (when (< index (length (getf request :questions)))
               (terpri stream)))))

(defun question-answer-text (request answers)
  "把回答写成一条**用户消息**的正文：选一下就是用户说了一句（dsh web 的口径）。

ANSWERS 是 `ANSWER-REQUEST-IN-PANEL` 收集的那种 plist 列表（`:ID` `:SELECTED` `:CUSTOM`）。
多问时按 `1)` `2)` 分行；同一问的多个标签用「、」连；自定义文本接在后面。"
  (let ((questions (getf request :questions)))
    (with-output-to-string (out)
      (loop for answer in answers
            for index from 1
            for selected = (coerce (getf answer :selected) 'list)
            for custom = (getf answer :custom)
            do (when (> (length questions) 1)
                 (format out "~d) " index))
               (format out "~{~a~^、~}" selected)
               (when custom
                 (when selected (write-string "；" out))
                 (write-string custom out))
               (when (< index (length questions))
                 (terpri out))))))

(defun question-prompt (index count question)
  "迷你缓冲那一行提示：第几个、问题、选项编号（挤在一行里）。
一问有选项时它只当「自己写…」那一行回车后的提示；没有选项时（自由文本）就是正题。"
  (format nil "[~d/~d] ~a  ~@[~{ ~{~a.~a~}~}~] "
          index count (getf question :question)
          (when (plusp (length (option-labels question)))
            (loop for label in (option-labels question)
                  for option-index from 1
                  collect (list option-index
                                (if (> (length label) 18)
                                    (concatenate 'string (subseq label 0 18) "…")
                                    label))))))

;;; ---------------------------------------------------------------------------
;;; 选择框的状态：↑/↓ 挪到哪一行、多选打了哪几个勾
;;; ---------------------------------------------------------------------------
;;;
;;; 这一层全是**纯逻辑**（只有 QUESTION-CHOICE-ROWS 把状态翻成一行行文本，也一样无窗可验），
;;; 界面那侧只负责「照着画」与「按一个键改一下状态再重画」。审计直接调这些函数。

(defstruct (question-choice (:constructor %make-question-choice (question labels)))
  "面板上那个选择框的当前状态。

  * QUESTION —— 正在问的这一问（eikonal.harness 的形状）；
  * LABELS —— 选项标签（OPTION-LABELS 取出来缓存一份）；
  * INDEX —— 高亮在第几行，0 起；等于 LABELS 长度那一行是「自己写…」；
  * CHOSEN —— 多选时已经打勾的选项下标（0 起，升序），单选时不用。"
  (question nil :read-only t)
  (labels '() :read-only t)
  (index 0)
  (chosen '()))

(defun question-choice-multi-select-p (choice)
  "这一问是不是可多选。"
  (getf (question-choice-question choice) :multi-select))

(defun question-choice-row-count (choice)
  "选择框一共有几行（选项数 + 「自己写…」那一行）。"
  (1+ (length (question-choice-labels choice))))

(defun question-choice-move (choice delta)
  "把高亮上下挪 DELTA 行（到底绕回另一头），返回挪完的位置。"
  (setf (question-choice-index choice)
        (mod (+ (question-choice-index choice) delta)
             (question-choice-row-count choice))))

(defun question-choice-toggle (choice)
  "多选：把当前高亮那一行打勾 / 取消打勾（「自己写…」那一行不动），返回新的已选下标。
单选或高亮在「自己写…」上时什么都不做。"
  (let ((index (question-choice-index choice)))
    (when (and (question-choice-multi-select-p choice)
               (< index (length (question-choice-labels choice))))
      (let ((chosen (question-choice-chosen choice)))
        (setf (question-choice-chosen choice)
              (if (member index chosen)
                  (remove index chosen)
                  (sort (cons index chosen) #'<)))))))

(defun question-choice-custom-selected-p (choice)
  "高亮现在是不是在「自己写…」那一行。"
  (= (question-choice-index choice) (length (question-choice-labels choice))))

(defun question-choice-selected-labels (choice)
  "现在该交回去的选中标签：

  * 多选 —— 打勾的那些，按选项顺序；
  * 单选 —— 高亮那一行；高亮在「自己写…」上时什么都不选。"
  (let ((labels (question-choice-labels choice)))
    (if (question-choice-multi-select-p choice)
        (loop for index in (question-choice-chosen choice)
              collect (nth index labels))
        (let ((index (question-choice-index choice)))
          (if (< index (length labels)) (list (nth index labels)) '())))))

(defun question-choice-current-label (choice)
  "高亮那一行写什么；停在「自己写…」上就给那四个字。"
  (let ((index (question-choice-index choice))
        (labels (question-choice-labels choice)))
    (if (< index (length labels))
        (nth index labels)
        "自己写…")))

(defun question-choice-hint (multi-select-p)
  "选择框的用法提示：**框里最后一行**（选项下面），按 MULTI-SELECT-P 决定有没有空格打勾。

用户 2026-11-16：解释语句放选择框下面，而不是整块选择区的最下面（以前它写在迷你缓冲
那一行，看着像全局状态，和框脱节）。**纯函数**，审计直接验。

2026-12-07 重做（参考 dsh web 的 QuestionComposer）：数字直选早就实现了（1-9 挪高亮）
但**从来没写进提示**，用户不可能发现；这次连「Enter 文字」一起写清楚。"
  (if multi-select-p
      "↑↓ 移动 · 1-9 直选 · 空格 勾选 · 回车 确认 · Esc 取消"
      "↑↓ 移动 · 1-9 直选 · 回车 确认 · Esc 取消"))

(defun question-choice-muted-ink ()
  "选择框的次要墨色（说明、提示、眉毛行）：主题的 SHADOW face；取不到给 NIL（用默认墨）。

和 QUESTIONS-ASK 里画提示同一套：选择框的层次感（主问题 / 选项 / 说明 / 提示）全靠
这一个「淡一档」的墨色，不是靠字号 —— 正文只有一档字号，只能靠墨色分层。"
  (ignore-errors (eikonal.theme:face-ink :shadow :foreground nil)))

(defun question-choice-ui-size (ratio)
  "选择框的字号档：按 UI 字号缩放。

DSH web 的 composer 用 14px 选项 / 16px 标题 / 13px 说明 / 11px 眉毛；这里以
`:ui` 档（默认 14px @0.7）为 1.0，四个档位按同一比例走，换 UI 字号时整框一起变。
"
  (max 8 (round (* *ui-font-size* ratio))))

(defun question-choice-ui-style (ratio &key (face :roman))
  "选择框用的 CLIM text style：`:ui` 族、按 RATIO 缩放的字号。"
  (eikonal.clim:make-text-style :ui face (question-choice-ui-size ratio)))

(defparameter +question-choice-label-indent+ (make-string 4 :initial-element #\Space)
  "选项行/说明行前面留给序号徽标的空位。

比例字下空格宽度跟字号走；4 个空格在 14px 下约 16px，让 20px 徽标（x+2..x+22）
与标签（x+16 起画、实际字盒从 x+16 算）之间留 4–6px。绘制端不依赖这个数：
徽标按行首文字盒定位，chip 是标签后面的独立 text-run。
")

(defun question-choice-rows (choice)
  "选择框里每一行写什么，返回一串 `(文本 种类 高亮吗 choice-index 属性表)`。

  * 种类 :EYEBROW —— 顶上那条上下文（header/多选/第几问）；:TITLE —— 问题本身；
    :OPTION —— 一个选项（文本只含标签，序号由绘制端画成徽标）；:DETAIL —— 选项说明
    （**每一项都有**，不再只给高亮项）；:CUSTOM ——「自己写…」；:HINT —— 用法提示；
    :SPACER —— 空行；
  * 属性表带 `:CHOICE-*`：`:CHOICE-KIND` / `:CHOICE-NUMBER` / `:CHOICE-RECOMMENDED` /
    `:CHOICE-CHOSEN` / `:CHOICE-MULTI` / `:CHOICE-HIGHLIGHTED`。这些属性会随
    text-run 进 STYLE-CONTEXT，绘制端按**行里的文字盒**找它们，不靠行号 —— 长标签
    折行时徽标/chip 不会错位。

**纯函数**（审计直接验）。2026-12-07 按 dsh web 的 QuestionComposer 重做：
眉毛（上下文）→ 加粗的问题 → 每项「序号徽标 + 标签（+ 推荐 chip）+ 说明」→ 自己写
→ 淡墨提示。选项行不再拼 `▸ 1`；高亮/选中由 pill 和徽标表现，文本只管内容。
"
  (let* ((labels (question-choice-labels choice))
         (multi (question-choice-multi-select-p choice))
         (index (question-choice-index choice))
         (chosen (question-choice-chosen choice))
         (question (question-choice-question choice))
         (options (getf question :options))
         (header (getf question :header))
         (rows '()))
    (flet ((push-row (text kind highlighted &optional choice-index props)
             (push (list text kind highlighted choice-index props) rows)))
      ;; 眉毛：header、多选、第几问；不写装饰性重括号，靠字号/墨色分层。
      (let ((crumbs (remove nil (list header
                                      (and multi "多选")
                                      (let ((total (getf question :total)))
                                        (and (and total (> total 1))
                                             (format nil "第 ~d/~d 问"
                                                     (or (getf question :progress) 1)
                                                     total)))))))
        (when crumbs
          (push-row (format nil "~{~a~^ · ~}" crumbs) :eyebrow nil)))
      ;; 问题本身：加粗、独占一行，贴在选项正上方。
      (push-row (getf question :question) :title nil)
      (push-row "" :spacer nil)
      (let ((recommended (recommended-option-indices question)))
        (loop for label in labels
              for row from 0
              for display = (nth-value 0 (parse-recommended-label label))
              for description = (and options
                                     (< row (length options))
                                     (getf (aref options row) :description))
              for recommended-p = (and (member row recommended) t)
              for chosen-p = (and (member row chosen) t)
              do (push-row (concatenate 'string +question-choice-label-indent+ display)
                           :option
                           (= row index)
                           row
                           (list :choice-kind :option
                                 :choice-number (1+ row)
                                 :choice-recommended recommended-p
                                 :choice-chosen chosen-p
                                 :choice-multi multi
                                 :choice-highlighted (= row index)))
                 ;; 说明紧跟它那一项，每一项都写；折行时也属于同一项。
                 (when (and description (plusp (length description)))
                   (push-row (concatenate 'string
                                          +question-choice-label-indent+
                                          description)
                             :detail
                             (= row index)
                             row
                             (list :choice-kind :detail
                                   :choice-number (1+ row)
                                   :choice-highlighted (= row index))))))
      (push-row (concatenate 'string +question-choice-label-indent+ "自己写…")
                :custom
                (question-choice-custom-selected-p choice)
                (length labels)
                (list :choice-kind :custom
                      :choice-highlighted (question-choice-custom-selected-p choice)))
      (push-row "" :spacer nil)
      ;; 用法提示是框的一部分：贴在选项/「自己写…」下面，不再画到迷你缓冲去。
      (push-row (question-choice-hint multi) :hint nil)
      (nreverse rows))))

(defvar *chat-question-choice-records* (make-hash-table :test #'eq :weakness :key)
  "面板 → 最近一帧画出来的那个选择框的**输出记录**（见 CHAT-DRAW-QUESTION-CHOICE）。

面板整段重画时框记录会重建，所以显示函数每次都把新的那条记进来；挪高亮只要
`REDISPLAY` 这一条，不必把整段对话重放一遍（见 REFRESH-QUESTION-CHOICE）。面板被清掉时
CLIM 会把旧记录从那本更新映射里删掉，这里留着的旧记录因此只是「下一次整段重画之前」
的临时值 —— 真要用它之前都先看窗格还在不在（SHEET-GRAFTED-P）。")

(defun question-choice-card-nodes (rows)
  "ROWS（`(TEXT KIND HIGHLIGHTED CHOICE-INDEX PROPS)`）→ 一个 `:card` 块。

纯函数：卡片只描述结构（行、padding、字号/墨色、`:CHOICE-*` 属性）；徽标、pill、
推荐 chip 由 `block-frames` 按**文字盒里的属性**画，不按行号 —— 长标签折行也不会错位。
"
  (let ((children '())
        (line 0)
        (choice-lines '()))
    (loop for (text kind highlighted choice-index props) in rows
          for first = t then nil
          do (unless first
               (push (doc:make-line-break) children))
             (push (doc:make-text-run
                    text
                    :attributes
                    (append
                     (case kind
                       (:eyebrow
                        (list :text-style (question-choice-ui-style 0.79)
                              :ink (question-choice-muted-ink)))
                       (:title
                        (list :text-style (question-choice-ui-style 1.14
                                                                    :face :bold)))
                       (:option
                        (list :text-style (question-choice-ui-style 1.0)))
                       (:detail
                        (list :text-style (question-choice-ui-style 0.93)
                              :ink (question-choice-muted-ink)))
                       (:custom
                        (list :text-style (question-choice-ui-style 1.0)))
                       (:hint
                        (list :text-style (question-choice-ui-style 0.79)
                              :ink (question-choice-muted-ink)))
                       (t nil))
                     (when (integerp choice-index)
                       (list :choice-index choice-index))
                     props))
                   children)
             (when (integerp choice-index)
               (push (cons line choice-index) choice-lines))
             (incf line))
    (doc:make-block
     :card
     (nreverse children)
     :attributes
     (list :padding (question-choice-ui-size 0.86)
           :stretch t
           :row-gap (question-choice-ui-size 0.29)
           :decorations
           (list :choice-p t
                 :radius (question-choice-ui-size 0.86)
                 :pill-radius (question-choice-ui-size 0.57)
                 :choice-rows (nreverse choice-lines))))))

(defun document-surface-question-choice-click (pane choice-index)
  "把选择框高亮挪到 CHOICE-INDEX；返回 T 表示这一问确实在等选择。"
  (let* ((frame (with-noted-errors () (eikonal.clim:pane-frame pane)))
         (pending (and (typep frame 'eikonal) (frame-user-question frame)))
         (choice (and pending (pending-question-choice pending))))
    (when (and choice (integerp choice-index)
               (<= 0 choice-index)
               (< choice-index (question-choice-row-count choice)))
      (setf (question-choice-index choice) choice-index)
      (refresh-question-choice frame)
      t)))

(defun chat-question-choice-nodes (frame)
  "把这一问的选择框做成 document 节点，接在主聊天 surface 的对话末尾。

旧的自绘窗格按输出记录画框（CHAT-DRAW-QUESTION-CHOICE）；surface 是 document，所以
把 QUESTION-CHOICE-ROWS 做成一个 `:card` 块：卡片底、选中 pill、序号徽标/复选框、
推荐 chip 由 block-frames 按行里的 `:CHOICE-*` 属性画，文字仍是 text-run（可选中/复制）。
这些节点不写进会话：答完 CHOICE 清掉，下一次重画就只剩消息。"
  (let* ((pending (and (typep frame 'eikonal) (frame-user-question frame)))
         (choice (and pending (pending-question-choice pending))))
    (when choice
      (append
       (list (doc:make-line-break))
       (list (question-choice-card-nodes (question-choice-rows choice)))
       (list (doc:make-line-break))))))

(defun refresh-question-choice (frame)
  "挪高亮 / 打勾之后只重画选择框那一条记录（不整段重放对话面板）。

**必须在 frame 线程上调**（和 REFRESH-CHAT-TRANSCRIPT 一样）：它动的是窗格上的输出
记录。没有记录（框还没画过）、窗格没了或没挂上时回落到整段重画 —— 那几种时候本来就该
从头画一遍。锁与 REFRESH-CHAT-TRANSCRIPT 共用同一把，免得和别处的整段重放撞上（见那里
的注释）；回落的调用放在锁**外面**，不然同那把不递归的锁会自己等自己。"
  ;; 主聊天面板是 surface 时**没有**输出记录可局部重画：选择框是 document 末尾的
  ;; 临时节点（CHAT-QUESTION-CHOICE-NODES），换高亮就是换节点再重画整块 surface。
  (when (typep frame 'eikonal)
    (return-from refresh-question-choice
      (eikonal.editor.chat:chat-transcript-surface-refresh frame)))
  (eikonal.editor.chat:refresh-chat-transcript frame))

;;; ---------------------------------------------------------------------------
;;; frame 线程上读一个答案（↑/↓/回车/Esc）
;;; ---------------------------------------------------------------------------

