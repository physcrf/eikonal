;;; 审计：聊天消息的 document 投影（Phase 5 的第一步）。
;;;
;;; 验的是：
;;;
;;;   * 一条消息是一个 message-node（block，:BLOCK-KIND :MESSAGE），保留角色/种类/final；
;;;   * 子节点是「角色行 + 正文按行切开的 text-run + 空行」（思考不铺空行），节点纯文本仍是消息原文；
;;;   * 会话 -> simple-document：节点数 = 消息数，空会话是零节点；
;;;   * 每次调用都现取消息（builder 重画能看到新消息）；
;;;   * DRAW-DOCUMENT 的块级排版把消息节点画出来（有宽高、有墨迹）。
;;;
;;;   sbcl --non-interactive --load check-chat-document.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defun node-texts (node)
  "正文/角色行文本；时间那段（:TIME 属性）不算。"
  (loop for child in (eikonal.document:node-children node)
        when (and (eq (eikonal.document:node-kind child) :text)
                  (not (getf (eikonal.document:node-attributes child) :time)))
          collect (eikonal.document:node-text child)))

(defun consecutive-line-breaks-p (node)
  "NODE 的子节点里有没有连续两个 LINE-BREAK（也就是一行空行）。"
  (loop for (a b) on (eikonal.document:node-children node)
        when (and b
                  (eq (eikonal.document:node-kind a) :line-break)
                  (eq (eikonal.document:node-kind b) :line-break))
          return t))

(defun dark-p (pixel)
  (and (< (ldb (byte 8 16) pixel) 128)
       (< (ldb (byte 8 8) pixel) 128)
       (< (ldb (byte 8 0) pixel) 128)))

