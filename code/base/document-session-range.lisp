;;; 跨容器范围删除的计划与执行。
;;;
;;; 文档层只接受同一个容器内的范围；但选区、词删除和行删除天然会跨过块边界。
;;; 以前命令层把这些范围直接交给 :DELETE-TEXT，tree 后端在 %TREE-BLOCK-EDIT 里
;;; 报「跨块编辑未支持」，或者在块内路径上被更严格的文字端点规则拒绝。
;;;
;;; 这里把「删哪段、边界怎么收、两侧块要不要并」收成一个计划：
;;;
;;;   * 同一容器 / 同一顶层块的编辑仍走原有路径；
;;;   * 跨容器的范围先删首尾块被选中的部分（每层只删同一容器里的孩子，递归收口），
;;;     再删中间整块；
;;;   * 首尾都是同类可合并文字块（:PARAGRAPH / :LIST-ITEM，且没有嵌套块）时，
;;;     把右块残余子节点并入左块，光标停在拼接处；
;;;   * 其他情况保留块边界，只删选区内容；整块被选中的块直接删除。
;;;
;;; 合并时的注解不能丢：右块里幸存的端点先按「右块第 j 个孩子 -> 左块第
;;; (左块前缀孩子数 + j) 个孩子」重映射，再删除右块外壳。整块被选中的部分
;;; 的内容连同其注解一起删除，这正是用户删除选区所期望的。
;;;
;;; 这个文件只做 tree 后端的顶层范围计划；直接写节点的事务、撤销和能力检查仍由
;;; SESSION-EDIT 负责。
(cl:in-package #:eikonal.base)

(defparameter *tree-mergeable-block-kinds* '(:paragraph :list-item)
  "跨块删除后可以合并首尾内容的块种类。

合并是结构操作：只对同一种类、子节点都是行内内容的文字块做。标题、代码块、
表格、引用和带嵌套块的列表项保持边界，避免把块结构或语义改坏。")

(defun %tree-top-node-content-range (document index)
  "顶层第 INDEX 个节点的内容区间 (VALUES START END)。

块的内容从第一个叶子缝隙到块内尾隙；文字、换行和行内对象的内容就是节点自身
占的根级区间。块为空时两个端点都是它的内侧尾隙。"
  (let* ((node (doc:document-node-at document index))
         (start (doc:make-document-position index 0))
         (end (doc:make-document-position (1+ index) 0)))
    (if (eq (doc:node-kind node) :block)
        (values (doc:document-gap-next document start)
                (doc:document-gap-prev document end))
        (values start end))))

(defun %tree-top-node-content-start (document index)
  "顶层第 INDEX 个节点内容的第一个缝隙。"
  (let ((node (doc:document-node-at document index))
        (start (doc:make-document-position index 0)))
    (if (eq (doc:node-kind node) :block)
        (doc:document-gap-next document start)
        start)))

(defun %tree-block-tail-position (document container-path)
  "块容器 CONTAINER-PATH 的内容末尾（内侧尾隙）；不是块时给 NIL。"
  (let ((node (doc:document-node-at-path document container-path)))
    (when (and node (eq (doc:node-kind node) :block))
      (doc:make-document-position-path
       (concatenate 'simple-vector container-path
                    (vector (length (doc:node-children node))))
       0))))

(defun %tree-block-child-position (container-path index)
  "块容器 CONTAINER-PATH 第 INDEX 个孩子之前的缝隙。"
  (doc:make-document-position-path
   (concatenate 'simple-vector container-path (vector index)) 0))

(defun %tree-position-with-path-component (position depth value)
  "把 POSITION 路径第 DEPTH 段换成 VALUE，偏移/internal 原样保留。"
  (let ((path (copy-seq (doc:document-position-path position))))
    (setf (aref path depth) value)
    (doc:make-document-position-path
     path
     (doc:document-position-offset position)
     (doc:document-position-internal position))))

(defun %tree-trim-block-suffix (document container-path position)
  "把块容器从 POSITION 删到内容末尾（保留前缀），逐层处理嵌套孩子。

每层只删**同一个容器**里的孩子：先在包含 POSITION 的孩子里向下走，删掉该层
后面的兄弟；走到端点直接所在的那层，删 `[POSITION, 容器尾隙]`。每次删除都是
DOCUMENT 层的同容器范围，注解、表格/代码块属性与撤销都由同一条规则处理。
"
  (let* ((container (doc:document-node-at-path document container-path))
         (depth (length container-path))
         (path (doc:document-position-path position))
         (tail (%tree-block-tail-position document container-path)))
    (when (and tail (doc:position< position tail))
      (if (<= (length path) (1+ depth))
          ;; 端点就在当前容器里（直接文字孩子、节点前的缝隙或容器尾隙）。
          (doc:document-delete
           document (doc:make-document-range position tail))
          (let* ((children (doc:node-children container))
                 (child-index (aref path depth))
                 (next-index (1+ child-index)))
            ;; 先删掉包含端点的孩子之后的兄弟（该层后面的内容全在选区里）。
            (when (< next-index (length children))
              (doc:document-delete
               document
               (doc:make-document-range
                (%tree-block-child-position container-path next-index)
                tail)))
            ;; 再进入那个孩子继续收尾。
            (%tree-trim-block-suffix
             document
             (concatenate 'simple-vector container-path (vector child-index))
             position))))))

(defun %tree-trim-block-prefix (document container-path position)
  "把块容器从内容开头删到 POSITION（保留后缀），逐层处理嵌套孩子。

和 `%TREE-TRIM-BLOCK-SUFFIX` 对称：每层先删 POSITION 所在孩子之前的兄弟，再进入
孩子；删掉前兄弟后孩子下标变 0，POSITION 的对应路径段也随之改成 0。
"
  (let* ((container (doc:document-node-at-path document container-path))
         (depth (length container-path))
         (path (doc:document-position-path position))
         (tail (%tree-block-tail-position document container-path))
         (first-child (%tree-block-child-position container-path 0)))
    (when (and tail (doc:position< first-child position))
      (if (<= (length path) (1+ depth))
          ;; 端点就在当前容器里：从第一个孩子之前删到端点。
          (doc:document-delete
           document (doc:make-document-range first-child position))
          (let* ((child-index (aref path depth))
                 (child-position
                   (%tree-block-child-position container-path child-index)))
            ;; 删掉端点所在孩子之前的兄弟。
            (when (plusp child-index)
              (doc:document-delete
               document
               (doc:make-document-range first-child child-position)))
            ;; 前兄弟删掉后孩子下标变成 0；端点路径在该层同步改成 0。
            (let ((new-position
                    (if (plusp child-index)
                        (%tree-position-with-path-component position depth 0)
                        position)))
              (%tree-trim-block-prefix
               document
               (concatenate 'simple-vector container-path (vector 0))
               new-position)))))))

(defun %tree-common-container-path (document start end)
  "同一顶层块内两个端点最深的公共块容器；不安全的边界情况给 NIL。

两个端点必须在公共前缀后各自还有分量，这样它们属于容器里不同的孩子。若一个
端点是公共块路径本身，那是“块起点/块尾”边界，仍交回旧的 tree 块编辑规则。
表格行/表格/单元格也交回表格专用路径，避免改变它们保留空格的既有语义。
"
  (let* ((start-path (doc:document-position-path start))
         (end-path (doc:document-position-path end))
         (limit (min (length start-path) (length end-path)))
         (common 0))
    (loop while (and (< common limit)
                     (= (aref start-path common)
                        (aref end-path common)))
          do (incf common))
    (when (and (plusp common)
               (< common (length start-path))
               (< common (length end-path)))
      (let* ((path (subseq start-path 0 common))
             (node (doc:document-node-at-path document path)))
        (when (and node
                   (eq (doc:node-kind node) :block)
                   (not (member (doc:node-block-kind node)
                                '(:table :table-row :table-cell)
                                :test #'eq)))
          path)))))

(defun %tree-delete-cross-container-in-block (document start end)
  "删除同一顶层块内跨子容器的 [START, END)；返回起点，不能处理给 NIL。

在两端最深的公共块容器上，先把起点所在孩子从 START 收到尾，再把中间孩子
整块删掉，最后把终点所在孩子从开头删到 END。每步仍是同容器文档删除，表格
等复杂块由调用方回落到原规则。
"
  (let ((container-path (%tree-common-container-path document start end)))
    (when container-path
      (let* ((start-path (doc:document-position-path start))
             (end-path (doc:document-position-path end))
             (depth (length container-path))
             (start-child (aref start-path depth))
             (end-child (aref end-path depth))
             (start-direct (<= (length start-path) (1+ depth)))
             (end-direct (<= (length end-path) (1+ depth))))
        ;; 两个端点都直接挂在容器下时就是同容器范围，绕过本函数。
        (when (and (< start-child end-child)
                   (or (not start-direct) (not end-direct)))
          ;; 起点所在孩子先保留前缀；子块递进去做同样的逐层收尾。
          (unless start-direct
            (%tree-trim-block-suffix
             document
             (concatenate 'simple-vector container-path (vector start-child))
             start))
          (cond
            ;; 起点直接挂在容器下，终点在后面的孩子里：
            ;; 一起删掉起点孩子后缀和中间孩子，再收终点孩子的前缀。
            ((and start-direct (not end-direct))
             (doc:document-delete
              document
              (doc:make-document-range
               start
               (%tree-block-child-position container-path end-child)))
             (let ((new-end
                     (%tree-position-with-path-component
                      end depth (1+ start-child))))
               (%tree-trim-block-prefix
                document
                (concatenate 'simple-vector container-path
                             (vector (1+ start-child)))
                new-end)))
            ;; 终点直接挂在容器下：删掉起点孩子之后到终点之间的全部内容。
            ((and (not start-direct) end-direct)
             (doc:document-delete
              document
              (doc:make-document-range
               (%tree-block-child-position container-path (1+ start-child))
               end)))
            ;; 两端都在子块里：删中间孩子，再收终点孩子的前缀。
            ((and (not start-direct) (not end-direct))
             (when (< (1+ start-child) end-child)
               (doc:document-delete
                document
                (doc:make-document-range
                 (%tree-block-child-position container-path (1+ start-child))
                 (%tree-block-child-position container-path end-child))))
             (let ((new-end
                     (%tree-position-with-path-component
                      end depth (1+ start-child))))
               (%tree-trim-block-prefix
                document
                (concatenate 'simple-vector container-path
                             (vector (1+ start-child)))
                new-end))))
          start)))))

(defun %tree-top-node-mergeable-block-p (node)
  "NODE 是不是可以参与跨块合并的文字块。"
  (and node
       (eq (doc:node-kind node) :block)
       (member (doc:node-block-kind node) *tree-mergeable-block-kinds*
               :test #'eq)
       (let ((children (doc:node-children node)))
         (and (plusp (length children))
              (every (lambda (child)
                       (member (doc:node-kind child)
                               '(:text :line-break :inline-object)
                               :test #'eq))
                     children)))))

(defun %tree-range-node-record (document index start end)
  "顶层第 INDEX 个节点和范围 [START, END) 的关系记录；不相关给 NIL。

:CLASS 是 :PREFIX（保留选区前的前缀）、:SUFFIX（保留选区后的后缀）、
:FULL（整块删除）或 :MIDDLE（块内两侧都保留；跨块计划不处理）。"
  (let* ((node (doc:document-node-at document index))
         (root-start (doc:make-document-position index 0))
         (root-end (doc:make-document-position (1+ index) 0)))
    (multiple-value-bind (content-start content-end)
        (%tree-top-node-content-range document index)
      (cond
        ;; 内容区间与选区有交：按两侧是否被切开来分类。
        ((and (doc:position< content-start content-end)
              (doc:position< start content-end)
              (doc:position< content-start end))
         (let ((prefix-p (doc:position< content-start start))
               (suffix-p (doc:position< end content-end)))
           (list :index index
                 :class (cond ((and prefix-p suffix-p) :middle)
                              (prefix-p :prefix)
                              (suffix-p :suffix)
                              (t :full))
                 :content-start content-start
                 :content-end content-end)))
        ;; 空块/空内容没有内容区间，但整个节点区间都在选区内时仍要删除它。
        ((and (doc:position<= start root-start)
              (doc:position<= root-end end))
         (list :index index :class :full
               :content-start content-start
               :content-end content-end))
        (t nil)))))

(defun %tree-range-records (document start end)
  "范围 [START, END) 覆盖的顶层节点记录，按顶层下标升序。"
  (let* ((count (doc:document-node-count document))
         (low (max 0 (min (doc:document-position-index start)
                          (doc:document-position-index end))))
         (high (min (1- count)
                    (max (doc:document-position-index start)
                         (doc:document-position-index end)))))
    (when (and (plusp count) (<= low high))
      (loop for index from low to high
            for record = (%tree-range-node-record document index start end)
            when record collect record))))

(defun %tree-merge-boundary-index (document position left-p)
  "POSITION 附近可作为合并边界的顶层块下标，否则 NIL。

LEFT-P 为真时，POSITION 必须在这个块的内容内部或正好在内容末尾（左边保留完整
前缀）；为假时必须在内容内部或开头（右边保留完整后缀）。根级缝隙不属于块内容，
不会把相邻块拉进来合并：选区从块首开始、或到块首结束，不包含它前面的块边界。
"
  (let ((path (doc:document-position-path position)))
    (when (> (length path) 1)
      (let* ((index (aref path 0))
             (node (doc:document-node-at document index)))
        (when (and node (eq (doc:node-kind node) :block))
          (multiple-value-bind (content-start content-end)
              (%tree-top-node-content-range document index)
            (when (if left-p
                      (and (doc:position< content-start position)
                           (doc:position<= position content-end))
                      (and (doc:position<= content-start position)
                           (doc:position< position content-end)))
              index)))))))

(defun %tree-merge-block-annotation-mapper (a-index b-index shift)
  "把 B 块内的注解端点搬到 A 块尾部（B 的孩子插入 A 前 SHIFT 个之后）。

只处理 B 块节点自身和它下面的位置；B 后面的根级缝隙留给随后的整块删除按常规
范围映射处理。B 块内的子节点下标整体加上 SHIFT，祖先链只换掉顶层下标。
"
  (lambda (position)
    (let ((path (doc:document-position-path position))
          (offset (doc:document-position-offset position))
          (internal (doc:document-position-internal position)))
      (cond
        ((and (= (length path) 1)
              (= (aref path 0) b-index))
         (doc:make-document-position-path
          (vector a-index shift) offset internal))
        ((and (> (length path) 1)
              (= (aref path 0) b-index))
         (let ((new-path (copy-seq path)))
           (setf (aref new-path 0) a-index
                 (aref new-path 1) (+ shift (aref new-path 1)))
           (doc:make-document-position-path new-path offset internal)))
        (t position)))))

(defun document-block-merge-boundary-range (document position direction)
  "块边界合并的删除范围，或 NIL。

DIRECTION 为 :BACKWARD 时，POSITION 必须在某个块的内容起点，且它和前一个顶层块
都是同种类的可合并文字块；返回 `[前块内容末尾, POSITION]`。:FORWARD 对称，要求
POSITION 在当前块内容末尾，下一个顶层块可合并；返回 `[POSITION, 后块内容起点]`。

范围本身不删任何文字内容；它表示删除两个块之间的边界。`SESSION-EDIT
:DELETE-TEXT` 的跨容器计划会识别出两侧可合并块并把光标放在拼接处。调用方在范围
为 NIL 时保持原有的退格/Delete 语义（左移、结构命令或提示）。
"
  (let* ((canonical (doc:document-position-canonical document position))
         (path (doc:document-position-path canonical))
         (index (aref path 0))
         (count (doc:document-node-count document))
         (node (and (< index count) (doc:document-node-at document index))))
    (when (and (> (length path) 1)
               node
               (eq (doc:node-kind node) :block))
      (multiple-value-bind (content-start content-end)
          (%tree-top-node-content-range document index)
        (ecase direction
          (:backward
           (when (and (doc:position-same-gap-p document position content-start)
                      (plusp index))
             (let ((previous (doc:document-node-at document (1- index))))
               (when (and (%tree-top-node-mergeable-block-p previous)
                          (%tree-top-node-mergeable-block-p node)
                          (eq (doc:node-block-kind previous)
                              (doc:node-block-kind node)))
                 (multiple-value-bind (previous-start previous-end)
                     (%tree-top-node-content-range document (1- index))
                   (declare (ignore previous-start))
                   (doc:make-document-range previous-end position))))))
          (:forward
           (when (and (doc:position-same-gap-p document position content-end)
                      (< (1+ index) count))
             (let ((next (doc:document-node-at document (1+ index))))
               (when (and (%tree-top-node-mergeable-block-p node)
                          (%tree-top-node-mergeable-block-p next)
                          (eq (doc:node-block-kind node)
                              (doc:node-block-kind next)))
                 (multiple-value-bind (next-start next-end)
                     (%tree-top-node-content-range document (1+ index))
                   (declare (ignore next-end))
                   (doc:make-document-range position next-start)))))))))))

(defun %tree-delete-top-level-range (document first-index last-index)
  "删除顶层 FIRST-INDEX..LAST-INDEX（含两端），返回删除起点。

走完整的 %TREE-DOCUMENT-DELETE 顶层分支，标题删除后的升级规则因此保持有效。
"
  (when (<= first-index last-index)
    (%tree-document-delete
     document
     (doc:make-document-range
      (doc:make-document-position first-index 0)
      (doc:make-document-position (1+ last-index) 0)))))

(defun %tree-document-delete-across-containers (document range)
  "删除跨容器的 RANGE：整块删除 + 首尾残余 + 同类文字块合并。返回删除后的位置。

调用前 RANGE 已规范化。函数只负责计划与写 document；事务、能力门和会话光标由
SESSION-EDIT 负责。
"
  (let* ((start (doc:document-range-start range))
         (end (doc:document-range-end range))
         (records (%tree-range-records document start end))
         (prefix-record (find :prefix records :key (lambda (r) (getf r :class))))
         (suffix-record (find :suffix records :key (lambda (r) (getf r :class))))
         ;; 这两个下标必须在裁剪前算：裁剪首尾块会把原来的 END 路径换成新节点的
         ;; 路径，但顶层块下标不变。
         (a-index (%tree-merge-boundary-index document start t))
         (b-index (%tree-merge-boundary-index document end nil)))
    ;; 跨块计划不接受端点落在行内对象内部：保留前后两侧需要对象自己的 copy 协议，
    ;; 这里不猜对象语义（同顶层块内的对象编辑仍走原有 tree 路径）。
    (when (or (doc:document-position-internal start)
              (doc:document-position-internal end))
      (error "跨块删除不支持端点落在行内对象内部：~s → ~s。"
             start end))
    ;; 同一个顶层节点同时保留前后两侧意味着这是块内跨容器编辑，不该走到这里。
    (when (find :middle records :key (lambda (r) (getf r :class)))
      (error "跨块删除的内部节点同时保留两侧：~s → ~s。" start end))
    ;; 首尾部分先删掉被选中的后缀/前缀。顺序从后往前：先收尾块，再收首块，
    ;; 两个操作都不改变顶层节点数，后面的下标仍然有效。
    (when suffix-record
      (let* ((index (getf suffix-record :index))
             (node (doc:document-node-at document index)))
        (if (eq (doc:node-kind node) :block)
            (%tree-trim-block-prefix document (vector index) end)
            (%tree-document-delete
             document
             (doc:make-document-range
              (getf suffix-record :content-start) end)))))
    (when prefix-record
      (let* ((index (getf prefix-record :index))
             (node (doc:document-node-at document index)))
        (if (eq (doc:node-kind node) :block)
            (%tree-trim-block-suffix document (vector index) start)
            (%tree-document-delete
             document
             (doc:make-document-range
              start (getf prefix-record :content-end))))))
    ;; 首尾块（可能在选区里只保留了前缀/后缀）现在都是当前文档里的节点。
    (if (and a-index b-index (< a-index b-index)
             (let* ((a-node (doc:document-node-at document a-index))
                    (b-node (doc:document-node-at document b-index)))
               (and (%tree-top-node-mergeable-block-p a-node)
                    (%tree-top-node-mergeable-block-p b-node)
                    (eq (doc:node-block-kind a-node)
                        (doc:node-block-kind b-node)))))
          ;; 合并首尾块：把 B 的残余孩子接到 A 尾部，搬注解，再删掉 B 和中间整块。
          (let* ((a-node (doc:document-node-at document a-index))
                 (b-node (doc:document-node-at document b-index))
                 (a-child-count (length (doc:node-children a-node)))
                 (b-children (doc:node-children b-node)))
            (doc:document-insert
             document
             (doc:make-document-position-path
              (vector a-index a-child-count) 0)
             b-children)
            (doc:document-remap-annotations
             document
             (%tree-merge-block-annotation-mapper
              a-index b-index a-child-count))
            (%tree-delete-top-level-range document (1+ a-index) b-index)
            (doc:make-document-position-path
             (vector a-index a-child-count) 0))
          ;; 不合并：删掉选区覆盖的整顶层节点，保留首尾块各自的残余。
          (let* ((full-records
                   (remove-if-not (lambda (record)
                                    (eq (getf record :class) :full))
                                  records))
                 (first-full (and full-records
                                  (loop for record in full-records
                                        minimize (getf record :index))))
                 (last-full (and full-records
                                 (loop for record in full-records
                                       maximize (getf record :index))))
                 (removed (if (and first-full last-full)
                              (1+ (- last-full first-full))
                              0))
                 (deletion-position
                   (when (and first-full last-full)
                     (%tree-delete-top-level-range
                      document first-full last-full))))
            (cond
              (prefix-record
               ;; 保留下来的首块前缀末尾就是原来范围起点。
               start)
              (suffix-record
               ;; 删了前面的整块后，后缀块的下标往前挪 removed 个。
               (let* ((index (getf suffix-record :index))
                      (new-index (- index removed)))
                 (%tree-top-node-content-start document new-index)))
              (deletion-position deletion-position)
              (t start))))))
