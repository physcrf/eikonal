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
  * ABORTED-P —— 回合那边已经不等了（超时、打断、窗口关掉）。选择框读键时每 0.2 秒
    看一次这个标志，看到就收起；否则模型早走了，界面还停在模态框里吃键。"
  (request nil :read-only t)
  ;; 提问的会话（不一定是 frame 当前显示的那条）：卡片要写回它，不能写进用户后来
  ;; 切过去的另一条对话（2026-11-16 全量审查）。
  ;; 提问的会话：后端给的就是它；没给时由 com-answer-user-question 回落成
  ;; frame 当前那条（所以这里不再是 :READ-ONLY）。
  (session nil)
  (answer nil)
  (cancelled-p nil)
  (aborted-p nil)
  ;; --- 2026-12-10：非阻塞问答题（ASK-PANE）的进度 ---
  ;; 一份请求可能有好几问：INDEX 是正在问第几问（0 基），ANSWERS 是已经答完的
  ;; （push 进去的倒序，收尾时 nreverse）。PANE-STATE 是当前那张 ASK-PANE 的状态，
  ;; 收掉/答完之后置 NIL —— 中止轮询靠它认「这一张还在不在」。
  (index 0)
  (answers '())
  (pane-state nil)
  (card-appended-p nil))

(defun %question-options-vector (question)
  "QUESTION 的 :OPTIONS 收成 vector；形状由后端定，list/vector/nil 都认。

  以前各处写死 `across'，碰到 list 就 `The value (...) is not of type VECTOR'
  从 `%APPEND-QUESTION-CARD' 一路炸出去，被 COM-ANSWER-USER-QUESTION 的
  handler-case 咽掉，界面上只剩半张卡片、键全部没有路由。"
  (etypecase (getf question :options)
    (null #())
    (vector (getf question :options))
    (list (coerce (getf question :options) 'vector))))

(defun option-labels (question)
  "QUESTION 的选项标签，一个字符串列表。"
  (loop for option across (%question-options-vector question)
        collect (getf option :label)))

(defun option-descriptions (question)
  "QUESTION 每个选项的说明（缺省 NIL）；与 OPTION-LABELS 一一对应。"
  (loop for option across (%question-options-vector question)
        collect (getf option :description)))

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

选项由迷你缓冲上方的 ASK-PANE 表单负责（`QUESTIONS-ASK.LISP`）；把同一份选项再抄进正文，等于让
回复正文把提问整个念一遍 —— 与 dsh web 的口径相反。答完由用户那条消息（`QUESTION-ANSWER-TEXT`）
留下选了什么。"
  (let ((questions (getf request :questions)))
    ;; 容器形状同样不是我们定的：后端（JSON → plist）给 list 也给 vector。
    ;; 写死 `across' 时，list 形状的请求会在这里抛
    ;; `The value (...) is not of type VECTOR'，被 COM-ANSWER-USER-QUESTION 的
    ;; handler-case 咽掉，卡片画一半、键全不路由（2026-12-14「选择框卡死」）。
    (declare (type (or null list vector) questions))
    (setf questions (etypecase questions
                      (null #())
                      (vector questions)
                      (list (coerce questions 'vector))))
    (with-output-to-string (stream)
      (loop for question across questions
            for index from 1
            do (format stream "~d) ~@[【~a】~]~a~@[~%~a~]~%"
                       index
                       (getf question :header)
                       (getf question :question)
                       (getf question :detail))
               (when (< index (length questions))
                 (terpri stream))))))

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

;;; ---------------------------------------------------------------------------
;;; frame 线程上读一个答案（↑/↓/回车/Esc）
;;; ---------------------------------------------------------------------------
