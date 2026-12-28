;;; tree backend 的写路径：换行拆分、块边界 codec、块内编辑。
;;; run 内位置与注解平移已下沉到 DOCUMENT（SIMPLE-DOCUMENT-EDIT.LISP）；位置规范化见
;;; DOCUMENT-SESSION-POSITIONS.LISP。
(cl:in-package #:eikonal.base)

(declaim (ftype (function (t t) t)
                %tree-document-delete-across-containers)
         (ftype (function (t t t) t)
                %tree-delete-cross-container-in-block)
         (ftype (function (t t t) t)
                %tree-common-container-path))

;;; ---------------------------------------------------------------------------
;;; tree backend：SIMPLE-DOCUMENT 的写路径
;;;
;;; 顶层 run 内的切分与注解重映射由 DOCUMENT-INSERT/-DELETE/-REPLACE 负责；这里只
;;; 补 tree 自己的三件事：把带换行的 TEXT 拆成一行一个节点、块边界的 codec 插入、
;;; 块内（嵌套路径）的重建。命令层因此不用再区分整节点与 run 内两种粒度。
;;; ---------------------------------------------------------------------------

(defun %code-block-node-p (node)
  "NODE is a :CODE block."
  (and node
       (eq (doc:node-kind node) :block)
       (eq (doc:node-block-kind node) :code)))

(defun %code-text-attributes (attributes)
  "ATTRIBUTES with :CODE / :CODE-BLOCK set for a code-block text run."
  (list* :code t :code-block t
         (loop for (key value) on attributes by #'cddr
               unless (member key '(:code :code-block) :test #'eq)
                 append (list key value))))

(defun %text-run-with-attributes (text node &optional code-block-p)
  "造一个 TEXT，属性沿用 NODE —— 拆 run 不该顺手丢掉行内样式。

CODE-BLOCK-P 时确保代码块属性存在；页面读取后的 run 通常已有，这里覆盖插入时
旧节点不带属性的情况。"
  (doc:make-text-run
   text
   :attributes (if code-block-p
                   (%code-text-attributes (doc:node-attributes node))
                   (doc:node-attributes node))))

(defun %position-code-block (document position)
  "The nearest :CODE block containing POSITION, or NIL."
  (let ((path (doc:document-position-path position)))
    (loop for length from (length path) downto 1
          for node = (doc:document-node-at-path document
                                                (subseq path 0 length))
          when (%code-block-node-p node)
            return node)))

(defun %with-code-text-attributes (document position nodes)
  "Give plain text nodes inserted at POSITION code-block attributes when needed.

This is the insertion-side half of the code-cell source invariant: a user typing
into an empty/new code line or pasting across lines must get the same
:CODE / :CODE-BLOCK run attributes as a page-loaded source.  Existing attributes
(for example syntax faces) are preserved; only the two code markers are forced.
"
  (if (or (null nodes) (null (%position-code-block document position)))
      nodes
      (mapcar (lambda (node)
                (if (eq (doc:node-kind node) :text)
                    (doc:make-text-run
                     (doc:node-text node)
                     :attributes (%code-text-attributes
                                  (doc:node-attributes node)))
                    node))
              nodes)))

;;; ---------------------------------------------------------------------------
;;; 块内（嵌套路径）编辑：改 run → 重建块 → 替换顶层节点
;;;
;;; 块节点不可变，改里面的 run 就得克隆整条祖先链。同一 run 内的替换走
;;; %TREE-BLOCK-EDIT-RUN；扁平顶层块（code / quote / heading / list-item）的跨行
;;; 编辑、表格的跨格编辑各有一个专门分支（见下）。嵌套块/单元格仍留给后续的
;;; 跨格选区。
;;; ---------------------------------------------------------------------------

(defun %nested-position-p (position)
  (> (length (doc:document-position-path position)) 1))

(defun %same-container-node-range-p (start end)
  "RANGE 是不是同一个容器里的整节点区间（两端 offset 都为 0）。

CM3 T4 起这类区间直接交给 DOCUMENT 的嵌套 REPLACE；带偏移的（run 内部）仍走
%TREE-BLOCK-EDIT，因为 tree 的块 codec/表格格另有规则。
"
  (let ((start-path (doc:document-position-path start))
        (end-path (doc:document-position-path end)))
    (and (> (length start-path) 1)
         (= (length start-path) (length end-path))
         (equalp (subseq start-path 0 (1- (length start-path)))
                 (subseq end-path 0 (1- (length end-path))))
         (zerop (doc:document-position-offset start))
         (zerop (doc:document-position-offset end)))))

(defun %without-plist-key (plist key)
  "去掉 PLIST 里的 KEY 和它的值（`remove` 只删键会留下值，拼出畸形 plist）。"
  (loop for (name value) on plist by #'cddr
        unless (eq name key)
          append (list name value)))

(defun %replace-descendant (node relative-path new-node)
  "克隆 NODE，把 RELATIVE-PATH 所指的子孙换成 NEW-NODE。"
  (if (zerop (length relative-path))
      new-node
      (let* ((index (aref relative-path 0))
             (children (copy-list (doc:node-children node)))
             (child (nth index children)))
        (unless child
          (error "块里没有第 ~s 个子节点。" index))
        (setf (nth index children)
              (%replace-descendant child (subseq relative-path 1) new-node))
        (doc:make-block (doc:node-block-kind node) children
                        :attributes (doc:node-attributes node)))))

(defun %replace-top-node (document index new-node &key remap-annotations)
  "用 NEW-NODE 替换顶层第 INDEX 个节点；REMAP-ANNOTATIONS 见 DOCUMENT-SWAP-NODE。"
  (doc:document-swap-node document index new-node
                          :remap-annotations remap-annotations))

(defun %nodes-text (nodes)
  "块内**同一个 run** 的编辑只支持文本节点：拼出文本；遇到非 text 报错。"
  (with-output-to-string (out)
    (dolist (node nodes)
      (unless (eq (doc:node-kind node) :text)
        (error "同一个 run 内的编辑只支持文字，收到 ~s 节点。" (doc:node-kind node)))
      (write-string (doc:node-text node) out))))

(defun %clean-block-children (children)
  "丢掉空 text-run（空 run 没有内容，留着会让光标多走一格）；line-break 保留。"
  (remove-if (lambda (node)
               (and (eq (doc:node-kind node) :text)
                    (zerop (length (doc:node-text node)))))
             children))

(defun %replace-descendant-children (node relative-path children)
  "克隆 NODE，把 RELATIVE-PATH 指向的节点换成 CHILDREN（可多个）。

RELATIVE-PATH 的最后一段是目标节点在父 children 里的下标；祖先链逐层克隆，
块属性原样保留。
"
  (let* ((index (aref relative-path 0))
         (old-children (copy-list (doc:node-children node))))
    (if (= 1 (length relative-path))
        (doc:make-block (doc:node-block-kind node)
                        (append (subseq old-children 0 index)
                                children
                                (subseq old-children (1+ index)))
                        :attributes (doc:node-attributes node))
        (let ((child (nth index old-children)))
          (unless child
            (error "块里没有第 ~s 个子节点。" index))
          (setf (nth index old-children)
                (%replace-descendant-children
                 child (subseq relative-path 1) children))
          (doc:make-block (doc:node-block-kind node)
                          old-children
                          :attributes (doc:node-attributes node))))))

(defun %tree-block-edit-run (document block start end nodes)
  "同一个 run 内替换：prefix + NODES + suffix，重建祖先链。

插入的节点保留自己的属性（粗体/斜体 text-run、行内对象）；纯删除仍合成一个 run，
不在块里留下零碎 run。"
  (let* ((path (doc:document-position-path start))
         (old-node (doc:document-node-at-path document path))
         (text (doc:node-text old-node))
         (prefix (subseq text 0 (doc:document-position-offset start)))
         (suffix (subseq text (doc:document-position-offset end)))
         (block-index (aref path 0))
         (parent (doc:document-node-at-path
                  document (subseq path 0 (1- (length path)))))
         (code-block-p (%code-block-node-p parent))
         ;; 插入的节点带属性/是行内对象时才值得拆 run；普通纯文字仍合成一个 run，
         ;; 保持代码块逐行编辑的原有路径/光标语义（check-tree-editing）。
         (splice-p (some (lambda (node)
                           (or (not (eq (doc:node-kind node) :text))
                               (doc:node-attributes node)))
                         nodes)))
    (if (not splice-p)
        ;; 纯删除或纯文字插入：原有行为（prefix+inserted+suffix 合成一个 run）。
        (let* ((new-text (concatenate 'string prefix (%nodes-text nodes) suffix))
               (new-block (if (and (zerop (length new-text))
                                   (eq (doc:node-block-kind parent) :table-cell))
                              ;; 清空表格单元格：去掉 run，不留零长度节点。
                              (%replace-descendant-children
                               block (subseq path 1) '())
                              (let ((new-run (%text-run-with-attributes
                                              new-text old-node code-block-p)))
                                (%replace-descendant
                                 block (subseq path 1) new-run))))
               (run-index (aref path (1- (length path))))
               (remap (unless (zerop (length new-text))
                        (doc:make-block-edit-annotation-mapper
                         path (doc:document-position-offset start)
                         (doc:document-position-offset end)
                         (length text)
                         (list (cons run-index (length new-text))))))
               (new-block (if (eq (doc:node-block-kind new-block) :table)
                              (doc:make-block
                               :table (doc:node-children new-block)
                               :attributes (list* :edited t
                                                  (%without-plist-key
                                                   (doc:node-attributes new-block)
                                                   :edited)))
                              new-block)))
          (%replace-top-node document block-index new-block
                             :remap-annotations remap)
          (doc:make-document-position-path
           path (+ (doc:document-position-offset start) (length (%nodes-text nodes)))))
        ;; 插入/替换：prefix run + 插入节点 + suffix run，保留插入节点的 attrs/对象。
        (let* ((prefix-node (when (plusp (length prefix))
                              (%text-run-with-attributes
                               prefix old-node code-block-p)))
               (suffix-node (when (plusp (length suffix))
                              (%text-run-with-attributes
                               suffix old-node code-block-p)))
               (clean-nodes (%clean-block-children
                             (remove-if (lambda (node)
                                          (and (eq (doc:node-kind node) :text)
                                               (zerop (length (doc:node-text node)))))
                                        nodes)))
               (new-children (append (when prefix-node (list prefix-node))
                                     clean-nodes
                                     (when suffix-node (list suffix-node))))
               (new-block (%replace-descendant-children
                           block (subseq path 1) new-children))
               (new-block (if (eq (doc:node-block-kind new-block) :table)
                              (doc:make-block
                               :table (doc:node-children new-block)
                               :attributes (list* :edited t
                                                  (%without-plist-key
                                                   (doc:node-attributes new-block)
                                                   :edited)))
                              new-block))
               (run-index (aref path (1- (length path))))
               (first-insert (if prefix-node (1+ run-index) run-index))
               (last-insert (car (last clean-nodes)))
               (caret-index (if (null clean-nodes)
                                (if prefix-node run-index (1- first-insert))
                                (1- (+ first-insert (length clean-nodes)))))
               (caret-offset (cond
                               ((null clean-nodes) (length prefix))
                               ((eq (doc:node-kind last-insert) :text)
                                (length (doc:node-text last-insert)))
                               (t 0)))
               (text-only-p (every (lambda (node)
                                     (eq (doc:node-kind node) :text))
                                   clean-nodes))
               (layout (when text-only-p
                         (append (when prefix-node
                                   (list (cons run-index (length prefix))))
                                 (loop for node in clean-nodes
                                       for index from first-insert
                                       collect (cons index
                                                     (length (doc:node-text node))))
                                 (when suffix-node
                                   (list (cons (+ first-insert
                                                  (length clean-nodes))
                                               (length suffix)))))))
               (remap (when layout
                        (doc:make-block-edit-annotation-mapper
                         path (doc:document-position-offset start)
                         (doc:document-position-offset end)
                         (length text) layout)))
               (caret-path (concatenate 'vector
                                        (subseq path 0 (1- (length path)))
                                        (vector caret-index))))
          (%replace-top-node document block-index new-block
                             :remap-annotations remap)
          (doc:make-document-position-path caret-path caret-offset)))))

(defun %tree-block-clamp-end-gap (children position)
  "把块尾缝隙（孩子下标 = 孩子数、偏移 0）读成最后一个文字叶的末尾。

`DOCUMENT-POSITION-CANONICAL` 把「run 末尾」折成同层下一个缝隙；对块里最后一个
子节点，下一个缝隙就是块尾缝隙。位置相等判据上两者是一回事，但编辑原语按孩子
下标取节点，块尾缝隙取不到节点，于是块尾的退格/输入被当成「端点不落在文字上」
拒掉（用户 2026-12-24：标题最右边按退格毫无反应）。这里折回等价的文字端点。
"
  (let ((count (length children))
        (path (doc:document-position-path position)))
    (if (and (> (length path) 1)
             (plusp count)
             (= (aref path (1- (length path))) count)
             (zerop (doc:document-position-offset position)))
        (let ((last (car (last children))))
          (if (eq (doc:node-kind last) :text)
              (let ((clamped (copy-seq path)))
                (setf (aref clamped (1- (length clamped))) (1- count))
                (doc:make-document-position-path
                 clamped (length (doc:node-text last))))
              position))
        position)))

(defun %tree-block-edit-span (document block start end nodes)
  "块里**跨行**的编辑（Backspace 并行、Enter 拆行）：把块当平面子节点表切。

块可以是顶层块，也可以是嵌套块（例如代码格里的 `:CODE` 源码块）；子节点必须是
text / line-break 的扁平表。表格的跨格编辑仍走 `%TREE-TABLE-EDIT-SPAN`。"
  (declare (ignore block))
  (let* ((start-path (doc:document-position-path start))
         (end-path (doc:document-position-path end))
         (depth (length start-path)))
    (unless (and (plusp depth)
                 (= depth (length end-path))
                 (equalp (subseq start-path 0 (1- depth))
                         (subseq end-path 0 (1- depth))))
      (error "跨 run 编辑只支持同一个扁平块：~s → ~s。"
             start-path end-path))
    (let* ((block-path (subseq start-path 0 (1- depth)))
           (block-index (aref start-path 0))
           (block (doc:document-node-at-path document block-path))
           (children (doc:node-children block))
           ;; 块尾缝隙等价于最后一个文字叶的末尾（见 %TREE-BLOCK-CLAMP-END-GAP）。
           (start (%tree-block-clamp-end-gap children start))
           (end (%tree-block-clamp-end-gap children end))
           (s (aref (doc:document-position-path start) (1- depth)))
           (e (aref (doc:document-position-path end) (1- depth))))
      (unless (and block (eq (doc:node-kind block) :block))
        (error "跨 run 编辑的父节点不是块：~s。" block-path))
    ;; quote / heading / list-item / code / code-cell 里的源码块子节点同样是扁平的
    ;; text / line-break；表格走 %TREE-TABLE-EDIT-SPAN。这里按实际块路径找父块，
    ;; 不能把嵌套块的局部下标误当成顶层块下标。
    ;; 只有被替换的那一段（子节点 s..e）需要是扁平的 text / line-break；块里其余子节点
    ;; （行内公式、图片）原样留在新块里，不能因为它们拒绝整块编辑（用户 2026-12-25：
    ;; 列表项里两个相邻文字 run 之间退格被「只支持扁平的块」拒掉）。
    ;; 纯删除（M-BS / M-d / 选区 / 删行）允许被删的那一段跨过行内对象：公式/图片
    ;; 连同两端文字一起去掉（用户 2026-12-27：光标在公式后按 M-BS 报「只支持文字
    ;; 节点」）。插入/替换仍要求被替换的整段是文字；端点仍必须落在文字上（下面取
    ;; 前后缀要用 start-node / end-node 的文字）。
    (when (plusp (length nodes))
      (unless (every (lambda (child)
                       (member (doc:node-kind child)
                               '(:text :line-break)))
                     (subseq children s (1+ e)))
        (error "跨 run 编辑只支持文字节点（~s ~d..~d）。"
               (doc:node-block-kind block) s e)))
    (unless (<= s e)
      (error "范围方向反了：~s → ~s。" start-path end-path))
    (let* ((start-node (nth s children))
           (end-node (nth e children)))
      (unless (and start-node end-node
                   (eq (doc:node-kind start-node) :text)
                   (eq (doc:node-kind end-node) :text))
        (error "跨行编辑的端点必须落在文字上：~s → ~s。" start-path end-path))
      (let* ((prefix (subseq (doc:node-text start-node) 0
                             (doc:document-position-offset start)))
             (suffix (subseq (doc:node-text end-node)
                             (doc:document-position-offset end)))
             (prefix-node (when (plusp (length prefix))
                            (%text-run-with-attributes
                             prefix start-node (%code-block-node-p block))))
             (suffix-node (when (plusp (length suffix))
                            (%text-run-with-attributes
                             suffix end-node (%code-block-node-p block))))
             (inserted (%clean-block-children
                        (mapcar (lambda (node)
                                  (case (doc:node-kind node)
                                    (:text (%text-run-with-attributes
                                            (doc:node-text node) node
                                            (%code-block-node-p block)))
                                    (:line-break (doc:make-line-break))
                                    (t (error "块内编辑不支持 ~s 节点。"
                                              (doc:node-kind node)))))
                                nodes)))
             (head (%clean-block-children
                    (append (subseq children 0 s)
                            (when prefix-node (list prefix-node)))))
             (new-children
               (%clean-block-children
                (append head
                        inserted
                        (when suffix-node (list suffix-node))
                        (subseq children (1+ e)))))
             (new-block (doc:make-block (doc:node-block-kind block) new-children
                                        :attributes (doc:node-attributes block)))
             (last-insert (car (last inserted)))
             ;; 光标必须按**清理过**的 new-children 算：prefix 为空时它不在表里，
             ;; 插入内容整体前移一格；按原 s 算会把光标多推一行（2026-11-20 实测：
             ;; 代码块行首回车，光标落到上一行行尾）。
             (caret-index (cond ((null inserted)
                                 (if prefix-node
                                     (1- (length head))
                                     (length head)))
                                ((eq (doc:node-kind last-insert) :text)
                                 (1- (+ (length head) (length inserted))))
                                (t (+ (length head) (length inserted)))))
             (caret-offset (cond ((null inserted)
                                  (if prefix-node (length prefix) 0))
                                 ((eq (doc:node-kind last-insert) :text)
                                  (length (doc:node-text last-insert)))
                                 (t 0)))
             ;; DP1.2：跨 run 重建也要映射注解，否则块内注解留着旧下标。被替换的
             ;; 子节点里的注解丢掉（文字已经没了），之后的按子节点数差平移。
             (remap (doc:make-block-span-annotation-mapper
                     (coerce block-path 'vector) s e
                     (- (length new-children) (length children))))
             (top-node (doc:document-node-at document block-index))
             (new-top (%replace-descendant
                       top-node
                       (subseq block-path 1)
                       new-block)))
        (%replace-top-node document block-index new-top
                           :remap-annotations remap)
        (doc:make-document-position-path
         (concatenate 'vector block-path (vector caret-index)) caret-offset))))))

(defun %cell-run-text (cell)
  "单元格里的文字（取所有 text 子节点的拼接）。"
  (with-output-to-string (out)
    (dolist (child (doc:node-children cell))
      (when (eq (doc:node-kind child) :text)
        (write-string (doc:node-text child) out)))))

(defun %table-cell-with-text (cell text)
  "把 CELL 的文字换成 TEXT；空文字不再留一个零长度 text-run。

空 run 没有可放光标的字符，留着只会让序列化/光标多走一格（status §3.1 的
“表格跨格编辑留下空 text-run”）。
"
  (let ((first-text (find-if (lambda (child) (eq (doc:node-kind child) :text))
                             (doc:node-children cell))))
    (doc:make-block
     :table-cell
     (if (zerop (length text))
         '()
         (list (doc:make-text-run
                text
                :attributes (and first-text (doc:node-attributes first-text)))))
     :attributes (doc:node-attributes cell))))

(defun %table-edit-cell (cell row-index column start-row start-column
                         end-row end-column start-offset end-offset inserted)
  "选中范围内这一格的文字；范围外原样回答 CELL。"
  (let ((text (%cell-run-text cell)))
    (cond
      ((and (= row-index start-row) (= column start-column)
            (= row-index end-row) (= column end-column))
       (%table-cell-with-text
        cell (concatenate 'string (subseq text 0 start-offset)
                          inserted (subseq text end-offset))))
      ((and (= row-index start-row) (= column start-column))
       (%table-cell-with-text
        cell (concatenate 'string (subseq text 0 start-offset) inserted)))
      ((and (= row-index end-row) (= column end-column))
       (%table-cell-with-text cell (subseq text end-offset)))
      ((or (> row-index start-row)
           (and (= row-index start-row) (> column start-column)))
       (if (or (< row-index end-row)
               (and (= row-index end-row) (< column end-column)))
           (%table-cell-with-text cell "")
           cell))
      (t cell))))

(defun %table-edited-cell-paths (block block-index start-row end-row
                                   start-column end-column)
  "被表格跨格编辑碰到的单元格路径，用来丢掉那些单元格里的注解。

行/列序号按 %TREE-TABLE-EDIT-SPAN 的过滤口径数（只数 table-row / table-cell），
写进路径的却是真实子节点下标：表格里混进别的子节点时两者可能不同。
"
  (let ((paths '())
        (row-number -1))
    (loop for row in (doc:node-children block)
          for row-child from 0
          when (and (eq (doc:node-kind row) :block)
                    (eq (doc:node-block-kind row) :table-row))
            do (incf row-number)
               (when (<= start-row row-number end-row)
                 (let ((column-number -1))
                   (loop for cell in (doc:node-children row)
                         for cell-child from 0
                         when (and (eq (doc:node-kind cell) :block)
                                   (eq (doc:node-block-kind cell) :table-cell))
                           do (incf column-number)
                              (when (<= start-column column-number end-column)
                                (push (vector block-index row-child cell-child)
                                  paths))))))
    (nreverse paths)))

(defun %tree-table-cell-at (block row-index column-index)
  "表格过滤后的第 ROW-INDEX 行、第 COLUMN-INDEX 列单元格；越界给 NIL。"
  (let* ((rows (remove-if-not
                (lambda (child)
                  (and (eq (doc:node-kind child) :block)
                       (eq (doc:node-block-kind child) :table-row)))
                (doc:node-children block)))
         (row (nth row-index rows)))
    (and row
         (nth column-index
              (remove-if-not
               (lambda (child)
                 (and (eq (doc:node-kind child) :block)
                      (eq (doc:node-block-kind child) :table-cell)))
               (doc:node-children row))))))

(defun %tree-table-edit-span (document block block-index start end nodes)
  "表格块里跨单元格的替换：保留表格结构，把选中范围的文字清掉/换掉。

起点格保留 offset 之前的文字，终点格保留 offset 之后的文字，中间格清空；插入的
NODES 只接文字，接在起点格后面。
"
  (let* ((start-path (doc:document-position-path start))
         (end-path (doc:document-position-path end))
         (start-row (aref start-path 1))
         (start-column (aref start-path 2))
         (end-row (aref end-path 1))
         (end-column (aref end-path 2))
         (start-cell (%tree-table-cell-at block start-row start-column))
         (end-cell (%tree-table-cell-at block end-row end-column))
         ;; 规范拼法把单元格最后一个文字叶的末尾写成单元的尾隙
         ;; `#(表 行 格 孩子数):0`。表格编辑按 offset 切片，若把尾隙当 0，会把
         ;; 整个末格留下（或起点格从头删）。尾隙在这里解释为格内容的末尾。
         (start-offset
           (let ((offset (doc:document-position-offset start)))
             (if (and start-cell
                      (= (length start-path) 4)
                      (= (aref start-path 3)
                         (length (doc:node-children start-cell))))
                 (length (%cell-run-text start-cell))
                 offset)))
         (end-offset
           (let ((offset (doc:document-position-offset end)))
             (if (and end-cell
                      (= (length end-path) 4)
                      (= (aref end-path 3)
                         (length (doc:node-children end-cell))))
                 (length (%cell-run-text end-cell))
                 offset)))
         (inserted (with-output-to-string (out)
                     (dolist (node nodes)
                       (unless (eq (doc:node-kind node) :text)
                         (error "表格里只支持插入文字，收到 ~s。"
                                (doc:node-kind node)))
                       (write-string (doc:node-text node) out))))
         (rows (remove-if-not
                (lambda (child)
                  (and (eq (doc:node-kind child) :block)
                       (eq (doc:node-block-kind child) :table-row)))
                (doc:node-children block))))
    (unless (<= start-row end-row)
      (error "范围方向反了：~s → ~s。" start-path end-path))
    (let* ((new-rows
             (loop for row in rows
                   for row-index from 0
                   for cells = (remove-if-not
                                (lambda (child)
                                  (and (eq (doc:node-kind child) :block)
                                       (eq (doc:node-block-kind child) :table-cell)))
                                (doc:node-children row))
                   collect (doc:make-block
                            :table-row
                            (loop for cell in cells
                                  for column from 0
                                  collect (%table-edit-cell
                                           cell row-index column
                                           start-row start-column
                                           end-row end-column
                                           start-offset end-offset inserted))
                            :attributes (doc:node-attributes row))))
           (new-block
             (doc:make-block
              :table new-rows
              :attributes (list* :edited t
                                 (%without-plist-key
                                  (doc:node-attributes block) :edited))))
           ;; 表格结构没变、只重写了编辑范围内的单元格文字：那些单元格里的注解
           ;; 丢掉（偏移无法可靠平移），其余单元格的注解原样保留。
           (remap
             (doc:make-paths-drop-annotation-mapper
              (%table-edited-cell-paths block block-index
                                        start-row end-row
                                        start-column end-column))))
      (%replace-top-node document block-index new-block
                         :remap-annotations remap)
      ;; 新单元格被 %TABLE-CELL-WITH-TEXT 压成一个文字孩子（空文本则没有
      ;; 孩子）。旧代码把光标拼回 START-PATH；起点在单元格尾隙或原格有多个文字
      ;; 孩子时，这个路径既不指向新格也不是合法缝隙。按编辑后的起点格位置回报，
      ;; 空格的 0 下标尾隙仍合法。
      (doc:make-document-position-path
       (vector block-index start-row start-column 0)
       (+ start-offset (length inserted))))))

(defun %tree-block-edit (document start end nodes)
  "块内编辑：同一个 run 内替换，或代码块里跨行替换/插入。"
  ;; 块尾缝隙（孩子下标 = 孩子数）是块里最后一个文字叶末尾的规范拼法；先折回文字
  ;; 端点，否则这个合法位置既取不到子节点、又被「端点必须落在文字上」拒掉。
  (let ((top (and (plusp (length (doc:document-position-path start)))
                  (doc:document-node-at
                   document (aref (doc:document-position-path start) 0)))))
    (when (and top (eq (doc:node-kind top) :block))
      (let ((children (doc:node-children top)))
        (setf start (%tree-block-clamp-end-gap children start)
              end (%tree-block-clamp-end-gap children end)))))
  (setf nodes (%with-code-text-attributes document start nodes))
  (let* ((start-path (doc:document-position-path start))
         (end-path (doc:document-position-path end))
         (block-index (aref start-path 0))
         (block (doc:document-node-at document block-index)))
    (unless (= block-index (aref end-path 0))
      (error "跨块编辑未支持：~s → ~s。" start-path end-path))
    (cond
      ((and (equalp start-path end-path)
            (every (lambda (node) (eq (doc:node-kind node) :text)) nodes))
       (%tree-block-edit-run document block start end nodes))
      ((and (eq (doc:node-block-kind block) :table)
            (>= (length start-path) 4)
            (>= (length end-path) 4))
       (%tree-table-edit-span document block block-index start end nodes))
      (t
       (%tree-block-edit-span document block start end nodes)))))

(defun %tree-block-boundary-p (document index)
  "INDEX 是不是顶层块边界（块节点之前、节点数处、或空文档）。

顶层普通段落是 text-run（不是 block），插在它们里面的路径已经能靠行重建写回；
只有块边界前的插入会落到「没有 SOURCE-START 的顶层 text 节点」上，序列化会丢。
"
  (let ((count (doc:document-node-count document)))
    (or (zerop count)
        (>= index count)
        (eq (doc:node-kind (doc:document-node-at document index)) :block))))

(defun %tree-document-insert (document position nodes)
  "在 POSITION 插入 NODES，返回插入后的位置；POSITION 可以在 run 内部。"
  ;; 一个 text-run 里带换行是文本后端的写法；树文档的一行是一个节点，必须拆开，
  ;; 否则块内插入会造出「一行里含换行」的节点，排版和序列化都对不上。
  (setf nodes
        (loop for node in nodes
              append (if (and (eq (doc:node-kind node) :text)
                              (find #\Newline (doc:node-text node)))
                         (buffer-text-nodes (doc:node-text node))
                         (list node))))
  ;; 顶层块边界前插纯文本：格式 codec 知道源码怎么拼（markdown 登记一条插入），
  ;; 让它先接。否则新 text 节点没有源码区间，序列化时会被静默丢掉
  ;; （2026-11-16：打开 .md 光标停在 0:0，粘贴一段文字，保存后文件里没有）。
  (when (and (plusp (length nodes))
             (buffer-text-nodes-p nodes)
             (not (%nested-position-p position))
             (zerop (doc:document-position-offset position))
             (%tree-block-boundary-p document (doc:document-position-index position)))
    (let ((text (buffer-text-nodes-text nodes)))
      (when (plusp (length text))
        (let ((new (doc::tree-document-insert-text document position text)))
          (when new (return-from %tree-document-insert new))))))
  (when (%nested-position-p position)
    (let ((position (%canonical-document-position document position)))
      ;; 同容器的整节点位置（对象/换行/块之间、块首块尾）直接由 document 的
      ;; 嵌套 REPLACE 处理（CM3 T4），run 内部的文字插入仍走 tree 的块编辑。
      (when (zerop (doc:document-position-offset position))
        (return-from %tree-document-insert
          (doc:document-insert
           document position
           (%with-code-text-attributes document position nodes))))
      (return-from %tree-document-insert
        (%tree-block-edit document position position nodes))))
  ;; 顶层（含 run 内部）的切分与注解重映射在 document 层做（SIMPLE-DOCUMENT），
  ;; 这里只剩 tree 自己的两件事：把带换行的 TEXT 拆成一行一个节点、块边界交给
  ;; codec 拼源码。位置直接交给 DOCUMENT-INSERT，它现在接受 run 内偏移。
  (doc:document-insert document (%canonical-document-position document position) nodes))

(defun %tree-document-delete (document range)
  "删除 RANGE 覆盖的节点与 run 片段，返回删除发生的位置。

同一个容器（含块内 run 偏移）的编辑交给 document 层：它用一套规则切片、
重建容器、映射注解。端点落在行内对象/换行前的合法缝隙不会再被
%TREE-BLOCK-EDIT-SPAN 的文字端点检查拒绝。

跨容器的范围交给 `%TREE-DOCUMENT-DELETE-ACROSS-CONTAINERS` 的范围计划：
整块删除、删除首尾残余，必要时合并同类型的可合并文字块。这里的 `%TREE-BLOCK-EDIT`
只保留给**同一个顶层块内、跨不同子容器**的回落（表格跨格、代码块、以及端点
正好落在块边界的少数情况）；普通嵌套块先按最深公共块容器逐层收口。
"
  (let* ((raw-range (%canonical-document-range document range))
         (range (%canonical-document-range
                 document
                 (%tree-resolve-internal-range document raw-range)))
         (start (doc:document-range-start range))
         (end (doc:document-range-end range))
         (start-nested (%nested-position-p start))
         (end-nested (%nested-position-p end))
         (same-top-block
           (and start-nested end-nested
                (= (doc:document-position-index start)
                   (doc:document-position-index end)))))
    (cond
      ;; 顶层范围：document 层负责 run 内/整节点删除与注解映射；删掉标题块后
      ;; 仍按原有约定上提后续小节。
      ((and (not start-nested) (not end-nested))
       (let ((before-nodes (copy-list (doc:document-nodes document))))
         (prog1 (doc:document-delete document range)
           (%tree-promote-headings-after-delete document before-nodes))))
      ;; 同一个顶层块内：同容器交给 document（含 run 偏移）；跨容器才需要
      ;; tree 自己的块/表格/代码 codec。
      (same-top-block
       (if (doc:document-position-same-container-p start end)
           (doc:document-delete document range)
           (or (%tree-delete-cross-container-in-block document start end)
               (%tree-block-edit document start end nil))))
      ;; 跨块、顶层缝隙进入块、块内到顶层缝隙：统一范围计划。
      (t
       (%tree-document-delete-across-containers document range)))))

;;; ---------------------------------------------------------------------------
;;; 标题删除的自动升级
;;;
;;; 删掉一个标题块后，它下面的小节在层级上属于被删标题的父级：把删除点之后、
;;; 比被删标题更深的标题逐级上提一级，直到遇到同级或更高层标题（或文档末尾）。
;;; 编号由编号层从 :LEVEL 属性推导，改完属性编号自动跟上，这里不碰数字。
;;;
;;; 只把标题文字删空（空标题块）不走这里：空标题仍然是标题，块留在文档里。

(defun %tree-heading-level (node)
  "NODE 是标题块时给它的 :LEVEL，否则 NIL。"
  (when (and (eq (doc:node-kind node) :block)
             (eq (doc:node-block-kind node) :heading))
    (let ((level (getf (doc:node-attributes node) :level)))
      (and (integerp level) level))))

(defun %tree-heading-with-level (node level)
  "NODE 的 :LEVEL 改成 LEVEL 的标题块新节点；其余属性与子节点原样。"
  (let ((attributes (copy-list (doc:node-attributes node))))
    (setf (getf attributes :level) level)
    (doc:node-with-attributes node attributes)))

(defun %tree-promote-headings-after-delete (document before-nodes)
  "BEFORE-NODES 是删除前的顶层节点表。删掉的节点里有标题块时，从删除点起把
更深的标题各上提一级，直到同级或更高层标题。没有标题被删就什么都不做。"
  (let* ((before (coerce before-nodes 'vector))
         (after (coerce (doc:document-nodes document) 'vector))
         (before-count (length before))
         (after-count (length after))
         (prefix 0)
         (suffix 0))
    ;; 共同前缀与共同后缀按节点身份比对，剩下的中段就是这次删掉的顶层节点。
    (loop while (and (< prefix before-count)
                     (< prefix after-count)
                     (eq (aref before prefix) (aref after prefix)))
          do (incf prefix))
    (loop while (and (< suffix (- before-count prefix))
                     (< suffix (- after-count prefix))
                     (eq (aref before (- before-count suffix 1))
                         (aref after (- after-count suffix 1))))
          do (incf suffix))
    ;; 空 LOOP 的 MINIMIZE 返回 0，不是 NIL：没有删掉任何标题时会把后面所有
    ;; 标题误上提成 0 级。先用 collects 得到空表再 REDUCE。
    (let* ((removed-levels
             (loop for i from prefix below (- before-count suffix)
                   for level = (%tree-heading-level (aref before i))
                   when level collect level))
           (removed-level (and removed-levels (reduce #'min removed-levels))))
      (when removed-level
        (loop for i from prefix below after-count
              for node = (aref after i)
              for level = (%tree-heading-level node)
              when level
                do (if (<= level removed-level)
                       (return)
                       (doc:document-swap-node
                        document i (%tree-heading-with-level node (1- level)))))))))

(defun %tree-document-replace (document range nodes)
  "用 NODES 替换 RANGE；先删后插，两步在同一个外层事务里。"
  (let* ((raw-range (%canonical-document-range document range))
         (range (%canonical-document-range
                 document
                 (%tree-resolve-internal-range document raw-range)))
         (start (doc:document-range-start range))
         (end (doc:document-range-end range))
         (start-nested (%nested-position-p start))
         (end-nested (%nested-position-p end)))
    (when (or start-nested end-nested)
      (let ((same-container (doc:document-position-same-container-p start end))
            (same-top-block (and start-nested end-nested
                                 (= (doc:document-position-index start)
                                    (doc:document-position-index end)))))
        (cond
          ;; 同容器的整节点区间：document REPLACE 负责切片、重建与注解。
          ((and same-container (%same-container-node-range-p start end))
           (return-from %tree-document-replace
             (doc:document-replace document range nodes)))
          ;; 同容器的 run 内部 / 代码行 / 表格格：保留 tree 专用 codec。
          (same-container
           (return-from %tree-document-replace
             (%tree-block-edit document start end nodes)))
          ;; 同一个顶层块内，但表格/边界情况不走新的范围计划，仍交旧规则。
          ((and same-top-block
                (null (%tree-common-container-path document start end)))
           (return-from %tree-document-replace
             (%tree-block-edit document start end nodes))))))
    ;; 跨容器（含跨顶层块）的替换 = 同一个删除范围计划 + 插入；
    ;; 与 :DELETE-TEXT 共用合并、注解和 LCA 收口规则。
    (let ((position (%tree-document-delete document range)))
      (if (null nodes)
          position
          (%tree-document-insert document position nodes)))))
