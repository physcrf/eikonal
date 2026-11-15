;;; tree backend：SIMPLE-DOCUMENT 的写路径与 run 内编辑的注解平移。
;;; 位置规范化见 DOCUMENT-SESSION-POSITIONS.LISP。
(cl:in-package #:eikonal.base)

;;; ---------------------------------------------------------------------------
;;; tree backend：SIMPLE-DOCUMENT 的写路径
;;;
;;; SIMPLE-DOCUMENT 的 insert/delete/replace 只收整节点边界，而 document position
;;; 允许落在 text-run 内部。这里把内部位置拆成前后两个 run，再调用整节点的替换；
;;; 于是 caret 的 `(节点下标, run 内偏移)` 在 tree backend 上也能编辑，不必让每个
;;; 命令自己拼节点。
;;; ---------------------------------------------------------------------------

(defun %text-run-with-attributes (text node)
  "造一个 TEXT，属性沿用 NODE —— 拆 run 不该顺手丢掉行内样式。"
  (doc:make-text-run text :attributes (doc:node-attributes node)))

;;; ---------------------------------------------------------------------------
;;; tree backend：run 内编辑时的注解平移
;;;
;;; DOCUMENT-REPLACE / -DELETE 只认整节点边界（SIMPLE-DOCUMENT 的 check-node-boundary），
;;; 所以这里把 run 拆成 prefix/nodes/suffix、以整节点替换来做 run 内编辑。问题是
;;; SIMPLE-DOCUMENT 的注解映射只看节点下标：整节点替换会把覆盖该 run 的注解折叠成空
;;; （map-position-after-deletion 的第三支），于是「在粗体/链接 span 里打一个字」会
;;; 丢掉整个 span，而 buffer backend 上同样的编辑是对的。
;;;
;;; 这里在替换/删除**之前**记下注解，按 run 内偏移重新算一遍再写回去。规则与
;;; document 层的 map-annotation-after-insertion / -deletion 一致：
;;;   * 在 span 起点插入时，起点让到插入内容之后；在终点插入时，终点不动；
;;;   * 删除只让 span 收缩/截断，span 里被删掉的部分并到删除点。
;;; 写回发生在同一个事务里，提交快照因此拿到的是新注解；撤销仍按事务快照恢复。
;;; ---------------------------------------------------------------------------

(defun %run-insert-endpoint (index offset inserted-count position advance)
  "POSITION 在「(INDEX, OFFSET) 处插入 INSERTED-COUNT 个节点」之后的位置。

把一个 run 拆成 prefix + 新节点 + suffix，节点数从 1 变成 INSERTED-COUNT + 2，
所以这个 run **之后**的位置整体后移 INSERTED-COUNT + 1。ADVANCE 为真表示这是 span
的起点（插在起点上的内容算在 span 外，起点后移）；为假表示终点（终点停在原处，
不把插入内容并进来）。"
  (let ((position-index (doc:document-position-index position))
        (position-offset (doc:document-position-offset position))
        (delta (1+ inserted-count)))
    (cond
      ((< position-index index) position)
      ((> position-index index)
       (doc:make-document-position (+ position-index delta) position-offset))
      ((or (< position-offset offset)
           (and (= position-offset offset) (not advance)))
       position)
      (t
       (if (> position-offset offset)
           (doc:make-document-position
            (+ index 1 inserted-count) (- position-offset offset))
           (doc:make-document-position (+ index 1 inserted-count) 0))))))

(defun %run-insert-annotation (annotation index offset inserted-count)
  "ANNOTATION 在 run 内插入之后的版本；完全被挤掉时 NIL。"
  (let ((start (%run-insert-endpoint index offset inserted-count
                                     (doc:annotation-start annotation) t))
        (end (%run-insert-endpoint index offset inserted-count
                                   (doc:annotation-end annotation) nil)))
    (when (doc:position< start end)
      (doc:make-annotation start end (doc:annotation-attributes annotation)))))

(defun %run-delete-endpoint (start-index start-offset end-index end-offset
                             replacement-count position)
  "POSITION 在删除一段之后的版本。

同一 run 内删除（START-INDEX = END-INDEX）与跨 run 删除（END-INDEX > START-INDEX）
分开算：前者保留 prefix 与 suffix 的相对偏移，后者把中间节点与两端被删的片段并到
替换后的起点。REPLACEMENT-COUNT 是替换后新节点数（0 = 整段删掉）。"
  (let ((position-index (doc:document-position-index position))
        (position-offset (doc:document-position-offset position)))
    (if (= start-index end-index)
        ;; 同一个 run 内：prefix 还在 index，suffix 紧跟其后（replacement-count = 1）。
        (cond
          ((< position-index start-index) position)
          ((> position-index start-index)
           (if (plusp replacement-count)
               position
               (doc:make-document-position (1- position-index)
                                           position-offset)))
          ((<= position-offset start-offset) position)
          ((>= position-offset end-offset)
           (if (plusp replacement-count)
               (doc:make-document-position
                start-index (- position-offset (- end-offset start-offset)))
               (doc:make-document-position start-index 0)))
          (t (doc:make-document-position start-index start-offset)))
        (let* ((last-index (if (plusp end-offset) end-index (1- end-index)))
               (prefix-p (plusp start-offset))
               (suffix-index (if prefix-p (1+ start-index) start-index)))
          (cond
            ((< position-index start-index) position)
            ((> position-index last-index)
             (doc:make-document-position
              (- position-index (- (1+ last-index) start-index replacement-count))
              position-offset))
            ;; 起点 run 里、prefix 范围内的端点不动。
            ((and (= position-index start-index)
                  prefix-p
                  (<= position-offset start-offset))
             position)
            ;; 终点 run 里、suffix 范围内的端点跟到 suffix。
            ((and (= position-index end-index)
                  (plusp end-offset)
                  (>= position-offset end-offset))
             (doc:make-document-position
              suffix-index (- position-offset end-offset)))
            (t (doc:make-document-position start-index start-offset)))))))

(defun %run-delete-annotation (annotation start-index start-offset
                                          end-index end-offset replacement-count)
  "ANNOTATION 在 run 内删除之后的版本；完全被删掉时 NIL。"
  (let ((start (%run-delete-endpoint start-index start-offset
                                     end-index end-offset replacement-count
                                     (doc:annotation-start annotation)))
        (end (%run-delete-endpoint start-index start-offset
                                   end-index end-offset replacement-count
                                   (doc:annotation-end annotation))))
    (when (doc:position< start end)
      (doc:make-annotation start end (doc:annotation-attributes annotation)))))

(defun %canonical-tree-annotation-position (document position)
  "把注解端点折成规范位置：text-run 末尾写成下一个节点的 offset 0。

注解是我们自己造的（不经过 %CANONICAL-DOCUMENT-POSITION），插入/删除后很容易留下
`offset = run 长度` 这种写法。同一个缝隙两种写法会让 FRAGMENT 切片（要求
offset < 长度）与 position< 比较出错，所以写回前统一折一次。"
  (let ((index (doc:document-position-index position))
        (offset (doc:document-position-offset position))
        (count (doc:document-node-count document)))
    (cond
      ((>= index count) (doc:make-document-position count 0))
      ((and (typep (doc:document-node-at document index) 'doc:text-run)
            (>= offset (length (doc:node-text (doc:document-node-at document index)))))
       (doc:make-document-position (1+ index) 0))
      (t position))))

(defun %remap-tree-annotations (document annotations mapper)
  "把 ANNOTATIONS（编辑前的快照）逐个过 MAPPER 再写回 DOCUMENT；MAPPER 返回 NIL 的丢掉。"
  (setf (doc:document-annotations document)
        (loop for annotation in annotations
              for mapped = (funcall mapper annotation)
              when mapped
                collect (let ((start (%canonical-tree-annotation-position
                                      document (doc:annotation-start mapped)))
                              (end (%canonical-tree-annotation-position
                                    document (doc:annotation-end mapped))))
                          (when (doc:position< start end)
                            (doc:make-annotation
                             start end
                             (doc:annotation-attributes mapped))))))
  document)

;;; ---------------------------------------------------------------------------
;;; 块内（嵌套路径）编辑：改 run → 重建块 → 替换顶层节点
;;;
;;; 块节点不可变，改里面的 run 就得克隆整条祖先链。目前只支持**同一个 run 内**的
;;; 插入/删除/替换；跨 run、跨单元格的编辑报错（Stage 4.3 的选区跨格编辑以后再接）。
;;; ---------------------------------------------------------------------------

(defun %nested-position-p (position)
  (> (length (doc:document-position-path position)) 1))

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

(defun %replace-top-node (document index new-node)
  "用 NEW-NODE 替换顶层第 INDEX 个节点（块编辑只在顶层换块）。"
  (let ((total (length (doc:document-nodes document))))
    (doc:document-replace
     document
     (doc:make-document-range
      (doc:make-document-position index 0)
      (doc:make-document-position (min (1+ index) total) 0))
     (list new-node))))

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

(defun %tree-block-edit-run (document block start end nodes)
  "同一个 run 内替换：prefix + NODES + suffix，重建 run 与整条祖先链。"
  (let* ((path (doc:document-position-path start))
         (text (doc:node-text (doc:document-node-at-path document path)))
         (new-text (concatenate 'string
                                (subseq text 0 (doc:document-position-offset start))
                                (%nodes-text nodes)
                                (subseq text (doc:document-position-offset end))))
         (new-run (%text-run-with-attributes new-text
                                            (doc:document-node-at-path document path)))
         (block-index (aref path 0))
         (new-block (%replace-descendant block (subseq path 1) new-run))
         ;; 表格块要标 `:EDITED`：序列化只重建标过的表格（未编辑表格不做源码归一化）。
         (new-block (if (eq (doc:node-block-kind new-block) :table)
                        (doc:make-block
                         :table (doc:node-children new-block)
                         :attributes (list* :edited t
                                            (%without-plist-key
                                             (doc:node-attributes new-block)
                                             :edited)))
                        new-block)))
    (%replace-top-node document block-index new-block)
    (doc:make-document-position-path
     path (+ (doc:document-position-offset start) (length (%nodes-text nodes))))))

(defun %tree-block-edit-span (document block start end nodes)
  "代码块里**跨行**的编辑（Backspace 并行、Enter 拆行）：把块当平面子节点表切。

只支持 `:CODE` 块（子节点是 text / line-break 的扁平表）；表格的跨格编辑等选区跨格
（Stage 4.3）再接。"
  (let* ((start-path (doc:document-position-path start))
         (end-path (doc:document-position-path end))
         (block-index (aref start-path 0))
         (s (aref start-path 1))
         (e (aref end-path 1))
         (children (doc:node-children block)))
    (unless (eq (doc:node-block-kind block) :code)
      (error "跨 run 编辑目前只支持代码块（~s）。" (doc:node-block-kind block)))
    (unless (and (< (length start-path) 3) (< (length end-path) 3))
      (error "代码块没有更深的子节点：~s → ~s。" start-path end-path))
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
             (inserted (mapcar (lambda (node)
                                 (case (doc:node-kind node)
                                   (:text (doc:make-text-run (doc:node-text node)))
                                   (:line-break (doc:make-line-break))
                                   (t (error "块内编辑不支持 ~s 节点。"
                                             (doc:node-kind node)))))
                               nodes))
             (new-children
               (%clean-block-children
                (append (subseq children 0 s)
                        (list (%text-run-with-attributes prefix start-node))
                        inserted
                        (list (%text-run-with-attributes suffix end-node))
                        (subseq children (1+ e)))))
             (new-block (doc:make-block :code new-children
                                        :attributes (doc:node-attributes block)))
             (last-insert (car (last inserted)))
             (caret-index (if inserted
                              (min (+ s 1 (length inserted))
                                   (max 0 (1- (length new-children))))
                              (min s (max 0 (1- (length new-children))))))
             (caret-offset (cond ((null inserted) (length prefix))
                                 ((eq (doc:node-kind last-insert) :text)
                                  (length (doc:node-text last-insert)))
                                 (t 0))))
        (%replace-top-node document block-index new-block)
        (doc:make-document-position-path
         (vector block-index caret-index) caret-offset)))))

