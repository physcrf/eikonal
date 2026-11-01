;;; 聊天消息的 document 投影：一条消息 = 一个 message-node（block 节点）。
;;;
;;; Phase 5 的起点。消息本体还是 CHAT-MESSAGE（角色、正文、种类、耗时……），这里只是给它
;;; 一个节点形状，好让一个会话能作为 document 被 DRAW-DOCUMENT 画出来：
;;;
;;;   子节点 = 角色行（User / Assistant / System + 种类/streaming 标记）+
;;;            Markdown 各块（text-run / line-break，粗体/斜体/代码落成节点属性）+
;;;            末尾空行
;;;
;;; 块节点的默认 RENDER-NODE 按行排子节点（见 GUI 的 RENDERER.LISP），所以这里不需要
;;; 任何 CLIM 代码。`node-plain-text` 仍然回答消息原文（不是「角色行 + 正文」），这样
;;; document 的纯文本投影还是对话内容本身。
(cl:in-package #:eikonal.chat)

;;; ---------------------------------------------------------------------------
;;; message-node
;;; ---------------------------------------------------------------------------

(defclass message-node (eikonal.document:block)
  ((%message :initarg :message :reader message-node-message))
  (:documentation
   "一条聊天消息作为块节点：MESSAGE 是原来的 CHAT-MESSAGE，子节点是它的显示行。"))

(defmethod eikonal.document:node-plain-text ((node message-node))
  (chat-message-text (message-node-message node)))

(defmethod print-object ((node message-node) stream)
  (print-unreadable-object (node stream :type t)
    (format stream "~a ~a" (chat-message-role (message-node-message node))
            (let ((text (chat-message-text (message-node-message node))))
              (if (> (length text) 24)
                  (concatenate 'string (subseq text 0 24) "…")
                  text)))))

(defun message-node-role-label (message)
  "消息的角色行：`User` / `Assistant` / `System`。"
  (string-capitalize (string (chat-message-role message))))

(defvar *markdown-math-resolver* nil
  "If non-NIL, called with a `$...$` expression; return an object to render as an
inline object, or NIL to keep the expression as text.")

(defvar *markdown-image-resolver* nil
  "If non-NIL, called with (URL ALT) for Markdown images; return an object to
render as an inline object, or NIL to keep the alt text.")

(defvar *link-node-maker* nil
  "If non-NIL, a function of (LABEL URL) that returns the document node for a
Markdown link, or NIL to fall back.

eikonal.link installs its MAKE-LINK-NODE here when it is loaded (see
INSTALL-CHAT-LINK-NODE-MAKER there).  Without the package a link is a text run
with a :LINK attribute, which is still a link to the renderer -- just not a
link-object.  The package is optional, so chat must never require it.")

(defun link-node-maker ()
  "The function CHAT uses to turn a Markdown link run into a node, or NIL.

Priority: *LINK-NODE-MAKER*, then EIKONAL.LINK:MAKE-LINK-NODE looked up at
runtime (the link package may have been loaded after chat), then nothing."
  (or *link-node-maker*
      (let* ((package (find-package "EIKONAL.LINK"))
             (symbol (and package (find-symbol "MAKE-LINK-NODE" package))))
        (and symbol (fboundp symbol) symbol))))

(defun markdown-symbol (name)
  "Look up NAME in EIKONAL.MARKDOWN at runtime, or NIL when the package is absent."
  (let ((package (find-package "EIKONAL.MARKDOWN")))
    (and package (find-symbol name package))))

(defun markdown-provider (name)
  (let ((symbol (markdown-symbol name)))
    (and symbol (fboundp symbol) symbol)))

(defun call-with-markdown-resolvers (thunk)
  "Bind eikonal.markdown's resolver hooks to chat's while THUNK runs.
The markdown package is optional, so lookup is runtime-only; without it just call THUNK."
  (let ((math (markdown-symbol "*MARKDOWN-MATH-RESOLVER*"))
        (image (markdown-symbol "*MARKDOWN-IMAGE-RESOLVER*"))
        (link (markdown-symbol "*LINK-NODE-MAKER*")))
    (if (and math image link)
        (progv (list math image link)
            (list *markdown-math-resolver* *markdown-image-resolver*
                  (link-node-maker))
          (funcall thunk))
        (funcall thunk))))

(defun chat-markdown-blocks (text)
  "Parse TEXT with eikonal.markdown; without the package, one plain-text block."
  (let ((parse (markdown-provider "MARKDOWN-BLOCKS")))
    (if parse
        (funcall parse text)
        (list (list :kind :text :runs (list (list :text text)))))))

(defun %plain-block-text (block)
  "没有 eikonal.markdown 时一个块的文本：`:TEXT`，或者把它的 `:RUNS` 接起来。

之前只读 `:TEXT`，而 `CHAT-MARKDOWN-BLOCKS` 的退化块给的是 `:RUNS`，于是正文变成空串
—— 没有 markdown 包时聊天面板只剩角色行（T8c-2② 切到摊平投影时暴露出来）。"
  (or (getf block :text)
      (with-output-to-string (out)
        (dolist (run (getf block :runs))
          (write-string (or (getf run :text) "") out)))))

(defun chat-markdown-block-nodes (block)
  "Convert one Markdown block to document nodes; plain text without the package."
  (let ((convert (markdown-provider "MARKDOWN-BLOCK-NODES")))
    (if convert
        (funcall convert block)
        (list (eikonal.document:make-text-run
               (%plain-block-text block)
               :attributes '(:code t))))))

(defun chat-markdown-serialize-blocks (blocks &key (prefer-source t))
  "Serialize BLOCKS with eikonal.markdown; plain text without the package."
  (let ((serialize (markdown-provider "MARKDOWN-SERIALIZE-BLOCKS")))
    (if serialize
        (funcall serialize blocks :prefer-source prefer-source)
        (with-output-to-string (out)
          (dolist (block blocks)
            (format out "~a~%" (%plain-block-text block)))))))

(defun make-chat-link-node (label url &key heading-level)
  "LABEL pointing at URL as a document node.

Prefers the registered maker (a link-object node from eikonal.link); without it
the link stays a text run carrying :LINK, so plain chat still shows links."
  (let ((maker (link-node-maker)))
    (or (and maker (funcall maker label url))
        (eikonal.document:make-text-run
         label
         :attributes (append (list :link url)
                             (when heading-level
                               (list :heading-level heading-level)))))))

(defun message-node-header-label (message &key live)
  "角色行：角色名 + 非正文种类 / 工具名 / 耗时 + live 的 streaming 标记。"
  (let* ((role (message-node-role-label message))
         (kind (chat-message-kind message))
         (tool (and (member kind '(:tool-call :tool-result))
                    (chat-message-tool-name message)))
         (duration (chat-message-duration message))
         (tags (append (unless (eq kind :text)
                         (list (string-capitalize (string kind))))
                       (when tool (list tool))
                       (when duration (list (format nil "~,1fs" duration)))
                       (when live (list "streaming")))))
    (if tags
        (format nil "~a (~{~a~^, ~})" role tags)
        role)))

(defun message-node-time-label (message)
  "本地时间的 HH:MM；消息没有时间戳（旧会话/手工构造）就是 NIL。"
  (let ((stamp (chat-message-timestamp message)))
    (when stamp
      (multiple-value-bind (second minute hour) (decode-universal-time stamp)
        (declare (ignore second))
        (format nil "~2,'0d:~2,'0d" hour minute)))))

(defvar *message-expanded-p* (lambda (message) (declare (ignore message)) t)
  "Function from CHAT-MESSAGE to whether its body is expanded in the document
projection.  The default expands everything; the chat panel binds the real fold
state (`CHAT-MESSAGE-EXPANDED-P`).")

(defun message-node-expanded-p (message)
  (funcall *message-expanded-p* message))

(defun message-node-children (message &key live)
  "MESSAGE 的显示行：角色行、Markdown 各块（行内 run 化）、末尾空行。

LIVE 为真时角色行带 streaming 标记。没有 eikonal.markdown 时正文退回纯文本。

角色行与内联时间是否出现由主题的 *CHAT-PRESENTATION* 决定（见 PRESENTATION.LISP）：
dsh 主题不要正文的角色行，也不要内联时间（时间画在右侧）。"
  (let* ((role (chat-message-role message))
         (kind (chat-message-kind message))
         (header-p (chat-presentation-role-header-p role kind))
         (process-p (and (not (eq kind :text))
                         (not (eq role :user))
                         (chat-presentation-feature :process)))
         (time (and header-p
                    (not live)
                    (not process-p)
                    (chat-presentation-inline-time-p)
                    (message-node-time-label message))))
    (append
     (when header-p
       (if process-p
           (chat-process-header-nodes message)
           (list (eikonal.document:make-text-run
                  (message-node-header-label message :live live)
                  :attributes '(:bold t)))))
     (when time
       (list (eikonal.document:make-text-run
              (format nil "  ~a" time)
              :attributes '(:time t))))
     (list (eikonal.document:make-line-break))
     (if (and (not live)
              (chat-message-default-fold-p message)
              (not (message-node-expanded-p message)))
         (list (eikonal.document:make-text-run
                "…（已折叠，Tab 展开）"
                :attributes '(:italic t))
               (eikonal.document:make-line-break)
               (eikonal.document:make-line-break))
         (call-with-markdown-resolvers
          (lambda ()
            (append (loop for block in (chat-message-markdown-blocks message)
                          append (chat-markdown-block-nodes block))
                    (list (eikonal.document:make-line-break)))))))))

(defvar *message-node-cache*
  (make-hash-table :test #'eq :weakness :key :synchronized t)
  "CHAT-MESSAGE -> (KEY . MESSAGE-NODE)。键包含 live/折叠状态与正文；
非 live 消息正文不变时直接复用节点，流式只重建正在变的那一条。")

(defun %message-node-key (message live)
  (list live
        (and (not live)
             (chat-message-default-fold-p message)
             (not (message-node-expanded-p message)))
        ;; 主题换了角色行/时间口径，旧节点树不能再复用。
        (chat-presentation-signature)
        (chat-message-text message)))

(defun make-message-node (message &key live)
  "把 CHAT-MESSAGE 包成一个 message-node（:BLOCK，块类型 :MESSAGE）。

LIVE 为真表示这是会话里正在流式生成的回答（还没落成消息），属性里记 :LIVE T，
角色行末尾带 streaming 标记。同一消息在 live/折叠/正文都没变时复用上一棵节点树。"
  (let* ((key (%message-node-key message live))
         (cached (gethash message *message-node-cache*)))
    (if (and cached (equal key (car cached)))
        (cdr cached)
        (let ((node
                (make-instance 'message-node
                               :message message
                               :block-kind :message
                               :children (message-node-children message :live live)
                               :attributes (list :role (chat-message-role message)
                                                 :kind (chat-message-kind message)
                                                 :final-p (chat-message-final-p message)
                                                 :timestamp (chat-message-timestamp message)
                                                 :live live))))
          (setf (gethash message *message-node-cache*) (cons key node))
          node))))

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

(defun call-with-image-base-directory (directory thunk)
  "Bind EIKONAL.IMAGE:*IMAGE-BASE-DIRECTORY* by name when the package is present.

The image package is optional, so lookup is runtime-only; without it just call THUNK."
  (let ((symbol (let ((package (find-package "EIKONAL.IMAGE")))
                  (and package (find-symbol "*IMAGE-BASE-DIRECTORY*" package)))))
    (if (and symbol (boundp symbol))
        (progv (list symbol) (list directory) (funcall thunk))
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
(defun message-flat-nodes (message index)
  "MESSAGE 在摊平投影里的顶层节点；内容/下标没变时复用上次那批节点对象。"
  (let ((key (list index
                   (chat-message-role message)
                   (chat-message-kind message)
                   (message-node-expanded-p message)
                   (chat-presentation-signature)
                   (chat-message-text message)))
        (cached (gethash message *flat-node-list-cache*)))
    (if (and cached (equal key (car cached)))
        (cdr cached)
        (let* ((first-p t)
               (nodes (loop for node in (message-node-children message)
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

(defun chat-session-flat-nodes (session)
  "把会话摊平成**顶层**节点序列（T8c-2 第①步）。

每条消息的显示行（角色行、正文、空行）从 `MESSAGE-NODE-CHILDREN` 里提出来接到顶层，
带上 `:MESSAGE`（消息下标）与 `:ROLE`。于是文档位置能落到**字符**上：

  * 折叠消息免费的：`MESSAGE-NODE-CHILDREN` 对着折叠的消息本来就只给一行摘要；
  * 代码块/表格仍是块节点，留在顶层（它们内部还是块粒度）；
  * 实时思考/回答仍是块（`LIVE-MESSAGE-NODE`），以后再摊。

未变的消息复用 `MESSAGE-FLAT-NODES` 缓存里的节点对象，主 surface 才能在刷新时
用 EQ 比对出「只变了尾部」，做增量替换。"
  (let ((nodes '()))
    (loop for message in (chat-session-messages session)
          for index from 0
          do (dolist (node (message-flat-nodes message index))
               (push node nodes)))
    (nreverse nodes)))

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
  (call-with-image-base-directory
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
