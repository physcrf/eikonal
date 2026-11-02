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
(cl:in-package #:eikonal.editor.base)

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
           (eikonal.clim.sys:with-lock-held (*chat-registry-lock*)
             (gethash session *chat-session-frames*)))
      *last-chat-frame*))

;;; ---------------------------------------------------------------------------
;;; 一个问题、一次问答
;;; ---------------------------------------------------------------------------

(defstruct (pending-question (:constructor %make-pending-question (request)))
  "正在问人的那一问：请求、答案、取消标志，以及**选择框的当前状态**。

  * REQUEST —— 后端交过来的整份请求（一问或多问）；
  * ANSWER —— 读完的答案 plist（回合线程按它走）；
  * CANCELLED-P —— 人按了 Esc（与「答了空答案」是两件事）；
  * CHOICE —— 正在画的那个选择框的状态（QUESTION-CHOICE 结构）。面板的显示函数按它
    决定画不画框、高亮在哪一行；一问没问完之前一直有值，问完清掉（于是框自然收起）；
  * ABORTED-P —— 回合那边已经不等了（超时、打断、窗口关掉）。选择框读键时每 0.2 秒
    看一次这个标志，看到就收起；否则模型早走了，界面还停在模态框里吃键。"
  (request nil :read-only t)
  (answer nil)
  (cancelled-p nil)
  (aborted-p nil)
  (choice nil))

(defun option-labels (question)
  "QUESTION 的选项标签，一个字符串列表。"
  (loop for option across (or (getf question :options) #())
        collect (getf option :label)))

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
                                  (ignore-errors (parse-integer token)))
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
  "把整份请求写成给人看的几段话（面板上那一条 :QUESTION 消息的正文）。"
  (with-output-to-string (stream)
    (loop for question across (getf request :questions)
          for index from 1
          do (format stream "~d) ~@[【~a】~]~a~@[~%~a~]~%"
                     index
                     (getf question :header)
                     (getf question :question)
                     (getf question :detail))
             (loop for label in (option-labels question)
                   for option-index from 1
                   do (format stream "     ~d. ~a~%" option-index label))
             (when (getf question :multi-select)
               (format stream "     （可多选）~%"))
             (unless (getf question :options)
               (format stream "     （直接写你的答案）~%"))
             (when (< index (length (getf request :questions)))
               (terpri stream)))))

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
  "选择框的用法提示：画在最下面的迷你缓冲那一行，按 MULTI-SELECT-P 决定有没有空格打勾。

  **纯函数**，审计直接验。放在这儿而不是散在 READ-QUESTION-CHOICE 里，是因为框里第一行
  已经是问题本身（见 QUESTION-CHOICE-ROWS），用法提示只剩这一处。"
  (format nil "请选择：↑/↓ 移动，回车确认~:[~;，空格打勾~]，Esc 取消" multi-select-p))

