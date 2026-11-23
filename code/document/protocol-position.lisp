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
  "True when FIRST and SECOND name the same gap."
  (and (equalp (document-position-path first) (document-position-path second))
       (= (document-position-offset first) (document-position-offset second))
       (equalp (document-position-internal first)
               (document-position-internal second))))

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
                (zerop (document-position-offset position))
                (not advance))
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
