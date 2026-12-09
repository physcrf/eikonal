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
  (setf (%simple-nodes document)
        (%splice-node-vector (%simple-nodes document) start end nodes)))

(defun %edit-position (document position)
  "Answer (VALUES INDEX OFFSET) for POSITION, folding a run end onto the next gap.

Signals DOCUMENT-BOUNDARY-ERROR when POSITION is outside the node vector, points
into a non-text node, or carries a nested path.  Nested paths address block
interiors in the read protocol, but the edit primitives below splice the
top-level node vector; accepting one here would silently edit the wrong node
(2026-11-29 LR2.5).  Implement path-aware editing before lifting this rejection."
  (let* ((nodes (%simple-nodes document))
         (count (length nodes))
         (index (document-position-index position))
         (offset (document-position-offset position)))
    (unless (= 1 (length (document-position-path position)))
      (error 'document-boundary-error :document document :position position))
    (unless (and (integerp index) (integerp offset) (not (minusp offset)))
      (error 'document-boundary-error :document document :position position))
    (cond
      ((> index count)
       (error 'document-boundary-error :document document :position position))
      ((= index count)
       (if (plusp offset)
           (error 'document-boundary-error :document document :position position)
           (values index 0)))
      ((zerop offset) (values index 0))
      (t
       (let* ((node (aref nodes index))
              (length (and (typep node 'text-run)
                           (length (node-text node)))))
         (unless length
           (error 'document-boundary-error :document document :position position))
         (cond ((> offset length)
                (error 'document-boundary-error :document document :position position))
               ((= offset length) (values (1+ index) 0))
               (t (values index offset))))))))

(defun %shift-top-path (position delta)
  "POSITION with its top-level component shifted by DELTA; deeper path kept."
  (let ((path (document-position-path position)))
    (make-document-position-path
     (let ((copy (copy-seq path)))
       (setf (aref copy 0) (+ (aref copy 0) delta))
       copy)
     (document-position-offset position))))

(defun %run-merge-insert-endpoint (index offset inserted-length position advance)
  "POSITION after INSERTED-LENGTH characters were merged into run INDEX at OFFSET.

The node count does not change (plain text is merged back into the same run), so
only positions inside that root run move; nested annotations keep their paths."
  (let ((path (document-position-path position)))
    (if (> (length path) 1)
        position
        (let ((position-index (document-position-index position))
              (position-offset (document-position-offset position)))
          (cond
            ((/= position-index index) position)
            ((< position-offset offset) position)
            ((or (and (= position-offset offset) (not advance))
                 (<= position-offset offset))
             position)
            (t (make-document-position
                index (+ position-offset inserted-length))))))))

(defun %run-insert-endpoint (index offset inserted-count position advance)
  "POSITION 在「(INDEX, OFFSET) 处插入 INSERTED-COUNT 个节点」之后的位置。

插入把 run 拆成 prefix + NODES + suffix，节点数从 1 变成 INSERTED-COUNT + 2，
所以这个 run **之后**的位置整体后移 INSERTED-COUNT + 1。ADVANCE 为真表示这是
span 的起点（插在起点上的内容算在 span 外，起点后移）；为假表示终点（终点停在
原处，不把插入内容并进来）。"
  (let* ((path (document-position-path position))
         (position-index (document-position-index position))
         (position-offset (document-position-offset position))
         (delta (1+ inserted-count)))
    (cond
      ;; DP1.2：嵌套注解只随它所在的顶层节点整体平移，路径的其余段原样保留。
      ((> (length path) 1)
       (cond
         ((< position-index index) position)
         ((> position-index index) (%shift-top-path position delta))
         ;; 插入的 run 是顶层 text-run，注解不可能落在它内部；同顶层就原样。
         (t position)))
      ((< position-index index) position)
      ((> position-index index)
       (make-document-position (+ position-index delta) position-offset))
      ((or (< position-offset offset)
           (and (= position-offset offset) (not advance)))
       position)
      (t
       (if (> position-offset offset)
           (make-document-position
            (+ index 1 inserted-count) (- position-offset offset))
           (make-document-position (+ index 1 inserted-count) 0))))))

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

(defun %run-merge-insert-endpoint (index offset inserted-length position advance)
  "POSITION 在「往 INDEX 的 run 内 OFFSET 处并入 INSERTED-LENGTH 个字符」之后的位置。

合并保持节点数不变，所以 run 之后的位置不移动；只有同一个 run 里 offset 之后的
内容后移。ADVANCE 的语义与 %RUN-INSERT-ENDPOINT 相同：起点把插入内容算在外面，
终点停在插入内容之前。
"
  (let ((position-index (document-position-index position))
        (position-offset (document-position-offset position)))
    (cond
      ((/= position-index index) position)
      ((< position-offset offset) position)
      ((> position-offset offset)
       (make-document-position position-index
                               (+ position-offset inserted-length)))
      (advance
       (make-document-position position-index
                               (+ position-offset inserted-length)))
      (t position))))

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
               (%run-merge-insert-endpoint index offset inserted-length
                                           position t))
             (lambda (position)
               (%run-merge-insert-endpoint index offset inserted-length
                                           position nil)))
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
               (%run-insert-endpoint index offset count position t))
             (lambda (position)
               (%run-insert-endpoint index offset count position nil)))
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
  (multiple-value-bind (index offset) (%edit-position document position)
    (let ((new (coerce (normalize-document-nodes nodes) 'vector)))
      (cond
        ((zerop (length new))
         (make-document-position index offset))
        (t
         (%simple-insert-resolved document index offset new))))))

(defmethod document-delete ((document simple-document) range)
  "Delete the nodes and text-run slices covered by RANGE.

The endpoints may point inside text runs.  A whole-node range keeps the plain
node delete; a range that touches a run's interior replaces the affected nodes
with the surviving prefix/suffix and remaps annotations with the run-aware rule.
An empty range is a no-op: no transaction, no revision, no undo step."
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
