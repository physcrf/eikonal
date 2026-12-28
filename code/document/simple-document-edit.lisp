;;; SIMPLE-DOCUMENT 的编辑方法：位置落在 text-run 内部也成立。
;;;
;;; 协议里位置是「节点下标 + run 内偏移」，text-run 本来就可以在任何偏移处切开。
;;; 以前只有 TEXT-DOCUMENT 接受这种位置，SIMPLE-DOCUMENT（因此所有 tree document）
;;; 要求整节点边界，于是上层（BASE 的 DOCUMENT-SESSION-TREE）自己拆 run、自己重算
;;; 注解 —— 同一套注解规则在 document 与 session 各有一份，而 document 这份对 run
;;; 内编辑是错的（整节点替换会把覆盖该 run 的注解折叠掉）。
;;;
;;; 现在切分与重映射就在这里：一次编辑 = 一个事务 = 一条撤销，调用方不用再知道
;;; backend 的粒度差异。整节点边界仍走 SIMPLE-DOCUMENT.LISP 的编辑原语
;;; （%SIMPLE-INSERT-AT / %SIMPLE-DELETE-AT），撤销层也继续用它们。
;;;
;;; 从 SIMPLE-DOCUMENT 拆出来是文件大小棘轮的要求（2026-11-19）：那个文件只留
;;; 存储、原语与投影同步。
(cl:in-package #:eikonal.document)

;;; ---------------------------------------------------------------------------
;;; 位置落在 text-run 内部的编辑
;;;
;;; 协议里位置是「节点下标 + run 内偏移」，text-run 本来就可以在任何偏移处切开。
;;; 以前只有 TEXT-DOCUMENT 接受这种位置，SIMPLE-DOCUMENT（因此所有 tree document）
;;; 要求整节点边界，于是上层（BASE 的 DOCUMENT-SESSION-TREE）自己拆 run、自己重算
;;; 注解 —— 同一套注解规则在 document 与 session 各有一份，而 document 这份对 run
;;; 内编辑是错的（整节点替换会把覆盖该 run 的注解折叠掉）。现在切分与重映射搬回
;;; 这里：一次编辑 = 一个事务 = 一条撤销，调用方不用再知道 backend 的粒度差异。
;;; ---------------------------------------------------------------------------

(defun %simple-splice-at (document start end nodes)
  "Replace nodes START..END with the vector NODES; annotations stay untouched."
  (let* ((old (%simple-nodes document))
         (structural-p (or (some #'%structure-node-p nodes)
                           (%structure-edit-in-range-p old start end))))
    (setf (%simple-nodes document)
          (%splice-node-vector old start end nodes))
    (when structural-p
      (note-document-structure-edit document))))

(defun %edit-position (document position)
  "Answer (VALUES INDEX OFFSET) for POSITION, folding a run end onto the next gap.

Signals DOCUMENT-BOUNDARY-ERROR when POSITION is outside the node vector, points
into a non-text node, or carries a nested path.  The legality test is the one
gap validator (`DOCUMENT-POSITION-VALID-P'); the extra rule here is that the
edit primitives splice the top-level vector, so a nested path is rejected until
CM3 T4 makes `DOCUMENT-REPLACE' path-aware (2026-11-29 LR2.5)."
  (let* ((path (document-position-path position))
         (index (document-position-index position))
         (offset (document-position-offset position)))
    (unless (= 1 (length path))
      (error 'document-boundary-error :document document :position position))
    (unless (document-position-valid-p document position)
      (error 'document-boundary-error :document document :position position))
    (cond
      ((= index (document-node-count document)) (values index 0))
      ((zerop offset) (values index 0))
      (t
       (let* ((node (document-node-at document index))
              (length (length (node-text node))))
         (if (= offset length)
             (values (1+ index) 0)
             (values index offset)))))))

(defun %shift-top-path (position delta)
  "POSITION with its top-level component shifted by DELTA; deeper path kept."
  (let ((path (document-position-path position)))
    (make-document-position-path
     (let ((copy (copy-seq path)))
       (setf (aref copy 0) (+ (aref copy 0) delta))
       copy)
     (document-position-offset position))))

(defun %run-insert-endpoint (index offset position advance
                             &key (inserted-length 0) (node-delta 0))
  "POSITION after inserting text at (INDEX, OFFSET) of a run.

NODE-DELTA is how many nodes the insertion adds to the vector: 1 + the number of
inserted nodes when the run is split, 0 when the text is merged into the same
run.  INSERTED-LENGTH is the number of characters merged in the 0-delta case.

The endpoint rule itself is INSERTION-ENDPOINT-ADVANCES-P: text inserted at a
span's start stays outside (start advances), at its end stays outside (end does
not advance), and strictly inside is covered.  This one function is the only
run-offset insertion rule; the merge and split paths differ only by node-delta."
  (let* ((path (document-position-path position))
         (position-index (document-position-index position))
         (position-offset (document-position-offset position)))
    (cond
      ;; DP1.2：嵌套注解只随它所在的顶层节点整体平移，路径的其余段原样保留。
      ((> (length path) 1)
       (cond
         ((< position-index index) position)
         ((> position-index index)
          (if (plusp node-delta)
              (%shift-top-path position node-delta)
              position))
         ;; 插入的 run 是顶层 text-run，注解不可能落在它内部；同顶层就原样。
         (t position)))
      ((< position-index index) position)
      ((> position-index index)
       (if (plusp node-delta)
           (make-document-position (+ position-index node-delta) position-offset)
           position))
      ((not (insertion-endpoint-advances-p position-offset offset advance))
       position)
      ((zerop node-delta)
       (make-document-position position-index
                               (+ position-offset inserted-length)))
      ((> position-offset offset)
       (make-document-position (+ index node-delta)
                               (- position-offset offset)))
      (t
       (make-document-position (+ index node-delta) 0)))))

(defun %run-delete-endpoint (start-index start-offset end-index end-offset
                             replacement-count position)
  "POSITION 在删除一段之后的版本。

同一 run 内删除（START-INDEX = END-INDEX）与跨 run 删除（END-INDEX > START-INDEX）
分开算：前者保留 prefix 与 suffix 的相对偏移，后者把中间节点与两端被删的片段并到
替换后的起点。REPLACEMENT-COUNT 是替换后新节点数（0 = 整段删掉）。

DP1.2：嵌套注解（路径多于一层）只看**顶层**节点：被删区间覆盖的块整块删掉时注解
一起消失，否则随顶层下标平移，路径其余段原样保留。
"
  (let ((path (document-position-path position))
        (position-index (document-position-index position))
        (position-offset (document-position-offset position)))
    (cond
      ((> (length path) 1)
       (let ((last-index (if (plusp end-offset) end-index (1- end-index))))
         (cond
           ((< position-index start-index) position)
           ((> position-index last-index)
            (%shift-top-path
             position (- (- (1+ last-index) start-index replacement-count))))
           ;; 注解落在被删的顶层块里：块已不存在，注解一起消失。
           ((> last-index start-index) nil)
           ((or (plusp start-offset) (plusp end-offset)) nil)
           (t (%shift-top-path position (- replacement-count 1))))))
      ((= start-index end-index)
       (cond
         ((< position-index start-index) position)
         ((> position-index start-index)
          (if (plusp replacement-count)
              position
              (make-document-position (1- position-index) position-offset)))
         ((<= position-offset start-offset) position)
         ((>= position-offset end-offset)
          (if (plusp replacement-count)
              (make-document-position
               start-index (- position-offset (- end-offset start-offset)))
              (make-document-position start-index 0)))
         (t (make-document-position start-index start-offset))))
      (t
       (let* ((last-index (if (plusp end-offset) end-index (1- end-index)))
              (prefix-p (plusp start-offset))
              (suffix-index (if prefix-p (1+ start-index) start-index)))
         (cond
           ((< position-index start-index) position)
           ((> position-index last-index)
            (make-document-position
             (- position-index (- (1+ last-index) start-index replacement-count))
             position-offset))
           ((and (= position-index start-index)
                 prefix-p
                 (<= position-offset start-offset))
            position)
           ((and (= position-index end-index)
                 (plusp end-offset)
                 (>= position-offset end-offset))
            (make-document-position
             suffix-index (- position-offset end-offset)))
           (t (make-document-position start-index start-offset))))))))

(defun %canonical-annotation-position (document position)
  "把注解端点折成规范位置：text-run 末尾写成下一个节点的 offset 0。

注解不经过 %CANONICAL-DOCUMENT-POSITION，插入/删除后很容易留下 `offset = run
长度` 这种写法。同一个缝隙两种写法会让 FRAGMENT 切片（要求 offset < 长度）与
position< 比较出错，所以写回前统一折一次。"
  (let ((index (document-position-index position))
        (offset (document-position-offset position))
        (count (length (%simple-nodes document))))
    (cond
      ((>= index count) (make-document-position count 0))
      ((and (typep (aref (%simple-nodes document) index) 'text-run)
            (>= offset (length (node-text (aref (%simple-nodes document) index)))))
       (make-document-position (1+ index) 0))
      (t position))))

(defun %remap-run-annotations (document start-mapper end-mapper)
  "Rebuild DOCUMENT's annotations with START-MAPPER / END-MAPPER and canonicalize.

这条是**唯一**的注解重映射规则：普通 run 内插入/删除与块替换
（`DOCUMENT-SWAP-NODE :REMAP-ANNOTATIONS`）都走这里；offset 算术只存在于
position 映射函数（`%RUN-INSERT-ENDPOINT` / `%RUN-DELETE-ENDPOINT` /
`MAKE-BLOCK-EDIT-ANNOTATION-MAPPER`）里，不再有第二份 annotation -> annotation
平移。"
  (map-document-annotations
   document
   (lambda (annotation)
     ;; Mapper may answer NIL for an endpoint whose container was rebuilt: the
     ;; edited text is gone, so the annotation is dropped instead of surviving
     ;; with a stale index (MAKE-BLOCK-SPAN-ANNOTATION-MAPPER does this).
     (let ((new-start (funcall start-mapper (annotation-start annotation)))
           (new-end (funcall end-mapper (annotation-end annotation))))
       (when (and new-start new-end)
         (let ((start (%canonical-annotation-position document new-start))
               (end (%canonical-annotation-position document new-end)))
           (when (position< start end)
             (make-annotation start end (annotation-attributes annotation)))))))))

(defun document-remap-annotations (document mapper)
  "把 DOCUMENT 的全部注解端点过一遍 MAPPER（position -> position）。

块替换用同一条规则（两端用同一个 MAPPER）；返回值仍是 DOCUMENT。"
  (%remap-run-annotations document mapper mapper))

(defun %run-merge-insert-p (node nodes)
  "NODE 与 NODES 都是无属性纯文字时可以原地合并成一个 run。

合并只对普通正文成立：带属性（粗体/行内代码/源码区间）或行内对象的 run 仍按
prefix + NODES + suffix 拆开，保留对象/属性的语义（O1，2026-12-04）。
"
  (and (typep node 'text-run)
       (null (node-attributes node))
       (plusp (length nodes))
       (every (lambda (inserted)
                (and (eq (node-kind inserted) :text)
                     (null (node-attributes inserted))))
              nodes)))

(defun %run-merged-insert-text (nodes)
  "NODES 的纯文字拼接（%RUN-MERGE-INSERT-P 为真时用）；NODES 是列表或向量。"
  (with-output-to-string (out)
    (map nil (lambda (node) (write-string (node-text node) out)) nodes)))

(defun %simple-insert-in-run (document index offset nodes)
  "Insert NODES inside the text run at INDEX (0 < OFFSET < run length).

A plain-text insertion into a plain run is merged back into that single run: the
node count does not change, so paragraphs below keep their BASE and the
paragraph cache still hits (O1, 2026-12-04).  Runs with attributes or inserted
inline objects keep the prefix/NODES/suffix slicing.  Either way the edit is one
replace of the whole run, so undo restores the original single node, and the
answer is the position after the inserted text."
  (let* ((old (%simple-nodes document))
         (node (aref old index))
         (text (node-text node))
         (attributes (node-attributes node)))
    (if (%run-merge-insert-p node nodes)
        (let* ((inserted (%run-merged-insert-text nodes))
               (inserted-length (length inserted))
               (merged (make-text-run
                        (concatenate 'string
                                     (subseq text 0 offset)
                                     inserted
                                     (subseq text offset)))))
          (with-document-edit (document)
            (%simple-splice-at document index (1+ index) (vector merged))
            (%remap-run-annotations
             document
             (lambda (position)
               (%run-insert-endpoint index offset position t
                                     :inserted-length inserted-length))
             (lambda (position)
               (%run-insert-endpoint index offset position nil
                                     :inserted-length inserted-length)))
            (document-note-edit
             document
             (make-document-edit :kind :replace
                                 :start index
                                 :end (1+ index)
                                 :nodes (list merged)
                                 :removed (list node)))
            (make-document-position index (+ offset inserted-length))))
        (let* ((prefix (make-text-run (subseq text 0 offset) :attributes attributes))
               (suffix (make-text-run (subseq text offset) :attributes attributes))
               (replacement (concatenate 'vector (vector prefix) nodes (vector suffix)))
               (count (length nodes)))
          (with-document-edit (document)
            (%simple-splice-at document index (1+ index) replacement)
            (%remap-run-annotations
             document
             (lambda (position)
               (%run-insert-endpoint index offset position t
                                     :node-delta (1+ count)))
             (lambda (position)
               (%run-insert-endpoint index offset position nil
                                     :node-delta (1+ count))))
            (document-note-edit
             document
             (make-document-edit :kind :replace
                                 :start index
                                 :end (1+ index)
                                 :nodes (coerce replacement 'list)
                                 :removed (list node)))
            (make-document-position (+ index 1 count) 0))))))

(defun %simple-delete-in-run (document index start-offset end-offset)
  "Delete a slice inside one text run and answer the deletion point.

The surviving prefix/suffix become the run's new text (the run is dropped when
nothing is left); the edit is one replace so undo restores the single node."
  (let* ((old (%simple-nodes document))
         (node (aref old index))
         (text (node-text node))
         (new-text (concatenate 'string
                                (subseq text 0 start-offset)
                                (subseq text end-offset)))
         (replacement (if (zerop (length new-text))
                          #()
                          (vector (make-text-run
                                   new-text
                                   :attributes (node-attributes node))))))
    (with-document-edit (document)
      (%simple-splice-at document index (1+ index) replacement)
      (%remap-run-annotations
       document
       (lambda (position)
         (%run-delete-endpoint index start-offset index end-offset
                               (length replacement) position))
       (lambda (position)
         (%run-delete-endpoint index start-offset index end-offset
                               (length replacement) position)))
      (document-note-edit
       document
       (make-document-edit :kind :replace
                           :start index
                           :end (1+ index)
                           :nodes (coerce replacement 'list)
                           :removed (list node)))
      (make-document-position index start-offset))))

(defun %simple-delete-across-runs (document start-index start-offset
                                            end-index end-offset)
  "Delete from (START-INDEX, START-OFFSET) to (END-INDEX, END-OFFSET).

The first run keeps its prefix, the last run keeps its suffix, and everything
between is removed.  One replace edit, so undo puts all of it back at once."
  (let* ((old (%simple-nodes document))
         (last-index (if (plusp end-offset) end-index (1- end-index)))
         (start-node (aref old start-index))
         (prefix (when (plusp start-offset)
                   (make-text-run (subseq (node-text start-node) 0 start-offset)
                                  :attributes (node-attributes start-node))))
         (end-node (and (plusp end-offset) (aref old end-index)))
         (suffix (when end-node
                   (make-text-run (subseq (node-text end-node) end-offset)
                                  :attributes (node-attributes end-node))))
         (replacement (remove nil (list prefix suffix)))
         (removed (coerce (subseq old start-index (1+ last-index)) 'list)))
    (with-document-edit (document)
      (%simple-splice-at document start-index (1+ last-index)
                         (coerce replacement 'vector))
      (%remap-run-annotations
       document
       (lambda (position)
         (%run-delete-endpoint start-index start-offset end-index end-offset
                               (length replacement) position))
       (lambda (position)
         (%run-delete-endpoint start-index start-offset end-index end-offset
                               (length replacement) position)))
      (document-note-edit
       document
       (make-document-edit :kind :replace
                           :start start-index
                           :end (1+ last-index)
                           :nodes (coerce replacement 'list)
                           :removed removed))
      (make-document-position start-index start-offset))))

(defun %simple-delete-span (document start-index start-offset end-index end-offset)
  "Delete the text between two resolved positions, keeping the outer slices."
  (if (= start-index end-index)
      (%simple-delete-in-run document start-index start-offset end-offset)
      (%simple-delete-across-runs document start-index start-offset
                                  end-index end-offset)))

;;; ---------------------------------------------------------------------------
;;; Editing (transactional)
;;; ---------------------------------------------------------------------------

(defun %simple-insert-resolved (document index offset new)
  "Insert the vector NEW at the resolved (INDEX, OFFSET), answering the new position.

Runs inside the document layer only: it never re-enters the public generic, so a
TEXT-DOCUMENT's line-aware INSERT (which turns object insertion into a replace)
cannot recurse through here."
  (if (zerop offset)
      (with-document-edit (document)
        (%simple-insert-at document index new)
        (document-note-edit
         document
         (make-document-edit :kind :insert
                             :start index
                             :end (+ index (length new))
                             :nodes (coerce new 'list)))
        (make-document-position (+ index (length new)) 0))
      (%simple-insert-in-run document index offset new)))

(defmethod document-insert ((document simple-document) position nodes)
  "Insert NODES at POSITION, which may point inside a text run.

Inserting inside a run slices it into prefix/suffix and treats the whole run as
one replace, so undo restores the original node shape.  Annotations move as
ANNOTATION-MAPPING says: text inserted inside a span joins it, text inserted at
either end stays outside.

The edit is one transaction (one revision, one listener call, one undo step)
even when the caller did not open one.  Inserting no nodes is a no-op: it opens
no transaction, so it neither pollutes undo nor clears redo."
  (when (> (length (document-position-path position)) 1)
    (return-from document-insert
      (%nested-replace document
                       (make-document-range position position)
                       (normalize-document-nodes nodes))))
  (multiple-value-bind (index offset) (%edit-position document position)
    (let ((new (coerce (normalize-document-nodes nodes) 'vector)))
      (cond
        ((zerop (length new))
         (make-document-position index offset))
        (t
         (%simple-insert-resolved document index offset new))))))

(defun %simple-document-delete-range (document range)
  "Delete RANGE from DOCUMENT; any internal endpoints are already staged."
  (when (%nested-range-p range)
    (return-from %simple-document-delete-range
      (%nested-replace document range '())))
  (multiple-value-bind (start-index start-offset)
      (%edit-position document (document-range-start range))
    (multiple-value-bind (end-index end-offset)
        (%edit-position document (document-range-end range))
      (when (or (> start-index end-index)
                (and (= start-index end-index)
                     (> start-offset end-offset)))
        (error 'document-boundary-error
               :document document :position (document-range-start range)))
      (cond
        ((and (= start-index end-index) (= start-offset end-offset))
         (make-document-position start-index start-offset))
        ((and (zerop start-offset) (zerop end-offset))
         (with-document-edit (document)
           (let ((removed (%simple-delete-at document start-index end-index)))
             (document-note-edit
              document
              (make-document-edit :kind :delete
                                  :start start-index
                                  :end end-index
                                  :removed (coerce removed 'list)))
             (make-document-position start-index 0))))
        (t
         (%simple-delete-span document start-index start-offset
                              end-index end-offset))))))

(defmethod document-delete ((document simple-document) range)
  "Delete the nodes and text-run slices covered by RANGE.

The endpoints may point inside text runs.  A whole-node range keeps the plain
node delete; a range that touches a run's interior replaces the affected nodes
with the surviving prefix/suffix and remaps annotations with the run-aware rule.
An empty range is a no-op: no transaction, no revision, no undo step."
  (if (%document-internal-staging-range-p document range)
      (with-document-edit (document)
        (%simple-document-delete-range
         document (document-resolve-internal-range document range)))
      (%simple-document-delete-range document range)))

(defun %simple-document-replace-range (document range nodes)
  "Replace RANGE with NODES; any internal endpoints are already staged."
  (when (%nested-range-p range)
    (return-from %simple-document-replace-range
      (%nested-replace document range (normalize-document-nodes nodes))))
  (multiple-value-bind (start-index start-offset)
      (%edit-position document (document-range-start range))
    (multiple-value-bind (end-index end-offset)
        (%edit-position document (document-range-end range))
      (when (or (> start-index end-index)
                (and (= start-index end-index)
                     (> start-offset end-offset)))
        (error 'document-boundary-error
               :document document :position (document-range-start range)))
      (let ((new (coerce (normalize-document-nodes nodes) 'vector)))
        (cond
          ((and (= start-index end-index) (= start-offset end-offset)
                (zerop (length new)))
           (make-document-position start-index start-offset))
          ((and (= start-index end-index) (= start-offset end-offset))
           (%simple-insert-resolved document start-index start-offset new))
          (t
           (with-document-edit (document)
             (let ((position
                     (if (and (zerop start-offset) (zerop end-offset))
                         (with-document-edit (document)
                           (let ((removed (%simple-delete-at
                                           document start-index end-index)))
                             (document-note-edit
                              document
                              (make-document-edit
                               :kind :delete
                               :start start-index
                               :end end-index
                               :removed (coerce removed 'list)))
                             (make-document-position start-index 0)))
                         (%simple-delete-span document start-index start-offset
                                              end-index end-offset))))
               (if (zerop (length new))
                   position
                   (multiple-value-bind (index offset)
                       (%edit-position document position)
                     (%simple-insert-resolved document index offset new)))))))))))

(defmethod document-replace ((document simple-document) range nodes)
  "Replace RANGE with NODES; the endpoints may point inside text runs.

The nodes are spliced with the document-layer primitives (never by re-entering
the public INSERT/DELETE generics: a TEXT-DOCUMENT's INSERT turns object
insertion into a replace, which would recurse).  Annotations map through the
deletion and then through the insertion -- the same order a region replacement
in the buffer applies them -- and both edits land in one transaction, so undo is
one step.

Replacing an empty range with no nodes is a no-op, with no transaction and no
history."
  (if (%document-internal-staging-range-p document range)
      (with-document-edit (document)
        (%simple-document-replace-range
         document (document-resolve-internal-range document range) nodes))
      (%simple-document-replace-range document range nodes)))

;;; ---------------------------------------------------------------------------
;;; CM3 T4: nested replace (any depth, same container)
;;; ---------------------------------------------------------------------------
;;;
;;; 根级 replace 只 splice 顶层向量；块内的范围（`#(块 … 孩子)`）以前要由会话层
;;; 自己克隆祖先链、再 DOCUMENT-SWAP-NODE。这里把同一件事收进 document 层：
;;;
;;;   * 两端必须同容器（父路径完全相同）；跨容器是结构命令（合并块），不猜；
;;;   * 端点可以落在容器孩子的 run 内，端点处拆 prefix/suffix；
;;;   * 重建容器 → 沿祖先链重建到顶层 → 一次 DOCUMENT-SWAP-NODE（撤销仍是一条
;;;     顶层 :replace，复用事务/撤销）；
;;;   * 注解按「同一容器内先删后插」映射：前缀/后面的偏移平移，被删段里的端点
;;;     折到插入点；块内其它层的注解原样保留。
;;;
;;; text-buffer / text-document 没有块，嵌套路径在这里显式报 boundary error。

(defun %position-parent-path (position)
  (let ((path (eikonal.document:document-position-path position)))
    (and (> (length path) 1)
         (subseq path 0 (1- (length path))))))

(defun %nested-range-p (range)
  (or (> (length (document-position-path (document-range-start range))) 1)
      (> (length (document-position-path (document-range-end range))) 1)))

(defun %splice-child-list (children start end replacement)
  "CHILDREN 的 START..END 换成 REPLACEMENT（列表）。"
  (append (subseq children 0 start)
          replacement
          (subseq children end)))

(defun %rebuild-ancestor (document parent-path new-container)
  "Wrap NEW-CONTAINER back up to the root; answer (values TOP-INDEX TOP-NODE)."
  (let ((node new-container)
        (path parent-path))
    (loop while (> (length path) 1)
          do (let* ((parent-path (subseq path 0 (1- (length path))))
                    (parent (eikonal.document:document-node-at-path
                             document parent-path))
                    (slot (aref path (1- (length path))))
                    (children (eikonal.document:node-children parent)))
               (setf node (eikonal.document:make-block
                           (eikonal.document:node-block-kind parent)
                           (%splice-child-list children slot (1+ slot)
                                               (list node))
                           :attributes (eikonal.document:node-attributes parent))
                     path parent-path)))
    (values (aref path 0) node)))

(defun %map-nested-direct-child (position parent-path parent-length from to
                                 start-offset end-offset insert-slot delta
                                 prefix-p replacement-count)
  "Map a position that names a child of the edited container (path P ++ [slot])."
  (let ((path (document-position-path position))
        (slot (aref (document-position-path position) parent-length))
        (offset (document-position-offset position)))
    (cond
      ((< slot from) position)
      ((and prefix-p (= slot from) (< offset start-offset)) position)
      ((and (= slot to) (>= offset end-offset))
       ;; A position at/after the end boundary is outside the removed range even
       ;; when the end was a node boundary (SUFFIX-P false); the next child is
       ;; preserved and moves past any replacement nodes.
       (let ((new-path (copy-seq path)))
         (setf (aref new-path (1- (length new-path)))
               (+ insert-slot replacement-count))
         (eikonal.document:make-document-position-path
          new-path (max 0 (- offset end-offset))
          (document-position-internal position))))
      ((> slot to)
       (let ((new-path (copy-seq path)))
         (incf (aref new-path (1- (length new-path))) delta)
         (eikonal.document:make-document-position-path
          new-path offset (document-position-internal position))))
      (t
       (eikonal.document:make-document-position-path
        (concatenate 'simple-vector parent-path (vector insert-slot)) 0)))))

(defun %map-nested-descendant (position parent-path parent-length from to
                               insert-slot delta)
  "Map a position deeper than a direct child of the edited container."
  (let* ((path (document-position-path position))
         (slot (aref path parent-length)))
    (cond
      ((< slot from) position)
      ((< slot to)
       (eikonal.document:make-document-position-path
        (concatenate 'simple-vector parent-path (vector insert-slot)) 0))
      ((>= slot to)
       ;; Descendants of the first preserved child after the range move with it.
       ;; An end boundary inside a run cannot have descendants (runs are leaves).
       (let ((new-path (copy-seq path)))
         (incf (aref new-path parent-length) delta)
         (eikonal.document:make-document-position-path
          new-path (document-position-offset position)
          (document-position-internal position))))
      (t position))))

(defun %nested-replace-mapper (parent-path from to start-offset end-offset
                               insert-slot removed-count replacement-count
                               prefix-p suffix-p)
  "Annotation mapper for one nested replace (same container).

Coordinates: a position in the container's children has path P ++ [slot]; a run
interior adds an offset.  Local delete-then-insert rules:
  * before FROM, or inside the surviving prefix: unchanged;
  * inside the removed children/text: the insertion gap;
  * the surviving suffix keeps its slot, offset shifted by END-OFFSET;
  * children after the removed range shift by (replacement - removed)."
  (let ((parent-length (length parent-path))
        (delta (+ replacement-count
                  (if prefix-p 1 0)
                  (if suffix-p 1 0)
                  (- removed-count))))
    (lambda (position)
      (let* ((path (document-position-path position))
             (depth (length path)))
        (cond
          ((or (< depth (1+ parent-length))
               (not (equalp (subseq path 0 parent-length) parent-path)))
           position)
          ((= depth (1+ parent-length))
           (%map-nested-direct-child position parent-path parent-length from to
                                     start-offset end-offset insert-slot delta
                                     prefix-p replacement-count))
          (t
           (%map-nested-descendant position parent-path parent-length from to
                                   insert-slot delta)))))))

(defun %nested-replace (document range nodes)
  "Replace a same-container nested RANGE with NODES; answer the gap after NODES.

The container is rebuilt from its children; the ancestors are cloned so only one
top-level node is swapped (one undo step).  Signals DOCUMENT-BOUNDARY-ERROR for
cross-container or invalid ranges."
  (let* ((raw-start (document-range-start range))
         (raw-end (document-range-end range)))
    (unless (and (eikonal.document:document-position-valid-p document raw-start)
                 (eikonal.document:document-position-valid-p document raw-end))
      (error 'document-boundary-error :document document :position raw-start))
    (let* ((start (eikonal.document:document-position-canonical document raw-start))
           (end (eikonal.document:document-position-canonical document raw-end))
           (start-path (document-position-path start))
           (end-path (document-position-path end))
           (parent-path (%position-parent-path start)))
      (unless (and parent-path
                   (= (length start-path) (length end-path))
                   (equalp parent-path (%position-parent-path end)))
        (error 'document-boundary-error :document document :position raw-start))
      (unless (eikonal.document:position<= start end)
        (error 'document-boundary-error :document document :position raw-start))
      (let* ((container (eikonal.document:document-node-at-path document parent-path))
             (children (and container (eikonal.document:node-children container)))
             (from (aref start-path (1- (length start-path))))
             (to (aref end-path (1- (length end-path))))
             (start-offset (document-position-offset start))
             (end-offset (document-position-offset end))
             (prefix-p (plusp start-offset))
             (suffix-p (plusp end-offset))
             (prefix-node (and prefix-p (nth from children)))
             (suffix-node (and suffix-p (nth to children))))
        (when (and container
                   (eq (eikonal.document:node-block-kind container) :table-cell))
          (eikonal.document::%validate-table-cell-children nodes))
        (unless (and container
                     (typep container 'eikonal.document:block))
          (error 'document-boundary-error :document document :position raw-start))
        (unless (and (or (not prefix-p)
                         (and prefix-node
                              (eq (eikonal.document:node-kind prefix-node) :text)))
                     (or (not suffix-p)
                         (and suffix-node
                              (eq (eikonal.document:node-kind suffix-node) :text))))
          (error 'document-boundary-error :document document :position raw-start))
        (let* ((end-exclusive (if suffix-p (1+ to) to))
               (removed-count (- end-exclusive from))
               (insert-slot (if prefix-p (1+ from) from))
               (replacement (coerce (normalize-document-nodes nodes) 'vector))
               (replacement-count (length replacement))
               (prefix-text (and prefix-p
                                 (subseq (eikonal.document:node-text prefix-node)
                                         0 (min start-offset
                                                (length (eikonal.document:node-text
                                                         prefix-node))))))
               (suffix-text (and suffix-p
                                 (subseq (eikonal.document:node-text suffix-node)
                                         (min end-offset
                                              (length (eikonal.document:node-text
                                                       suffix-node))))))
               (pieces (append
                        (when prefix-p
                          (list (eikonal.document:make-text-run
                                 prefix-text
                                 :attributes (eikonal.document:node-attributes
                                              prefix-node))))
                        (coerce replacement 'list)
                        (when suffix-p
                          (list (eikonal.document:make-text-run
                                 suffix-text
                                 :attributes (eikonal.document:node-attributes
                                              suffix-node))))))
               (new-children (%splice-child-list children from end-exclusive pieces))
               (new-container (eikonal.document:make-block
                               (eikonal.document:node-block-kind container)
                               new-children
                               :attributes (eikonal.document:node-attributes
                                            container))))
          (multiple-value-bind (top-index top-node)
              (%rebuild-ancestor document parent-path new-container)
            (eikonal.document:document-swap-node
             document top-index top-node
             :remap-annotations
             (%nested-replace-mapper parent-path from to start-offset end-offset
                                     insert-slot removed-count replacement-count
                                     prefix-p suffix-p))
            (eikonal.document:make-document-position-path
             (concatenate 'simple-vector parent-path
                          (vector (+ insert-slot replacement-count)))
             0)))))))