(defun count-dark (pattern)
  (let ((array (climi::pattern-array pattern))
        (width (climi::pattern-width pattern))
        (height (climi::pattern-height pattern))
        (count 0))
    (dotimes (y height)
      (dotimes (x width)
        (when (funcall #'dark-p (aref array y x))
          (incf count))))
    count))

;;; ---------------------------------------------------------------------------
;;; 1. 消息 -> 节点 -> 会话 document
;;; ---------------------------------------------------------------------------

(let* ((session (eikonal.chat:make-chat-session))
       (_ (eikonal.chat:chat-append-message session :user (format nil "hello~%world")))
       (_ (eikonal.chat:chat-append-message
           session :assistant "an answer"
           :kind :text :final-p t))
       (document (eikonal.chat:chat-session-document session)))
  (declare (ignore _))
  (check "会话 document 的节点数 = 消息数"
         (= (eikonal.document:document-node-count document) 2)
         (format nil "~d" (eikonal.document:document-node-count document)))
  (let ((first (eikonal.document:document-node-at document 0)))
    (check "一条消息是一个 message-node（block / :MESSAGE）"
           (and (typep first 'eikonal.chat:message-node)
                (eq (eikonal.document:node-kind first) :block)
                (eq (eikonal.document:node-block-kind first) :message)))
    (check "节点保留角色、种类与 final 记号"
           (let ((attributes (eikonal.document:node-attributes first)))
             (and (eq (getf attributes :role) :user)
                  (eq (getf attributes :kind) :text)
                  (null (getf attributes :final-p)))))
    (check "节点纯文本是消息原文"
           (string= (eikonal.document:node-plain-text first) (format nil "hello~%world")))
    (check "子节点 = 角色行 + 正文行"
           (equal (node-texts first) (list "User" "hello" "world"))
           (format nil "~s" (node-texts first))))
  (let ((second (eikonal.document:document-node-at document 1)))
    (check "助手那条的 final 记号"
           (getf (eikonal.document:node-attributes second) :final-p))
    (check "助手那条的角色行"
           (equal (node-texts second) (list "Assistant" "an answer"))))
  (let* ((markdown-session (eikonal.chat:make-chat-session))
         (_ (eikonal.chat:chat-append-message
             markdown-session :assistant "**bold** and `code` plain"))
         (node (eikonal.document:document-node-at
                (eikonal.chat:chat-session-document markdown-session) 0)))
    (declare (ignore _))
    (let ((bold (find-if (lambda (child)
                           (and (eq (eikonal.document:node-kind child) :text)
                                (equal (eikonal.document:node-text child) "bold")
                                (getf (eikonal.document:node-attributes child)
                                      :bold)))
                         (eikonal.document:node-children node)))
          (code (find-if (lambda (child)
                           (and (eq (eikonal.document:node-kind child) :text)
                                (getf (eikonal.document:node-attributes child)
                                      :code)))
                         (eikonal.document:node-children node))))
      (check "Markdown 的粗体落成 :BOLD 节点属性"
             (and bold (equal (eikonal.document:node-text bold) "bold"))
             (and bold (eikonal.document:node-text bold)))
      (check "Markdown 的行内代码落成 :CODE 节点属性"
             (and code (equal (eikonal.document:node-text code) "code"))
             (and code (eikonal.document:node-text code)))))
  (check "document 纯文本是各条消息原文的拼接"
         (string= (eikonal.document:document-plain-text document)
                  (format nil "hello~%worldan answer"))
         (eikonal.document:document-plain-text document)))

;;; ---------------------------------------------------------------------------
;;; 摊平投影（T8c-2 第①步）：消息的子节点提到顶层，位置能落到字符上
;;; ---------------------------------------------------------------------------

(defun flat-message-text (document message-index)
  "摊平投影里某条消息自己那几个节点的文本（角色行、时间、正文）。"
  (with-output-to-string (out)
    (dotimes (i (eikonal.document:document-node-count document))
      (let ((node (eikonal.document:document-node-at document i)))
        (when (eql (eikonal.chat:chat-flat-node-message node) message-index)
          (write-string (eikonal.document:node-plain-text node) out))))))

(let* ((session (eikonal.chat:make-chat-session))
       (_ (progn (eikonal.chat:chat-append-message session :user "first question")
                 (eikonal.chat:chat-append-message session :assistant "second answer")))
       (document (eikonal.chat:chat-session-document session :flat t))
       (nodes (eikonal.document:document-nodes document)))
  (declare (ignore _))
  (check "摊平投影里没有 message-node 块"
         (null (find-if (lambda (node)
                          (typep node 'eikonal.chat:message-node))
                        nodes)))
  (check "摊平投影每个节点都带消息下标"
         (every (lambda (node)
                  (integerp (eikonal.chat:chat-flat-node-message node)))
                nodes))
  (check "摊平投影的正文仍按顺序都在"
         (let ((text (eikonal.document:document-plain-text document)))
           (and (search "first question" text)
                (search "second answer" text))))
  (check "字符位置能反查消息：first 在第一句里"
         (multiple-value-bind (message offset role)
             (eikonal.chat:chat-flat-message-at-offset
              document (search "first question"
                               (eikonal.document:document-plain-text document)))
           (and (eql message 0) (eq role :user)
                (string= (subseq (flat-message-text document message)
                                 offset (+ offset (length "first question")))
                         "first question"))))
  (check "字符位置能反查消息：second 在第二句里"
         (multiple-value-bind (message offset role)
             (eikonal.chat:chat-flat-message-at-offset
              document (search "second answer"
                               (eikonal.document:document-plain-text document)))
           (and (eql message 1) (eq role :assistant)
                (string= (subseq (flat-message-text document message)
                                 offset (+ offset (length "second answer")))
                         "second answer"))))
  (check "文档位置也能反查消息"
         (multiple-value-bind (message role)
             (eikonal.chat:chat-flat-message-at-position
              document (eikonal.document:make-document-position 0 0))
           (and (eql message 0) (eq role :user))))
  (check "越界偏移给 NIL"
         (null (eikonal.chat:chat-flat-message-at-offset document 100000))))

;;; 默认折叠的消息（思考/工具）在摊平投影里只留一行摘要 —— 折叠逻辑不用重写：
;;; MESSAGE-NODE-CHILDREN 本来就按折叠形态给节点。
(let* ((expanded-session (eikonal.chat:make-chat-session))
       (folded-session (eikonal.chat:make-chat-session)))
  (eikonal.chat:chat-append-message expanded-session :assistant "long body text")
  (eikonal.chat:chat-append-message folded-session :assistant "long body text"
                                    :kind :reasoning)
  ;; 面板会把 CHAT-MESSAGE-EXPANDED-P 绑成真实折叠状态；审计里直接绑成「都收着」。
  (let* ((eikonal.chat:*message-expanded-p*
           (lambda (message) (declare (ignore message)) nil))
         (expanded (eikonal.chat:chat-session-document expanded-session :flat t))
         (folded (eikonal.chat:chat-session-document folded-session :flat t)))
    (let ((expanded-text (eikonal.document:document-plain-text expanded))
          (folded-text (eikonal.document:document-plain-text folded)))
      ;; 折叠行不再写「…（已折叠，Tab 展开）」：摘要拼在标题后面（dsh web 的样子），
      ;; 面板那一层再按宽度截断。这里没有面板，摘要就是正文第一行。
      (check "默认折叠的消息在摊平投影里只留一行摘要"
             (and (search "· long body text" folded-text)
                  (null (search "已折叠" folded-text))
                  (search "long body text" expanded-text))
             (format nil "折叠文本 ~s" folded-text)))))

;;; 相邻的过程消息并成**一项**：折叠时只画一行总账（次数），空消息不占行。
(let ((session (eikonal.chat:make-chat-session)))
  (eikonal.chat:chat-append-message session :assistant "   " :kind :reasoning)
  (eikonal.chat:chat-append-message session :assistant "先看看。" :kind :reasoning
                                    :duration 1.5)
  (eikonal.chat:chat-append-message session :assistant "{}" :kind :tool-call
                                    :tool-name "bash" :duration 0.5)
  (eikonal.chat:chat-append-message session :assistant "a.txt" :kind :tool-result
                                    :tool-name "bash" :duration 2.0)
  (let* ((document (eikonal.chat:chat-session-document session :flat t))
         (text (with-output-to-string (out)
                 (loop for index below (eikonal.document:document-node-count document)
                       do (princ (eikonal.document:node-plain-text
                                  (eikonal.document:document-node-at document index))
                                 out)))))
    (check "相邻过程消息并成一行总账（不带用时，用时归底部状态行）"
           (and (search "次工具调用" text)
                (null (search "用时" text)))
           text)
    (check "空思考不占行、也不算进条数"
           (and (null (search "思考 ·" text))
                (search "3 条消息" text))
           text)
    ;; 总账那一行必须带 :MESSAGE-FIRST：绘制层是拿「一行第一个盒（图标）的节点属性」
    ;; 认消息的，少了它这一行就贴在用户气泡下沿（用户 2026-11-03 报「和蓝色框重叠」）。
    (let* ((count (eikonal.document:document-node-count document))
           (group-index (loop for index below count
                              when (getf (eikonal.document:node-attributes
                                          (eikonal.document:document-node-at document index))
                                         :group)
                                return index))
           (icon (and group-index (plusp group-index)
                      (eikonal.document:document-node-at document (1- group-index)))))
      (check "总账那一行的图标带 :MESSAGE-FIRST（否则吃掉消息间距）"
             (and icon
                  (getf (eikonal.document:node-attributes icon) :message-first))
             (format nil "group-index=~a icon-attrs=~a" group-index
                     (and icon (eikonal.document:node-attributes icon)))))))

;;; 总账行**下面**那条正文：第一行带 `:AFTER-SUMMARY`，排版据此只留过程间距、不再空出
;;; 一整行（用户 2026-11-04 报「已完成那一行和下面内容之间的空行去掉」）。这条标记只给
;;; 紧跟总账的那一条，后面的消息照旧吃消息间距。
(let* ((session (eikonal.chat:make-chat-session)))
  (eikonal.chat:chat-append-message session :assistant "先看看。" :kind :reasoning
                                    :duration 1.0)
  (eikonal.chat:chat-append-message session :assistant "a.txt" :kind :tool-result
                                    :tool-name "bash" :duration 2.0)
  (eikonal.chat:chat-append-message session :assistant "改好了。")
  (eikonal.chat:chat-append-message session :assistant "还有一句。")
  (let* ((document (eikonal.chat:chat-session-document session :flat t))
         (count (eikonal.document:document-node-count document))
         (attributes (lambda (index)
                       (and (< index count)
                            (eikonal.document:node-attributes
                             (eikonal.document:document-node-at document index)))))
         (summary (loop for index below count
                        when (getf (funcall attributes index) :group)
                          return index))
         ;; 总账行之后第一个「消息首行」就是下面那条正文的第一行。
         (next-first (loop for index from (1+ (or summary 0)) below count
                           when (getf (funcall attributes index) :message-first)
                             return index)))
    (check "总账行下面那条正文的第一行带 :AFTER-SUMMARY"
           (and next-first
                (getf (funcall attributes next-first) :after-summary))
           (format nil "summary=~a next-first=~a attrs=~a"
                   summary next-first (and next-first
                                           (funcall attributes next-first))))
    (check ":AFTER-SUMMARY 只给紧跟总账的那一条（后面的消息照旧）"
           (loop for index from (1+ (or next-first 0)) below count
                 never (getf (funcall attributes index) :after-summary)))))

;;; 过程串**展开**之后：总账那一行不消失（它是折叠回去的把手），成员行缩进接在它下面
;;; —— 整串是一个框包着那些折叠行（用户 2026-11-04 报「总账行展开之后无法再折叠」
;;; 并要「总账行是一个总框包含其他折叠行」）。
(let ((session (eikonal.chat:make-chat-session)))
  (eikonal.chat:chat-append-message session :assistant "先看看。" :kind :reasoning
                                    :duration 1.0)
  (eikonal.chat:chat-append-message session :assistant "a.txt" :kind :tool-result
                                    :tool-name "bash" :duration 2.0)
  (let* ((messages (eikonal.chat:chat-session-messages session))
         (first-message (first messages))
         (eikonal.chat::*group-expanded-p*
           (lambda (key) (eq key first-message))))
    (let* ((document (eikonal.chat:chat-session-document session :flat t))
           (count (eikonal.document:document-node-count document))
           (attributes (lambda (index)
                         (eikonal.document:node-attributes
                          (eikonal.document:document-node-at document index))))
           (text (with-output-to-string (out)
                   (loop for index below count
                         do (princ (eikonal.document:node-plain-text
                                    (eikonal.document:document-node-at document index))
                                   out))))
           (header (loop for index below count
                         when (getf (funcall attributes index) :group-header)
                           return index))
           (member (loop for index below count
                         when (getf (funcall attributes index) :group-member)
                           return index)))
      (check "展开的过程串仍留着总账抬头（折叠回去的把手）"
             (and (search "已完成" text) header)
             (format nil "header=~a text=~s" header text))
      (check "抬头的图标也带 :GROUP（Tab 在整行任何位置都收回整串）"
             (and header
                  (getf (funcall attributes header) :group)
                  (getf (funcall attributes header) :message-first))
             (format nil "attrs=~a" (and header (funcall attributes header))))
      (check "成员行带 :GROUP-MEMBER（在抬头里面、缩进一档）"
             (and member (getf (funcall attributes member) :group-member))
             (format nil "member=~a attrs=~a"
                     member (and member (funcall attributes member)))))))

;;; 空代码块（一对围栏、里面没内容）不该画成一张卡：只有语言标签和「复制」按钮。
(let ((session (eikonal.chat:make-chat-session)))
  (let ((empty (eikonal.chat:chat-append-message
                session :assistant (format nil "```lisp~%```"))))
    (check "空代码块不产生块（不画空卡）"
           (null (eikonal.chat:chat-message-markdown-blocks empty))
           (format nil "~s" (eikonal.chat:chat-message-markdown-blocks empty))))
  (let ((real (eikonal.chat:chat-append-message
               session :assistant
               (format nil "看看：~%```lisp~%(defun g (y) y)~%```"))))
    ;; 四反引号自套一层（演示嵌套代码时常用）：markdown 的代码块是**一行一块**，
    ;; 但整段必须是同一块代码：语言为空（不是一粒反引号）、只有第一行带 :CODE-FIRST、
    ;; 内层 ``` 当正文而不是提前收尾。以前这几条全错，画出来是两个空卡（用户 2026-11-03）。
    (let* ((nested (eikonal.chat:chat-append-message
                    session :assistant
                    (format nil "````~%见 `chat-status.lisp:37` 那一行。~%→ TEXT (:CODE T)~%````")))
           (blocks (eikonal.chat:chat-message-markdown-blocks nested)))
      (check "四反引号：整段都是代码块、语言里没有反引号"
             (and blocks
                  (every (lambda (block) (eq (getf block :kind) :code)) blocks)
                  (every (lambda (block)
                           (let ((language (getf block :language)))
                             (not (and language (find #\` language)))))
                         blocks))
             (format nil "~s" (mapcar (lambda (b) (list (getf b :kind) (getf b :language)))
                                      blocks)))
      (check "四反引号：只有第一行带 :CODE-FIRST"
             (and (getf (first blocks) :block-first)
                  (notany (lambda (block) (getf block :block-first)) (rest blocks)))
             (format nil "~s" (mapcar (lambda (b) (getf b :block-first)) blocks))))
    (check "有内容的代码块照旧保留"
           (some (lambda (block) (eq (getf block :kind) :code))
                 (eikonal.chat:chat-message-markdown-blocks real))
           (format nil "~s" (mapcar (lambda (b) (getf b :kind))
                                    (eikonal.chat:chat-message-markdown-blocks real))))))

(check "空会话是零节点 document"
       (zerop (eikonal.document:document-node-count
               (eikonal.chat:chat-session-document
                (eikonal.chat:make-chat-session)))))

;;; ---------------------------------------------------------------------------
;;; 2. 每次现取：builder 重画能看到新消息
;;; ---------------------------------------------------------------------------

(let* ((session (eikonal.chat:make-chat-session))
       (before (eikonal.chat:chat-session-document session)))
  (eikonal.chat:chat-append-message session :user "later")
  (let ((after (eikonal.chat:chat-session-document session)))
    (check "新消息会出现在下一次投影里"
           (and (zerop (eikonal.document:document-node-count before))
                (= (eikonal.document:document-node-count after) 1)))))

;;; ---------------------------------------------------------------------------
;;; 2b. 流式回答：live-answer 也投影成一条 :LIVE 节点
;;; ---------------------------------------------------------------------------

(let* ((session (eikonal.chat:make-chat-session))
       (_ (eikonal.chat:chat-append-message session :user "question"))
       (before (eikonal.chat:chat-session-document session)))
  (declare (ignore _))
  (eikonal.chat:chat-session-note-live-answer session "partial **answer**")
  (let* ((during (eikonal.chat:chat-session-document session))
         (live (eikonal.document:document-node-at
                during (1- (eikonal.document:document-node-count during)))))
    (check "流式回答在 document 里追加一条节点"
           (= (eikonal.document:document-node-count during)
              (1+ (eikonal.document:document-node-count before)))
           (format nil "~d vs ~d"
                   (eikonal.document:document-node-count during)
                   (eikonal.document:document-node-count before)))
    (check "流式节点带 :LIVE 属性"
           (getf (eikonal.document:node-attributes live) :live))
    (check "流式节点的角色行标 streaming"
           (equal (first (node-texts live)) "Assistant (streaming)")
           (first (node-texts live)))
    (check "流式节点的纯文本就是 live-answer"
           (string= (eikonal.document:node-plain-text live)
                    "partial **answer**"))
    (check "流式节点不写进会话的消息序列"
           (= (eikonal.chat:chat-session-message-count session) 1)))
  (eikonal.chat:chat-session-clear-live-answer session)
  (check "清空 live-answer 之后节点消失"
         (= (eikonal.document:document-node-count
             (eikonal.chat:chat-session-document session))
            (eikonal.document:document-node-count before))))

;;; ---------------------------------------------------------------------------
;;; 2c2. 消息角色行带本地时间 HH:MM（live 行不带）
;;; ---------------------------------------------------------------------------

(let* ((stamp 0)
       (session (eikonal.chat:make-chat-session))
       (_ (eikonal.chat:chat-append-message session :user "timed"
                                            :timestamp stamp))
       (node (eikonal.document:document-node-at
              (eikonal.chat:chat-session-document session) 0)))
  (declare (ignore _))
  (let ((time (find-if (lambda (child)
                         (and (eq (eikonal.document:node-kind child) :text)
                              (getf (eikonal.document:node-attributes child)
                                    :time)))
                       (eikonal.document:node-children node))))
    (multiple-value-bind (second minute hour) (decode-universal-time stamp)
      (declare (ignore second))
      (check "消息角色行带 HH:MM 时间"
             (and time
                  (string= (eikonal.document:node-text time)
                           (format nil "  ~2,'0d:~2,'0d" hour minute)))
             (and time (eikonal.document:node-text time))))))

;;; ---------------------------------------------------------------------------
;;; 2c3. 删除线与链接属性也进 text-run
;;; ---------------------------------------------------------------------------

(let* ((session (eikonal.chat:make-chat-session))
       (_ (eikonal.chat:chat-append-message
           session :assistant "~~old~~ [site](https://example.com)"))
       (node (eikonal.document:document-node-at
              (eikonal.chat:chat-session-document session) 0)))
  (declare (ignore _))
  (labels ((text-slot (text)
             (find-if (lambda (child)
                        (and (eq (eikonal.document:node-kind child) :text)
                             (string= (eikonal.document:node-text child) text)))
                      (eikonal.document:node-children node))))
    (let ((old (text-slot "old"))
          (link (find-if (lambda (child)
                           (and (eq (eikonal.document:node-kind child) :text)
                                (getf (eikonal.document:node-attributes child)
                                      :link)))
                         (eikonal.document:node-children node))))
      (check "删除线落成 :STRIKETHROUGH 属性"
             (and old
                  (getf (eikonal.document:node-attributes old) :strikethrough)))
      (check "没有 link 包时链接落成 text-run + :LINK"
             (and link
                  (string= "https://example.com"
                           (getf (eikonal.document:node-attributes link)
                                 :link)))))))

;;; ---------------------------------------------------------------------------
;;; 2c4. Markdown 表格行在 document 里用可见分隔条拼起来
;;; ---------------------------------------------------------------------------

(let* ((session (eikonal.chat:make-chat-session))
       (_ (eikonal.chat:chat-append-message
           session :assistant
           (format nil "| a | b |~%| --- | --- |~%| 1 | 2 |")))
       (document (eikonal.chat:chat-session-document session))
       (table (labels ((walk (node)
                         (when (eq (eikonal.document:node-kind node) :block)
                           (if (eq (eikonal.document:node-block-kind node) :table)
                               node
                               (some #'walk
                                     (eikonal.document:node-children node))))))
                (some #'walk (eikonal.document:document-nodes document))))
       (text (and table (eikonal.document:node-plain-text table))))
  (declare (ignore _))
  (check "表格在 document 里是块节点（行/单元格在块里）"
         (and table
              (search "a" text)
              (search "b" text)
              (search "1" text)
              (search "2" text))
         (format nil "~s" text)))

;;; ---------------------------------------------------------------------------
;;; 2c5. 过程消息默认折叠；展开钩子由面板绑定
;;; ---------------------------------------------------------------------------

(let* ((session (eikonal.chat:make-chat-session))
       (_ (eikonal.chat:chat-append-message session :assistant
                                            (format nil "secret~%第二行不该出现")
                                            :kind :reasoning))
       (folded
         (let ((eikonal.chat:*message-expanded-p*
                 (lambda (message) (declare (ignore message)) nil)))
           (eikonal.document:document-node-at
            (eikonal.chat:chat-session-document session) 0)))
       (expanded
         (eikonal.document:document-node-at
          (eikonal.chat:chat-session-document session) 0)))
  (declare (ignore _))
  ;; 折叠行现在写「标题 · 正文第一行」：第一行要看得见，后面的正文与那行提示都不要。
  (check "过程消息默认折叠时只留第一行摘要"
         (let ((text (apply #'concatenate 'string (node-texts folded))))
           (and (search "secret" text)
                (not (search "第二行不该出现" text))
                (not (search "已折叠" text))))
         (format nil "折叠文本 ~s" (apply #'concatenate 'string (node-texts folded))))
  (check "展开钩子为真时正文出现"
         (search "第二行不该出现"
                 (apply #'concatenate 'string (node-texts expanded)))))

;;; ---------------------------------------------------------------------------
;;; 2d. 工具消息的角色行带工具名与耗时
;;; ---------------------------------------------------------------------------

(let* ((session (eikonal.chat:make-chat-session))
       (_ (eikonal.chat:chat-append-message
           session :assistant "calling"
           :kind :tool-call :tool-name "bash" :duration 0.4))
       (document (eikonal.chat:chat-session-document session))
       (node (eikonal.document:document-node-at document 0)))
  (declare (ignore _))
  (check "tool-call 的角色行带工具名与耗时"
         (equal (first (node-texts node))
                "Assistant (Tool-Call, bash, 0.4s)")
         (first (node-texts node))))

;;; ---------------------------------------------------------------------------
;;; 2c. 流式思考：live-reasoning 与 live-answer 各一条，思考在前
;;; ---------------------------------------------------------------------------

(let* ((session (eikonal.chat:make-chat-session))
       (_ (eikonal.chat:chat-append-message session :user "q"))
       (before (eikonal.chat:chat-session-document session)))
  (declare (ignore _))
  (eikonal.chat:chat-session-note-live-reasoning session "thinking")
  (let* ((during (eikonal.chat:chat-session-document session))
         (live (eikonal.document:document-node-at
                during (1- (eikonal.document:document-node-count during)))))
    (check "live reasoning 追加一条节点"
           (= (eikonal.document:document-node-count during)
              (1+ (eikonal.document:document-node-count before))))
    (check "live reasoning 节点带 :LIVE 与 :REASONING"
           (and (getf (eikonal.document:node-attributes live) :live)
                (eq (getf (eikonal.document:node-attributes live) :kind)
                    :reasoning)))
    (check "live reasoning 的角色行"
           (equal (first (node-texts live))
                  "Assistant (Reasoning, streaming)")
           (first (node-texts live))))
  (eikonal.chat:chat-session-note-live-answer session "answer")
  (let* ((during (eikonal.chat:chat-session-document session))
         (count (eikonal.document:document-node-count during))
         (reasoning (eikonal.document:document-node-at during (- count 2)))
         (answer (eikonal.document:document-node-at during (1- count))))
    (check "live reasoning 在 live answer 之前"
           (and (eq (getf (eikonal.document:node-attributes reasoning) :kind)
                    :reasoning)
                (eq (getf (eikonal.document:node-attributes answer) :kind)
                    :text)))
    (check "live answer 的角色行"
           (equal (first (node-texts answer)) "Assistant (streaming)")
           (first (node-texts answer))))
  (eikonal.chat:chat-session-clear-live-reasoning session)
  (eikonal.chat:chat-session-clear-live-answer session)
  (check "清空 live reasoning/answer 之后回到原样"
         (= (eikonal.document:document-node-count
             (eikonal.chat:chat-session-document session))
            (eikonal.document:document-node-count before))))

;;; 2c2. 实时思考不带空行：模型思考的段落之间常是 `\n\n`，实时块每 60ms 长一次，
;;; 空行会把面板不停往下撑（用户 2026-11-04 报「思考的时候不停换空行」）。实时投影
;;; 按行切开、丢掉空行，最后一行自带 LINE-BREAK，不再补末尾空行。
(let* ((session (eikonal.chat:make-chat-session))
       (_ (eikonal.chat:chat-append-message session :user "q")))
  (declare (ignore _))
  (eikonal.chat:chat-session-note-live-reasoning
   session (format nil "第一段。~%~%第二段。~%~%"))
  (let* ((document (let ((eikonal.chat::*message-expanded-p* (constantly t)))
                     (eikonal.chat:chat-session-document session)))
         (live (eikonal.document:document-node-at
                document (1- (eikonal.document:document-node-count document)))))
    (check "实时思考不出现空行（没有连续 LINE-BREAK）"
           (not (consecutive-line-breaks-p live))
           (format nil "~s" (node-texts live)))
    (check "实时思考的两段都还在、各占一行"
           (equal (node-texts live)
                  (list "Assistant (Reasoning, streaming)"
                        "第一段。" "第二段。"))
           (format nil "~s" (node-texts live)))))

;;; 2c2b. 实时思考默认收成一行，摘要跟着**最新一行**走：以前取第一行，第一行写完
;;; 这一行就再也不动（用户 2026-11-04 报「折叠行显示一行之后不动」）。
(let* ((session (eikonal.chat:make-chat-session))
       (_ (eikonal.chat:chat-append-message session :user "q")))
  (declare (ignore _))
  (eikonal.chat:chat-session-note-live-reasoning session "第一行")
  (let* ((document (let ((eikonal.chat::*message-expanded-p* (constantly nil)))
                     (eikonal.chat:chat-session-document session)))
         (live (eikonal.document:document-node-at
                document (1- (eikonal.document:document-node-count document)))))
    (check "实时思考默认收成一行，摘要写最后一行"
           (member " · 第一行" (node-texts live) :test #'string=)
           (format nil "~s" (node-texts live)))
    (eikonal.chat:chat-session-note-live-reasoning
     session (format nil "~%第二行"))
    (let* ((document (let ((eikonal.chat::*message-expanded-p* (constantly nil)))
                       (eikonal.chat:chat-session-document session)))
           (live (eikonal.document:document-node-at
                  document (1- (eikonal.document:document-node-count document)))))
      (check "实时思考摘要跟着最新一行刷新（不再是第一行）"
             (and (member " · 第二行" (node-texts live) :test #'string=)
                  (not (member " · 第一行" (node-texts live) :test #'string=)))
             (format nil "~s" (node-texts live))))))

;;; 2c3. 跑完落盘的思考、展开时同样不铺空行（回合跑着时它默认就是展开的）。
(let* ((session (eikonal.chat:make-chat-session))
       (_ (eikonal.chat:chat-append-message
           session :assistant (format nil "第一段。~%~%第二段。")
           :kind :reasoning)))
  (declare (ignore _))
  (let* ((document (let ((eikonal.chat::*message-expanded-p* (constantly t)))
                     (eikonal.chat:chat-session-document session)))
         (node (eikonal.document:document-node-at document 0)))
    (check "落盘的思考展开后也不出现空行"
           (not (consecutive-line-breaks-p node))
           (format nil "~s" (node-texts node)))
    (check "落盘的思考两段都还在、各占一行"
           (equal (node-texts node)
                  (list "Assistant (Reasoning)" "第一段。" "第二段。"))
           (format nil "~s" (node-texts node)))))


;;; 2c4. 跑着时工具调用与结果合并成一条，但**消息下标不能前移**：摊平投影按消息个数
;;; 给 `:MESSAGE`，合并掉结果那条要留空占位（见 CHAT-MERGE-TOOL-RESULTS）；否则 Tab /
;;; 复制会落到后面那一条消息上。
(let* ((session (eikonal.chat:make-chat-session))
       (_ (eikonal.chat:chat-append-message session :user "q"))
       (_ (eikonal.chat:chat-append-message session :assistant "想" :kind :reasoning))
       (_ (eikonal.chat:chat-append-message session :assistant "bash {}"
                                            :kind :tool-call :tool-name "bash"))
       (_ (eikonal.chat:chat-append-message session :assistant "ok"
                                            :kind :tool-result :tool-name "bash"))
       (_ (eikonal.chat:chat-append-message session :assistant "answer")))
  (declare (ignore _))
  (setf (eikonal.chat:chat-session-state session) :running)
  (let* ((document (eikonal.chat:chat-session-document session :flat t))
         (indexes '()))
    (dotimes (index (eikonal.document:document-node-count document))
      (let ((message-index
              (getf (eikonal.document:node-attributes
                     (eikonal.document:document-node-at document index))
                    :message)))
        (when message-index (pushnew message-index indexes))))
    (check "跑着时合并工具行后消息下标仍对齐（结果下标留空、答案仍是 4）"
           (equal (sort (copy-list indexes) #'<) '(0 1 2 4))
           (format nil "~s" (sort (copy-list indexes) #'<)))
    (check "合并后的工具行正文同时有调用与结果"
           (let ((text (eikonal.document:document-plain-text document)))
             (and (search "bash {}" text)
                  (search "ok" text))))
    (check "跑着时只画一个工具行标题（没有 Tool-Result 那一行）"
           (not (search "Assistant (Tool-Result"
                        (eikonal.document:document-plain-text document))))
    ;; 合并行的摘要：调用参数是 JSON，不拿来当摘要；结果那一段才说明这一步干了什么。
    ;; 以前合并行的 kind 仍是 :tool-call、摘要被一律压掉，跑着时这一行只剩一个工具名，
    ;; 看上去是空的（用户 2026-11-04 报「只有思考折叠行显示了内容，其他都是空内容」）。
    (let* ((messages (eikonal.chat:chat-session-messages session))
           (merged (find :tool-call (eikonal.chat:chat-transcript-items messages
                                                                        :running t)
                         :key (lambda (item)
                                (and (not (consp item))
                                     (eikonal.chat:chat-message-kind item))))))
      (check "合并工具行的折叠摘要取结果那一行（不是空的）"
             (equal "ok" (eikonal.chat::chat-process-summary merged))
             (format nil "~s" (and merged (eikonal.chat::chat-process-summary merged))))
      (check "空参数的单条工具调用仍然不拿 JSON 当摘要"
             (let ((call (nth 2 messages)))
               (null (eikonal.chat::chat-process-summary call)))
             (format nil "~s" (eikonal.chat::chat-process-summary (nth 2 messages))))
      (check "单条工具调用（结果还没回）从参数里取 command 预览"
             (equal "echo timing-ok"
                    (eikonal.chat::chat-process-summary
                     (eikonal.chat:make-chat-message
                      :assistant "bash {\"command\":\"echo timing-ok\"}"
                      :kind :tool-call :tool-name "bash")))
             (format nil "~s"
                     (eikonal.chat::chat-process-summary
                      (eikonal.chat:make-chat-message
                       :assistant "bash {\"command\":\"echo timing-ok\"}"
                       :kind :tool-call :tool-name "bash")))))))

;;; 结果为空（有些工具本来就什么都不回）：「合并行 + 空结果」也要有内容，别又只剩一个
;;; 工具名 —— 用户 2026-11-04 看到的「除了思考之外的折叠行都是空白的」就是这个形状。
(let* ((session (eikonal.chat:make-chat-session))
       (_ (eikonal.chat:chat-append-message session :user "跑一下"))
       (_ (eikonal.chat:chat-append-message session :assistant "bash {}" :kind :tool-call
                                            :tool-name "bash"))
       (_ (eikonal.chat:chat-append-message session :assistant "" :kind :tool-result
                                            :tool-name "bash"))
       (_ (setf (eikonal.chat:chat-session-state session) :running))
       (merged (find :tool-call
                     (eikonal.chat:chat-transcript-items
                      (eikonal.chat:chat-session-messages session) :running t)
                     :key (lambda (item)
                            (and (not (consp item))
                                 (eikonal.chat:chat-message-kind item))))))
  (declare (ignore _))
  (check "合并行 + 空结果：摘要写「（无输出）」而不是空"
         (equal "（无输出）" (eikonal.chat::chat-process-summary merged))
         (format nil "~s" (and merged (eikonal.chat::chat-process-summary merged)))))

;;; ---------------------------------------------------------------------------
;;; 3. 块级排版：DRAW-DOCUMENT 能把消息节点画出来
;;; ---------------------------------------------------------------------------

(let* ((session (eikonal.chat:make-chat-session))
       (_ (eikonal.chat:chat-append-message session :user "hi"))
       (document (eikonal.chat:chat-session-document session))
       (pattern nil)
       (width 0)
       (height 0))
  (declare (ignore _))
  (setf pattern
        (eikonal.clim.raster-image:with-output-to-rgba-pattern
            (stream :width 200 :height 160)
          (let ((layout (eikonal.typesetting:typeset-document
                         document
                         (eikonal.editor.base:make-clim-metrics stream)
                         :width 180)))
            (eikonal.editor.base:paint-typeset-layout layout stream :x 10 :y 10)
            (setf width (eikonal.typesetting:layout-width layout)
                  height (eikonal.typesetting:layout-height layout)))))
  (check "消息 document 画出正宽高"
         (and (plusp width) (plusp height))
         (format nil "w=~s h=~s" width height))
  (check "消息 document 有墨迹"
         (plusp (count-dark pattern))
         (format nil "~d" (count-dark pattern))))

;;; ---------------------------------------------------------------------------
;;; 主聊天面板的 document surface 桥
;;; ---------------------------------------------------------------------------

(let* ((frame (make-instance 'eikonal.editor.base::eikonal))
       (chat-session (eikonal.chat:make-chat-session))
       (_ (eikonal.chat:chat-append-message chat-session :user "surface bridge"))
       (session nil))
  (declare (ignore _))
  (setf (eikonal.editor.base::frame-chat-session frame) chat-session
        session (eikonal.editor.base::make-chat-transcript-surface-session frame))
  (check "主聊天面板能建只读 surface session"
         (eikonal.base:session-read-only-p session))
  (check "主聊天 surface session 用 read-only mode"
         (eq (eikonal.base:session-mode session)
             (eikonal.base:find-mode "read-only-document-mode")))
  (check "主聊天 surface 拿到聊天 document"
         (search "surface bridge"
                 (eikonal.document:document-plain-text
                  (eikonal.base:session-document session))))
  (setf (eikonal.editor.base::frame-chat-transcript-surface-active-p frame) t
        (eikonal.editor.base::frame-chat-transcript-active frame) t
        ;; CH1 之后命令表选择由 FOCUS-TARGET 决定：:transcript 焦点要求窗格存在。
        ;; 测试 frame 是裸实例（没有 port），造一个窗格实例就够查命令表。
        (eikonal.editor.base::frame-chat-transcript-surface-pane frame)
        (make-instance 'eikonal.editor.base::chat-transcript-surface-pane))
  (check "主聊天 surface 激活时查 chat-surface-table"
         (eq (eikonal.esclados.frame:find-applicable-command-table frame)
             (eikonal.clim:find-command-table 'eikonal.editor.base::chat-surface-table)))
  (check "旧 surface 切换命令已移除"
         (null (eikonal.editor.base:find-command-by-name
                "toggle-chat-transcript-surface"
                'eikonal.editor.base:global-table))))

;;; ---------------------------------------------------------------------------
;;; 3. 代码块是块节点（UD1 Stage 3.3：message > code 块，聊天里 :COMPACT 排版）
;;; ---------------------------------------------------------------------------

(let* ((session (eikonal.chat:make-chat-session))
       (_ (eikonal.chat:chat-append-message
           session :assistant
           (format nil "看代码~%~%```lisp~%(defun f ())~%```")))
       (document (eikonal.chat:chat-session-document session :flat t))
       (nodes (coerce (eikonal.document:document-nodes document) 'list))
       (code (find-if (lambda (node)
                        (and (eq (eikonal.document:node-kind node) :block)
                             (eq (eikonal.document:node-block-kind node) :code)))
                      nodes)))
  (check "聊天代码块是块节点（不是摊平的文字行）"
         (not (null code))
         (format nil "kinds=~s"
                 (mapcar #'eikonal.document:node-kind nodes)))
  (check "代码块带块身份、语言与 :COMPACT"
         (let ((attributes (and code (eikonal.document:node-attributes code))))
           (and (getf attributes :block-id)
                (eq :code (getf attributes :block-kind))
                (string= "lisp" (getf attributes :code-language))
                (getf attributes :compact)))
         (format nil "~s" (and code (eikonal.document:node-attributes code))))
  (check "代码块的文字在块里（含 defun）"
         (and code (search "defun" (eikonal.document:node-plain-text code))))
  (check "代码块在摊平投影里仍属于该消息（带 :MESSAGE）"
         (let ((attributes (and code (eikonal.document:node-attributes code))))
           (and attributes (integerp (getf attributes :message))))))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(report-audit :label "聊天 document 检查")
(if (zerop *failures*)
    (progn (format t "~&@@@ CHAT-DOCUMENT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CHAT-DOCUMENT-FAILED~%") (uiop:quit 1)))
