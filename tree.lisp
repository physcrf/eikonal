;;; Markdown 源保真树（UD1 Stage 2.2）：块 plist → document **block** 节点。
;;;
;;; `:MARKDOWN` codec（MARKDOWN-NODES.LISP）把每行摊平成 text-run，送给现有视图；
;;; 这里给的是**同一份解析结果的结构化投影**：标题/引用/列表/表格/代码/未知语法是
;;; `block` 节点，块内是普通行内节点（D1：普通段落不升级成 block）。
;;;
;;; 每个结构块带 `:RAW`（原文切片）、`:SOURCE-START` / `:SOURCE-END`（在整篇源码里的
;;; 偏移），以及自有的 kind 属性（:LEVEL / :ALIGNS / :MARKER / :CHECKED / :LANGUAGE）。
;;; 这些属性只描述块，不参与排版；Stage 3 的块盒再解释它们。
;;;
;;; `.md` 现在**默认**以这棵树打开（`markdown-tree` 文件格式，见 MODE.LISP）；
;;; `:MARKDOWN-TREE` codec 与 `:MARKDOWN` 共用同一套序列化：未编辑逐字节回原文，
;;; 编辑只重写被碰到的行/块（最小重写）。旧的 `EIKONAL_MARKDOWN_TREE` 开关已删。
(cl:in-package #:eikonal.markdown)

;; TREE-TABLE-REBUILT-RAW 在 TREE-INLINE-MARKDOWN 之前定义（后者在文件后半段）。
(declaim (ftype (function (t &key (:heading t)) (or null string)) tree-inline-markdown))

(defclass markdown-tree-document (tree-document)
  ((source :initarg :source :reader markdown-tree-document-source)
   (rewrites :initform (make-hash-table :test #'equal)
             :reader markdown-tree-document-rewrites)
   ;; 节点自身比对出来的重写（每次序列化重算）：撤销/重做后不会残留旧编辑。
   (node-rewrites :initform (make-hash-table :test #'equal)
                  :reader markdown-tree-document-node-rewrites)
   ;; 跨行/跨块删除删掉的源码区间 (start end)：序列化时一并移除，撤销后能自校验失效。
   (deleted-spans :initform nil
                  :accessor markdown-tree-document-deleted-spans)
   ;; 新插入块的源码文本 (position . text)：这些节点本身没有源码区间，序列化时按
   ;; 位置插进原文。
   (insertions :initform nil
               :accessor markdown-tree-document-insertions)
  ;; G6e：当前文档用 source 模式打开（文本即真相，写回走源保真路径）。
  (source-mode-p :initform nil
                 :accessor markdown-tree-document-source-mode-p))
  (:documentation
   "Markdown 解析出的树：节点是内容真相；SOURCE 用来给未编辑的文档逐字节回原文。

REWRITES 是「块路径 → 新 raw」的最小重写表（Stage 2.3）：编辑只改被碰到的块，
未改的字节原样保留。编辑迁移（Stage 2.5）会把这里换成节点自身的 dirty 标记。

`MARKDOWN-DOCUMENT`（buffer 后端）仍是编辑视图的真相；这棵树先给块级消费者用。"))

;;; ---------------------------------------------------------------------------
;;; 块属性
;;; ---------------------------------------------------------------------------

(defun make-block-attributes (block &rest extra)
  "块 plist 的公共属性：raw + 源码区间；EXTRA 追加 kind 自己的键。"
  (append (list :raw (getf block :source)
                :source-start (getf block :source-start)
                :source-end (getf block :source-end))
          extra))

(defun tree-nodes-plain (nodes)
  "节点的纯文本（文字 + 换行 + 对象自己的 plain text），用来判断块/行是否被编辑过。"
  (with-output-to-string (out)
    (dolist (node nodes)
      (case (eikonal.document:node-kind node)
        (:text (write-string (eikonal.document:node-text node) out))
        (:line-break (write-char #\Newline out))
        (t (let ((plain (ignore-errors (eikonal.document:node-plain-text node))))
             (when plain (write-string plain out))))))))

(defun make-tree-block (kind children attributes)
  "结构块：children 是块内节点（行内 + 换行）；块本身是一行，末尾不再补 LINE-BREAK。

`:PLAIN` 是建立时的纯文本指纹：序列化时拿它和当前子节点比，只有被编辑过的块才重建
源码（未编辑的块保持原字节，G1）。
"
  (let ((children (remove nil children)))
    (eikonal.document:make-block
     kind children
     :attributes (if (getf attributes :plain)
                     attributes
                     (append attributes (list :plain (tree-nodes-plain children)))))))

;;; ---------------------------------------------------------------------------
;;; 行内与行
;;; ---------------------------------------------------------------------------

(defun tree-inline-nodes (runs &rest args)
  "行内 run 表 → 节点（沿用 :MARKDOWN codec 的转换，图片/公式/链接 resolver 不变）。"
  (apply #'markdown-run-nodes runs args))

(defun tree-cell-block (cell-runs aligns index &key run-attributes)
  "表格单元格：一个 :TABLE-CELL 块，children 是行内节点。

RUN-ATTRIBUTES 追加到每个行内节点上：聊天层靠行属性里的 `:BLOCK-KIND` /
`:BLOCK-ID` / `:TABLE-HEADER` 找表格分组与表头（和摊平投影时代一致）。
"
  (let ((runs (tree-inline-nodes cell-runs)))
    (make-tree-block
     :table-cell
     (if run-attributes
         (mapcar (lambda (run)
                   (eikonal.document:node-with-attributes
                    run (append run-attributes
                                (eikonal.document:node-attributes run))))
                 runs)
         runs)
     (list :align (and aligns (nth index aligns))))))

(defun tree-table-node (block)
  (let* ((aligns (getf block :aligns))
         (header (getf block :header-runs))
         (rows (getf block :row-runs))
         (id (markdown-block-id block))
         (table-attributes (list :block-id id :block-kind :table))
         (header-attributes (list* :table-header t table-attributes))
         (header-row
           (make-tree-block
            :table-row
            (loop for cell in header
                  for index from 0
                  collect (tree-cell-block cell aligns index
                                           :run-attributes header-attributes))
            (list :header t)))
         (body-rows
           (loop for cells in rows
                 collect (make-tree-block
                          :table-row
                          (loop for cell in cells
                                for index from 0
                                collect (tree-cell-block
                                         cell aligns index
                                         :run-attributes table-attributes))
                          nil))))
    (make-tree-block :table
                     (cons header-row body-rows)
                     (make-block-attributes
                      block :aligns aligns
                            :block-id (markdown-block-id block)
                            :block-kind :table
                            :block-first t
                            :block-last t
                            :table-header (and header t)))))

(defun tree-code-node (blocks)
  "连续 :CODE 块合成一个代码块：children 是逐行 text-run（中间夹 LINE-BREAK）。"
  (let* ((first (first blocks))
         (last (car (last blocks)))
         (language (getf first :language))
         (fence-character (getf first :fence-character))
         (fence-run (getf first :fence-run))
         (fence-start (getf first :fence-start))
         (fence-end (getf last :fence-end))
         (raw (format nil "~{~a~^~%~}"
                      (mapcar (lambda (block) (getf block :source))
                              blocks)))
         (id (markdown-block-id first))
         (children
           (loop for block in blocks
                 for line = (getf block :source)
                 for index from 0
                 when (plusp index) collect (eikonal.document:make-line-break)
                 collect (eikonal.document:make-text-run
                          line :attributes
                          (append (list :code t :code-block t
                                        :block-id id
                                        :block-kind :code)
                                  (when (getf block :block-first)
                                    (list :block-first t))
                                  (when (getf block :block-last)
                                    (list :block-last t)))))))
    (make-tree-block :code
                     children
                     (list :raw raw
                           :source-start (getf first :source-start)
                           :source-end (getf last :source-end)
                           :language language
                           :code-language language
                           :fenced (getf first :fenced)
                           :fence-character fence-character
                           :fence-run fence-run
                           ;; 围栏本身也在块的源码区间里（改语言/内容时要整体替换）；
                           ;; 旧 SOURCE-START/END 仍是内容区间，保源码保真测试的口径。
                           :fence-source-start fence-start
                           :fence-source-end fence-end
                           ;; 块身份/首末行/块级代码都是内容事实；聊天/呈现层按它们分组。
                           :block-id (markdown-block-id first)
                           :block-kind :code
                           :block-first t
                           :block-last t
                           :code-block t))))

;;; ---------------------------------------------------------------------------
;;; 块 → 顶层节点
;;; ---------------------------------------------------------------------------

(defun markdown-tree-node (block)
  "一个非代码块 → 顶层节点（结构块是 BLOCK，普通段落是摊平的行内节点）。"
  (case (getf block :kind)
    (:blank
     (list (eikonal.document:make-line-break
            :attributes (append (make-block-attributes block)
                                (list :plain "")))))
    (:rule
     (list (make-tree-block :rule nil (make-block-attributes block))))
    (:heading
     (list (make-tree-block :heading
                            (tree-inline-nodes (getf block :runs)
                                               :bold t
                                               :heading-level (getf block :level))
                            (make-block-attributes block
                                                   :level (getf block :level)))))
    (:quote
     (list (make-tree-block :quote
                            (tree-inline-nodes (getf block :runs))
                            (make-block-attributes block))))
    (:bullet
     (list (make-tree-block :list-item
                            (tree-inline-nodes (getf block :runs))
                            (make-block-attributes
                             block :marker (getf block :marker)
                                   :indent (getf block :indent)
                                   :ordered nil))))
    (:numbered
     (list (make-tree-block :list-item
                            (tree-inline-nodes (getf block :runs))
                            (make-block-attributes
                             block :marker (getf block :marker)
                                   :indent (getf block :indent)
                                   :ordered t))))
    (:task
     (list (make-tree-block :list-item
                            (tree-inline-nodes (getf block :runs))
                            (make-block-attributes
                             block :marker (getf block :marker)
                                   :indent (getf block :indent)
                                   :checked (getf block :checked)
                                   :ordered nil))))
    (:table
     (list (tree-table-node block)))
    (:math-block
     (list (make-tree-block :math-block
                            (tree-inline-nodes
                             (list (list :math (getf block :text)
                                         :text (getf block :text))))
                            (make-block-attributes block))))
    (:html
     (list (make-tree-block :raw
                            (loop for line in (getf block :text)
                                  for index from 0
                                  when (plusp index)
                                    collect (eikonal.document:make-line-break)
                                  collect (eikonal.document:make-text-run line))
                            (make-block-attributes block :syntax :html))))
    (:unknown
     (list (make-tree-block :raw
                            (loop for line in (or (getf block :text) '())
                                  for index from 0
                                  when (plusp index)
                                    collect (eikonal.document:make-line-break)
                                  collect (eikonal.document:make-text-run line))
                            (make-block-attributes
                             block :syntax (or (getf block :syntax) :unknown)))))
    (:link-definition
     (list (make-tree-block :raw nil
                            (make-block-attributes block
                                                   :syntax :link-definition))))
    (:indented-code
     (list (make-tree-block :code
                            (loop for line in (getf block :text)
                                  for index from 0
                                  when (plusp index)
                                    collect (eikonal.document:make-line-break)
                                  collect (eikonal.document:make-text-run
                                           line :attributes
                                                (list :code t :code-block t)))
                            (make-block-attributes block :indented t))))
    (t
     ;; 普通段落：不升级成 block（D1），仍是摊平的行内节点 + 行尾换行。
     ;; 行尾 LINE-BREAK 带原文/区间/纯文本指纹：这一行被改过时按行重写 span。
     (let ((runs (tree-inline-nodes (getf block :runs))))
       (append runs
               (list (eikonal.document:make-line-break
                      :attributes (append (make-block-attributes block)
                                          (list :plain (tree-nodes-plain runs))))))))))

(defun markdown-code-tree-nodes (blocks)
  "连续的 `:CODE` 行（解析器每行一个 plist）合成**一个**代码块节点。

聊天把一条消息的块逐块转节点；如果每行各转一次，三行代码就变成三张各一行的代码卡，
卡与卡之间的抬头/留白看起来就是「行间空行」。这里和 `MARKDOWN-TREE-NODES` 一样，
先把一段连续代码行合成一个块，再交给 `TREE-CODE-NODE`。"
  (list (tree-code-node blocks)))

(defun markdown-block-tree-nodes (block)
  "一个 Markdown 块 plist → 树节点列表（聊天/呈现层把 code/table 升级成块时用）。

普通段落仍摊平（D1），代码/表格/标题/引用/列表等给 `:BLOCK` 节点。注意围栏在
解析器里是**每行一个** `:CODE` 块（由 `MARKDOWN-TREE-NODES` 先合并再转换）；这里
单个 `:CODE` 块同样走 `TREE-CODE-NODE`，否则会掉进「普通段落」分支变成空行。
"
  (markdown-check-block-representable block)
  (case (getf block :kind)
    (:code (list (tree-code-node (list block))))
    (t (markdown-tree-node block))))

(defun markdown-tree-nodes (text)
  "TEXT 的树节点序列；连续的 :CODE 行合成一个 :CODE 块。

末尾那个 `:BLANK` 是 `MARKDOWN-MD-SPLIT-LINES` 为「文件以换行结尾」补的空行，
不是用户写的空行：如果它前面是普通文字段，文字段自己的 LINE-BREAK 已经代表行尾，
丢掉这个多余块；如果前面是块（标题/代码/表格/引用），它是块的换行终止符，保留。
没有尾随换行时，文字段自动补的那条 LINE-BREAK 也要去掉，否则文档末尾会多一行。
"
  (let* ((nodes '())
         (blocks (markdown-blocks text))
         (ends-with-newline
           (and (plusp (length text))
                (member (char text (1- (length text))) '(#\Newline #\Return))))
         (last (car (last blocks)))
         (penultimate (when (>= (length blocks) 2)
                        (nth (- (length blocks) 2) blocks))))
    ;; 文件以换行结尾时，解析器把最后的空行也做成一个 :BLANK。普通文字段后面这份
    ;; 是重复的（文字段自带行尾 LINE-BREAK）；块后面这份是块的终止符，保留。
    (when (and ends-with-newline
               (eq (getf last :kind) :blank)
               (string= "" (or (getf last :source) ""))
               (eq (getf penultimate :kind) :text))
      (setf blocks (butlast blocks)))
    (loop while blocks do
      (let ((block (pop blocks)))
        (if (eq (getf block :kind) :code)
            (let ((run (list block)))
              (loop while (and blocks (eq (getf (first blocks) :kind) :code))
                    do (push (pop blocks) run))
              (push (tree-code-node (nreverse run)) nodes))
            (dolist (node (markdown-tree-node block))
              (push node nodes)))))
    (let ((ordered (nreverse nodes)))
      ;; 没有尾随换行：最后一段文字由 MARKDOWN-LINE-NODES 自动补的 LINE-BREAK
      ;; 不属于源码；去掉它，文档末尾才不会被排版层再加一行空行。
      (when (and (not ends-with-newline)
                 ordered
                 (eq (eikonal.document:node-kind (car (last ordered))) :line-break)
                 (null (eikonal.document:node-attributes (car (last ordered)))))
        (setf ordered (butlast ordered)))
      ordered)))

;;; ---------------------------------------------------------------------------
;;; Codec
;;; ---------------------------------------------------------------------------

(defun make-markdown-tree-document (text)
  (make-instance 'markdown-tree-document
                 :nodes (coerce (markdown-tree-nodes text) 'vector)
                 :source text))

(defmethod eikonal.document:document-parse ((source string)
                                            (mode (eql :markdown-tree)))
  (make-markdown-tree-document source))

(defmethod eikonal.document:document-parse ((source string)
                                            (mode (eql :markdown)))
  "UD1 Stage 2.4：`:MARKDOWN` 的解析结果就是树（渲染投影由调用方另外要）。"
  (make-markdown-tree-document source))

;;; ---------------------------------------------------------------------------
;;; 最小重写（Stage 2.3）
;;; ---------------------------------------------------------------------------

(defun markdown-source-line-terminator (source)
  "SOURCE 的行尾：第一个换行前有 CR 就是 CRLF，否则 LF。"
  (let ((newline (position #\Newline source)))
    (if (and newline (plusp newline)
             (char= (char source (1- newline)) #\Return))
        (format nil "~c~c" #\Return #\Newline)
        (string #\Newline))))

(defun %markdown-text-nodes (text)
  "TEXT 的 text-run / line-break 节点序列（空行不产空 run，末尾换行多一行）。"
  (let ((nodes '())
        (start 0)
        (length (length text)))
    (loop
      (let ((newline (position #\Newline text :start start)))
        (let ((line (subseq text start (or newline length))))
          (unless (zerop (length line))
            (push (eikonal.document:make-text-run line) nodes)))
        (if newline
            (progn
              (push (eikonal.document:make-line-break) nodes)
              (setf start (1+ newline)))
            (return))))
    (nreverse nodes)))

(defmethod eikonal.document::tree-document-insert-text
    ((document markdown-tree-document) position text)
  "在顶层块边界插入字面文本：登记一条源码插入，再插节点。

序列化是「原 source + 最小重写」；新节点没有 SOURCE-START/END，只插节点必然被丢。
这里把 TEXT 按源码拼接规则登记进 INSERTIONS（块边界前补换行、文末按需补前导换行），
节点只负责让它在版面上看得见、能继续编辑。
"
  (let* ((index (eikonal.document:document-position-index position))
         (count (eikonal.document:document-node-count document))
         (source (markdown-tree-document-source document))
         (terminator (markdown-source-line-terminator source))
         (newline (char terminator (1- (length terminator))))
         (at-end (>= index count))
         (node (and (not at-end) (eikonal.document:document-node-at document index)))
         (offset (if node
                     (or (getf (eikonal.document:node-attributes node) :source-start)
                         (length source))
                     (length source)))
         (needs-leading (and at-end
                             (plusp (length source))
                             (not (char= (char source (1- (length source))) newline))))
         (needs-trailing (and (plusp (length text))
                              (not (char= (char text (1- (length text))) newline))
                              ;; 块边界前必须收行；文末则只在原文本来以换行结尾时
                              ;; 保持同样的收尾（不把文件改成没有尾随换行）。
                              (or (not at-end)
                                  (and (plusp (length source))
                                       (char= (char source (1- (length source)))
                                              newline)))))
         (inserted (concatenate 'string
                                (if needs-leading terminator "")
                                text
                                (if needs-trailing terminator "")))
         (nodes (%markdown-text-nodes text)))
    (when nodes
      (setf (first nodes)
            (eikonal.document:node-with-attributes
             (first nodes)
             (append (list :inserted-at offset)
                     (eikonal.document:node-attributes (first nodes)))))
      (eikonal.document:document-insert
       document (eikonal.document:make-document-position index 0) nodes)
      (push (cons offset inserted)
            (markdown-tree-document-insertions document))
      (eikonal.document:make-document-position (+ index (length nodes)) 0))))


(defun markdown-convert-line-terminators (raw terminator)
  "把 RAW 里的 LF 换成本文档的行尾；RAW 自带的 CR 不重复写。

未编辑的字节不经过这里（直接来自原文），所以 CRLF 文件不会因为我们「重写一个块」
就把整篇改成 LF。"
  (if (string= terminator (string #\Newline))
      (remove #\Return raw)
      (with-output-to-string (out)
        (loop for character across raw
              do (cond ((char= character #\Newline)
                        (write-string terminator out))
                       ((char= character #\Return)
                        ;; 新 raw 自己带的 CR 由下一行的 LF 一起写，跳过。
                        nil)
                       (t (write-char character out)))))))

(defun markdown-rewrite-source (source edits)
  "EDITS 是 (START END RAW) 的列表；按区间从后往前替换，返回新源码。"
  (let ((result source))
    (dolist (edit (sort (copy-list edits) #'> :key #'first) result)
      (destructuring-bind (start end raw) edit
        (setf result (concatenate 'string
                                  (subseq result 0 start)
                                  raw
                                  (subseq result end)))))))

(defun tree-fenced-raw-p (raw)
  "RAW 的首行本身就是一个围栏吗？"
  (and raw
       (let* ((newline (position #\Newline raw))
              (first (subseq raw 0 (or newline (length raw)))))
         (multiple-value-bind (fence-p)
             (markdown-md-fence-p (markdown-md-trim first))
           fence-p))))

(defun tree-wrap-code-raw (block content)
  "把 CONTENT 包进 BLOCK 原来的围栏（语言取块属性）。"
  (let* ((attributes (eikonal.document:node-attributes block))
         (character (or (getf attributes :fence-character) #\`))
         (run (or (getf attributes :fence-run) 3))
         (language (getf attributes :language))
         (run (max run (1+ (tree-code-max-fence-run content character))))
         (fence (make-string run :initial-element character)))
    (format nil "~a~@[~a~]~%~@[~a~%~]~a"
            fence
            (and language (plusp (length language)) language)
            (and (plusp (length content)) content)
            fence)))

(defun markdown-tree-rewrite-block (document path new-raw)
  "把 PATH 所指的块的新 raw 记下来（最小重写）；返回 DOCUMENT。

路径必须指向带源码区间的结构块（`:TABLE` / `:CODE` / `:HEADING` / …）。重写不改节点
树本身 —— 行的换算是 Stage 2.5 的编辑迁移；这里只保证「只改这个块的字节」。

代码块的 span 现在包含围栏；调用方给的是**内容**时自动套回原围栏，已经带围栏的
raw 原样写。这样显式重写 API 的语义与以前一致（`new-raw` = 内容）。"
  (let* ((node (eikonal.document:document-node-at-path
                document (coerce path 'simple-vector)))
         (attributes (and node (eikonal.document:node-attributes node)))
         (start (getf attributes :source-start))
         (end (getf attributes :source-end)))
    (unless (and node (eq :block (eikonal.document:node-kind node)) start end)
      (error "~s 不是带源码区间的 Markdown 块，不能按 span 重写。" path))
    (when (and (eq (eikonal.document:node-block-kind node) :code)
               (getf attributes :fenced)
               (not (tree-fenced-raw-p new-raw)))
      (setf new-raw (tree-wrap-code-raw node new-raw)))
    (setf (gethash (coerce path 'list)
                   (markdown-tree-document-rewrites document))
          new-raw)
    document))

(defun tree-table-rows (block)
  (remove-if-not (lambda (child)
                   (and (eq (eikonal.document:node-kind child) :block)
                        (eq (eikonal.document:node-block-kind child) :table-row)))
                 (eikonal.document:node-children block)))

(defun tree-row-cells (row)
  (remove-if-not (lambda (child)
                   (and (eq (eikonal.document:node-kind child) :block)
                        (eq (eikonal.document:node-block-kind child) :table-cell)))
                 (eikonal.document:node-children row)))

(defun tree-table-align-marker (align)
  "列对齐 → 分隔行里那一格（`---` / `:---:` / `---:`）。左对齐用 `---`，与手写的
默认写法一致，重建时不制造无谓差异。"
  (case align
    (:left "---")
    (:center ":---:")
    (:right "---:")
    (t "---")))

(defun tree-table-separator-line (block)
  "原 raw 里的分隔行（第二行，含 `-` 的那行）；没有给 NIL。

只改单元格文本/增删行时，分隔行原样保留 —— 否则 `---` 会被重建写成 `:---`，
「最小重写」反而改了不该改的字节。
"
  (let ((raw (getf (eikonal.document:node-attributes block) :raw)))
    (when raw
      (let ((lines (uiop:split-string raw :separator '(#\Newline))))
        (when (and (second lines) (find #\- (second lines)))
          (second lines))))))

(defun tree-table-cell-source (cell &key canonical)
  "一格表格单元格的 Markdown 源码。

用 `TREE-INLINE-MARKDOWN` 保留粗体/代码/链接的标记；`|` 必须转义（否则一格变两格）。
行内对象（图片/公式）没有可逆的文本表示，退回纯文本 —— 这会丢格式，但至少不把表格
结构弄坏（`:EDITED` 的表格本来就是最小重写，对象单元格应当另走节点写路径）。
"
  (let* ((children (eikonal.document:node-children cell))
         (inline (and children (tree-inline-markdown children :canonical canonical)))
         (text (or inline
                   (eikonal.document:node-plain-text cell))))
    ;; 单元格里不能有换行：换行会结束这一行、把后半个单元格拆成新行。压成空格。
    (markdown-md-escape-table-cell
     (with-output-to-string (out)
       (loop for character across text
             do (write-char (if (member character '(#\Newline #\Return))
                                #\Space
                                character)
                            out))))))

(defun tree-table-rebuilt-raw (block &key canonical)
  "按当前单元格重建表格源码（`| a | b |` + 原分隔行）。"
  (let* ((rows (tree-table-rows block))
           (aligns (getf (eikonal.document:node-attributes block) :aligns)))
      (when rows
        (with-output-to-string (out)
          (loop for row in rows
                for row-index from 0
                for cells = (tree-row-cells row)
                do (format out "| ~{~a~^ | ~} |" (mapcar (lambda (cell) (tree-table-cell-source cell :canonical canonical)) cells))
                   (when (zerop row-index)
                     (format out "~%")
                     (if (and (not (getf (eikonal.document:node-attributes block)
                                         :aligns-edited))
                              (tree-table-separator-line block))
                         (write-string (tree-table-separator-line block) out)
                         (format out "| ~{~a~^ | ~} |"
                                 (loop for column from 0 below (length cells)
                                       collect (tree-table-align-marker
                                                (and aligns (nth column aligns)))))))
                   (unless (eq row (car (last rows)))
                     (format out "~%")))))))

(defun tree-table-current-raw (block)
  "表格块**当前**的子节点文本；只有标了 `:EDITED` 的表格才重建。

未编辑表格的源码间距/补白可能与重建不同，不能主动重写（否则未编辑文档不再逐字节回
原文）。
"
  (when (getf (eikonal.document:node-attributes block) :edited)
    (tree-table-rebuilt-raw block)))

(defun tree-block-current-raw (block)
  "块**当前**的子节点文本：代码块按行拼、编辑过的表格按单元格拼；其他块给 NIL。

未编辑的块给 NIL —— 源码保真仍靠原 raw，序列化不会主动重写。
"
  (case (eikonal.document:node-block-kind block)
    (:code
     (with-output-to-string (out)
       (dolist (child (eikonal.document:node-children block))
         (case (eikonal.document:node-kind child)
           (:text (write-string (eikonal.document:node-text child) out))
           (:line-break (write-char #\Newline out))
           (t nil)))))
    (:table (tree-table-current-raw block))
    (t nil)))

(defun tree-inline-markdown (nodes &key heading canonical)
  "行内节点 → Markdown 标记（编辑过的行重建时用）。

有内联对象（图片/公式）时 CANONICAL 为真才写出规范形式，否则给 NIL：它们没有可逆的
文本表示，这一行暂不支持重建。CANONICAL 复用 MARKDOWN-MD-SERIALIZE-RUNS 的样式状态机，
避免把连续的 bold run 拼成 `**a****b**`。"
  (let ((ok t)
        (runs '()))
    (dolist (node nodes)
      (case (eikonal.document:node-kind node)
        (:text
         (let ((attributes (eikonal.document:node-attributes node)))
           (push (list :text (eikonal.document:node-text node)
                       :bold (and (not heading) (getf attributes :bold))
                       :italic (getf attributes :italic)
                       :strikethrough (getf attributes :strikethrough)
                       :code (getf attributes :code)
                       :link (getf attributes :link)
                       :link-ref (getf attributes :link-ref)
                       :image (getf attributes :image)
                       :math (getf attributes :math))
                 runs)))
        (:line-break (push (list :line t) runs))
        (t (setf ok nil))))
    (setf runs (nreverse runs))
    (cond
      ((not ok) nil)
      (canonical (markdown-md-serialize-runs runs))
      (t
       (with-output-to-string (out)
         (dolist (run runs)
           (if (getf run :line)
               (write-char #\Newline out)
               (let* ((text (getf run :text))
                      (attributes run)
                      (link (getf attributes :link))
                      (code (getf attributes :code))
                      (bold (getf attributes :bold))
                      (italic (getf attributes :italic))
                      (strike (getf attributes :strikethrough)))
                 (cond
                   (code (format out "`~a`" text))
                   (link (format out "[~a](~a)" text link))
                   (t (let ((body (markdown-md-escape-text text)))
                        (when strike
                          (setf body (format nil "~~*~a*~~" body)))
                        (when italic
                          (setf body (format nil "*~a*" body)))
                        (when bold
                          (setf body (format nil "**~a**" body)))
                        (write-string body out))))))))))))

(defun tree-code-content (block &key indent)
  "代码块 BLOCK 的子节点 → 文本（行间换行）；INDENT 为真时每行补四格缩进。

缩进代码块的源码缩进不在节点里（子节点是去缩进的行），重建时按 CommonMark 的
四格缩进写回；空行保持空行，不写尾随空格。
"
  (with-output-to-string (out)
    (let ((line-start t))
      (dolist (child (eikonal.document:node-children block))
        (case (eikonal.document:node-kind child)
          (:text (when (and indent line-start
                            (plusp (length (eikonal.document:node-text child))))
                   (write-string "    " out))
                 (write-string (eikonal.document:node-text child) out)
                 (setf line-start nil))
          (:line-break (write-char #\Newline out)
                       (setf line-start t))
          (t nil))))))

(defun tree-code-fence-info (raw)
  "RAW 的首行是围栏时给 (values CHARACTER RUN LANGUAGE)；不是围栏给 NIL。"
  (when raw
    (let* ((newline (position #\Newline raw))
           (first (subseq raw 0 (or newline (length raw)))))
      (multiple-value-bind (fence-p language run character)
          (markdown-md-fence-p (markdown-md-trim first))
        (when fence-p
          (values character run language))))))

(defun tree-code-max-fence-run (text character)
  "TEXT 里以 CHARACTER 开头的最长连续串长度；用来避免内容里的围栏提前收尾。"
  (loop for line in (uiop:split-string text :separator '(#\Newline))
        maximize (loop for index from 0 below (length line)
                       while (char= (char line index) character)
                       finally (return index))))

(defun tree-code-rebuilt-raw (block)
  "代码块当前子节点文本；围栏块保留围栏与（可编辑的）info 语言。

缩进代码块每行补四格缩进；围栏块按 `:LANGUAGE` 写 info 串，内容里出现同字符的长围栏时
把外层围栏加长。空行保持空行，不写尾随空格。
"
  (let* ((attributes (eikonal.document:node-attributes block))
         (indented (getf attributes :indented))
         (language (getf attributes :language))
         (raw (getf attributes :raw))
         (character (getf attributes :fence-character))
         (run (getf attributes :fence-run)))
    ;; 解析器把围栏标在块上；旧文档/手工构造的块退回从 RAW 首行猜。
    (unless character
      (multiple-value-bind (raw-character raw-run)
          (tree-code-fence-info raw)
        (setf character raw-character
              run raw-run)))
    (if character
        (let* ((content (tree-code-content block))
               (run (max (or run 3)
                         (1+ (tree-code-max-fence-run content character))))
               (fence (make-string run :initial-element character)))
          (format nil "~a~@[~a~]~%~@[~a~%~]~a"
                  fence
                  (and language (plusp (length language)) language)
                  (and (plusp (length content)) content)
                  fence))
        (tree-code-content block :indent indented))))

(defun tree-indented-code-raw (block)
  (tree-code-rebuilt-raw block))

(defun tree-block-rebuilt-raw (block &key canonical)
  "块当前子节点 → Markdown 源码；暂不支持重建的块给 NIL。

只对**被编辑过**的块调用（调用方先比 `:PLAIN` 指纹）。
"
  (let* ((kind (eikonal.document:node-block-kind block))
         (attributes (eikonal.document:node-attributes block))
         (children (eikonal.document:node-children block))
         (inline (tree-inline-markdown children :canonical canonical)))
    (case kind
      (:code (tree-code-rebuilt-raw block))
      (:table (tree-table-rebuilt-raw block :canonical canonical))
      (:heading
       (let ((level (or (getf attributes :level) 1))
             (heading-inline (tree-inline-markdown
                              children :heading t :canonical canonical)))
         (and heading-inline
              (format nil "~a ~a" (make-string level :initial-element #\#)
                      heading-inline))))
      (:quote
       ;; 合并引用可能有多行：每一行都要 `> `；只加第一行会把第二行变成普通正文。
       ;; 空行写 `>`（不写行尾空格），与 STYLE.md 的机械规则一致。
       (and inline
            (with-output-to-string (out)
              (loop with start = 0
                    for end = (position #\Newline inline :start start)
                    for line = (subseq inline start (or end (length inline)))
                    do (write-char #\> out)
                       (unless (zerop (length line))
                         (write-char #\Space out)
                         (write-string line out))
                    while end
                    do (terpri out)
                       (setf start (1+ end))))))
      (:list-item
       (and inline
            (let* ((marker (if (and canonical
                                     (not (getf attributes :ordered)))
                                "-"
                                (string-right-trim
                                 " " (or (getf attributes :marker) "-"))))
                   (indent (or (getf attributes :indent) 0))
                   (task-p (member :checked attributes))
                   (checked (getf attributes :checked)))
              (format nil "~a~a ~a~a"
                      (make-string indent :initial-element #\Space)
                      marker
                      (if task-p (if checked "[x] " "[ ] ") "")
                      inline))))
      (:raw
       (and (member (getf attributes :syntax) '(:html :unknown))
            (with-output-to-string (out)
              (loop for child in children
                    for first = t then nil
                    do (case (eikonal.document:node-kind child)
                         (:text (unless first (terpri out))
                                (write-string (eikonal.document:node-text child) out))
                         (:line-break (terpri out)))))))
      (t nil))))

(defun markdown-tree-sync-edited-blocks (document)
  "把**节点被改过**的块/行同步成最小重写（只有被碰到的 span 会变）。

指纹是建树时记的 `:PLAIN`（纯文本）：当前子节点文本和它不同才重建源码；没改的块/行
不登记，未编辑文档仍逐字节回原文（G1）。每次序列化都重算 —— 撤销之后旧编辑不能残留。
"
  (let ((table (markdown-tree-document-node-rewrites document))
        (index 0)
        (line-nodes '()))
    (clrhash table)
    (labels ((sync-block (node position)
               (let* ((attributes (eikonal.document:node-attributes node))
                      (plain (getf attributes :plain))
                      (raw (getf attributes :raw)))
                 (when (and raw plain)
                   (let ((current (tree-nodes-plain
                                   (eikonal.document:node-children node))))
                     ;; 对齐/列数改动不改变纯文本，但必须重写分隔行；表格结构命令
                     ;; 标 `:EDITED`（插/删空行时纯文本也不变），属性命令标
                     ;; `:ATTRIBUTES-EDITED`。只比纯文本会静默丢掉这些编辑。
                     (unless (and (string= plain current)
                                  (not (getf attributes :aligns-edited))
                                  (not (getf attributes :edited))
                                  (not (getf attributes :attributes-edited)))
                       (let ((rebuilt (tree-block-rebuilt-raw node)))
                         (unless rebuilt
                           (error "块 ~s 的源码重建未实现，拒绝保存（避免丢编辑）。"
                                  (eikonal.document:node-block-kind node)))
                         (setf (gethash (coerce (vector position) 'list) table)
                               rebuilt)))))))
             (sync-line (line-break position)
               (let* ((attributes (eikonal.document:node-attributes line-break))
                      (plain (getf attributes :plain)))
                 (when (and plain (getf attributes :source-start))
                   (let* ((runs (nreverse line-nodes))
                          (current (tree-nodes-plain runs)))
                     (unless (string= plain current)
                       (let ((markdown (tree-inline-markdown runs)))
                         (unless markdown
                           (error "这一行含内联对象，暂不支持源码重建（避免丢编辑）。"))
                         (setf (gethash (coerce (vector position) 'list) table)
                               markdown))))))))
      (loop for node in (eikonal.document:document-nodes document)
            do (case (eikonal.document:node-kind node)
                 (:block
                  (setf line-nodes '())
                  (sync-block node index))
                 (:line-break
                  (if (getf (eikonal.document:node-attributes node) :source-start)
                      ;; 带原文区间的行尾：这一行（可能被 Enter 拆成几段）整体对比、
                      ;; 整段重写。
                      (progn (sync-line node index)
                             (setf line-nodes '()))
                      ;; 没有 attrs 的换行是**编辑时新插入**的（Enter 拆行）：留在
                      ;; 本行组里，由行尾那个带 attrs 的 break 一起比较/重写。
                      (push node line-nodes)))
                 (t (push node line-nodes)))
               (incf index))
      ;; 末尾还有没被 attrs 行尾收走的行内节点 = 文档末尾新加的行：没有源码区间，
      ;; 登记成**追加**（序列化时接在原文末尾，换行符按文档原有风格）。
      (let ((pending (remove-if
                      (lambda (node)
                        ;; 带 :INSERTED-AT 的节点已经由 INSERTIONS 负责写出；再走
                        ;; :APPEND 会重复一遍（2026-11-16：文末粘贴出现两份）。
                        (getf (eikonal.document:node-attributes node) :inserted-at))
                      (nreverse line-nodes))))
        (when pending
          (let ((markdown (tree-inline-markdown pending)))
            (unless markdown
              (error "文档末尾的新行含内联对象，暂不支持最小保存。"))
            (setf (gethash :append table) markdown))))
      document)))

;;; --- 表格块的节点编辑（Stage 4.3 数据层） --------------------------------
;;;
;;; 编辑只换块里的节点，然后标 `:EDITED`：序列化时 `TREE-BLOCK-CURRENT-RAW` 用单元格
;;; 文本重建这个块的源码，`MARKDOWN-TREE-SYNC-EDITED-BLOCKS` 只重写这一块。

(defun %table-block-at (document index)
  (let ((node (nth index (eikonal.document:document-nodes document))))
    (when (and node
               (eq (eikonal.document:node-kind node) :block)
               (eq (eikonal.document:node-block-kind node) :table))
      node)))

(defun %replace-top-level-block (document index new-block)
  "用 NEW-BLOCK 替换顶层第 INDEX 个节点；回答 DOCUMENT。"
  (let* ((total (length (eikonal.document:document-nodes document)))
         (end-path (vector (min (1+ index) total))))
    (eikonal.document:document-replace
     document
     (eikonal.document:make-document-range
      (eikonal.document:make-document-position-path (vector index) 0)
      (eikonal.document:make-document-position-path end-path 0))
     (list new-block))
    document))

(defun %rebuild-table-row (row cells)
  (eikonal.document:make-block :table-row cells
                               :attributes (eikonal.document:node-attributes row)))

(defun %rebuild-table-block (table rows)
  (eikonal.document:make-block
   :table rows
   :attributes (list* :edited t
                      (%without-plist-key
                       (eikonal.document:node-attributes table) :edited))))

(defun %empty-table-cell (&optional text)
  (eikonal.document:make-block
   :table-cell (list (eikonal.document:make-text-run (or text "")))))

(defun %table-column-count (table)
  (let ((rows (tree-table-rows table)))
    (if rows (length (tree-row-cells (first rows))) 0)))

(defun %without-plist-key (plist key)
  "去掉 PLIST 里的 KEY 和它的值（`remove` 只删键会留下值，拼出畸形 plist）。"
  (loop for (name value) on plist by #'cddr
        unless (eq name key)
          append (list name value)))

(defun %table-rebuild-with (table rows &key aligns aligns-edited)
  (let ((attributes (%without-plist-key
                     (eikonal.document:node-attributes table) :edited)))
    (when aligns
      (setf attributes (list* :aligns aligns attributes)))
    (when aligns-edited
      (setf attributes (list* :aligns-edited t attributes)))
    (eikonal.document:make-block :table rows
                                 :attributes (list* :edited t attributes))))

(defun %table-replace-block (document table-index table rows &key aligns aligns-edited)
  (%replace-top-level-block document table-index
                            (%table-rebuild-with table rows
                                                 :aligns aligns
                                                 :aligns-edited aligns-edited)))

(defun markdown-tree-insert-table-column (document table-index column
                                          &optional texts)
  "在第 COLUMN 列前插一列（TEXTS 按行给单元格文本，缺省空串）。"
  (let* ((table (%table-block-at document table-index)))
    (unless table (error "~s 不是表格块。" table-index))
    (let* ((rows (tree-table-rows table))
           (width (%table-column-count table))
           (column (min column width))
           (aligns (copy-list (or (getf (eikonal.document:node-attributes table)
                                        :aligns)
                                  (make-list width :initial-element :left))))
           (new-rows
             (loop for row in rows
                   for row-index from 0
                   for cells = (tree-row-cells row)
                   collect (%rebuild-table-row
                            row
                            (append (subseq cells 0 column)
                                    (list (%empty-table-cell
                                           (nth row-index texts)))
                                    (subseq cells column))))))
      (%table-replace-block document table-index table new-rows
                            :aligns (append (subseq aligns 0 column)
                                            (list :left)
                                            (subseq aligns column))
                            :aligns-edited t))))

(defun markdown-tree-delete-table-column (document table-index column)
  "删掉第 COLUMN 列（至少留一列）。"
  (let* ((table (%table-block-at document table-index)))
    (unless table (error "~s 不是表格块。" table-index))
    (let* ((rows (tree-table-rows table))
           (width (%table-column-count table))
           (aligns (copy-list (or (getf (eikonal.document:node-attributes table)
                                        :aligns)
                                  (make-list width :initial-element :left)))))
      (unless (and (< column width) (> width 1))
        (error "列 ~s 越界或只剩一列。" column))
      (%table-replace-block
       document table-index table
       (loop for row in rows
             for cells = (tree-row-cells row)
             collect (%rebuild-table-row
                      row (append (subseq cells 0 column)
                                  (subseq cells (1+ column)))))
       :aligns (append (subseq aligns 0 column)
                       (subseq aligns (1+ column)))
       :aligns-edited t))))

(defun markdown-tree-set-table-align (document table-index column align)
  "把第 COLUMN 列设成 ALIGN（:left / :center / :right），重写分隔行。"
  (let* ((table (%table-block-at document table-index)))
    (unless table (error "~s 不是表格块。" table-index))
    (let* ((rows (tree-table-rows table))
           (width (%table-column-count table))
           (aligns (copy-list (or (getf (eikonal.document:node-attributes table)
                                        :aligns)
                                  (make-list width :initial-element :left)))))
      (unless (< column width)
        (error "列 ~s 越界。" column))
      (setf (nth column aligns) align)
      (%table-replace-block document table-index table rows
                            :aligns aligns :aligns-edited t))))

(defun markdown-tree-set-table-cell (document table-index row-index column text)
  "把第 TABLE-INDEX 个表格块的 (ROW, COLUMN) 单元格文本换成 TEXT。

只改节点、标 `:EDITED`；序列化时只重写这个表格块的 span（Stage 4.3 数据层）。
"
  (let* ((table (%table-block-at document table-index)))
    (unless table
      (error "~s 不是表格块。" table-index))
    (let* ((rows (tree-table-rows table))
           (row (nth row-index rows))
           (cells (and row (tree-row-cells row))))
      (unless (and row (< column (length cells)))
        (error "表格没有 (~s, ~s) 这个单元格。" row-index column))
      (let* ((cell (nth column cells))
             (first-text (find-if (lambda (child)
                                    (eq (eikonal.document:node-kind child) :text))
                                  (eikonal.document:node-children cell)))
             (new-cell (eikonal.document:make-block
                        :table-cell
                        (list (eikonal.document:make-text-run
                               text
                               :attributes (and first-text
                                                (eikonal.document:node-attributes
                                                 first-text))))
                        :attributes (eikonal.document:node-attributes cell)))
             (new-cells (copy-list cells)))
        (setf (nth column new-cells) new-cell)
        (let ((new-rows (copy-list rows)))
          (setf (nth row-index new-rows) (%rebuild-table-row row new-cells))
          (%replace-top-level-block document table-index
                                    (%rebuild-table-block table new-rows)))))))

(defun markdown-tree-insert-table-row (document table-index row-index &optional texts)
  "在第 ROW-INDEX 行前插一行（TEXTS 是各列文本，缺省空串）。"
  (let* ((table (%table-block-at document table-index)))
    (unless table (error "~s 不是表格块。" table-index))
    (let* ((rows (tree-table-rows table))
           (width (length (tree-row-cells (or (first rows) rows))))
           (cells (loop for column below width
                        collect (%empty-table-cell (nth column texts))))
           (new-rows (append (subseq rows 0 (min row-index (length rows)))
                             (list (eikonal.document:make-block :table-row cells))
                             (subseq rows (min row-index (length rows))))))
      (%replace-top-level-block document table-index
                                (%rebuild-table-block table new-rows)))))

(defun markdown-tree-delete-table-row (document table-index row-index)
  "删掉第 ROW-INDEX 行（数据行；表头行删了表格就没了，拒绝）。"
  (let* ((table (%table-block-at document table-index)))
    (unless table (error "~s 不是表格块。" table-index))
    (let* ((rows (tree-table-rows table)))
      (unless (and (< row-index (length rows)) (plusp row-index))
        (error "不能删表头行或越界的行：~s。" row-index))
      (%replace-top-level-block document table-index
                                (%rebuild-table-block
                                 table (append (subseq rows 0 row-index)
                                               (subseq rows (1+ row-index))))))))

(defun %node-source-span (node)
  (let ((attributes (and node (eikonal.document:node-attributes node))))
    (let ((start (getf attributes :source-start))
          (end (getf attributes :source-end)))
      (and start end (list start end)))))

(defun markdown-tree-record-deleted-range (document start end)
  "记录「多行/多块被删掉」的源码区间；撤销恢复节点后由有效性检查自动失效。

只处理扁平 range（块内编辑由块重写覆盖）。区间末端取**后一个带源码区间的节点**的
起点：这样连它前面的换行符一起删掉，保存时两行真正并起来。
"
  (when (and (= 1 (length (eikonal.document:document-position-path start)))
             (= 1 (length (eikonal.document:document-position-path end))))
    (let* ((nodes (eikonal.document:document-nodes document))
           (from (eikonal.document:document-position-index start))
           (end-index (eikonal.document:document-position-index end))
           (end-offset (eikonal.document:document-position-offset end))
           (last-included (if (plusp end-offset) end-index (1- end-index)))
           (spans (loop for index from from to last-included
                        for node = (nth index nodes)
                        for span = (%node-source-span node)
                        when span collect span)))
      (when spans
        (let ((first-start (reduce #'min spans :key #'car))
              (after-start nil)
              (count (length nodes)))
          (loop for index from (1+ last-included) below count
                when (and (null after-start) (%node-source-span (nth index nodes)))
                  do (setf after-start (car (%node-source-span (nth index nodes)))))
          (let ((end-limit (or after-start
                               (length (markdown-tree-document-source document)))))
            (when (> end-limit first-start)
              (push (list first-start end-limit)
                    (markdown-tree-document-deleted-spans document)))))))))

(defmethod eikonal.document:document-delete :around
    ((document markdown-tree-document) range)
  (markdown-tree-record-deleted-range
   document
   (eikonal.document:document-range-start range)
   (eikonal.document:document-range-end range))
  (call-next-method))

(defmethod eikonal.document:document-replace :around
    ((document markdown-tree-document) range nodes)
  (declare (ignore nodes))
  (markdown-tree-record-deleted-range
   document
   (eikonal.document:document-range-start range)
   (eikonal.document:document-range-end range))
  (call-next-method))

(defun markdown-tree-live-deleted-spans (document)
  "仍然有效的删除区间：被当前节点区间覆盖的说明撤销把内容恢复回来了，丢掉。"
  (let ((spans (markdown-tree-document-deleted-spans document))
        (nodes (eikonal.document:document-nodes document)))
    (remove-if
     (lambda (span)
       (some (lambda (node)
               (let ((node-span (%node-source-span node)))
                 (and node-span
                      (< (first node-span) (second span))
                      (> (second node-span) (first span)))))
             nodes))
     spans)))

(defun markdown-coalesce-edits (edits)
  "把相接/重叠的区间并成一条：前一条的 raw 接后一条的 raw，端点取最大。"
  (let ((sorted (sort (copy-list edits) #'< :key #'first))
        (result '()))
    (dolist (edit sorted)
      (let ((last (first result)))
        (if (and last (<= (first edit) (second last)))
            (setf (second last) (max (second last) (second edit))
                  (third last) (concatenate 'string (third last) (third edit)))
            (push (list (first edit) (second edit) (third edit)) result))))
    (nreverse result)))

;;; --- 行结构转换（Stage 4.4 结构命令的数据层） ------------------------------
;;;
;;; 只换节点、保留原源码区间：序列化按新 kind 重建这一行（加/去标题、引用、列表
;;; 标记）；原文其他字节不动。

(defun %line-run-start (nodes index)
  "从 INDEX-1 往前找这一行的第一个行内节点（遇到换行/块就停）。"
  (let ((first index))
    (loop for i from (1- index) downto 0
          for node = (nth i nodes)
          when (eq (eikonal.document:node-kind node) :text)
            do (setf first i)
          else return nil)
    first))

(defun markdown-tree-toggle-task (document index)
  "切换第 INDEX 个任务列表项的复选框；不是任务项就报错。"
  (let* ((node (nth index (eikonal.document:document-nodes document)))
         (attributes (and node (eikonal.document:node-attributes node))))
    (unless (and node (eq (eikonal.document:node-kind node) :block)
                 (eq (eikonal.document:node-block-kind node) :list-item)
                 (member :checked attributes))
      (error "第 ~s 个节点不是任务列表项。" index))
    (let* ((checked (not (getf attributes :checked)))
           (new-attributes (list* :checked checked
                                  (list* :plain ""
                                         (%without-plist-key
                                          (%without-plist-key attributes :checked)
                                          :plain))))
           (new-block (eikonal.document:make-block
                       :list-item
                       (eikonal.document:node-children node)
                       :attributes new-attributes)))
      (eikonal.document:document-replace
       document
       (eikonal.document:make-document-range
        (eikonal.document:make-document-position index 0)
        (eikonal.document:make-document-position (1+ index) 0))
       (list new-block))
      document)))

(defun markdown-tree-convert-line-to-block (document index kind
                                            &key (level 1) (marker "- ")
                                                 indent checked)
  "把 INDEX 处的段落行（行尾断点）或块换成 KIND 的结构块。

只重建这一行/块的源码区间；其他行不动。
"
  (let* ((nodes (eikonal.document:document-nodes document))
         (node (nth index nodes))
         (attributes (eikonal.document:node-attributes node))
         (start (getf attributes :source-start))
         (end (getf attributes :source-end))
         (block-p (eq (eikonal.document:node-kind node) :block)))
    (unless (and start end)
      (error "第 ~s 个节点没有源码区间，不能转结构。" index))
    (let* ((first (if block-p index (%line-run-start nodes index)))
           (runs (if block-p
                     (eikonal.document:node-children node)
                     (subseq nodes first index)))
           (new-attributes
             (append (list :raw "" :source-start start :source-end end
                           :plain "")
                     (case kind
                       (:heading (list :level level))
                       (:list-item (list :marker marker :indent (or indent 0)
                                         :ordered nil :checked checked))
                       (t nil))))
           (block (make-tree-block kind (copy-list runs) new-attributes)))
      (eikonal.document:document-replace
       document
       (eikonal.document:make-document-range
        (eikonal.document:make-document-position first 0)
        (eikonal.document:make-document-position (1+ index) 0))
       (list block))
      document)))

(defun markdown-tree-convert-block-to-paragraph (document index)
  "把 INDEX 处的结构块换成普通段落行（去掉标题/引用/列表标记）。"
  (let* ((nodes (eikonal.document:document-nodes document))
         (node (nth index nodes))
         (attributes (eikonal.document:node-attributes node))
         (start (getf attributes :source-start))
         (end (getf attributes :source-end)))
    (unless (and start end (eq (eikonal.document:node-kind node) :block))
      (error "第 ~s 个节点不是带源码区间的块。" index))
    (let* ((runs (loop for child in (eikonal.document:node-children node)
                       when (eq (eikonal.document:node-kind child) :text)
                         collect (eikonal.document:make-text-run
                                  (eikonal.document:node-text child)
                                  :attributes
                                  (%without-plist-key
                                   (%without-plist-key
                                    (eikonal.document:node-attributes child)
                                    :bold)
                                   :heading-level))))
           (break (eikonal.document:make-line-break
                   :attributes (list :raw "" :source-start start
                                     :source-end end :plain ""))))
      (eikonal.document:document-replace
       document
       (eikonal.document:make-document-range
        (eikonal.document:make-document-position index 0)
        (eikonal.document:make-document-position (1+ index) 0))
       (append runs (list break)))
      document)))

(defun %strip-source-attributes (node)
  "去掉插入节点的源码区间/指纹（它们不对应原文里的任何 span）。"
  (let ((attributes (eikonal.document:node-attributes node)))
    (dolist (key '(:source-start :source-end :raw :edited :aligns-edited))
      (setf attributes (%without-plist-key attributes key)))
    (if (eq (eikonal.document:node-kind node) :block)
        (eikonal.document:make-block
         (eikonal.document:node-block-kind node)
         (mapcar #'%strip-source-attributes
                 (eikonal.document:node-children node))
         :attributes attributes)
        (eikonal.document:node-with-attributes node attributes))))

(defun markdown-tree-insert-block (document index kind &key (level 1)
                                                       (language nil) after)
  "在第 INDEX 个顶层节点前插入一个 KIND 的新块（INDEX = 节点数时追加到末尾）。

新块的源码文本记在 `INSERTIONS` 里（序列化时插进原文）；节点本身没有源码区间，
所以**在新块里继续编辑不会自动写回** —— 先只支持插块本身（结构命令第一步）。
回答第一个新节点的下标。
"
  (unless (markdown-block-editable-p
           (case kind
             (:heading :heading)
             (:code :code)
             (:quote :quote)
             (:list-item :bullet)
             (:table :table)
             (t :text)))
    (error "Markdown profile 不允许在 document 模式新建 ~s 块。" kind))
  (let* ((nodes (eikonal.document:document-nodes document))
         (count (length nodes))
         (index (min (max index 0) count))
         (source (markdown-tree-document-source document))
         (terminator (markdown-source-line-terminator source))
         (text (case kind
                 (:heading (format nil "~a ~a"
                                   (make-string (or level 1) :initial-element #\#)
                                   "标题"))
                 (:code (format nil "```~@[~a~]~%~%```"
                                (string-downcase (or language ""))))
                 (:quote "> 引用")
                 (:list-item "- 列表项")
                 (:table (format nil "| a | b |~%| --- | --- |~%|  |  |"))
                 (t "新段落")))
         (position
           (cond
             ;; 在 INDEX 节点这一行**之后**插：源码位置 = 该节点的区间末尾 + 换行符。
             (after
              (let* ((anchor (nth index nodes))
                     (end (and anchor
                               (getf (eikonal.document:node-attributes anchor)
                                     :source-end))))
                (if end
                    (min (length source) (+ end (length terminator)))
                    (length source))))
             ((< index count)
              (or (loop for i from index below count
                        for start = (getf (eikonal.document:node-attributes
                                           (nth i nodes))
                                          :source-start)
                        when start return start)
                  (length source)))
             (t (length source))))
         (at-end (and (= index count)
                      (plusp (length source))
                      (char/= (char source (1- (length source)))
                              (char terminator 0))))
         (insert-index (if after (1+ index) index))
         (inserted-text (concatenate 'string
                                     (if at-end (string (char terminator 0)) "")
                                     text (string (char terminator 0))))
         (new-nodes (mapcar (lambda (node)
                              (%strip-source-attributes
                               (eikonal.document:node-with-attributes
                                node
                                (append (list :inserted-at position)
                                        (eikonal.document:node-attributes node)))))
                            (eikonal.document:document-nodes
                             (eikonal.document:document-parse text :markdown)))))
    (push (cons position inserted-text)
          (markdown-tree-document-insertions document))
    (eikonal.document:document-insert
     document (eikonal.document:make-document-position insert-index 0) new-nodes)
    insert-index))

(defun tree-block-standalone-markdown (block &key canonical)
  "块作为**独立 Markdown 源码**的写法（插入新块时用）：代码块带围栏，其余见
`TREE-BLOCK-REBUILT-RAW`。

围栏块已经由 `TREE-CODE-REBUILT-RAW` 带围栏（并按内容加长），不要再包一层；
缩进代码块没有围栏，独立插入时补一对。"
  (if (eq (eikonal.document:node-block-kind block) :code)
      (let ((attributes (eikonal.document:node-attributes block))
            (language (getf (eikonal.document:node-attributes block) :language)))
        (if (or (getf attributes :fence-character)
                (and canonical (getf attributes :indented)))
            (tree-code-rebuilt-raw block)
            (format nil "```~@[~a~]~%~a~%```"
                    (string-downcase (or language ""))
                    (tree-code-rebuilt-raw block))))
      (tree-block-rebuilt-raw block :canonical canonical)))

(defun markdown-tree-live-insertions (document)
  "仍有效的插入：只有还带着 `:INSERTED-AT` 标记的节点才保留记录（撤销会删节点）。"
  (let ((markers '()))
    (dolist (node (eikonal.document:document-nodes document))
      (let ((marker (getf (eikonal.document:node-attributes node)
                          :inserted-at)))
        (when marker (push marker markers))))
    (remove-if-not (lambda (insertion)
                     (member (car insertion) markers :test #'eql))
                   (markdown-tree-document-insertions document))))

(defun markdown-tree-serialize (document)
  "没有块级改动时逐字节回原文；有改动时只替换那些块的区间（最小重写）。

序列化前先把「节点被改过的代码块」同步成重写（`MARKDOWN-TREE-SYNC-EDITED-BLOCKS`）：
树是内容真相，`SOURCE` 只用来保持未编辑部分的字节。
"
  (markdown-tree-sync-edited-blocks document)
  (let* ((source (markdown-tree-document-source document))
         (explicit (markdown-tree-document-rewrites document))
         (derived (markdown-tree-document-node-rewrites document))
         (rewrites (make-hash-table :test #'equal)))
    (maphash (lambda (path raw) (setf (gethash path rewrites) raw)) explicit)
    ;; 节点派生的重写优先：它反映当前节点内容（撤销后这里为空/回原样）。
    (maphash (lambda (path raw) (setf (gethash path rewrites) raw)) derived)
    (if (and (zerop (hash-table-count rewrites))
             (null (markdown-tree-document-insertions document))
             (null (markdown-tree-live-deleted-spans document)))
        source
        (let ((terminator (markdown-source-line-terminator source))
              (edits '())
              (append-text nil))
          (maphash
           (lambda (path raw)
             (if (eq path :append)
                 (setf append-text raw)
                 (let* ((node (eikonal.document:document-node-at-path
                               document (coerce path 'simple-vector)))
                        (attributes (and node (eikonal.document:node-attributes node)))
                        (fenced-code-p
                          (and node
                               (eq (eikonal.document:node-block-kind node) :code)
                               (getf attributes :fenced)))
                        (start (if fenced-code-p
                                   (or (getf attributes :fence-source-start)
                                       (getf attributes :source-start))
                                   (getf attributes :source-start)))
                        (end (if fenced-code-p
                                 (or (getf attributes :fence-source-end)
                                     (getf attributes :source-end))
                                 (getf attributes :source-end))))
                   (unless (and node start end)
                     (error "重写路径 ~s 已经不在文档里。" path))
                   (push (list start end
                               (markdown-convert-line-terminators raw terminator))
                         edits))))
           rewrites)
          ;; 新插入块的源码（零宽区间）也变成编辑。
          (dolist (insertion (reverse (markdown-tree-live-insertions document)))
            (let* ((position (car insertion))
                   (text (cdr insertion))
                   (node (find-if
                          (lambda (candidate)
                            (eql (getf (eikonal.document:node-attributes candidate)
                                       :inserted-at)
                                 position))
                          (eikonal.document:document-nodes document))))
              ;; 新块被编辑过：用块当前内容重生成插入文本（含围栏等独立写法）。
              (when node
                (let* ((attributes (eikonal.document:node-attributes node))
                       (plain (getf attributes :plain))
                       (current (tree-nodes-plain
                                 (eikonal.document:node-children node))))
                  (unless (and plain (string= plain current))
                    (let ((rebuilt (tree-block-standalone-markdown node)))
                      (when rebuilt
                        (setf text (concatenate
                                    'string rebuilt
                                    (string (char terminator 0)))))))))
              (push (list position position
                          (markdown-convert-line-terminators text terminator))
                    edits)))
          ;; 跨行/跨块删除的区间也变成编辑（raw 为空），和重写区间合并成一次替换。
          (dolist (span (markdown-tree-live-deleted-spans document))
            (push (list (first span) (second span) "") edits))
          (setf edits (markdown-coalesce-edits edits))
          (let ((result (markdown-rewrite-source source edits)))
            (if (null append-text)
                result
                (let* ((text (markdown-convert-line-terminators append-text terminator))
                       (terminator-char (char terminator 0))
                       (separator (if (or (zerop (length result))
                                          (char= (char result (1- (length result)))
                                                 terminator-char))
                                      ""
                                      (string terminator-char)))
                       (body (concatenate 'string result separator text)))
                  (if (and (plusp (length body))
                           (char= (char body (1- (length body))) terminator-char))
                      body
                      (concatenate 'string body (string terminator-char))))))))))

(defmethod eikonal.document:document-serialize ((document markdown-tree-document)
                                                (mode (eql :markdown-tree)))
  "源保真 codec；canonical 只走文件写路径 MARKDOWN-TREE-WRITE。"
  (markdown-tree-serialize document))

(defmethod eikonal.document:document-serialize ((document markdown-tree-document)
                                                (mode (eql :markdown)))
  "默认 Markdown codec：源保真；canonical 只走文件写路径。"
  (markdown-tree-serialize document))

(defmethod eikonal.document:document-serialize ((document markdown-tree-document)
                                                (mode (eql :markdown-canonical)))
  "规范化标记：先按当前（含最小重写）源码，再让块序列化重写标记。"
  (markdown-serialize-blocks (markdown-blocks (markdown-tree-serialize document))
                             :prefer-source nil))

;;; ---------------------------------------------------------------------------
;;; 影子规范 writer（G6a）
;;; ---------------------------------------------------------------------------

(define-condition markdown-canonical-unsupported (error)
  ((nodes :initarg :nodes :reader markdown-canonical-unsupported-nodes))
  (:documentation
   "The canonical writer met a construct it cannot write from nodes alone.
Signalled instead of silently dropping the construct (G6 contract 3).")
  (:report
   (lambda (condition stream)
     (format stream "canonical Markdown writer does not support ~s"
             (mapcar #'eikonal.document:node-kind
                     (markdown-canonical-unsupported-nodes condition))))))

(defun markdown-tree-serialize-canonical (document)
  "Serialize DOCUMENT from its nodes only; SOURCE and rewrite tables are ignored.

This is the shadow writer for G6a (`document` as truth): every block/line is
rebuilt from nodes with canonical markers.  It signals
MARKDOWN-CANONICAL-UNSUPPORTED instead of dropping a construct; the corpus diff
uses that to tell writer bugs from expected normalization.

Output ends with exactly one newline (empty document: empty string)."
  (let ((out (make-string-output-stream))
        (line '()))
    (labels ((flush-line ()
               (when line
                 (let ((markdown (tree-inline-markdown (nreverse line)
                                                       :canonical t)))
                   (unless markdown
                     (error 'markdown-canonical-unsupported
                            :nodes (reverse line)))
                   (write-string markdown out)
                   (setf line nil))))
             (newline ()
               (write-char #\Newline out)))
      (dolist (node (eikonal.document:document-nodes document))
        (case (eikonal.document:node-kind node)
          (:block
           (flush-line)
           (let ((markdown (or (tree-block-standalone-markdown node :canonical t)
                               ;; 不能从节点重建时保留当前块源码，绝不静默丢。
                               (getf (eikonal.document:node-attributes node) :raw))))
             (unless markdown
               (error 'markdown-canonical-unsupported :nodes (list node)))
             (write-string markdown out)
             (newline)))
          (:line-break
           (flush-line)
           (newline))
          (t
           (push node line))))
      (flush-line))
    (let ((text (get-output-stream-string out)))
      (if (zerop (length text))
          ""
          (concatenate 'string
                       (string-right-trim '(#\Newline) text)
                       (string #\Newline))))))
