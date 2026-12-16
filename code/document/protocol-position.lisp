;;; 位置/范围与编辑后的映射。
;;; 节点协议见 PROTOCOL.LISP / PROTOCOL-NODES.LISP。
;;;
;;; UD1 Stage 1：位置 = **路径 + 偏移**。路径是子节点下标链：
;;;   * 顶层 text-run 是长度 1 的路径 `#(index)`，与旧扁平位置一一对应；
;;;   * 块里的位置是 `#(块 行 单元格 text-run)`，偏移只对 text-run 有意义；
;;;   * `DOCUMENT-POSITION-INDEX` 仍是**根层**访问器（旧调用点不动）；
;;;     嵌套位置用 `DOCUMENT-POSITION-PATH` / `DOCUMENT-NODE-AT-PATH`。
;;;   * 行内对象位置还可带可选的 `INTERNAL` 向量（对象内部坐标）；core 只把它纳入
;;;     相等/排序，不解释段含义。
;;;
;;; 排序按路径字典序（祖先在子孙之前）；插入/删除映射按「编辑所在层」调整路径：
;;; 更深的位置只在祖先被删时折叠到删除起点。
(cl:in-package #:eikonal.document)

;;; ---------------------------------------------------------------------------
;;; Positions and ranges
;;; ---------------------------------------------------------------------------

(defstruct (document-position
             (:constructor %make-document-position (path offset &optional internal))
             (:copier nil))
  ;; 路径永远是 simple-vector；不要原地改它（构造器会拷一份）。
  (path #(0) :type simple-vector)
  (offset 0 :type (integer 0 *))
  ;; 行内对象内部坐标（可选）。CORE 只把它当成可比较的整数向量，不理解段含义；
  ;; 行内对象（公式）自己解释。没有它时位置仍是“节点 + 字符偏移”。
  (internal nil))

(defun %check-position-internal (internal)
  (when internal
    (unless (and (vectorp internal)
                 (every (lambda (item) (and (integerp item) (not (minusp item))))
                        internal))
      (error "document-position 的 internal 必须是非负整数向量或 NIL：~s"
             internal)))
  internal)

(defun make-document-position (index &optional (offset 0) internal)
  "扁平位置：顶层第 INDEX 个节点里的第 OFFSET 个字符；路径是 `#(INDEX)`。

INTERNAL 是行内对象自己的坐标（可选，非负整数向量）；CORE 不解释它，只参与
相等/排序，供对象在“节点 + 字符”之外表达内部位置。
旧调用点（Stage 1 之前的所有代码）继续用它，行为不变。"
  (check-type index (integer 0 *))
  (check-type offset (integer 0 *))
  (%make-document-position (vector index) offset
                           (%check-position-internal internal)))

(defun make-document-position-path (path &optional (offset 0) internal)
  "路径位置：PATH 是子节点下标向量（非空），OFFSET 是叶节点内的字符偏移。

`#(2)` 等价于 `(MAKE-DOCUMENT-POSITION 2 OFFSET)`；`#(2 0 1 0)` 指第 2 个节点
（块）→ 第 0 行 → 第 1 格 → 第 0 个 text-run。路径只描述**节点**；块节点的
OFFSET 必须是 0（由调用方 / `DOCUMENT-POSITION-FROM-PATH` 保证）。"
  ;; COERCE 在已经是 simple-vector 时不复制，调用方随后改原向量会改到位置里。
  (let ((copy (copy-seq (coerce path 'simple-vector))))
    (unless (plusp (length copy))
      (error "document-position 的路径不能为空：~s" path))
    (dotimes (depth (length copy))
      (let ((index (aref copy depth)))
        (unless (and (integerp index) (not (minusp index)))
          (error "document-position 路径第 ~d 段不是非负整数：~s" depth path))))
    (check-type offset (integer 0 *))
    (%make-document-position copy offset
                             (%check-position-internal internal))))

(defun document-position-index (position)
  "根层下标（路径第一段）。

嵌套位置的第一段是块下标，拿它去 `DOCUMENT-NODE-AT` 只能取到块本身；要在块内
走，用 `DOCUMENT-POSITION-PATH` 或 `DOCUMENT-NODE-AT-PATH`。"
  (aref (document-position-path position) 0))

(defun document-position-depth (position)
  "路径长度：顶层位置 = 1。"
  (length (document-position-path position)))

(defmethod print-object ((position document-position) stream)
  (print-unreadable-object (position stream :type t)
    (format stream "~{~d~^.~}:~d~@[/~{~d~^.~}~]"
            (coerce (document-position-path position) 'list)
            (document-position-offset position)
            (and (document-position-internal position)
                 (coerce (document-position-internal position) 'list)))))

;;; --- 路径小工具 -------------------------------------------------------------

(defun %path-common-prefix-length (first second)
  (let ((limit (min (length first) (length second))))
    (loop for depth below limit
          while (= (aref first depth) (aref second depth))
          finally (return depth))))

(defun %path-with-component (path depth delta)
  "PATH 的 DEPTH 段加 DELTA，返回新路径（不改原向量）。"
  (let ((copy (copy-seq path)))
    (setf (aref copy depth) (max 0 (+ (aref copy depth) delta)))
    copy))

(defun %position-with-path (position path)
  (%make-document-position path (document-position-offset position)
                           (document-position-internal position)))

;;; --- 比较 -------------------------------------------------------------------

(defun position= (first second)
  "True when FIRST and SECOND have the same **spelling** (path/offset/internal).

This is the hot comparison: it does not canonicalize.  The run-end spelling and
the next gap are the same gap but not `POSITION=`; callers that mean the gap
must use `POSITION-SAME-GAP-P`.  GUI state stores canonical spellings, so
spelling equality is enough there."
  (and (equalp (document-position-path first) (document-position-path second))
       (= (document-position-offset first) (document-position-offset second))
       (equalp (document-position-internal first)
               (document-position-internal second))))

(defun position-same-gap-p (document first second)
  "True when FIRST and SECOND name the same gap in DOCUMENT, ignoring spelling.

Folds both through `DOCUMENT-POSITION-CANONICAL`, so `(run, len)` and the next
gap compare equal.  Use this at API boundaries where two spellings can meet;
keep `POSITION=` for the hot path over already-canonical state."
  (position= (document-position-canonical document first)
             (document-position-canonical document second)))

(defun %path< (first second)
  "路径字典序；一个是另一个的前缀时，短的在前（祖先在子孙之前）。"
  (let ((common (%path-common-prefix-length first second))
        (limit (min (length first) (length second))))
    (cond ((< common limit)
           (< (aref first common) (aref second common)))
          (t (< (length first) (length second))))))

(defun %internal< (first second)
  "Lexicographic order for two optional integer vectors; NIL sorts first."
  (cond
    ((and (null first) (null second)) nil)
    ((null first) t)
    ((null second) nil)
    (t
     (loop for i below (min (length first) (length second))
           for a = (aref first i)
           for b = (aref second i)
           when (/= a b) return (< a b)
           finally (return (< (length first) (length second)))))))

(defun position< (first second)
  "True when FIRST is strictly before SECOND in document order.

路径相同才比偏移与行内坐标；祖先位置在其子孙之前。"
  (let ((first-path (document-position-path first))
        (second-path (document-position-path second)))
    (if (equalp first-path second-path)
        (let ((first-offset (document-position-offset first))
              (second-offset (document-position-offset second)))
          (if (= first-offset second-offset)
              (%internal< (document-position-internal first)
                          (document-position-internal second))
              (< first-offset second-offset)))
        (%path< first-path second-path))))

(defun position<= (first second)
  (or (position= first second) (position< first second)))

(defstruct (document-range
             (:constructor make-document-range (start end)))
  (start nil :type (or null document-position))
  (end nil :type (or null document-position)))

(defmethod print-object ((range document-range) stream)
  (print-unreadable-object (range stream :type t)
    (format stream "~s..~s"
            (document-range-start range)
            (document-range-end range))))

(defun range-empty-p (range)
  "True when RANGE covers no content."
  (let ((start (document-range-start range))
        (end (document-range-end range)))
    (or (null start) (null end) (position<= end start))))

;;; 把位置映射过一次节点编辑。两个函数都按**整节点**编辑：
;;; INSERTION 是新节点插入的那个间隙，RANGE 覆盖被删掉的节点。唯一的语义选择是
;;; 「正好落在编辑点上的位置怎么办」：跟踪 marker 的调用方用 ADVANCE 选
;;; （真 = 走过插入的节点，假 = 留在它们前面）。

(defun insertion-endpoint-advances-p (position-offset insertion-offset advance)
  "Whether an endpoint at POSITION-OFFSET ends up after text inserted at
INSERTION-OFFSET.  ADVANCE is true for a span start and false for a span end:
typing at the start leaves the new text outside, typing inside covers it, and
typing at the end also leaves it outside.  This is the single endpoint rule
shared by node/run annotation mapping and text-buffer's (line, column) mapping."
  (or (> position-offset insertion-offset)
      (and (= position-offset insertion-offset) advance)))

(defun map-position-after-insertion (position insertion node-count &key (advance t))
  "Where POSITION ends up after NODE-COUNT nodes are inserted at INSERTION.

插入发生在 INSERTION 的**父层**、INSERTION 所指数节点之前。路径规则：
  * 位置在插入点的祖先上：不动；
  * 位置就是插入点节点、或在它内部：该节点整体后移 NODE-COUNT（同层偏移 0 且
    ADVANCE 为假时留在原地）；
  * 同层兄弟：只有排在插入点后面的才后移。
"
  (let* ((path (document-position-path position))
         (insert-path (document-position-path insertion))
         (insert-depth (length insert-path))
         (common (%path-common-prefix-length path insert-path)))
    (cond
      ;; 插入点在位置内部（位置是插入点的祖先）：不动。
      ((and (< (length path) insert-depth) (= common (length path)))
       position)
      ;; 位置就是插入点节点或它的子孙：节点整体后移。
      ((and (>= (length path) insert-depth) (>= common insert-depth))
       (if (and (= (length path) insert-depth)
                (not (insertion-endpoint-advances-p
                      (document-position-offset position)
                      (document-position-offset insertion)
                      advance)))
           position
           (%position-with-path
            position
            (%path-with-component path (1- insert-depth) node-count))))
      ;; 同层兄弟：排在插入点后面的后移。
      ((and (>= (length path) insert-depth)
            (= common (1- insert-depth))
            (> (aref path (1- insert-depth))
               (aref insert-path (1- insert-depth))))
       (%position-with-path
        position
        (%path-with-component path (1- insert-depth) node-count)))
      (t position))))

(defun map-position-after-deletion (position range)
  "Where POSITION ends up after RANGE is deleted.

删除的是同一层（RANGE 起点所在层）的连续节点。路径规则：
  * 位置在删除层的祖先上：不动；
  * 位置在删除区间内的节点、或它们的子孙上：折叠到删除起点；
  * 同层兄弟：起点之前的留在原地，终点之后的按删除个数前移。
"
  (let* ((start (document-range-start range))
         (end (document-range-end range))
         (start-path (document-position-path start))
         (end-path (document-position-path end))
         (depth (length start-path))
         (path (document-position-path position))
         (common (%path-common-prefix-length path start-path)))
    (cond
      ;; 位置在删除层之上：不动。
      ((< (length path) depth) position)
      ;; 位置在删除起点节点内部：折叠到删除起点。
      ((>= common depth)
       (%make-document-position start-path 0))
      ;; 同层：按区间判断。
      ((= common (1- depth))
       (let ((index (aref path (1- depth)))
             (start-index (aref start-path (1- depth)))
             (end-index (aref end-path (1- depth))))
         (cond ((< index start-index) position)
               ((>= index end-index)
                (%position-with-path
                 position
                 (%path-with-component path (1- depth)
                                       (- (- end-index start-index)))))
               (t (%make-document-position start-path 0)))))
      ;; 不同子树：不动。
      (t position))))

(defun map-range-after-insertion (range insertion node-count
                                  &key (start-advance nil) (end-advance t))
  "Map RANGE through an insertion of NODE-COUNT nodes at INSERTION.

By default the start stays outside the inserted nodes and the end moves past
them, so an insertion at the start of the range grows it; START-ADVANCE moves
the start past the insertion instead."
  (make-document-range
   (map-position-after-insertion (document-range-start range) insertion
                                 node-count :advance start-advance)
   (map-position-after-insertion (document-range-end range) insertion
                                 node-count :advance end-advance)))

(defun map-range-after-deletion (range deleted)
  "Map RANGE through the deletion of DELETED."
  (make-document-range
   (map-position-after-deletion (document-range-start range) deleted)
   (map-position-after-deletion (document-range-end range) deleted)))

;;; ---------------------------------------------------------------------------
;;; CM3 T1: gap algebra
;;; ---------------------------------------------------------------------------
;;;
;;; 位置是节点树里的**缝隙**。这里把「这个位置合法吗 / 唯一写法是什么 /
;;; 左右下一个缝隙 / 缝隙两边是什么原子」收成一处；表面/编辑器/片段/注解不再
;;; 各写一套边界规则。
;;;
;;; 缝隙的写法（见 documentation/document-model.md §1.1）：
;;;   * 非末段 0 <= ci < count(level i)，末段 0 <= cn <= count(level n)；
;;;   * 末段 cn == count 是「容器尾隙」；
;;;   * offset 只在 cn < count 且第 cn 个孩子是 TEXT-RUN 时有意义。
;;; 规范写法只有一种：run 末尾（offset == len）折叠成下一个缝隙。

(defun document-position-valid-p (document position)
  "True when POSITION is a legal gap of DOCUMENT, at any depth.

This is the single validator: annotations, fragments and the editing entry
points all ask it (CM3 T1).  A container tail gap (last component == child
count, offset 0) is legal."
  (and (typep position 'document-position)
       (let* ((path (document-position-path position))
              (offset (document-position-offset position)))
         (and path (integerp offset) (<= 0 offset)
              (%position-path-valid-p document path offset)))))

(defun %position-path-valid-p (document path offset)
  "Walk PATH in DOCUMENT and check OFFSET at its end."
  (let ((depth (length path)))
    (dotimes (level depth)
      (let* ((parent (and (plusp level)
                          (subseq path 0 level)))
             (index (aref path level))
             (last-level-p (= level (1- depth)))
             (child-count (%children-count document parent)))
        (cond
          ((not (integerp index)) (return-from %position-path-valid-p nil))
          ((= index child-count)
           ;; 只有**末段**允许等于孩子数（容器尾隙）。
           (return-from %position-path-valid-p
             (and last-level-p (zerop offset))))
          ((> index child-count)
           (return-from %position-path-valid-p nil))
          (t
           (let ((child (%child-at document parent index)))
             (unless child (return-from %position-path-valid-p nil))
             (if last-level-p
                 (return-from %position-path-valid-p
                   (etypecase child
                     (text-run (<= offset (length (node-text child))))
                     (node (zerop offset))))
                 (unless (typep child 'block)
                   (return-from %position-path-valid-p nil))))))))
    ;; 走到这里只可能是空路径；空路径不是位置。
    nil))

(defun document-position-valid-in-nodes-p (nodes position)
  "True when POSITION is a legal root-level gap in the flat child list NODES.

Used by fragments (a slice is a flat list) and by callers that have children
rather than a document; the rule is the one parent of the single validator
`DOCUMENT-POSITION-VALID-P'."
  (and (typep position 'document-position)
       (let* ((path (document-position-path position))
              (offset (document-position-offset position))
              (count (length nodes)))
         (and (= (length path) 1)
              (let ((index (aref path 0)))
                (and (integerp index) (<= 0 index count)
                     (cond
                       ((= index count) (zerop offset))
                       (t
                        (let ((node (nth index nodes)))
                          (etypecase node
                            (text-run (<= offset (length (node-text node))))
                            (node (zerop offset))))))))))))

(defun document-position-canonical (document position)
  "The unique spelling of the gap POSITION names; signals a boundary error.

The only fold is the run-end equivalence: `(path, len)` becomes
`(path with last+1, 0)` -- the same gap written the other way (CM3 §1.1).
Idempotent; the answer is itself a legal gap when the input is."
  (unless (document-position-valid-p document position)
    (error 'document-boundary-error :document document :position position))
  (let* ((path (document-position-path position))
         (offset (document-position-offset position))
         (depth (length path))
         (node (%node-at document path)))
    (if (and node
             (typep node 'text-run)
             (= offset (length (node-text node))))
        ;; 折叠到同层下一个缝隙；run 是孩子，最后一个加一不会超过孩子数。
        (%make-document-position (%path-with-component path (1- depth) 1)
                                 0
                                 (document-position-internal position))
        position)))

(defun document-position-same-container-p (first second)
  "True when FIRST and SECOND are gaps of the same container (same parent path).

Root-level gaps (path length 1) share the document as their container.  The
edit primitives use this to decide that a range is a text edit rather than a
structural command (CM3 T4).
"
  (let ((first-path (document-position-path first))
        (second-path (document-position-path second)))
    (and (= (length first-path) (length second-path))
         (equalp (subseq first-path 0 (1- (length first-path)))
                 (subseq second-path 0 (1- (length second-path)))))))

(defun document-position-gap-p (document position)
  "True when POSITION is a legal, canonical gap of DOCUMENT.

Kept as the spelling callers use when they mean \"a gap\" rather than \"the
position of a node\"; it is the same predicate as `DOCUMENT-POSITION-VALID-P'
plus canonical form (CM3 T1)."
  (and (document-position-valid-p document position)
       (position= position (document-position-canonical document position))))

;;; --- 容器与孩子 ------------------------------------------------------------

(defun %children-count (document parent-path)
  "How many children the container at PARENT-PATH has (root when empty)."
  (if (zerop (length parent-path))
      (document-node-count document)
      (let ((node (%node-at document parent-path)))
        (if (typep node 'block) (length (node-children node)) 0))))

(defun %child-at (document parent-path index)
  "The child at INDEX of the container at PARENT-PATH (root when empty)."
  (if (zerop (length parent-path))
      (and (< -1 index (document-node-count document))
           (document-node-at document index))
      (let ((node (%node-at document parent-path)))
        (when (typep node 'block)
          (nth index (node-children node))))))

(defun %node-at (document path)
  "The node PATH addresses, NIL when the path is a tail gap or runs off."
  (and path
       (plusp (length path))
       (let ((last (aref path (1- (length path))))
             (parent (subseq path 0 (1- (length path)))))
         (and (< last (%children-count document parent))
              (%child-at document parent last)))))

(defun document-gap-container (document position)
  "Where the gap POSITION stops: (values KIND CHILDREN SLOT).

KIND is `:inside-run` when the gap is between two characters of a TEXT-RUN
(CHILDREN is that run's parent container and SLOT its index), otherwise
`:between` (the gap is between SLOT-1 and SLOT).  CHILDREN is the child list of
the container (the document itself uses its node vector); SLOT is the local
child index.  A tail gap has SLOT == (length CHILDREN)."
  (let* ((canonical (document-position-canonical document position))
         (path (document-position-path canonical))
         (offset (document-position-offset canonical))
         (depth (length path))
         (parent (subseq path 0 (1- depth)))
         (slot (aref path (1- depth)))
         (node (%node-at document path)))
    (if (and node (typep node 'text-run) (plusp offset))
        (values :inside-run
                (if (zerop (length parent))
                    (document-nodes document)
                    (node-children (%node-at document parent)))
                slot)
        (values :between
                (if (zerop (length parent))
                    (document-nodes document)
                    (node-children (%node-at document parent)))
                slot))))

;;; --- prev/next --------------------------------------------------------------

(defun %first-gap-of-node (node path)
  "The first caret gap inside NODE: a block recurses to its first leaf.

An empty block has no leaf: its only caret stop is the inner tail gap (the
block's own position is a node position, not a caret stop; CM3 §1.1)."
  (cond
    ((typep node 'block)
     (let ((children (node-children node)))
       (if children
           (%first-gap-of-node (first children)
                               (concatenate 'simple-vector
                                            path (vector 0)))
           (%make-document-position
            (concatenate 'simple-vector path (vector 0)) 0))))
    (t (%make-document-position path 0))))

(defun %gap-before-node (document path)
  "The caret gap immediately before the node at PATH.

A previous block sibling contributes its inner tail gap (its last line's end),
not its first/last leaf; walking out of a container repeats at the parent."
  (let* ((depth (length path))
         (parent (subseq path 0 (1- depth)))
         (slot (aref path (1- depth))))
    (cond
      ((> slot 0)
       (let* ((sibling-slot (1- slot))
              (sibling (%child-at document parent sibling-slot))
              (sibling-path (concatenate 'simple-vector parent
                                         (vector sibling-slot))))
         (if (typep sibling 'block)
             (%make-document-position
              (concatenate 'simple-vector sibling-path
                           (vector (length (node-children sibling))))
              0)
             (%last-gap-of-node sibling sibling-path))))
      ((zerop (length parent)) nil)
      (t (%gap-before-node document parent)))))

(defun %last-gap-of-node (node path)
  "The last gap inside NODE (a block recurses to its last leaf)."
  (cond
    ((typep node 'text-run)
     (%make-document-position path (max 0 (1- (length (node-text node))))))
    ((typep node 'block)
     (let ((children (node-children node)))
       (if children
           (%last-gap-of-node (car (last children))
                              (concatenate 'simple-vector path
                                           (vector (1- (length children)))))
           ;; 空块没有叶子：最后一个 caret 缝隙是它的内侧尾隙。
           (%make-document-position
            (concatenate 'simple-vector path (vector 0)) 0))))
    (t (%make-document-position path 0))))

(defun %gap-after-node (document path)
  "The gap immediately after the node at PATH: next sibling, else the tail gap.

The tail of a nested container is a position of its own (the last line's end);
it is **not** the same visual point as the gap after the container in its
parent, so this stops at the container tail instead of walking out."
  (let* ((depth (length path))
         (parent (subseq path 0 (1- depth)))
         (slot (aref path (1- depth)))
         (count (%children-count document parent)))
    (if (< (1+ slot) count)
        (%first-gap-of-node (%child-at document parent (1+ slot))
                            (concatenate 'simple-vector parent
                                         (vector (1+ slot))))
        (%make-document-position (concatenate 'simple-vector parent
                                              (vector count))
                                 0))))

(defun document-gap-prev (document position)
  "The gap immediately before POSITION in document order, or NIL at the start.

Accepts every legal gap; the run-end spelling is canonicalized first, so
`(run, len)` and the next gap answer the same.

The answer is always a **distinct** gap: if the raw predecessor is a text-run
end whose canonical spelling is POSITION itself (the gap before a child after a
text run), step inside that run so left movement actually moves.  Without this,
`CARET-CELL-PREV` returned the same cell at every run/child boundary and the
caret could not move left (found by the random-document property test,
2026-12-11)."
  (unless (document-position-valid-p document position)
    (error 'document-boundary-error :document document :position position))
  (let* ((canonical (document-position-canonical document position))
         (path (document-position-path canonical))
         (offset (document-position-offset canonical))
         (depth (length path)))
    (let ((previous
            (if (plusp offset)
                (%make-document-position path (1- offset))
                ;; offset 0：缝隙在这个节点/容器之前。
                (let* ((parent (subseq path 0 (1- depth)))
                       (slot (aref path (1- depth)))
                       (count (%children-count document parent)))
                  (cond
                    ;; 空容器的尾隙：它没有内容，前一个 caret 缝隙在容器之前。
                    ((and (= slot count) (zerop count))
                     (if (zerop (length parent))
                         nil
                         (%gap-before-node document parent)))
                    (t (%gap-before-node document path)))))))
      (when previous
        (let ((canonical-previous
                (document-position-canonical document previous)))
          (if (position= canonical-previous canonical)
              ;; PREVIOUS is the run-end spelling of the same gap: return the
              ;; character before it instead.
              (let ((previous-path (document-position-path previous))
                    (previous-offset
                      (document-position-offset previous)))
                (if (plusp previous-offset)
                    (%make-document-position
                     previous-path (1- previous-offset)
                     (document-position-internal previous))
                    previous))
              previous))))))

(defun document-gap-next (document position)
  "The gap immediately after POSITION in document order, or NIL at the end.

A block is entered (next from before it is its first leaf gap); leaving a
container tail gap walks out to the gap after the container."
  (unless (document-position-valid-p document position)
    (error 'document-boundary-error :document document :position position))
  (let* ((canonical (document-position-canonical document position))
         (path (document-position-path canonical))
         (offset (document-position-offset canonical))
         (depth (length path))
         (parent (subseq path 0 (1- depth)))
         (slot (aref path (1- depth)))
         (count (%children-count document parent))
         (node (%node-at document path)))
    (cond
      ;; 容器尾隙：离开容器。
      ((= slot count)
       (if (zerop (length parent))
           nil
           (%gap-after-node document parent)))
      ((and node (typep node 'text-run) (< offset (1- (length (node-text node)))))
       (%make-document-position path (1+ offset)))
      ((and node (typep node 'block) (node-children node) (zerop offset))
       (%first-gap-of-node node path))
      ((and node (typep node 'block) (null (node-children node)) (zerop offset))
       ;; 空块：先到它自己的尾隙，再到块的后面。
       (%make-document-position (concatenate 'simple-vector path (vector 0)) 0))
      (t (%gap-after-node document path)))))

;;; --- 缝隙两边的原子 --------------------------------------------------------

(defun %atom-of-node (node path first-p)
  "The first/last content atom inside NODE, as a plist, or NIL."
  (cond
    ((typep node 'text-run)
     (let ((text (node-text node)))
       (unless (zerop (length text))
         (list :kind :text
               :path path
               :offset (if first-p 0 (1- (length text)))
               :character (char text (if first-p 0 (1- (length text))))))))
    ((typep node 'line-break)
     (list :kind :line-break :path path))
    ((typep node 'inline-object)
     (list :kind :object :path path :object (node-object node)))
    ((typep node 'block)
     (let ((children (node-children node)))
       (when children
         (let ((index (if first-p 0 (1- (length children)))))
           (%atom-of-node (nth index children)
                          (concatenate 'simple-vector path (vector index))
                          first-p)))))
    (t nil)))

(defun %atom-before-gap (document canonical)
  "The content atom immediately left of the canonical gap, or NIL at the start.

Walks previous gaps: a text gap contributes the character at its offset, an
object/line-break its node, and structural points (block positions, container
tails) contribute nothing and are skipped."
  (loop for gap = (document-gap-prev document canonical) then (document-gap-prev document gap)
        while gap
        do (let* ((path (document-position-path gap))
                  (offset (document-position-offset gap))
                  (node (%node-at document path)))
             (cond
               ((and node (typep node 'text-run) (< offset (length (node-text node))))
                (return (list :kind :text :path path :offset offset
                              :character (char (node-text node) offset))))
               ((typep node 'inline-object)
                (return (list :kind :object :path path :object (node-object node))))
               ((typep node 'line-break)
                (return (list :kind :line-break :path path)))))
        finally (return nil)))

(defun %atom-after-gap (document canonical)
  "The content atom immediately right of the canonical gap, or NIL at the end.

Mirror of `%ATOM-BEFORE-GAP': text gaps contribute their character, blocks
descend to their first atom, and structural points are skipped."
  (loop for gap = canonical then (document-gap-next document gap)
        while gap
        do (let* ((path (document-position-path gap))
                  (offset (document-position-offset gap))
                  (node (%node-at document path)))
             (cond
               ((and node (typep node 'text-run) (< offset (length (node-text node))))
                (return (list :kind :text :path path :offset offset
                              :character (char (node-text node) offset))))
               ((typep node 'inline-object)
                (return (list :kind :object :path path :object (node-object node))))
               ((typep node 'line-break)
                (return (list :kind :line-break :path path)))))
        finally (return nil)))

(defun document-gap-atoms (document position)
  "The content atoms on each side of POSITION: (values LEFT RIGHT).

Each atom is a plist: `(:kind :text :path P :offset N :character C)`,
`(:kind :object :path P :object O)`, or `(:kind :line-break :path P)`.
NIL means the document edge.  Shared by deletion, copying and diagnostics so
they agree on what a gap touches (CM3 §1.6)."
  (unless (document-position-valid-p document position)
    (error 'document-boundary-error :document document :position position))
  (let ((canonical (document-position-canonical document position)))
    (values (%atom-before-gap document canonical)
            (%atom-after-gap document canonical))))
