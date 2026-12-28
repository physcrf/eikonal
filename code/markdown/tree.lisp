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
(declaim (ftype (function (t &key (:heading t) (:canonical t)) (or null string))
                tree-inline-markdown))

(defstruct (markdown-document-state
             (:constructor make-markdown-document-state))
  "Markdown codec 挂在一份 eikonal-document 上的私有状态。

SOURCE 是源文本（source 模式/回退块用）；SOURCE-MODE-P 是当前打开模式。
节点/事务/序列化语义都在 eikonal-document 上，这里不复制树内容。"
  (source "" :type string)
  (source-mode-p nil))

(defvar *markdown-document-states*
  (make-hash-table :test #'eq :weakness :key)
  "eikonal-document -> MARKDOWN-DOCUMENT-STATE（弱键，文档死了状态跟着消失）。")

(defun markdown-document-state (document)
  (or (gethash document *markdown-document-states*)
      (setf (gethash document *markdown-document-states*)
            (make-markdown-document-state))))

(defun markdown-document-p (document)
  "DOCUMENT 是不是一份 Markdown 文档（唯一类 eikonal-document + markdown 状态）。"
  (and (typep document 'eikonal.eikon:eikon-document)
       (not (null (gethash document *markdown-document-states*)))))

(defun markdown-document-source (document)
  "Markdown 源文本；没有状态给 NIL。"
  (let ((state (gethash document *markdown-document-states*)))
    (and state (markdown-document-state-source state))))

(defun (setf markdown-document-source) (source document)
  (setf (markdown-document-state-source (markdown-document-state document))
        (or source ""))
  source)

(defun markdown-document-source-mode-p (document)
  (let ((state (gethash document *markdown-document-states*)))
    (and state (markdown-document-state-source-mode-p state))))

(defun (setf markdown-document-source-mode-p) (value document)
  (setf (markdown-document-state-source-mode-p
         (markdown-document-state document))
        (and value t))
  value)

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
        (t (let ((plain ; swallow-ok: plain-text projection fallback is display-only; a missing derived text contributes nothing
                              (ignore-errors (eikonal.document:node-rendered-text node))))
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

AT1.5：单元格不再重复写 `:align`——表格块的 `:aligns` 是唯一真源（旧的
每格 `:align` 仍由排版层当显式覆盖读取，但不在这里生成第二份）。

RUN-ATTRIBUTES 追加到每个行内节点上：聊天层靠行属性里的 `:BLOCK-KIND` /
`:BLOCK-ID` / `:TABLE-HEADER` 找表格分组与表头（和摊平投影时代一致）。
"
  (declare (ignore aligns index))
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
     nil)))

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

(defun markdown-block-document-nodes (block &key compact)
  "一个解析块 → document 节点：code/table 给块节点，其余按普通行内节点。

标准块的选择（哪些升级成 :BLOCK、:compact 标记）归 markdown 文档模型；
聊天/预览只消费结果。"
  (flet ((add-compact (nodes)
           (if compact
               (mapcar (lambda (node)
                         (eikonal.document:node-with-attributes
                          node (append '(:compact t)
                                       (eikonal.document:node-attributes node))))
                       nodes)
               nodes)))
    (if (member (getf block :kind) '(:code :indented-code :table))
        (add-compact (markdown-block-tree-nodes block))
        (markdown-block-nodes block))))

(defun markdown-blocks-document-nodes (blocks &key (compact t))
  "一串解析块 → document 节点。

连续的 `:CODE` 行（同一围栏，:BLOCK-START 相同）合成一个代码块节点；
其余块交给 MARKDOWN-BLOCK-DOCUMENT-NODES。"
  (let ((result '()))
    (loop while blocks
          for block = (pop blocks)
          do (if (eq (getf block :kind) :code)
                 (let ((run (list block))
                       (block-start (getf block :block-start)))
                   (loop while (and blocks
                                    (eq (getf (first blocks) :kind) :code)
                                    (eql (getf (first blocks) :block-start)
                                         block-start))
                         do (push (pop blocks) run))
                   (let ((nodes (markdown-code-tree-nodes (nreverse run))))
                     (setf result
                           (nconc result
                                  (if compact
                                      (mapcar (lambda (node)
                                                (eikonal.document:node-with-attributes
                                                 node
                                                 (append '(:compact t)
                                                         (eikonal.document:node-attributes
                                                          node))))
                                              nodes)
                                      nodes)))))
                 (setf result
                       (nconc result
                              (markdown-block-document-nodes block
                                                             :compact compact)))))
    result))

;;; ---------------------------------------------------------------------------
;;; Codec
;;; ---------------------------------------------------------------------------

(defun make-markdown-tree-document (text)
  (let ((document (make-instance 'eikonal.eikon:eikon-document
                                 :nodes (coerce (markdown-tree-nodes text)
                                                'vector))))
    (setf (markdown-document-source document) text)
    document))

(defmethod eikonal.document:document-parse ((source string)
                                            (mode (eql :markdown-tree)))
  (make-markdown-tree-document source))

(defmethod eikonal.document:document-parse ((source string)
                                            (mode (eql :markdown)))
  "UD1 Stage 2.4：`:MARKDOWN` 的解析结果就是树（渲染投影由调用方另外要）。"
  (make-markdown-tree-document source))

;;; ---------------------------------------------------------------------------
;;; 顶层插入（G6d 后只改节点；没有 INSERTIONS/源码偏移）
;;; ---------------------------------------------------------------------------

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

(defmethod eikonal.document:tree-document-insert-text
    ((document eikonal.eikon:eikon-document) position text)
  "Insert literal TEXT at the top-level block boundary; nodes are the only truth.

G6d removed the source/insertion tables: the canonical writer emits the inserted
nodes, so no source-offset bookkeeping is needed."
  (if (markdown-document-p document)
      (let* ((index (eikonal.document:document-position-index position))
             (nodes (%markdown-text-nodes text)))
        (when nodes
          (eikonal.document:document-insert
           document (eikonal.document:make-document-position index 0) nodes)
          (eikonal.document:make-document-position (+ index (length nodes)) 0)))
      (call-next-method)))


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
                   (eikonal.document:node-rendered-text cell))))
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
                do (format out "| ~{~a~^ | ~} |"
                           (mapcar (lambda (cell)
                                     (tree-table-cell-source cell :canonical canonical))
                                   cells))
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
                       :math (getf attributes :math)
                       :script (getf attributes :script))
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
                      (strike (getf attributes :strikethrough))
                      (script (getf attributes :script))
                      (body
                        (cond
                          (code (format nil "`~a`" text))
                          (link (format nil "[~a](~a)" text link))
                          (t (let ((body (markdown-md-escape-text text)))
                               (when strike
                                 (setf body (format nil "~~*~a*~~" body)))
                               (when italic
                                 (setf body (format nil "*~a*" body)))
                               (when bold
                                 (setf body (format nil "**~a**" body)))
                               body)))))
                 (when script
                   (let ((tag (if (eq script :sub) "sub" "sup")))
                     (setf body (format nil "<~a>~a</~a>" tag body tag))))
                 (write-string body out)))))))))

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