(defun question-choice-rows (choice)
  "选择框里每一行写什么，返回一串 `(文本 种类 高亮吗)`：

  * 种类 :TITLE —— 顶上那一行问题（带 header）；:OPTION —— 一个选项；:DETAIL —— 高亮
    那一项的说明（有才写）；:CUSTOM —— 最后那行「自己写…」；
  * 高亮吗 —— 界面按它换墨色 / 加粗。

**纯函数**（审计直接验）：行首 `▸ ` 是高亮，多选打勾带 `[×]` / `[ ]`。"
  (let* ((labels (question-choice-labels choice))
         (multi (question-choice-multi-select-p choice))
         (index (question-choice-index choice))
         (chosen (question-choice-chosen choice))
         (question (question-choice-question choice))
         (options (getf question :options))
         (rows '()))
    (flet ((push-row (text kind highlighted)
             (push (list text kind highlighted) rows)))
      ;; 顶上这一行是**问题本身**（带 header）：问的是哪一问，就贴在选项正上方 ——
      ;; 而不是让它只出现在最下面的迷你缓冲里（见 READ-QUESTION-CHOICE 那一行）。
      (push-row (format nil "~@[【~a】~]~a"
                        (getf question :header)
                        (getf question :question))
                :title nil)
      (loop for label in labels
            for row from 0
            do (push-row (format nil "~a~a~d. ~a"
                                 (if (= row index) "▸ " "  ")
                                 (if multi (if (member row chosen) "[×] " "[ ] ") "")
                                 (1+ row)
                                 label)
                         :option
                         (= row index)))
      (let ((description (and options
                              (< index (length labels))
                              (getf (aref options index) :description))))
        (when description
          ;; 缩进对齐到「标签」那一列（多选前面多了 [ ] 那四格）。
          (push-row (format nil "~a~a" (if multi "         " "     ") description)
                    :detail nil)))
      (push-row (format nil "~a~a自己写…"
                        (if (question-choice-custom-selected-p choice) "▸ " "  ")
                        (if multi "    " ""))
                :custom
                (question-choice-custom-selected-p choice))
      (nreverse rows))))

(defvar *chat-question-choice-records* (make-hash-table :test #'eq :weakness :key)
  "面板 → 最近一帧画出来的那个选择框的**输出记录**（见 CHAT-DRAW-QUESTION-CHOICE）。

面板整段重画时框记录会重建，所以显示函数每次都把新的那条记进来；挪高亮只要
`REDISPLAY` 这一条，不必把整段对话重放一遍（见 REFRESH-QUESTION-CHOICE）。面板被清掉时
CLIM 会把旧记录从那本更新映射里删掉，这里留着的旧记录因此只是「下一次整段重画之前」
的临时值 —— 真要用它之前都先看窗格还在不在（SHEET-GRAFTED-P）。")

(defun chat-question-choice-nodes (frame)
  "把这一问的选择框做成 document 节点，接在主聊天 surface 的对话末尾。

旧的自绘窗格按输出记录画框（CHAT-DRAW-QUESTION-CHOICE）；surface 是 document，所以
把 QUESTION-CHOICE-ROWS 的每一行做成 text-run + line-break。这些节点不写进会话：
答完 CHOICE 清掉，下一次重画就只剩消息。

为什么要有它：模型提问时，问题卡片（含选项）本来就是会话里的一条消息，surface 看得见；
看不见的是**高亮在哪一行** —— 方向键在改状态，屏幕上却没有任何变化。"
  (let* ((pending (and (typep frame 'eikonal) (frame-user-question frame)))
         (choice (and pending (pending-question-choice pending))))
    (when choice
      (append
       (list (eikonal.document:make-line-break))
       (loop for (text kind highlighted) in (question-choice-rows choice)
             for first = t then nil
             append (append (unless first
                              (list (eikonal.document:make-line-break)))
                            (list (eikonal.document:make-text-run
                                   text
                                   :attributes
                                   (append (when (or (eq kind :title)
                                                     highlighted)
                                             '(:bold t))
                                           ;; **高亮那一行要铺底色**，不能只靠加粗：
                                           ;; 等宽字体没有真正的粗体面时 `:BOLD` 画出来和
                                           ;; 常规一模一样（实测两行墨量 151 : 151），行首那个
                                           ;; `▸` 又只有 24 个像素 —— 于是整个框看上去「没有
                                           ;; 选中项」，方向键按下去毫无反应（用户 2026-11-02
                                           ;; 报「没有光标选择，像卡死一样」）。
                                           (when highlighted
                                             (list :background-ink
                                                   (document-surface-selection-ink))))))))
       (list (eikonal.document:make-line-break))))))

(defun chat-draw-question-choice (pane pending)
  "把 PENDING 那一问的选择框画在面板最后面（高亮那一行蓝字加粗）。

调用者是 CHAT.LISP 的 DISPLAY-CHAT-TRANSCRIPT：它把整段对话写完之后接上这一块 ——
选择框是**临时**界面，不进会话，所以按 frame 上挂着的那一问画，任何一次重画都画得出它。

框整体包在 `UPDATING-OUTPUT` 里（带一个固定的 UNIQUE-ID），返回的那条记录记进
`*CHAT-QUESTION-CHOICE-RECORDS*`：挪高亮时按它局部重画（见 REFRESH-QUESTION-CHOICE），
不必整段重放 —— 会话一长，方向键的迟钝就全出在这一遍重放上（实测 2 万字时一次 65MS，
整趟 150MS）。记录在哪儿画、`UPDATING-OUTPUT` 的语义本来就是为这种「一小块会变」准备的。"
  (let ((choice (pending-question-choice pending)))
    (when choice
      (terpri pane)
      (setf (gethash pane *chat-question-choice-records*)
            (eikonal.clim:updating-output (pane :unique-id 'chat-question-choice)
              (eikonal.clim:surrounding-output-with-border
                  (pane :shape :rounded :padding-x 6 :padding-y 4)
                (dolist (row (question-choice-rows choice))
                  (destructuring-bind (text kind highlighted-p) row
                    (declare (ignore kind))
                    (eikonal.clim:with-drawing-options
                        (pane :ink (if highlighted-p eikonal.clim:+blue+ eikonal.clim:+black+)
                              :text-face (if highlighted-p :bold :roman))
                      (format pane "~a~%" text))))))))))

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
      (chat-transcript-surface-refresh frame)))
  (refresh-chat-transcript frame))

;;; ---------------------------------------------------------------------------
;;; frame 线程上读一个答案（↑/↓/回车/Esc）
;;; ---------------------------------------------------------------------------

