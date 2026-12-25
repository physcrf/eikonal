;;; 会话 → document、live 节点与扁平节点。
;;; 节点投影见 MESSAGE-NODE.LISP。
(cl:in-package #:eikonal.chat)

;;; ---------------------------------------------------------------------------
;;; 会话 -> document
;;; ---------------------------------------------------------------------------

(defun live-message-node (text kind &key start)
  "实时思考/回答的块节点。折叠状态挂到稳定关键字上（见 CHAT-MESSAGE-FOLD-KEY）：
实时消息对象每次刷新都换，拿它当键的话展开一次都留不住。"
  (let ((message (make-chat-message :assistant text :kind kind
                                    :final-p (eq kind :text)
                                    :live-start start)))
    (setf (gethash message *chat-live-message-keys*)
          (if (eq kind :reasoning) :live-reasoning :live-answer))
    (make-message-node message :live t)))

(defun chat-session-markdown (session)
  "Serialize SESSION's messages as Markdown (headers + each message's blocks)."
  (with-output-to-string (out)
    (dolist (message (chat-session-messages session))
      (format out "## ~a~%~%" (message-node-header-label message))
      (let ((blocks (chat-message-markdown-blocks message)))
        (when blocks
          (write-string (chat-markdown-serialize-blocks blocks) out)
          (terpri out)))
      (terpri out))))

(defun chat-empty-code-block-p (block)
  "这个块是不是**空代码块**（围栏里有语言、没内容）。

空围栏照样会被画成一张卡：左上角语言标签、右上角「复制」，正文一片空白 —— 脑子里
写代码块时常常先敲一对围栏再填，中间那段就是空的（用户 2026-11-03 报「对话框里莫名
有一个空的 lisp 代码框」）。"
  (and (eq (getf block :kind) :code)
       (let ((text (or (getf block :text) "")))
         ;; 空 = 去掉空白、不可见字符（NBSP / 零宽空格 / BOM）和**围栏记号本身**之后
         ;; 什么都不剩。后一条是关键：```` 这种四反引号（回复里自套一层围栏时常用）
         ;; 被解析成代码块时，正文常常只剩围栏记号 —— 画出来就是一张空的卡：左上角没有
         ;; 语言、右上角一个「复制」（用户 2026-11-03 报）。
         ;; **不再把反引号当空白**：markdown 那边修好之前，四反引号会被解析成「语言 = 一粒
         ;; 反引号」的错块，拿这条兜底；现在围栏按长度认，代码块里一行 ``` 是**正文**，
         ;; 把它当空丢掉会把代码吃残（用户 2026-11-03 报「内容全被包进去了」）。
         (every (lambda (ch)
                  (or (member ch '(#\Space #\Tab #\Newline #\Return #\Page))
                      (member (char-code ch) '(160 8203 65279))))
                text))))

(defun chat-normalize-blocks (blocks)
  "把一串块收拾干净；返回新列表。

反引号语言那种错块会**连着好几块**（` ```` `开口后每一行各成一块），所以一块降级之后，
紧跟其后仍然解析成代码块的兄弟块也一起降级 —— 否则第一块成了段落，剩下的还画成一张
没抬头的小卡（用户 2026-11-03 看到的第二张框）。"
  (let ((demote nil)
        (result '()))
    (dolist (block blocks)
      (cond
        ((and (eq (getf block :kind) :code)
              (find #\` (or (getf block :language) "")))
         (setf demote t)
         (push (chat-block-as-text block) result))
        ((and demote (eq (getf block :kind) :code))
         (push (chat-block-as-text block) result))
        (t
         (setf demote nil)
         (push block result))))
    (nreverse result)))

(defun chat-block-as-text (block)
  "把代码块当成普通段落：引用了文件行号的那种本来就该按正文画。"
  (list :kind :text
        :runs (list (list :text (or (getf block :text) "")))
        :source (or (getf block :source) (getf block :text))))

(defun chat-message-markdown-blocks (message)
  "MESSAGE 解析好的 Markdown 块，第一次算、之后复用（渲染缓存，不落盘）。

空代码块直接丢掉：画出来是一张没内容的卡，只有语言标签和「复制」按钮。"
  (if (chat-message-markdown-cached-p message)
      (chat-message-markdown-cache message)
      (let ((blocks (chat-normalize-blocks
                     (remove-if #'chat-empty-code-block-p
                                (chat-markdown-blocks
                                 (string-right-trim '(#\Newline #\Return)
                                                    (chat-message-text message)))))))
        (setf (chat-message-markdown-cached-p message) t
              (chat-message-markdown-cache message) blocks)
        blocks)))

(defun call-with-markdown-context (directory thunk)
  "Bind markdown's inline resolver context to DIRECTORY while THUNK runs.

The Markdown subsystem is optional; without it just call THUNK.  The context is
also where relative images resolve, so chat no longer binds an image package
variable."
  (let* ((symbol (markdown-symbol "*INLINE-RESOLVER-CONTEXT*"))
         (context (eikonal.document:make-inline-resolver-context
                   :base-directory directory)))
    (if (and symbol (boundp symbol))
        (progv (list symbol) (list context) (funcall thunk))
        (funcall thunk))))

(defun %stamp-flat-node (node index message first-p &key after-summary extra-attributes)
  "摊平投影里给节点打上它属于哪条消息，以及绘制层要用的数据提示。

这些是**数据**不是样式：主题的 painter 据此分组（消息、代码卡、过程行）。
EXTRA-ATTRIBUTES 原样接在后面（过程串抬头/成员行用，见 CHAT-SESSION-FLAT-NODES）。

AFTER-SUMMARY 为真时，这一条消息的第一行再盖一个 `:AFTER-SUMMARY`：它前面紧挨着的
是过程串收起来之后那行总账（见 CHAT-SESSION-FLAT-NODES），排版据此不留一整个消息间距
—— 否则总账行和它下面的正文之间空出一整行（用户 2026-11-04 报「已完成那一行和下面
内容之间的空行去掉」）。"
  (eikonal.document:node-with-attributes
   node
   (append (list :message index
                 :role (chat-message-role message)
                 :kind (chat-message-kind message)
                 :tool (chat-message-tool-name message)
                 :timestamp (chat-message-timestamp message))
           (when first-p (list :message-first t))
           (when (and first-p after-summary) (list :after-summary t))
           extra-attributes
           (eikonal.document:node-attributes node))))

(defvar *flat-node-list-cache*
  (make-hash-table :test #'eq :weakness :key :synchronized t)
  "CHAT-MESSAGE -> (KEY . 摊平后的节点列表)。

摊平投影把每条消息的显示行复制一份打上 :MESSAGE；不缓存的话每次刷新都给整篇
新节点，document 里的旧节点无法复用，版面缓存也全 miss。")
(defun message-flat-nodes (message index &key (header t) after-summary group-member
                                                  (group-id nil))
  "MESSAGE 在摊平投影里的顶层节点；内容/下标没变时复用上次那批节点对象。

HEADER 为 NIL 时不发这块消息的角色行/过程行 —— 工具调用与它的结果合成一行时，结果的
那一行不重复画（见 CHAT-SESSION-FLAT-NODES）。

GROUP-MEMBER 为真时这一条是**过程串里面的成员行**：每个节点都盖 `:GROUP-MEMBER`，
排版据此缩进一档（见 chat 的主题化外观）。GROUP-ID 是所属过程组的稳定 key，盖
`:CHAT-GROUP-ID`，通用块折叠适配器据此隐藏成员。

AFTER-SUMMARY / GROUP-MEMBER 进缓存键：同一条消息紧跟在总账行后面、或者在展开的串里
当成员，节点属性不同，不能共用一批节点对象。"
  (let ((key (list index header after-summary group-member group-id
                   (chat-message-role message)
                   (chat-message-kind message)
                   (message-node-expanded-p message)
                   (chat-presentation-signature)
                   ;; 耗时是回合收尾才填的可变字段，头里要显示它：不进 key 的话
                   ;; 流式时缓存的旧头会让「（2.3 秒）」永远不出现。
                   (chat-message-duration message)
                   *chat-transcript-running*
                   (chat-message-live-start message)
                   (chat-message-text message)))
        (cached (gethash message *flat-node-list-cache*)))
    (if (and cached (equal key (car cached)))
        (cdr cached)
        (let* ((first-p t)
               (extra (append (when group-member '(:group-member t))
                              (when group-id (list :chat-group-id group-id))))
               (nodes (loop for node in (message-node-children message :header header)
                            collect (let ((node (%stamp-flat-node
                                                node index message first-p
                                                :after-summary after-summary
                                                :extra-attributes extra)))
                                      ;; 只有第一个**文字/对象**节点算消息开头；
                                      ;; 角色行/时间被主题关掉时开头是 LINE-BREAK，
                                      ;; 别把「消息首行」标在一个换行上。
                                      (unless (eq (eikonal.document:node-kind node)
                                                  :line-break)
                                        (setf first-p nil))
                                      node))))
          (setf (gethash message *flat-node-list-cache*) (cons key nodes))
          nodes))))

(defvar *group-expanded-p* (lambda (message) (declare (ignore message)) nil)
  "过程串（相邻的思考/工具调用/工具结果并成的那一项）是不是展开的；键是串里**第一条**消息。

默认收着：折叠起来就是一行总账。这一层不认识界面，由图形层绑成
`CHAT-GROUP-EXPANDED-P`（键同样是那第一条消息，串往后长时第一条稳定）。")

(defun chat-group-summary-node (messages index &key open usage)
  "过程串**折叠之后**那一行：图标 + 一句总账（次数）；只有一条过程消息时是那一条自己的
折叠行（图标 + 标题 + 正文第一行，按面板宽度截断）。

用时**不写在这儿**：面板最下面那行状态已经有整个回合的总用时，这里再写一遍就是同一件
事出现两次（用户 2026-11-04 要求去掉）。

OPEN 为真时这一串是**展开**的：这一行不消失，留在成员行上面当抬头（也是折叠回去的
把手，用户 2026-11-04 报「总账行展开之后无法再折叠」）。展开时末尾只留一个换行 —— 多
出来的那条是折叠态用来和下面正文隔开的空行，抬头后面紧接成员行时不需要。

返回节点列表；`%STAMP-FLAT-NODE` 会给它们打上 :MESSAGE / :GROUP，于是 Tab 能认出
「光标在过程串上」并翻这一串（见 CHAT-SURFACE-TOGGLE-FOLD）。"
  (declare (ignore index))
  (let ((messages (remove-if #'chat-message-blank-p messages)))
    (labels ((as-group-node (node)
               ;; `:group` 让光标落在图标/标题/摘要上时 Tab 翻的也是这一组，而不是
               ;; 退化成「翻这一条消息」。
               (eikonal.document:node-with-attributes
                node
                (append '(:group t)
                        (eikonal.document:node-attributes node)))))
      (if (and messages (null (rest messages)))
          ;; UD3.5 之后单条过程消息也被包成一个过程组；它不该显示「N 行 / M 字」，
          ;; 而是恢复成单条消息折叠行原来的样子（图标 + 标题 + 正文第一行，按面板
          ;; 宽度截断；用户 2026-12-15 要求恢复）。展开时不再重复摘要。
          (append
           (mapcar #'as-group-node
                   (chat-process-header-nodes
                    (first messages)
                    :summary (not open)
                    :collapsed (not open)))
           (when usage
             (list (eikonal.document:make-text-run
                    (format nil " · ~a" usage)
                    :attributes (append '(:group t)
                                        (when *meta-ink*
                                          (list :ink *meta-ink*))))))
           (list (eikonal.document:make-line-break))
           (unless open (list (eikonal.document:make-line-break))))
          (let* (;; 空消息既不算条数也不进摘要（它们本来就不占行）。
                 (label (chat-process-group-summary messages :usage usage))
                 (text (format nil " ~a" label)))
            (append
             (list (eikonal.document:make-inline-object
                    (make-chat-icon :sparkle :ink *meta-ink*))
                   (eikonal.document:make-text-run
                    text
                    :attributes (append '(:group t :bold t)
                                        (when *meta-ink*
                                          (list :ink *meta-ink*))))
                   (eikonal.document:make-line-break))
             ;; 折叠态多留一条换行：它和下面的正文之间那段空白由排版的消息间距来给。
             (unless open (list (eikonal.document:make-line-break)))))))))

(defun chat-session-flat-nodes (session)
  "把会话摊平成**顶层**节点序列（T8c-2 第①步）。

每条消息的显示行（角色行、正文、空行）从 `MESSAGE-NODE-CHILDREN` 里提出来接到顶层，
带上 `:MESSAGE`（消息下标）与 `:ROLE`。于是文档位置能落到**字符**上：

  * 折叠消息免费的：`MESSAGE-NODE-CHILDREN` 对着折叠的消息本来就只给一行摘要；
  * 代码块/表格仍是块节点，留在顶层（它们内部还是块粒度）；
  * 实时思考/回答仍是块（`LIVE-MESSAGE-NODE`），以后再摊；
  * 回合跑着时同一工具的调用与结果并成一条（`CHAT-MERGE-TOOL-RESULTS`），结果那条换成
    空消息占位 —— 不产节点，但保住后面消息的 `:MESSAGE` 下标。

未变的消息复用 `MESSAGE-FLAT-NODES` 缓存里的节点对象，主 surface 才能在刷新时
用 EQ 比对出「只变了尾部」，做增量替换。

紧跟在总账行（折叠起来的过程串）后面的那条消息，第一行带 `:AFTER-SUMMARY`（见
`%STAMP-FLAT-NODE`）：排版据此用过程间距而不是一整个消息间距，总账行下面不再空一行。"
  (let* ((messages (chat-session-messages session))
         (items (chat-transcript-items messages :running
                                       (eq (chat-session-state session) :running)))
         (running (eq (chat-session-state session) :running))
         ;; 最近一条用户消息的位置：只有它之后的过程串属于「本回合」，用量也只接到
         ;; 本回合最后一个总账行上（用户 2026-12-05 要求把记录写进「已完成」那行）。
         (last-user (position-if (lambda (message)
                                   (eq (chat-message-role message) :user))
                                 messages :from-end t))
         (usage-text (and (not running) (chat-turn-usage-text session)))
         (last-turn-group
           (when usage-text
             (let ((message-index 0)
                   (found nil))
               (dolist (item items found)
                 (when (and (consp item)
                            (>= message-index (if last-user (1+ last-user) 0)))
                   (setf found item))
                 (incf message-index (if (consp item) (length item) 1))))))
         (nodes '())
         (index 0)
         ;; 上一项是收起来的过程串总账行 → 下一条消息的第一行不吃整个消息间距。
         (after-summary nil))
    (dolist (item items)
      (cond
        ;; 相邻的思考/工具调用/工具结果并成**一项**：折叠时只画一行总账（次数），
        ;; 展开才一条条列出来。以前一条一行，空思考与空 bash 也各占一行，过程一长就刷屏
        ;; （用户 2026-11-02 报「很多空的思考和 bash」）。
        ((consp item)
         ;; UD3.5：过程组是 eikonal 文档里的可折叠块（:CHAT-PROCESS-GROUP），
         ;; 成员始终作为后续顶层节点投影；折叠由通用 block-fold 适配器按
         ;; :CHAT-GROUP-ID 隐藏，不再按投影时删节点。
         (let* ((group-key (chat-process-group-key item))
                (expanded (funcall *group-expanded-p* group-key))
                (usage (and (eq item last-turn-group) usage-text))
                (header (chat-group-summary-node item index :open expanded :usage usage))
                (children (loop for node in header
                                for first-p = t then nil
                                collect (%stamp-group-node node index (first item)
                                                           first-p :open expanded)))
                (block (eikonal.document:make-block
                        :chat-process-group children
                        :attributes (list :message index
                                          :role (chat-message-role (first item))
                                          :kind (chat-message-kind (first item))
                                          :message-first t
                                          :group t
                                          :group-header t
                                          :group-open expanded
                                          :compact t
                                          :block-id group-key
                                          :chat-group-id group-key))))
           (push block nodes)
           (dolist (message item)
             (unless (chat-message-blank-p message)
               ;; 单条过程组（一条思考 / 一次工具调用）的抬头就是这条消息自己的折叠
               ;; 行：成员行不再画第二遍「思考」（用户 2026-12-25 截图：两行标题嵌套）。
               ;; 展开靠整组的 block-fold，所以成员正文始终按展开投；抬头已经占了
               ;; 第一行，成员那个给标题收尾的前导换行也一并去掉。
               (let* ((single (null (rest item)))
                      (eikonal.chat:*message-expanded-p*
                        (if single
                            (lambda (message) (declare (ignore message)) t)
                            eikonal.chat:*message-expanded-p*))
                      (member-nodes (message-flat-nodes message index
                                                        :group-member t
                                                        :group-id group-key
                                                        :header (not single))))
                 (when single
                   (loop while (and member-nodes
                                    (eq (eikonal.document:node-kind (first member-nodes))
                                        :line-break))
                         do (pop member-nodes)))
                 (dolist (node member-nodes)
                   (push node nodes))))
             (incf index))
           (setf after-summary (not expanded))))
        (t
         (unless (chat-message-blank-p item)
           (dolist (node (message-flat-nodes item index
                                             :after-summary after-summary))
             (push node nodes)))
         (incf index)
         (setf after-summary nil))))
    (nreverse nodes)))

(defun chat-message-blank-p (message)
  "这条过程消息有没有内容（正文去掉空白之后是空的）。
空思考 / 空 bash 结果不该占一行 —— 用户 2026-11-02 报「很多空的思考和 bash」。"
  (let ((text (chat-message-text message)))
    (or (null text)
        (zerop (length (string-trim '(#\Space #\Tab #\Newline #\Return) text))))))

(defun %stamp-group-node (node index message first-p &key open)
  "给过程串那一行打上与「第一条消息」相同的归属（:GROUP 已经在文本 run 的属性里）。

FIRST-P 必须给**这一行的第一个盒**（图标）盖上 `:MESSAGE-FIRST`：绘制层是拿「一行
第一个盒的节点属性」认消息的，图标不带这个标记时总账那一行就被当成「同一条消息的后续
行」，拿不到消息间距 —— 于是它贴在用户气泡下沿上，看上去像压在蓝框里
（用户 2026-11-03 报）。

OPEN（这一串展开着）时再盖 `:GROUP-OPEN` 与 `:GROUP-HEADER`：抬头整行都算过程串的
把手（Tab 收回整串，不管光标落在图标还是文字上），成员行的光标归属则要跳过它
（见 CHAT-SURFACE-MESSAGE-RANGE）。"
  (%stamp-flat-node node index message first-p
                    :extra-attributes (when open
                                        '(:group t :group-open t :group-header t))))

(defun chat-flat-node-message (node)
  "摊平投影里 NODE 属于哪条消息（下标），不属于任何消息给 NIL。"
  (getf (eikonal.document:node-attributes node) :message))

(defun chat-flat-message-at-position (document position)
  "DOCUMENT（摊平投影）的 POSITION 属于哪条消息：返回 (values 消息下标 角色)。

篇末（INDEX = 节点数，即 `(count, 0)`）折到最后一个带 `:MESSAGE` 的节点；否则
聊天跟底后光标正好在篇末，TAB 折叠 / 复制当前消息会误报“不在消息上”。"
  (let* ((count (eikonal.document:document-node-count document))
         (index (eikonal.document:document-position-index position)))
    (when (plusp count)
      (loop for i downfrom (min index (1- count)) to 0
            for node = (eikonal.document:document-node-at document i)
            for attributes = (eikonal.document:node-attributes node)
            when (getf attributes :message)
              return (values (getf attributes :message)
                             (getf attributes :role))))))

(defun chat-flat-message-at-offset (document offset)
  "DOCUMENT（摊平投影）里第 OFFSET 个字符属于哪条消息：返回
(values 消息下标 消息内偏移 角色)；越界或落在额外节点上给 NIL。"
  (let ((base 0)
        (starts (make-hash-table))
        (total (eikonal.document:document-character-count document)))
    (when (or (minusp offset) (>= offset total))
      (return-from chat-flat-message-at-offset nil))
    (loop for index from 0 below (eikonal.document:document-node-count document)
          for node = (eikonal.document:document-node-at document index)
          for attributes = (eikonal.document:node-attributes node)
          for owner = (getf attributes :message)
          for length = (length (eikonal.document:node-plain-text node))
          do (when owner
               (unless (nth-value 1 (gethash owner starts))
                 (setf (gethash owner starts) base))
               (when (< offset (+ base length))
                 (return-from chat-flat-message-at-offset
                   (values owner (- offset (gethash owner starts))
                           (getf attributes :role)))))
             (incf base length))))

(defun chat-session-document (session &key extra-nodes flat document live-only (live t))
  "把 SESSION 的消息做成一个 SIMPLE-DOCUMENT：一条消息一个 message-node。

FLAT 为真时改成**摊平投影**：消息的子节点提到顶层、带 `:MESSAGE` 属性，见
`CHAT-SESSION-FLAT-NODES`。

EXTRA-NODES 直接接在末尾（不写进会话、不进消息缓存）：主聊天 surface 用它把「模型
正在问人」的选择框画出来 —— 那一块是临时界面，答完就该消失（见 CHAT.LISP 的
CHAT-QUESTION-CHOICE-NODES）。

DOCUMENT 给了就**原地同步节点**（只替换非 EQ 的尾巴），不给就新建；主聊天 surface
用它做增量刷新。每次调用都从会话现取消息，所以 document 窗口按 g 重画时看到的总是
最新的对话。会话正在流式生成时，LIVE 为真（默认）会再追加 live-reasoning / live-answer
各一条带 :LIVE T 的 message-node（思考在前、回答在后）；它们不写进会话的消息序列，那一步
落成消息后自己就消失了。

**主聊天 surface 传 `:LIVE NIL`**：实时思考/回答由独立的 CHAT-LIVE-PANE 显示（见
CHAT-LIVE-PANE.LISP）。把 live 节点留在转录 document 里，每片分片都会改 document
revision，整篇重排 60~80ms —— 这正是流式期间卡顿的根源。LIVE-ONLY 为真时只产 live
节点（给实时小窗格用，不落历史消息）。"
  (call-with-markdown-context
   (chat-session-anchor session)
   (lambda ()
     (let* ((messages (unless (or live-only flat)
                        ;; FLAT 分支用 `CHAT-SESSION-FLAT-NODES` 自己从消息建顶层节点，
                        ;; 这份 `messages` 只喂给非 FLAT 分支。以前不分形状都先 MAPCAR 一遍
                        ;; `MAKE-MESSAGE-NODE`：2000 条消息上光算缓存键就 ~12ms（LP1.0 实测），
                        ;; 而结果在 FLAT 下直接扔掉 —— 主聊天 surface 正是 FLAT。
                        (mapcar #'make-message-node (chat-session-messages session))))
            (reasoning (and live (chat-session-live-reasoning session)))
            (answer (and live (chat-session-live-answer session)))
            (live-nodes
              (append (when (and reasoning (plusp (length reasoning)))
                        (list (live-message-node
                               reasoning :reasoning
                               :start (chat-session-live-reasoning-start session))))
                      (when (and answer (plusp (length answer)))
                        (list (live-message-node answer :text))))))
       (let ((nodes (append (cond (live-only nil)
                                  (flat (chat-session-flat-nodes session))
                                  (t messages))
                            live-nodes extra-nodes)))
         (if document
             (eikonal.document:sync-document-nodes document nodes)
             ;; 投影来源标记：这份 document 的内容真相是 SESSION 的 message list；
             ;; 只读窗口据此选 :BUILDER backend（见 DOCUMENT-PROJECTION）。
             (eikonal.document:make-simple-document
              :nodes nodes :projection :builder)))))))