(defun %cell-run-text (cell)
  "单元格里的文字（取所有 text 子节点的拼接）。"
  (with-output-to-string (out)
    (dolist (child (doc:node-children cell))
      (when (eq (doc:node-kind child) :text)
        (write-string (doc:node-text child) out)))))

(defun %table-cell-with-text (cell text)
  (let ((first-text (find-if (lambda (child) (eq (doc:node-kind child) :text))
                             (doc:node-children cell))))
    (doc:make-block
     :table-cell
     (list (doc:make-text-run
            text
            :attributes (and first-text (doc:node-attributes first-text))))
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
         (start-offset (doc:document-position-offset start))
         (end-offset (doc:document-position-offset end))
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
                                  (doc:node-attributes block) :edited)))))
      (%replace-top-node document block-index new-block)
      (doc:make-document-position-path
       start-path (+ start-offset (length inserted))))))

(defun %tree-block-edit (document start end nodes)
  "块内编辑：同一个 run 内替换，或代码块里跨行替换/插入。"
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
                         (%text-nodes (doc:node-text node))
                         (list node))))
  ;; 顶层块边界前插纯文本：格式 codec 知道源码怎么拼（markdown 登记一条插入），
  ;; 让它先接。否则新 text 节点没有源码区间，序列化时会被静默丢掉
  ;; （2026-11-16：打开 .md 光标停在 0:0，粘贴一段文字，保存后文件里没有）。
  (when (and (plusp (length nodes))
             (%text-nodes-p nodes)
             (not (%nested-position-p position))
             (zerop (doc:document-position-offset position))
             (%tree-block-boundary-p document (doc:document-position-index position)))
    (let ((text (%text-document-nodes-text nodes)))
      (when (plusp (length text))
        (let ((new (doc::tree-document-insert-text document position text)))
          (when new (return-from %tree-document-insert new))))))
  (when (%nested-position-p position)
    (let ((position (%canonical-document-position document position)))
      (return-from %tree-document-insert
        (%tree-block-edit document position position nodes))))
  (let* ((position (%canonical-document-position document position))
         (index (doc:document-position-index position))
         (offset (doc:document-position-offset position)))
    (if (zerop offset)
        (doc:document-insert document position nodes)
        (let* ((node (doc:document-node-at document index))
               (text (doc:node-text node))
               (annotations (doc:document-annotations document))
               (count (length nodes))
               (prefix (%text-run-with-attributes (subseq text 0 offset) node))
               (suffix (%text-run-with-attributes (subseq text offset) node)))
          (doc:document-replace document
                                (doc:make-document-range
                                 (doc:make-document-position index 0)
                                 (doc:make-document-position (1+ index) 0))
                                (append (list prefix) nodes (list suffix)))
          (%remap-tree-annotations
           document annotations
           (lambda (annotation)
             (%run-insert-annotation annotation index offset count)))
          (doc:make-document-position (+ index 1 count) 0)))))

