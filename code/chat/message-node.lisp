;;; 2026-11-02 LF1：本文件保留 MESSAGE-NODE 的节点投影；
;;; 会话 → document 与扁平节点见 MESSAGE-NODE-SESSION.LISP。
;;; 聊天消息的 document 投影：一条消息 = 一个 message-node（block 节点）。
;;;
;;; Phase 5 的起点。消息本体还是 CHAT-MESSAGE（角色、正文、种类、耗时……），这里只是给它
;;; 一个节点形状，好让一个会话能作为 document 被 typeset/surface 画出来：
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

(defun markdown-symbol (name)
  "Look up NAME in EIKONAL.MARKDOWN at runtime, or NIL when the package is absent."
  (let ((package (find-package "EIKONAL.MARKDOWN")))
    (and package (find-symbol name package))))

(defun markdown-provider (name)
  (let ((symbol (markdown-symbol name)))
    (and symbol (fboundp symbol) symbol)))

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

(defun chat-markdown-code-nodes (blocks)
  "把一段**连续**的代码行合成一个代码块节点；没有 markdown 时逐块退化成正文。"
  (let ((tree (markdown-provider "MARKDOWN-CODE-TREE-NODES")))
    (if tree
        (mapcar (lambda (node)
                  (%colorize-code-block
                   (eikonal.document:node-with-attributes
                    node (append '(:compact t) (eikonal.document:node-attributes node)))))
                (funcall tree blocks))
        (mapcan #'chat-markdown-block-nodes blocks))))

;;; T2: three-color code cards.  Font-lock faces already exist in the host Lisp
;;; mode (lisp-comment/string/keyword); chat code blocks were one color.  The
;;; colorizer runs on the code-block node before it reaches the typesetter, so
;;; hit-testing/positions still see the same character sequence (only the run
;;; split changes), and themes can still override the faces.

(defparameter +chat-code-keywords+
  '("defun" "defmacro" "defgeneric" "defmethod" "defclass" "defstruct"
    "defvar" "defparameter" "defconstant" "defpackage" "in-package" "lambda"
    "let" "let*" "flet" "labels" "if" "when" "unless" "cond" "case" "loop"
    "do" "dolist" "dotimes" "progn" "prog1" "handler-case" "handler-bind"
    "restart-case" "multiple-value-bind" "destructuring-bind" "values"))

(defun %code-face-ink (face)
  "Theme ink for FACE, or NIL when the theme/lisp-mode faces are not loaded."
  (let* ((package (find-package "EIKONAL.THEME"))
         (symbol (and package (find-symbol "FACE-INK" package))))
    (and symbol (fboundp symbol)
         (ignore-errors (funcall symbol face :foreground nil)))))

(defun %code-word-char-p (character)
  (or (alphanumericp character)
      (member character '(#\- #\_ #\* #\+ #\/ #\< #\> #\= #\! #\?))))

(defun %code-run-nodes (text attributes)
  "Split TEXT into text-run nodes with :ink for comment/string/keyword tokens.

Only the run split changes; the concatenated text, offsets and paths are the
same.  A token that cannot get a theme ink stays in the default-color run."
  (let ((length (length text))
        (start 0)
        (category nil)
        (runs '()))
    (labels ((flush (end)
               (when (< start end)
                 (push (eikonal.document:make-text-run
                        (subseq text start end)
                        :attributes
                        (if category
                            (let ((ink (%code-face-ink category)))
                              (if ink
                                  (append (list :ink ink) attributes)
                                  attributes))
                            attributes))
                       runs))
               (setf start end)))
      (loop with position = 0
            while (< position length)
            do (let ((character (char text position)))
                 (cond
                   ((char= character #\;)
                    (flush position)
                    (setf category :lisp-comment)
                    (let ((end (or (position #\Newline text
                                             :start position)
                                   length)))
                      (flush end)
                      (setf position end
                            category nil)))
                   ((char= character #\")
                    (flush position)
                    (setf category :lisp-string)
                    (let ((cursor (1+ position)))
                      (loop while (< cursor length)
                            do (cond ((char= (char text cursor) #\\) (incf cursor 2))
                                     ((char= (char text cursor) #\") (incf cursor) (return))
                                     (t (incf cursor))))
                      (flush (min cursor length))
                      (setf position (min cursor length)
                            category nil)))
                   ((%code-word-char-p character)
                    (let ((cursor position))
                      (loop while (and (< cursor length)
                                       (%code-word-char-p (char text cursor)))
                            do (incf cursor))
                      (let ((word (string-downcase (subseq text position cursor))))
                        (flush position)
                        (setf category (and (member word +chat-code-keywords+
                                                    :test #'string=)
                                            :lisp-keyword))
                        (flush cursor)
                        (setf position cursor
                              category nil))))
                   (t
                    (flush position)
                    (setf category nil)
                    (flush (1+ position))
                    (setf position (1+ position))))))
      (nreverse runs))))

(defun %colorize-code-block (node)
  "Return a code block with its text-run children split for font-lock inks."
  (if (eq (eikonal.document:node-block-kind node) :code)
      (eikonal.document:make-block
       :code
       (mapcan (lambda (child)
                 (if (eq (eikonal.document:node-kind child) :text)
                     (%code-run-nodes (eikonal.document:node-text child)
                                      (eikonal.document:node-attributes child))
                     (list child)))
               (eikonal.document:node-children node))
       :attributes (eikonal.document:node-attributes node))
      node))

(defun chat-markdown-block-nodes (block)
  "把一个 Markdown 块转成 document 节点。

块级代码升级成**块节点**（UD1 3.3：message > code 块），并标 `:COMPACT`：聊天里
代码块不留缩进/段距（只留背景标记），排出来和旧摊平投影位置一致 —— 视觉基线的
`code-*` 场景必须逐像素不变（第一版没标，块内边距把行高撑开，六个场景整体位移）。
没有 eikonal.markdown 时退回纯文本。
"
  (let ((tree (markdown-provider "MARKDOWN-BLOCK-TREE-NODES"))
        (convert (markdown-provider "MARKDOWN-BLOCK-NODES")))
    (cond
      ((and tree (member (getf block :kind) '(:code :indented-code :table)))
       (mapcar (lambda (node)
                 ;; NODE-WITH-ATTRIBUTES 是**替换**属性表（不是合并）：块自己的
                 ;; :block-id/:block-kind/:code-language 必须带上，否则聊天分组/语言
                 ;; 标签全丢。
                 (%colorize-code-block
                  (eikonal.document:node-with-attributes
                   node (append '(:compact t) (eikonal.document:node-attributes node)))))
               (funcall tree block)))
      (convert (funcall convert block))
      (t (list (eikonal.document:make-text-run
                (%plain-block-text block)
                :attributes '(:code t)))))))

(defun chat-markdown-serialize-blocks (blocks &key (prefer-source t))
  "Serialize BLOCKS with eikonal.markdown; plain text without the package."
  (let ((serialize (markdown-provider "MARKDOWN-SERIALIZE-BLOCKS")))
    (if serialize
        (funcall serialize blocks :prefer-source prefer-source)
        (with-output-to-string (out)
          (dolist (block blocks)
            (format out "~a~%" (%plain-block-text block)))))))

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

(defvar *meta-ink* nil
  "过程行摘要（标题后面那句正文预览）的墨色；NIL 就用正文墨色。

这一层不认识主题（`eikonal.chat` 不依赖 `eikonal.theme`），所以由图形层把它绑成 `shadow`
face（见 CHAT-PRESENTATION 的 CHAT-META-INK）。摘要是附属信息，和标题同色会抢读。")

(defvar *message-expanded-p* (lambda (message) (declare (ignore message)) t)
  "Function from CHAT-MESSAGE to whether its body is expanded in the document
projection.  The default expands everything; the chat panel binds the real fold
state (`CHAT-MESSAGE-EXPANDED-P`).")

(defun message-node-expanded-p (message)
  (funcall *message-expanded-p* message))

(defun message-node-reasoning-nodes (message)
  "展开的思考正文：按行切开、**丢掉空行**，每行一个 TEXT-RUN + LINE-BREAK。

思考是过程输出，模型用 `\n\n` 分段；实时块又跟着流式分片每 60ms 重画一次，段落空行
会把整块不停往下撑。空行不带信息，展开的思考一律不铺。最后一行自带 LINE-BREAK，不再
补一条 —— 否则末尾总挂着一个空行，用户看到的就是「不停换空行」。"
  (let ((lines '()))
    (with-input-from-string (in (or (chat-message-text message) ""))
      (loop for line = (read-line in nil nil)
            while line
            for trimmed = (string-right-trim '(#\Space #\Tab #\Return) line)
            unless (zerop (length (string-trim '(#\Space #\Tab #\Return) line)))
              do (push trimmed lines)))
    (loop for line in (nreverse lines)
          append (list (eikonal.document:make-text-run line)
                       (eikonal.document:make-line-break)))))

(defun message-node-children (message &key live (header t))
  "MESSAGE 的显示行：角色行、正文（思考按行铺、不铺空行；其余 Markdown 块）、末尾空行。

LIVE 为真时角色行带 streaming 标记。没有 eikonal.markdown 时正文退回纯文本。

角色行与内联时间是否出现由主题的 *CHAT-PRESENTATION* 决定（见 PRESENTATION.LISP）：
dsh 主题不要正文的角色行，也不要内联时间（时间画在右侧）。"
  (let* ((role (chat-message-role message))
         (kind (chat-message-kind message))
         ;; 实时思考也走**同一套折叠状态**：默认收成一行，摘要每 60ms 跟着最新一行
         ;; 刷新；点开才铺全文（见 CHAT-PROCESS-SUMMARY 的 :LIVE）。
         (collapsed (and (chat-message-default-fold-p message)
                         (not (message-node-expanded-p message))))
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
     (when (and header-p header)
       (if process-p
           (chat-process-header-nodes message :summary collapsed
                                             :collapsed collapsed :live live)
           ;; 没有主题（纯文本档）时没有过程图标与「思考」这种标题，摘要仍要接在角色行
           ;; 后面 —— 折叠起来的那条**必须**留下正文第一行，否则只剩一个
           ;; 「Assistant (Reasoning)」，什么也看不出来。
           (append
            (list (eikonal.document:make-text-run
                   (message-node-header-label message :live live)
                   :attributes '(:bold t)))
            (let ((summary (and collapsed (chat-process-summary message :live live))))
              (when summary
                (list (eikonal.document:make-text-run
                       (format nil " · ~a" summary)
                       :attributes (when *meta-ink* (list :ink *meta-ink*)))))))))
     (when time
       (list (eikonal.document:make-text-run
              (format nil "  ~a" time)
              :attributes '(:time t))))
     (list (eikonal.document:make-line-break))
     (cond
       ((and (eq kind :reasoning) (not collapsed))
        ;; 展开的思考（实时或跑完落盘）：按行铺开、丢空行；每行自带 LINE-BREAK
        ;; （见 MESSAGE-NODE-REASONING-NODES），末尾不再补一条。
        (message-node-reasoning-nodes message))
       (collapsed
        ;; 折叠**不再另起一行写「…（已折叠，Tab 展开）」**：那一行占地方又不带信息。
        ;; 摘要已经拼在标题后面（见 CHAT-PROCESS-HEADER-NODES：标题 · 正文第一行…），
        ;; 折叠与否看图标和这一行就够（用户 2026-11-02 要求照 dsh web 的样子）。
        ;; 实时那一行只留一个换行：它是最新内容，下面再挂一个空行会被当成「又在换行」。
        (if live
            (list (eikonal.document:make-line-break))
            (list (eikonal.document:make-line-break)
                  (eikonal.document:make-line-break))))
       (t
        (append (let ((result '())
                     (blocks (chat-message-markdown-blocks message)))
                 (loop while blocks
                       for block = (pop blocks)
                       do (if (eq (getf block :kind) :code)
                              (let ((run (list block))
                                    (block-start (getf block :block-start)))
                                ;; 只合并**同一围栏**的连续代码行；两段内容相同但
                                ;; 分属不同围栏的代码，靠 :BLOCK-START 区分，不能并成
                                ;; 一张卡（check-chat-presentation 的「两块内容相同的
                                ;; 代码各成一组」）。
                                (loop while (and blocks
                                                 (eq (getf (first blocks) :kind) :code)
                                                 (eql (getf (first blocks) :block-start)
                                                      block-start))
                                      do (push (pop blocks) run))
                                (setf result (nconc result
                                                    (chat-markdown-code-nodes
                                                     (nreverse run)))))
                              (setf result (nconc result
                                                  (chat-markdown-block-nodes block)))))
                 result)
                (list (eikonal.document:make-line-break))))))))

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
        ;; 耗时在回合收尾才写进消息对象，头里要显示它（见 MESSAGE-FLAT-NODES 的 key）。
        (chat-message-duration message)
        ;; 摘要的墨色与截断宽度都进了节点属性：主题/面板宽度一变，旧节点不能复用。
        *meta-ink*
        *process-summary-fitter*
        (chat-message-text message)))

(defun make-message-node (message &key live)
  "把 CHAT-MESSAGE 包成一个 message-node（:BLOCK，块类型 :MESSAGE）。

LIVE 为真表示这是会话里正在流式生成的回答（还没落成消息），属性里记 :LIVE T，
角色行末尾带 streaming 标记。同一消息在 live/折叠/正文都没变时复用上一棵节点树。"
  (let* ((key (%message-node-key message live))
         (cached (gethash message *message-node-cache*)))
    ;; 实时节点**不缓存**：它的正文每 60ms 就变，缓存键虽然带正文，但实时消息对象
    ;; 每次都是新的，缓存本来就命中不了；还要防一个坑 —— 万一节点对象被复用，摘要会
    ;; 停在旧的那一行（用户 2026-11-04 报「折叠行显示一行之后不动」）。
    (if (and (not live) cached (equal key (car cached)))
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
          (unless live
            (setf (gethash message *message-node-cache*) (cons key node)))
          node))))

