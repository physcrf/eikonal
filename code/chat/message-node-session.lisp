;;; 会话 → document、live 节点与扁平节点。
;;; 节点投影见 MESSAGE-NODE.LISP。
(cl:in-package #:eikonal.chat)

;;; ---------------------------------------------------------------------------
;;; 会话 -> document
;;; ---------------------------------------------------------------------------

(defun live-message-node (text kind)
  (make-message-node
   (make-chat-message :assistant text :kind kind
                      :final-p (eq kind :text))
   :live t))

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

(defun chat-message-markdown-blocks (message)
  "MESSAGE 解析好的 Markdown 块，第一次算、之后复用（渲染缓存，不落盘）。"
  (if (chat-message-markdown-cached-p message)
      (chat-message-markdown-cache message)
      (let ((blocks (chat-markdown-blocks
                     (string-right-trim '(#\Newline #\Return)
                                        (chat-message-text message)))))
        (setf (chat-message-markdown-cached-p message) t
              (chat-message-markdown-cache message) blocks)
        blocks)))

(defun call-with-markdown-context (directory thunk)
  "Bind markdown's inline resolver context to DIRECTORY while THUNK runs.

The markdown package is optional; without it just call THUNK.  The context is
also where relative images resolve, so chat no longer binds an image package
variable."
  (let* ((symbol (markdown-symbol "*INLINE-RESOLVER-CONTEXT*"))
         (context (eikonal.document:make-inline-resolver-context
                   :base-directory directory)))
    (if (and symbol (boundp symbol))
        (progv (list symbol) (list context) (funcall thunk))
        (funcall thunk))))

(defun %stamp-flat-node (node index message first-p)
  "摊平投影里给节点打上它属于哪条消息，以及绘制层要用的数据提示。

这些是**数据**不是样式：主题的 painter 据此分组（消息、代码卡、过程行）。"
  (eikonal.document:node-with-attributes
   node
   (append (list :message index
                 :role (chat-message-role message)
                 :kind (chat-message-kind message)
                 :tool (chat-message-tool-name message)
                 :timestamp (chat-message-timestamp message))
           (when first-p (list :message-first t))
           (eikonal.document:node-attributes node))))

(defvar *flat-node-list-cache*
  (make-hash-table :test #'eq :weakness :key :synchronized t)
  "CHAT-MESSAGE -> (KEY . 摊平后的节点列表)。

摊平投影把每条消息的显示行复制一份打上 :MESSAGE；不缓存的话每次刷新都给整篇
新节点，document 里的旧节点无法复用，版面缓存也全 miss。")
(defun message-flat-nodes (message index &key (header t))
  "MESSAGE 在摊平投影里的顶层节点；内容/下标没变时复用上次那批节点对象。

HEADER 为 NIL 时不发这块消息的角色行/过程行 —— 工具调用与它的结果合成一行时，结果的
那一行不重复画（见 CHAT-SESSION-FLAT-NODES）。"
  (let ((key (list index header
                   (chat-message-role message)
                   (chat-message-kind message)
                   (message-node-expanded-p message)
                   (chat-presentation-signature)
                   ;; 耗时是回合收尾才填的可变字段，头里要显示它：不进 key 的话
                   ;; 流式时缓存的旧头会让「（2.3 秒）」永远不出现。
                   (chat-message-duration message)
                   (chat-message-text message)))
        (cached (gethash message *flat-node-list-cache*)))
    (if (and cached (equal key (car cached)))
        (cdr cached)
        (let* ((first-p t)
               (nodes (loop for node in (message-node-children message :header header)
                            collect (let ((node (%stamp-flat-node
                                                node index message first-p)))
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

(defun chat-group-duration (messages)
  "一串过程内容总共花了多少秒；算不出来给 NIL。

优先把每条消息自己记的 :DURATION 加起来（后端逐步报的）；没有就退回首尾时间戳的差
（只有整秒精度）。"
  (let* ((messages (remove-if #'chat-message-blank-p messages))
         (durations (remove nil (mapcar #'chat-message-duration messages))))
    (cond
      ;; 后端逐步报的耗时加起来最准；只有个别步骤报了也照样加（空的跳过）。
      (durations (reduce #'+ durations))
      (t
       (let ((first (chat-message-timestamp (first messages)))
             (last (chat-message-timestamp (car (last messages)))))
         (when (and first last (> last first))
           (- last first)))))))

(defun chat-group-summary-node (messages index)
  "过程串折叠之后那一行：图标 + 一句总账（次数 + 用时）。

返回节点列表；`%STAMP-FLAT-NODE` 会给它们打上 :MESSAGE / :GROUP，于是 Tab 能认出
「光标在过程串上」并翻这一串（见 CHAT-SURFACE-TOGGLE-FOLD）。"
  (let* ((duration (chat-group-duration messages))
         ;; 空消息既不算条数也不进摘要（它们本来就不占行）。
         (label (chat-process-group-summary
                 (remove-if #'chat-message-blank-p messages)))
         (text (format nil " ~a~@[ · 用时 ~a 秒~]"
                       label
                       (and duration (chat-format-seconds duration)))))
    (list (eikonal.document:make-inline-object (make-chat-icon :sparkle :ink *meta-ink*))
          (eikonal.document:make-text-run
           text
           :attributes (append '(:group t :bold t)
                               (when *meta-ink* (list :ink *meta-ink*))))
          (eikonal.document:make-line-break)
          (eikonal.document:make-line-break))))

(defun chat-format-seconds (seconds)
  (if (< seconds 10)
      (format nil "~,1f" seconds)
      (format nil "~d" (round seconds))))

(defun chat-session-flat-nodes (session)
  "把会话摊平成**顶层**节点序列（T8c-2 第①步）。

每条消息的显示行（角色行、正文、空行）从 `MESSAGE-NODE-CHILDREN` 里提出来接到顶层，
带上 `:MESSAGE`（消息下标）与 `:ROLE`。于是文档位置能落到**字符**上：

  * 折叠消息免费的：`MESSAGE-NODE-CHILDREN` 对着折叠的消息本来就只给一行摘要；
  * 代码块/表格仍是块节点，留在顶层（它们内部还是块粒度）；
  * 实时思考/回答仍是块（`LIVE-MESSAGE-NODE`），以后再摊。

未变的消息复用 `MESSAGE-FLAT-NODES` 缓存里的节点对象，主 surface 才能在刷新时
用 EQ 比对出「只变了尾部」，做增量替换。"
  (let ((nodes '())
        (index 0)
        (running (eq (chat-session-state session) :running)))
    (dolist (item (chat-transcript-items (chat-session-messages session)
                                         :running running))
      (cond
        ;; 相邻的思考/工具调用/工具结果并成**一项**：折叠时只画一行总账（次数 + 用时），
        ;; 展开才一条条列出来。以前一条一行，空思考与空 bash 也各占一行，过程一长就刷屏
        ;; （用户 2026-11-02 报「很多空的思考和 bash」）。
        ((consp item)
         (if (funcall *group-expanded-p* (first item))
             (dolist (message item)
               (unless (chat-message-blank-p message)
                 (dolist (node (message-flat-nodes message index))
                   (push node nodes)))
               (incf index))
             (progn
               (dolist (node (chat-group-summary-node item index))
                 (push (%stamp-group-node node index (first item)) nodes))
               (incf index (length item)))))
        (t
         (unless (chat-message-blank-p item)
           (dolist (node (message-flat-nodes item index))
             (push node nodes)))
         (incf index))))
    (nreverse nodes)))

(defun chat-message-blank-p (message)
  "这条过程消息有没有内容（正文去掉空白之后是空的）。
空思考 / 空 bash 结果不该占一行 —— 用户 2026-11-02 报「很多空的思考和 bash」。"
  (let ((text (chat-message-text message)))
    (or (null text)
        (zerop (length (string-trim '(#\Space #\Tab #\Newline #\Return) text))))))

(defun %stamp-group-node (node index message)
  "给过程串那一行打上与「第一条消息」相同的归属（:GROUP 已经在文本 run 的属性里）。"
  (%stamp-flat-node node index message
                    (eq (eikonal.document:node-kind node) :text)))

(defun tool-result-of (call result)
  "RESULT 是不是 CALL（一条工具调用）的结果：紧随其后、同一条工具。"
  (and (eq (chat-message-kind call) :tool-call)
       (eq (chat-message-kind result) :tool-result)
       (equal (chat-message-tool-name call) (chat-message-tool-name result))))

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

(defun chat-session-document (session &key extra-nodes flat document)
  "把 SESSION 的消息做成一个 SIMPLE-DOCUMENT：一条消息一个 message-node。

FLAT 为真时改成**摊平投影**：消息的子节点提到顶层、带 `:MESSAGE` 属性，见
`CHAT-SESSION-FLAT-NODES`。

EXTRA-NODES 直接接在末尾（不写进会话、不进消息缓存）：主聊天 surface 用它把「模型
正在问人」的选择框画出来 —— 那一块是临时界面，答完就该消失（见 CHAT.LISP 的
CHAT-QUESTION-CHOICE-NODES）。

DOCUMENT 给了就**原地同步节点**（只替换非 EQ 的尾巴），不给就新建；主聊天 surface
用它做增量刷新。每次调用都从会话现取消息，所以 document 窗口按 g 重画时看到的总是
最新的对话。会话正在流式生成时，live-reasoning / live-answer 各追加一条带 :LIVE T 的
message-node（思考在前、回答在后）；它们不写进会话的消息序列，那一步落成消息后自己
就消失了。"
  (call-with-markdown-context
   (chat-session-anchor session)
   (lambda ()
     (let* ((messages (mapcar #'make-message-node (chat-session-messages session)))
            (reasoning (chat-session-live-reasoning session))
            (answer (chat-session-live-answer session))
            (live-nodes
              (append (when (and reasoning (plusp (length reasoning)))
                        (list (live-message-node reasoning :reasoning)))
                      (when (and answer (plusp (length answer)))
                        (list (live-message-node answer :text))))))
       (let ((nodes (append (if flat (chat-session-flat-nodes session) messages)
                            live-nodes extra-nodes)))
         (if document
             (eikonal.document:sync-document-nodes document nodes)
             (eikonal.document:make-simple-document :nodes nodes)))))))