(defun %tree-document-delete (document range)
  "删除 RANGE 覆盖的节点与 run 片段，返回删除发生的位置。"
  (when (or (%nested-position-p (doc:document-range-start range))
            (%nested-position-p (doc:document-range-end range)))
    (let* ((range (%canonical-document-range document range)))
      (return-from %tree-document-delete
        (%tree-block-edit document
                          (doc:document-range-start range)
                          (doc:document-range-end range)
                          nil))))
  (let* ((range (%canonical-document-range document range))
         (start (doc:document-range-start range))
         (end (doc:document-range-end range))
         (start-index (doc:document-position-index start))
         (start-offset (doc:document-position-offset start))
         (end-index (doc:document-position-index end))
         (end-offset (doc:document-position-offset end))
         ;; 快照要在编辑**之前**取：整节点替换会先把注解折叠掉（见上面那节）。
         (annotations (doc:document-annotations document)))
    (cond
      ;; 同一个 run 内部（含从 run 开头到中间）：替换成 prefix + suffix。
      ((= start-index end-index)
       (if (= start-offset end-offset)
           start
           (let* ((node (doc:document-node-at document start-index))
                  (text (doc:node-text node))
                  (new-text (concatenate 'string
                                         (subseq text 0 start-offset)
                                         (subseq text end-offset)))
                  (replacement (if (zerop (length new-text))
                                   '()
                                   (list (%text-run-with-attributes
                                          new-text node))))
                  (replacement-count (if replacement 1 0)))
             (if replacement
                 (doc:document-replace
                  document
                  (doc:make-document-range
                   (doc:make-document-position start-index 0)
                   (doc:make-document-position (1+ start-index) 0))
                  replacement)
                 (doc:document-delete
                  document
                  (doc:make-document-range
                   (doc:make-document-position start-index 0)
                   (doc:make-document-position (1+ start-index) 0))))
             (%remap-tree-annotations
              document annotations
              (lambda (annotation)
                (%run-delete-annotation annotation
                                        start-index start-offset
                                        end-index end-offset
                                        replacement-count)))
             (doc:make-document-position start-index start-offset))))
      (t
       ;; 跨 run：保留 start run 的 prefix 与 end run 的 suffix。
       (let* ((last-index (if (plusp end-offset) end-index (1- end-index)))
              (prefix (when (plusp start-offset)
                        (%text-run-with-attributes
                         (subseq (doc:node-text
                                  (doc:document-node-at document start-index))
                                 0 start-offset)
                         (doc:document-node-at document start-index))))
              (suffix (when (plusp end-offset)
                        (%text-run-with-attributes
                         (subseq (doc:node-text
                                  (doc:document-node-at document end-index))
                                 end-offset)
                         (doc:document-node-at document end-index))))
              (replacement (remove nil (list prefix suffix)))
              (affected (doc:make-document-range
                         (doc:make-document-position start-index 0)
                         (doc:make-document-position (1+ last-index) 0))))
         (when (<= start-index last-index)
           (if replacement
               (doc:document-replace document affected replacement)
               (doc:document-delete document affected))
           (%remap-tree-annotations
            document annotations
            (lambda (annotation)
              (%run-delete-annotation annotation
                                      start-index start-offset
                                      end-index end-offset
                                      (length replacement)))))
         (doc:make-document-position start-index start-offset))))))

(defun %tree-document-replace (document range nodes)
  "用 NODES 替换 RANGE；先删后插，两步在同一个外层事务里。"
  (when (or (%nested-position-p (doc:document-range-start range))
            (%nested-position-p (doc:document-range-end range)))
    (let* ((range (%canonical-document-range document range)))
      (return-from %tree-document-replace
        (%tree-block-edit document
                          (doc:document-range-start range)
                          (doc:document-range-end range)
                          nodes))))
  (let ((position (%tree-document-delete document range)))
    (if (null nodes)
        position
        (%tree-document-insert document position nodes))))

