;;; document session：document + mode + backend + view state 的唯一一层。
;;;
;;; 命令层只调 SESSION-EDIT；它按固定顺序做四件事：先问 mode 允不允许、在一个
;;; document 事务里改节点、提交、最后更新光标/选区。buffer backend 把编辑落到
;;; Cluffer（buffer 是 txt/md 的源码真相），tree backend 直接改 SIMPLE-DOCUMENT
;;; （eik 的内容真相）；上层不关心 backend 的差别（documentation/roadmap.md §3.4）。
;;;
;;; 这一阶段只实现文本操作：:INSERT-TEXT / :DELETE-TEXT / :REPLACE-TEXT。结构
;;; 操作（:WRAP-INLINE、:SET-HEADING……）在后面的阶段接；操作 → 能力的映射已经在
;;; MODE.LISP 里，所以 mode 现在就能声明完整的能力集合。
;;;
;;; **拒绝发生在打开事务之前**：能力检查、节点种类检查、位置规范化都在编辑之前，
;;; 于是被拒绝的操作不会留下半截修改，也不会留下空的撤销条目。
(cl:in-package #:eikonal.base)

;;; ---------------------------------------------------------------------------
;;; 条件
;;; ---------------------------------------------------------------------------

(define-condition document-operation-not-allowed (eikonal.error)
  ((mode :initarg :mode :initform nil
         :reader document-operation-not-allowed-mode)
   (operation :initarg :operation :initform nil
              :reader document-operation-not-allowed-operation)
   (capability :initarg :capability :initform nil
               :reader document-operation-not-allowed-capability)
   (node :initarg :node :initform nil
         :reader document-operation-not-allowed-node))
  (:report
   (lambda (condition stream)
     (let ((mode (document-operation-not-allowed-mode condition)))
       (format stream "模式 ~a 不允许 document 操作 ~s~@[（需要能力 ~s）~]~@[；节点 ~s~]。"
               (if mode (mode-name mode) "fundamental")
               (document-operation-not-allowed-operation condition)
               (document-operation-not-allowed-capability condition)
               (document-operation-not-allowed-node condition)))))
  (:documentation
   "SESSION-EDIT 在 mode 的能力集合之外执行操作时发出。

它在打开 document 事务之前发出，所以被拒绝的操作不会改内容、不会留下撤销条目。"))

(define-condition document-operation-unsupported (eikonal.error)
  ((operation :initarg :operation :initform nil
              :reader document-operation-unsupported-operation)
   (mode :initarg :mode :initform nil
         :reader document-operation-unsupported-mode))
  (:report
   (lambda (condition stream)
     (let ((mode (document-operation-unsupported-mode condition)))
       (format stream "模式 ~a 声明了能力，但 session 还没实现操作 ~s。"
               (if mode (mode-name mode) "fundamental")
               (document-operation-unsupported-operation condition)))))
  (:documentation
   "mode 允许、但这一阶段的 SESSION-EDIT 还没实现的操作（Phase A 只有文本操作）。

继承 EIKONAL.ERROR，于是命令循环会把它显示成一条消息，而不是让窗口卡住。"))

;;; ---------------------------------------------------------------------------
;;; View state
;;; ---------------------------------------------------------------------------

(defclass document-view-state ()
  ((%caret :initarg :caret
           :initform (doc:make-document-position 0 0)
           :accessor view-state-caret)
   (%selection :initarg :selection :initform nil :accessor view-state-selection)
   (%scroll :initarg :scroll :initform 0 :accessor view-state-scroll)
   ;; 选区的锚点（Emacs 的 mark）。它只在 surface 上，不进 document；没有 mark 时
   ;; 光标移动不会改变选区。
   (%mark :initarg :mark :initform nil :accessor view-state-mark)
   ;; 包自己的每窗状态（alist：key -> 任意对象）。link 的命中/选中/编辑草稿放在这里，
   ;; 于是同一份 document 的两个窗格各有一份，不再需要全局的「当前链接」。
   (%package-state :initform nil :accessor %view-state-package-state))
  (:documentation
   "一个 surface 的临时状态：光标、选区、mark、滚动。

它**不进 document**：同一份 document 可以在两个窗格里各有一个光标。光标是 document
position，选区是 document range（没有选区时是 NIL），mark 是选区的锚点，滚动是界面
自己的数值。"))

(defun view-state-package-state (state key &optional default)
  "STATE 里 KEY 这个包私有状态；没有时 DEFAULT。"
  (getf (%view-state-package-state state) key default))

(defun (setf view-state-package-state) (value state key)
  "把 STATE 里 KEY 的包私有状态设成 VALUE。"
  (setf (getf (%view-state-package-state state) key) value))

(defun make-view-state (&key caret selection (scroll 0) mark)
  "造一个 view state；CARET 缺省是文档开头。"
  (make-instance 'document-view-state
                 :caret (or caret (doc:make-document-position 0 0))
                 :selection selection
                 :scroll scroll
                 :mark mark))

(defgeneric view-document-session (view)
  (:documentation
   "VIEW 正在显示的 DOCUMENT-SESSION；不是 document surface 就 NIL。

这是给包（math/link/eikon）的唯一入口：包拿到一个流或窗格，问它属不属于
某个编辑会话，再从这个 session 的 view state 取自己的每窗状态。基类默认
NIL，界面层给 document-surface-pane 加方法。")
  (:method ((view t))
    (declare (ignore view))
    nil))

;;; ---------------------------------------------------------------------------
;;; Session
;;; ---------------------------------------------------------------------------

(defclass document-session ()
  ((%document :initarg :document :reader session-document)
   (%mode :initarg :mode :initform nil :reader session-mode)
   ;; :BUFFER = 缓冲区是源码真相（txt/md）；:TREE = document 是真相（eik）；
   ;; :BUILDER = 只读的会话/帮助/转录文档。
   (%backend :initarg :backend :initform :tree
             :type (member :buffer :tree :builder)
             :reader session-backend)
   (%view-state :initarg :view-state :initform (make-view-state)
                :reader session-view-state)
   ;; 只读 header（.eik）或文件权限给的只读；与 mode 能力是两道独立的门。
   (%read-only-p :initarg :read-only :initform nil :accessor session-read-only-p))
  (:documentation
   "surface 与 backend 之间唯一的一层：内容（document）、能力（mode）、来源
（backend）与临时状态（view state）绑在一起。命令层只调 SESSION-EDIT。

撤销归属记在 **document 事务**上（DOCUMENT-TRANSACTION-OWNER），不再有每 session
的本地栈：事务全局栈是共享的，只有栈顶那条属于本 session 时才允许撤销（见
SESSION-UNDO）。之前用本地栈，一条命令里多次 SESSION-EDIT 会重复压入同一条事务，
之后的撤销会被这条永远对不上的旧条目卡住（见 document-model.md §2.7）。"))

(defmethod print-object ((session document-session) stream)
  ;; 不数节点：buffer backend 的 node count 要扫全文，调试器打印一个 session 不该
  ;; 变成 O(缓冲区) 的操作。
  (print-unreadable-object (session stream :type t)
    (let ((mode (session-mode session)))
      (format stream "~a / ~a backend"
              (if mode (mode-name mode) "fundamental")
              (session-backend session)))))

(defun make-document-session (document &key mode (backend :tree) view-state read-only)
  "为 DOCUMENT 造一个 session；BACKEND 缺省 `:TREE`。

MODE 为 NIL 表示 fundamental 行为（纯文本能力）。READ-ONLY 为真时 SESSION-EDIT 拒绝
所有编辑操作（`:SELECT` / `:COPY` 仍允许）；`.eik` 的只读 header 走这一条。只读的
builder document 用 `:BUILDER`，它的写入口会报 `DOCUMENT-IMMUTABLE-ERROR`。"
  (make-instance 'document-session
                 :document document
                 :mode mode
                 :backend backend
                 :view-state (or view-state (make-view-state))
                 :read-only read-only))

(defun make-buffer-document-session (buffer &key mode)
  "为 BUFFER 造一个 `:BUFFER` backend 的 session。

MODE 缺省取 `BUFFER-MODE`；没有模式时是 fundamental。缓冲区本来就实现 document
协议，所以 document 就是缓冲区本身，不复制一份正文。缓冲区自己只读时 session 也
只读，命令层能在打开事务之前拒绝。"
  (make-document-session buffer
                         :mode (or mode (buffer-mode buffer))
                         :backend :buffer
                         :read-only (buffer-read-only-p buffer)))

;;; ---------------------------------------------------------------------------
;;; 能力检查
;;; ---------------------------------------------------------------------------

(defun document-operation-read-only-p (operation)
  "OPERATION 是不是只读的（不改变 document），如 :SELECT / :COPY。

只读面板也要能选区和复制；`MODE-DOCUMENT-EDITABLE-P` 不该把这两种操作也挡掉。"
  (member operation '(:select :copy) :test #'eq))

(defun ensure-document-operation (session operation &key node)
  "确认 SESSION 的 mode 允许 OPERATION（给了 NODE 时也允许这个节点）。

先看只读，再看能力，两种拒绝都报 `DOCUMENT-OPERATION-NOT-ALLOWED`：只读的
CAPABILITY 是 `:DOCUMENT.READ-ONLY`，其余是操作或节点真正需要的能力。这个函数
不打开事务，所以它报错时 document 一定没变。

`:SELECT` / `:COPY` 不改变 document，只受能力集合约束，不受“可编辑”门限制 ——
否则只读面板既不能选也不能复制，与 roadmap §3.1 矛盾。"
  (let ((mode (session-mode session)))
    (unless (or (document-operation-read-only-p operation)
                (and (not (session-read-only-p session))
                     (mode-document-editable-p mode)))
      (error 'document-operation-not-allowed
             :mode mode
             :operation operation
             :node node
             :capability :document.read-only))
    (unless (mode-allows-operation-p mode operation :node node)
      (error 'document-operation-not-allowed
             :mode mode
             :operation operation
             :node node
             :capability (or (and node (document-node-capability node))
                             (document-operation-capability operation))))
    t))

;;; ---------------------------------------------------------------------------
;;; 对象命中
;;; ---------------------------------------------------------------------------

(defgeneric session-object-at (session position)
  (:documentation
   "POSITION 所在节点如果是行内对象，返回那个对象；否则 NIL。

surface 的点击先经过这里，再决定交给 `INLINE-OBJECT-CLICK` 还是只选中对象。"))

(defmethod session-object-at ((session document-session) position)
  (let* ((document (session-document session))
         (index (doc:document-position-index position))
         (count (doc:document-node-count document)))
    (when (< -1 index count)
      (let ((node (doc:document-node-at document index)))
        (when (typep node 'doc:inline-object)
          (doc:node-object node))))))

;;; ---------------------------------------------------------------------------
;;; 位置与节点
;;;
;;; document position 的规范写法把「run 末尾」写成下一个节点的 offset 0，只有
;;; text-run 内部才有非零 offset。界面层的光标常常存成 offset = 长度，这里统一折回
;;; 规范写法；buffer backend 的映射函数也只接受规范位置。
;;; ---------------------------------------------------------------------------

(defun %canonical-document-position (document position)
  "把 POSITION 折成规范的 document 位置；越界或非法位置报 boundary error。"
  (let* ((index (doc:document-position-index position))
         (offset (doc:document-position-offset position))
         (count (doc:document-node-count document)))
    (cond
      ((= index count)
       (unless (zerop offset)
         (error 'doc:document-boundary-error :document document
                                             :position position))
       (doc:make-document-position count 0))
      ((or (< index 0) (> index count))
       (error 'doc:document-boundary-error :document document :position position))
      (t
       (let ((node (doc:document-node-at document index)))
         (cond
           ((typep node 'doc:text-run)
            (let ((length (length (doc:node-text node))))
              (cond ((or (minusp offset) (> offset length))
                     (error 'doc:document-boundary-error :document document
                                                         :position position))
                    ((= offset length)
                     (doc:make-document-position (1+ index) 0))
                    (t position))))
           ((zerop offset) position)
           (t (error 'doc:document-boundary-error :document document
                                               :position position))))))))

(defun %canonical-document-range (document range)
  "把 RANGE 的两端都折成规范位置，并确认 START 不晚于 END。"
  (let ((start (%canonical-document-position
                document (doc:document-range-start range)))
        (end (%canonical-document-position
              document (doc:document-range-end range))))
    (unless (doc:position<= start end)
      (error 'doc:document-boundary-error :document document :position start))
    (doc:make-document-range start end)))

(defun %coerce-session-nodes (nodes)
  "把 NODES 化成 document 节点表。

接受 NIL、单个节点、字符串（→ 一个 text-run）或它们的列表。命令层可以直接写
字符串，不必自己造 text-run。"
  (let ((list (cond ((null nodes) '())
                    ((typep nodes 'doc:node) (list nodes))
                    ((stringp nodes) (list nodes))
                    ((listp nodes) nodes)
                    (t (error "~s 不是 document 节点、字符串或它们的表。" nodes)))))
    ;; 空 text-run 没有内容也没有内部缝隙；先丢掉，插入/替换的位置才不会把它算进去。
    (remove-if (lambda (node)
                 (and (typep node 'doc:text-run)
                      (zerop (length (doc:node-text node)))))
               (loop for node in list
                     collect (cond ((typep node 'doc:node) node)
                                   ((stringp node) (doc:make-text-run node))
                                   (t (error "~s 不是 document 节点。" node)))))))

(defun %ensure-text-nodes (session operation nodes)
  "NODES 只能含文本 run / line-break；否则报操作不允许。

`:INSERT-TEXT` / `:REPLACE-TEXT` 是文本操作，混进 inline object 或 block 会在打开
事务之前被拒绝 —— text-mode 的边界就是靠这里落到实处的。"
  (dolist (node nodes)
    (unless (member (doc:node-kind node) '(:text :line-break) :test #'eq)
      (error 'document-operation-not-allowed
             :mode (session-mode session)
             :operation operation
             :node node
             :capability (document-node-capability node)))))

(defun %ensure-text-range (session operation range)
  "RANGE 覆盖的节点只能含文本 run / line-break；否则报操作不允许。

RANGE 已经规范化过，所以「end 在某个节点之前」就是 end offset 为 0，那个节点不
算被删除，也不该被检查。"
  (let* ((document (session-document session))
         (count (doc:document-node-count document))
         (start (doc:document-range-start range))
         (end (doc:document-range-end range))
         (first (doc:document-position-index start))
         (last (doc:document-position-index end))
         (last-included (if (plusp (doc:document-position-offset end))
                            last
                            (1- last))))
    (loop for index from first to last-included
          when (and (>= index 0) (< index count))
            do (let ((node (doc:document-node-at document index)))
                 (unless (member (doc:node-kind node) '(:text :line-break)
                                 :test #'eq)
                   (error 'document-operation-not-allowed
                          :mode (session-mode session)
                          :operation operation
                          :node node
                          :capability (document-node-capability node)))))))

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

(defun %tree-document-insert (document position nodes)
  "在 POSITION 插入 NODES，返回插入后的位置；POSITION 可以在 run 内部。"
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
  (let ((position (%tree-document-delete document range)))
    (if (null nodes)
        position
        (%tree-document-insert document position nodes))))

;;; ---------------------------------------------------------------------------
;;; backend 分发
;;; ---------------------------------------------------------------------------

(defun %session-insert (session position nodes)
  "在 POSITION 插入 NODES；返回插入后的位置。"
  (ecase (session-backend session)
    (:buffer (doc:document-insert (session-document session) position nodes))
    (:tree (%tree-document-insert (session-document session) position nodes))
    (:builder (error 'doc:document-immutable-error
                     :document (session-document session)
                     :operation :insert))))

(defun %session-delete (session range)
  "删除 RANGE；返回删除发生的位置。"
  (ecase (session-backend session)
    (:buffer (doc:document-delete (session-document session) range))
    (:tree (%tree-document-delete (session-document session) range))
    (:builder (error 'doc:document-immutable-error
                     :document (session-document session)
                     :operation :delete))))

(defun %session-replace (session range nodes)
  "用 NODES 替换 RANGE；返回替换后的位置。"
  (ecase (session-backend session)
    (:buffer (doc:document-replace (session-document session) range nodes))
    (:tree (%tree-document-replace (session-document session) range nodes))
    (:builder (error 'doc:document-immutable-error
                     :document (session-document session)
                     :operation :replace))))

;;; ---------------------------------------------------------------------------
;;; Session 的编辑入口
;;; ---------------------------------------------------------------------------

(defun %session-caret-range (session)
  "以当前光标为中心的空 range；没有 range 参数时的缺省。"
  (let ((caret (view-state-caret (session-view-state session))))
    (doc:make-document-range caret caret)))

(defun %session-edit-range (session range)
  "RANGE 缺省取选区；没有选区就取光标处的空 range。"
  (or range
      (view-state-selection (session-view-state session))
      (%session-caret-range session)))

(defun %session-note-edit (state position)
  "把编辑后的位置写进 view state：光标移动，选区清掉。"
  (setf (view-state-caret state) position
        (view-state-selection state) nil)
  position)

(defun %document-top-undo-transaction (document)
  "缓冲区用 Cluffer 的 document undo 栈；tree document 用 doc 的栈。"
  (if (typep document 'standard-buffer)
      (first (buffer-document-undo-stack document))
      (doc:document-top-undo-transaction document)))

(defun %document-top-redo-transaction (document)
  (if (typep document 'standard-buffer)
      (first (buffer-document-redo-stack document))
      (doc:document-top-redo-transaction document)))

(defun %session-owns-transaction-p (session transaction)
  "This session may undo/redo TRANSACTION (the document's global top).

Sessions only walk back entries **they produced**: the undo stack is per document,
and a second pane showing the same document must not undo the first pane's edit.
Ownership is stamped on the transaction by %WITH-SESSION-TRANSACTION."
  (and transaction
       (eq (doc:document-transaction-owner transaction) session)))

(defun %stamp-session-transaction (session document)
  "Mark DOCUMENT's open transaction as SESSION's, unless someone already did.

The command loop may have opened the transaction before the first SESSION-EDIT
(the normal command case); the first edit through a session decides who owns the
resulting undo entry.  A later edit through another pane on the same document
must not steal it."
  (let ((transaction (doc:current-document-transaction document)))
    (when (and transaction
               (null (doc:document-transaction-owner transaction)))
      (setf (doc:document-transaction-owner transaction) session))
    transaction))

(defmacro %with-session-transaction ((session document) &body body)
  "在 DOCUMENT 上开事务执行 BODY，并把事务记成 SESSION 的（撤销归属）。

没有外层事务时自己开一条；有（命令循环开的）就并进去。两种情况都把当前事务的
OWNER 标成 SESSION，SESSION-UNDO 据此判断能不能撤全局栈顶。"
  `(doc:with-document-transaction (,document)
     (%stamp-session-transaction ,session ,document)
     ,@body))

(defgeneric session-edit (session operation &key range nodes attributes)
  (:documentation
   "在 SESSION 上执行一个 document 操作。

顺序固定：能力检查 → 位置/节点规范化 → 打开 document 事务 → 通过 document 协议
改内容 → 提交 → 更新光标/选区。被拒绝或位置非法的操作在打开事务之前就报错，不产生
半截修改。ATTRIBUTES 留给结构操作（:WRAP-INLINE 等），文本操作目前忽略。"))

(defmethod session-edit ((session document-session) operation
                         &key range nodes attributes)
  (declare (ignore attributes))
  ;; 能力检查在最前：被拒绝的操作连位置都不读，更不会打开事务。
  (ensure-document-operation session operation)
  (unless (member operation '(:insert-text :delete-text :replace-text
                              :insert-object :insert-block)
                  :test #'eq)
    (error 'document-operation-unsupported
           :mode (session-mode session)
           :operation operation))
  (let* ((document (session-document session))
         (state (session-view-state session))
         (nodes (%coerce-session-nodes nodes))
         (canonical-range
           (%canonical-document-range
            document
            (if (eq operation :insert-text)
                (or range (%session-caret-range session))
                (%session-edit-range session range)))))
    (ecase operation
      (:insert-text
       (%ensure-text-nodes session operation nodes)
       (unless (doc:range-empty-p canonical-range)
         (error "~s 的 RANGE 必须是空区间；替换请用 :REPLACE-TEXT。" operation))
       (let ((position (doc:document-range-start canonical-range)))
         (if (null nodes)
             (%session-note-edit state position)
             (let ((new (%with-session-transaction (session document)
                          (%session-insert session position nodes))))
               (%session-note-edit state new)))))
      (:delete-text
       (%ensure-text-range session operation canonical-range)
       (if (doc:range-empty-p canonical-range)
           (%session-note-edit state (doc:document-range-start canonical-range))
           (let ((new (%with-session-transaction (session document)
                        (%session-delete session canonical-range))))
             (%session-note-edit state new))))
      (:replace-text
       (%ensure-text-range session operation canonical-range)
       (%ensure-text-nodes session operation nodes)
       (cond
         ((and (doc:range-empty-p canonical-range) (null nodes))
          (%session-note-edit state (doc:document-range-start canonical-range)))
         ((doc:range-empty-p canonical-range)
          (let ((new (%with-session-transaction (session document)
                       (%session-insert
                        session
                        (doc:document-range-start canonical-range)
                        nodes))))
            (%session-note-edit state new)))
         ((null nodes)
          (let ((new (%with-session-transaction (session document)
                       (%session-delete session canonical-range))))
            (%session-note-edit state new)))
         (t
          (let ((new (%with-session-transaction (session document)
                       (%session-replace session canonical-range nodes))))
            (%session-note-edit state new)))))
      ((:insert-object :insert-block)
       (unless (= 1 (length nodes))
         (error "~s 一次只能插入一个节点，收到 ~d 个。"
                operation (length nodes)))
       (let ((node (first nodes)))
         (unless (eq (doc:node-kind node)
                     (if (eq operation :insert-object)
                         :inline-object
                         :block))
           (error "~s 的节点种类不对：~s。" operation (doc:node-kind node)))
         ;; 操作能力之外还要过节点能力（链接/图片/公式/块种类）。
         (ensure-document-operation session operation :node node)
         (let ((new (%with-session-transaction (session document)
                      (%session-replace session canonical-range
                                        (list node)))))
           (%session-note-edit state new)))))))

;;; ---------------------------------------------------------------------------
;;; codec 与撤销
;;; ---------------------------------------------------------------------------

(defgeneric session-parse (session source)
  (:documentation "用 SESSION 的 mode 把 SOURCE 解析成 document。"))

(defmethod session-parse ((session document-session) source)
  (mode-parse-document (session-mode session) source))

(defgeneric session-serialize (session)
  (:documentation "把 SESSION 的 document 按 mode 序列化。"))

(defmethod session-serialize ((session document-session))
  (mode-serialize-document (session-mode session) (session-document session)))

(defun %clamp-session-view-state (session)
  "编辑历史变了之后把光标夹回 document 内，并清掉可能失效的选区。"
  (let* ((document (session-document session))
         (count (doc:document-node-count document))
         (state (session-view-state session))
         (caret (view-state-caret state))
         (index (min (max 0 (doc:document-position-index caret)) count))
         (offset (doc:document-position-offset caret)))
    (setf (view-state-caret state)
          (if (< index count)
              (let ((node (doc:document-node-at document index)))
                (if (typep node 'doc:text-run)
                    (doc:make-document-position
                     index (min offset (length (doc:node-text node))))
                    (doc:make-document-position index 0)))
              (doc:make-document-position count 0))
          (view-state-selection state) nil)
    session))

(defgeneric session-undo (session)
  (:documentation "撤销 SESSION 最近一次 document 事务；没有历史时返回 NIL。"))

(defgeneric session-redo (session)
  (:documentation "重做 SESSION 最近撤销的 document 事务；没有历史时返回 NIL。"))

(defmethod session-undo ((session document-session))
  (let* ((document (session-document session))
         (transaction (%document-top-undo-transaction document)))
    ;; 只有全局栈顶那条事务属于本 session 时才撤销；别的窗格又改过就先不动，
    ;; 免得把别人的编辑一起撤掉。合并过的连续打字保留最早那条事务，OWNER 不变。
    (when (%session-owns-transaction-p session transaction)
      (prog1 (doc:document-undo document)
        (%clamp-session-view-state session)))))

(defmethod session-redo ((session document-session))
  (let* ((document (session-document session))
         (transaction (%document-top-redo-transaction document)))
    (when (%session-owns-transaction-p session transaction)
      (prog1 (doc:document-redo document)
        (%clamp-session-view-state session)))))