(defun tree-block-rebuilt-raw (block &key canonical)
  "块当前子节点 → Markdown 源码；暂不支持重建的块给 NIL。

只对**被编辑过**的块调用（调用方先比 `:PLAIN` 指纹）。
"
  (let* ((kind (eikonal.document:node-block-kind block))
         (attributes (eikonal.document:node-attributes block))
         (raw (getf attributes :raw))
         (children (eikonal.document:node-children block))
         (inline (tree-inline-markdown children :canonical canonical)))
    (when (member kind '(:code-cell :code-output) :test #'eq)
      (error 'markdown-canonical-unsupported :nodes (list block)))
    ;; 跨行 strong 在块内也是字面 **；保留块源码，避免 canonical 把它转义。
    (when (and raw
               (not (member kind '(:code :table) :test #'eq))
               (%unbalanced-strong-marker-p raw))
      (return-from tree-block-rebuilt-raw raw))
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

(defun %without-plist-key (plist key)
  "去掉 PLIST 里的 KEY 和它的值（`remove` 只删键会留下值，拼出畸形 plist）。"
  (loop for (name value) on plist by #'cddr
        unless (eq name key)
          append (list name value)))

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

(defun tree-block-standalone-markdown (block &key canonical)
  "块作为**独立 Markdown 源码**的写法（插入新块时用）：代码块带围栏，其余见
`TREE-BLOCK-REBUILT-RAW`。

围栏块已经由 `TREE-CODE-REBUILT-RAW` 带围栏（并按内容加长），不要再包一层；
    缩进代码块没有围栏，独立插入时补一对。"
  (when (member (eikonal.document:node-block-kind block)
                '(:code-cell :code-output) :test #'eq)
    (error 'markdown-canonical-unsupported :nodes (list block)))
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

(defun markdown-tree-serialize (document)
  "树文档统一返回 canonical Markdown；source 模式不经过这里（文本即真相）。"
  (markdown-tree-serialize-canonical document))

(defmethod eikonal.document:document-serialize ((document eikonal.eikon:eikon-document)
                                                (mode (eql :markdown-tree)))
  "树文档写回 canonical Markdown（G6d）。"
  (unless (markdown-document-p document)
    (error "这不是 Markdown 文档：~s" document))
  (markdown-tree-serialize document))

(defmethod eikonal.document:document-serialize ((document eikonal.eikon:eikon-document)
                                                (mode (eql :markdown)))
  "默认 Markdown codec：canonical 写回（G6d）。"
  (unless (markdown-document-p document)
    (error "这不是 Markdown 文档：~s" document))
  (markdown-tree-serialize document))

(defmethod eikonal.document:document-serialize ((document eikonal.eikon:eikon-document)
                                                (mode (eql :markdown-canonical)))
  "规范化标记：树文档已经是 canonical，直接返回。"
  (unless (markdown-document-p document)
    (error "这不是 Markdown 文档：~s" document))
  (markdown-tree-serialize document))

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

(defun %line-preserve-raw-p (raw)
  "T when RAW has unbalanced strong markers (a strong span crossing a line).

Rebuilding would escape the marker and change rendering; keep the source line."
  (%unbalanced-strong-marker-p raw))

(defun markdown-tree-serialize-canonical (document)
  "Serialize DOCUMENT from its nodes only; SOURCE and rewrite tables are ignored.

This is the shadow writer for G6a (`document` as truth): every block/line is
rebuilt from nodes with canonical markers.  It signals
MARKDOWN-CANONICAL-UNSUPPORTED instead of dropping a construct; the corpus diff
uses that to tell writer bugs from expected normalization.

Output ends with exactly one newline (empty document: empty string)."
  (let ((out (make-string-output-stream))
        (line '()))
    (labels ((flush-line (raw)
               (when line
                 (let* ((nodes (nreverse line))
                        (markdown (if (%line-preserve-raw-p raw)
                                      raw
                                      (tree-inline-markdown nodes :canonical t))))
                   (unless markdown
                     (error 'markdown-canonical-unsupported :nodes nodes))
                   (write-string markdown out)
                   (setf line nil))))
             (newline ()
               (write-char #\Newline out)))
      (let ((nodes (coerce (eikonal.document:document-nodes document) 'list)))
        ;; 文件末尾的空块不是内容；canonical 只留一个结尾换行。
        (loop while (and nodes
                         (eq (eikonal.document:node-kind (car (last nodes))) :block)
                         (eq (eikonal.document:node-block-kind (car (last nodes)))
                             :blank))
              do (setf nodes (butlast nodes)))
        (dolist (node nodes)
        (case (eikonal.document:node-kind node)
          (:block
           (flush-line nil)
           (let ((markdown (or (tree-block-standalone-markdown node :canonical t)
                               ;; 不能从节点重建时保留当前块源码，绝不静默丢。
                               (getf (eikonal.document:node-attributes node) :raw))))
             (unless markdown
               (error 'markdown-canonical-unsupported :nodes (list node)))
             (write-string markdown out)
             (newline)))
          (:line-break
           (flush-line (getf (eikonal.document:node-attributes node) :raw))
           (newline))
          (t
           (push node line)))))
      (flush-line nil))
    (let ((text (get-output-stream-string out)))
      (if (zerop (length text))
          ""
          (concatenate 'string
                       (string-right-trim '(#\Newline) text)
                       (string #\Newline))))))
