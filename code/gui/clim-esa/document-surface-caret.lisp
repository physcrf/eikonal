;;; 光标与选区：pixel、normalize、set/copy。
;;; 布局见 DOCUMENT-SURFACE-LAYOUT.LISP。
(cl:in-package #:eikonal.editor.surface)

;; 光标一动就要把 INFO 条的行号刷掉；这两个函数在后面的文件里（GUI-EVENTS.LISP /
;; GUI.LISP），本文件先加载，先说一声免得编译时当成没定义。
(declaim (ftype (function (t) t) editor-window)
         (ftype (function (&optional t) t) refresh-editor-info-pane)
         ;; 定义在 DOCUMENT-SURFACE-MOTION.LISP（本文件之后加载）；复制块内
         ;; 部分选区时用它取纯文本，避免 DOCUMENT-FRAGMENT 的根级边界错误。
         (ftype (function (t t) t) eikonal.editor.surface:document-surface-range-plain-text))

;;; ---------------------------------------------------------------------------
;;; 光标与选区
;;; ---------------------------------------------------------------------------

(defun canonical-document-position (document position)
  "POSITION 在 DOCUMENT 里的**唯一**拼法：直接走协议的规范缝隙。

2026-12-11：这里以前自己夹取、并且**保留** `(run, len)`，声称「读的时候才折」。
于是同一个缝隙在 view state 里可以有两种拼法：`(0,3)` 和 `(1,0)`；`POSITION=` 只比
拼法，布局和绘制也各按一种解释 —— 同一个位置画在两个屏幕格，后续按键的行为就取决于
你从哪边到达。现在写入就折成协议拼法（`(run, len)` → 下一个缝隙），drawing/moving
只看到一种位置。

不合法的位置（例如 `LINE-BREAK` 内部的 `(1,1)`）才回落到旧的夹取规则：脚本/点击
偶尔会给出这类值，宁可夹到最近的合法缝隙，也不要让非法位置躺进 view state。"
  ; swallow-ok: 光标位置 canonical 化回落原位置；只影响 caret 显示/定位
  (let ((canonical (ignore-errors
                     (doc:document-position-canonical document position))))
    (if canonical
        canonical
        (let ((count (doc:document-node-count document))
              (path (doc:document-position-path position))
              (index (doc:document-position-index position))
              (offset (doc:document-position-offset position))
              (internal (doc:document-position-internal position)))
          (cond
            ((> (length path) 1)
             (doc:make-document-position-path path (max 0 offset) internal))
            ((zerop count)
             (doc:make-document-position 0 0))
            ((>= index count)
             (doc:make-document-position count 0))
            (t
             (let ((node (doc:document-node-at document index)))
               (if (eq (doc:node-kind node) :text)
                   (doc:make-document-position
                    index (min (max 0 offset)
                               (length (doc:node-text node)))
                    internal)
                   (doc:make-document-position index 0 internal)))))))))

(defun document-surface-caret (pane)
  "PANE 的光标，折成规范位置；空文档给 (0,0)。

**INDEX == 节点数是合法位置**（文档末尾）：BUFFER-DOCUMENT-POSITION 把「行尾」折成
下一个节点的下标，整篇末尾就是 `(count, 0)`。这里把末尾折成最后一个文字节点的末尾
（画在最后一个字**后面**），其他位置用 `CANONICAL-DOCUMENT-POSITION` 规范化；
块内路径（深度 > 1）不折。"
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (document (and session (base:session-document session)))
         (state (and session (base:session-view-state session)))
         ;; FM1.5：显示 caret 从 session 的 text-cursor 镜像读位置；view-state 仍是
         ;; 写入的暂存，`SESSION-FOCUS-CURSOR` 读时会对齐。
         (raw (and state
                   (eikonal.focus:location-position
                    (eikonal.focus:cursor-location
                     (base:session-focus-cursor session))))))
    (when (and document state raw)
      (let* ((count (doc:document-node-count document))
             (caret (canonical-document-position document raw))
             (path (doc:document-position-path caret))
             (index (doc:document-position-index caret)))
        (if (and (= (length path) 1)
                 (plusp count)
                 (>= index count))
            (let* ((last (1- count))
                   (node (doc:document-node-at document last)))
              (if (eq (doc:node-kind node) :text)
                  (doc:make-document-position
                   last (length (doc:node-text node)))
                  (doc:make-document-position count 0)))
            caret)))))

(defgeneric document-surface-caret-moved (pane direction)
  (:documentation
   "光标真的移动之后调用的旁路通知；DIRECTION 是 :LEFT/:RIGHT/:UP/:DOWN。
默认不做事。聊天面板用它做两件事：往上走就停跟底，以及给流式刷新让路。")
  (:method ((pane t) direction)
    (declare (ignore pane direction))
    nil)
  (:method ((pane eikonal.editor.surface:document-surface-pane) direction)
    "任何 surface 上移光标都算「人在动」：流式刷新据此让路（见 `CHAT-CARET-BUSY-P`）。

以前只有聊天输入框/对话区记这个时刻，于是**在编辑区**按方向键时流式刷新仍是 60ms
一次整段重排（20~30ms/次）：按键排在重排后面，一按一卡；手停下来时队列里还有一串
键在走，看上去就是光标「滑行」（用户 2026-11-16 报的「思考的时候光标移动卡顿」）。

INFO 条的行号也在这里补一次：移动命令在命令边界关掉了整帧重画（见
COMMAND-INHIBITS-FRAME-REDISPLAY-P），只重画 INFO 那一小条比整帧便宜得多，
不补的话 `L<n>` 要等到下一次不被抑制的命令才动（用户 2026-12-04 报）。"
    (declare (ignore direction))
    (let ((frame (with-noted-errors ()
                    (eikonal.clim:pane-frame pane))))
      (when (typep frame 'eikonal)
        (setf (frame-chat-caret-activity-at frame) (get-internal-real-time))
        (when (eq pane (editor-window frame))
          (refresh-editor-info-pane frame))))))

(defun document-surface-caret-boundary-p (pane)
  "光标是否正好落在**软换行边界**上（同一个 offset 既是上一行行尾、又是下一行行首）。

块内路径位置也走 `LAYOUT-PATH-CARET` 的边界判定：块里的长段落同样折行，以前只问
`LAYOUT-CARET`（扁平位置），块内的边界永远回答 NIL，点击/拖动定不了侧。
"
  (let* ((layout (eikonal.editor.surface:document-surface-layout pane))
         (caret (document-surface-caret pane)))
    (when (and layout caret)
      (nth-value 4 (eikonal.typesetting:layout-stop-geometry layout caret)))))

(defparameter +inline-object-caret-gap+ 3.0
  "文档光标紧跟在一个行内对象后面时，向右让出的像素。

公式/图片最后一个字形正好在对象右缘；方块光标从右缘起画会贴住甚至盖住最后一笔
（用户 2026-11-24：sqrt{ss+2} 从右边退出后光标和 2 挨得太近）。只影响文档边界
光标，公式内部的结构光标不变。")

(defun %document-surface-ordered-range (first second)
  (if (doc:position<= first second)
      (doc:make-document-range first second)
      (doc:make-document-range second first)))

(defun eikonal.editor.surface:document-surface-mark (pane)
  "PANE 所在 session cursor 的 ANCHOR（UC1.4：pane 不再有自己的 mark 槽）。"
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (cursor (and session (base:session-focus-cursor session))))
    (and cursor (eikonal.focus:cursor-anchor cursor))))

(defun (setf eikonal.editor.surface:document-surface-mark) (value pane)
  "兼容 setter：写 cursor 的 ANCHOR；非 NIL 即活动选区。"
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (cursor (and session (base:session-focus-cursor session))))
    (when cursor
      (setf (eikonal.focus:cursor-anchor cursor) value
            (eikonal.focus:cursor-selection-active-p cursor) (and value t)))
    value))

(defun document-surface-selection (pane)
  (let ((session (eikonal.editor.surface:document-surface-session pane)))
    (and session (base:view-state-selection (base:session-view-state session)))))

(defun document-surface-set-selection (pane range)
  "直接设置选区；调用方负责 range 合法。"
  (let ((session (eikonal.editor.surface:document-surface-session pane)))
    (when session
      (base:ensure-document-operation session :select)
      (setf (base:view-state-selection (base:session-view-state session)) range)
      range)))

(defun document-surface-fold-block-gap (document position &optional layout)
  "把「块路径上的缝隙」折成块内第一个叶子缝隙；其它位置原样返回。

实现在排版层（`EIKONAL.TYPESETTING:FOLD-BLOCK-GAP`），因为纵向移动的细胞函数也要
用它：判断的位置必须是 `SET-CARET` 最终写入的位置。

有版面时改走 `LAYOUT-FOLD-BLOCK-GAP`：块前面的缝隙如果坐在上一行行尾，就不能折进
块内第一行（否则按 End/C-e、点击行尾或按上/下会把光标跳进下一个块）。这个判断和
布局几何共用同一条规则，界面存储不再另立一套「块路径一律折」的规则。"
  (if layout
      (eikonal.typesetting:layout-fold-block-gap layout position)
      (eikonal.typesetting:fold-block-gap document position)))

(defun document-surface-clear-caret-presentation (pane)
  "清掉只属于上一个光标位置的呈现状态：软换行侧、goal 列、行首前缀停靠位。

位置写入和内容编辑（会改变光标位置）都要调它。以前只有 SET-CARET 清；编辑走
SESSION-EDIT 直接改 cursor，软换行侧/goal/prefix 会留到下一键，导致后续上下或
删行按旧状态判断。"
  (setf (eikonal.editor.surface:document-surface-caret-affinity pane) nil
        (eikonal.editor.surface:document-surface-caret-goal pane) nil
        (eikonal.editor.surface:document-surface-caret-prefix pane) nil)
  pane)

(defmethod eikonal.base:session-caret-changed
    ((session base:document-session) position)
  "SESSION 的光标写入后，清掉同一 frame 里显示 SESSION 的窗格呈现状态。

`SESSION-SET-CARET` 的调用方（链接、标签页、标题/章节跳转、舞台恢复）有的只拿
session、不经过 `DOCUMENT-SURFACE-SET-CARET`；软换行侧、goal、前缀停靠位如果不
在这里清，下一次导航仍按旧位置判断。"
  (declare (ignore position))
  (let ((document (base:session-document session))
        (frame (and (boundp 'eikonal.clim:*application-frame*)
                    eikonal.clim:*application-frame*)))
    (when (and document frame)
      (with-noted-errors ()
        (flet ((clear-pane (pane)
                 (when (and (typep pane 'document-surface-pane)
                            (eq (document-surface-session pane) session))
                   (document-surface-clear-caret-presentation pane))))
          (if (typep frame 'eikonal)
              (dolist (pane (eikonal.editor.base:document-view-panes
                             document frame))
                (clear-pane pane))
              ;; document-editor 等独立 frame 没有 EIKONAL 的主窗格访问器；
              ;; FRAME-PANES 给的是顶层 vrack，必须递归走 sheet 树。
              (labels ((walk (pane)
                         (clear-pane pane)
                         (dolist (child (with-noted-errors ()
                                          (eikonal.clim:sheet-children pane)))
                           (walk child))))
                (let ((all (eikonal.clim:frame-panes frame)))
                  (dolist (top (if (listp all) all (list all)))
                    (walk top))))))))))

(defun document-surface-set-caret (pane position)
  "移动光标；有 mark 时把选区更新为 mark..POSITION，否则清掉选区。

从外面（点击、搜索、命令）设光标时把软换行边界的那一侧复位到默认（上一行行尾）；
方向键自己跨边界时会在调用之后重新设 `DOCUMENT-SURFACE-CARET-AFFINITY'。"
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (state (and session (base:session-view-state session)))
         (document (and session (base:session-document session)))
         (position (if document
                       (canonical-document-position document position)
                       position)))
    (when state
      ;; 光标不能落进折叠隐藏的块：先展开覆盖它的折叠（只改 view state），
      ;; 版面缓存跟着失效，下一次 display 重新排。
      (when (and document position
                 (block-fold-unfold-position session position))
        (eikonal.editor.surface:document-surface-invalidate-layout pane))
      ;; 光标由任何路径挪动：旧的软换行侧与旧 goal column 都作废，行首前缀里的
      ;; 停止位也一样（前缀不是文档位置，移动位置就等于离开前缀）。放在这里，
      ;; 点击/搜索/撤销/翻页不需要各自记着清。
      ;; 块路径只有在它就是该行行尾时才是合法的光标停点（排版层行尾位置就是块前
      ;; 缝隙）；在块自己的第一行则仍折进第一个叶子。用版面判断，而不是无条件折。
      (setf position
            (document-surface-fold-block-gap
             document position
             (and (typep pane 'document-surface-pane)
                  (document-surface-pane-layout pane))))
      (document-surface-clear-caret-presentation pane)
      (setf (base:view-state-caret state) position)
      ;; UC1.4：选区由 cursor 的 ANCHOR..location 派生。mark 存在时移动 caret
      ;; 就重新激活选区（旧 pane mark 的语义）；mark 为 NIL 时没有选区。
      (let ((cursor (base:session-focus-cursor session)))
        (when (eikonal.focus:cursor-anchor cursor)
          (setf (eikonal.focus:cursor-selection-active-p cursor) t))))
    position))

(defun document-surface-set-mark (pane)
  "把选区锚点放到当前光标；返回 mark。"
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (cursor (and session (base:session-focus-cursor session))))
    (when session
      (base:ensure-document-operation session :select)
      (let ((mark (document-surface-caret pane)))
        (setf (eikonal.focus:cursor-anchor cursor) mark
              ;; 刚设锚点时还没有选区；下一次移动 caret 才把 active 打开。
              (eikonal.focus:cursor-selection-active-p cursor) nil)
        mark))))

(defun document-surface-clear-mark (pane)
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (cursor (and session (base:session-focus-cursor session))))
    (when cursor
      (setf (eikonal.focus:cursor-anchor cursor) nil
            (eikonal.focus:cursor-selection-active-p cursor) nil))
    pane))

(defun document-surface-select-object (pane index)
  "只选中 INDEX 处的节点（不进入对象编辑）。"
  (document-surface-select-object-path pane (vector index)))

(defun %document-path-after-node (path)
  "PATH's node, then its next sibling (or the gap after the last child)."
  (let ((after (copy-seq path)))
    (incf (aref after (1- (length after))))
    after))

(defun document-surface-select-object-path (pane path)
  "Select the node at document PATH (a vector), including block children.

A display equation is an inline object inside a block; its path is e.g. #(1 0),
so the old top-level INDEX could only select the whole block."
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (state (and session (base:session-view-state session)))
         (start (doc:make-document-position-path path 0))
         (end (doc:make-document-position-path
               (%document-path-after-node path) 0)))
    (when state
      (base:ensure-document-operation session :select)
      ;; 走唯一的 caret 写入点：它会同步 buffer point、清旧侧/goal、展开折叠。
      ;; 之后 selection setter 把 range 折成 cursor 的 anchor（caret 停在 start，
      ;; anchor 落在 end），不再有 pane mark 的第二份写点。
      (document-surface-set-caret pane start)
      (setf (base:view-state-selection state)
            (doc:make-document-range start end)))
    start))

(defun %document-surface-normalize-position (document position)
  "选区端点折成 fragment 合法的节点边界（行尾 = 下一节点 0）。

**嵌套路径原样保留**：块内选区的端点如果折成根下标，C-k/复制会拿块首去
拼 range，最后删/复制整块（2026-12-06 块内 C-k 事故）。块内文本只夹 offset，
不再丢掉 path。
"
  (let ((path (doc:document-position-path position))
        (offset (doc:document-position-offset position)))
    (if (> (length path) 1)
        (let ((node (with-noted-errors ()
                      (doc:document-node-at-path document path))))
          (cond
            ((and node (eq (doc:node-kind node) :text))
             (doc:make-document-position-path
              path (min offset (length (doc:node-text node)))))
            ((and node (plusp offset))
             (doc:make-document-position-path path 0))
            (t position)))
        (let ((index (doc:document-position-index position)))
          (let ((node (and (< index (doc:document-node-count document))
                           (doc:document-node-at document index))))
            (cond
              ((and node (eq (doc:node-kind node) :text))
               (if (>= offset (length (doc:node-text node)))
                   (doc:make-document-position (1+ index) 0)
                   (doc:make-document-position index offset)))
              ((and node (plusp offset))
               (doc:make-document-position index 0))
              (t position)))))))

(defun %document-surface-normalize-range (document range)
  (let* ((start (%document-surface-normalize-position
                 document (doc:document-range-start range)))
         (end (%document-surface-normalize-position
               document (doc:document-range-end range))))
    (if (doc:position<= start end)
        (doc:make-document-range start end)
        (doc:make-document-range end start))))

(defun %document-nested-sibling-nodes (document start end)
  "Nodes for a range that selects whole siblings inside a block, or NIL.

DOCUMENT-FRAGMENT only understands top-level positions; a display equation is
a child of a block (#(2 0)), so copying its selected node produced an empty
fragment.  This handles the common same-parent case."
  (let ((start-path (doc:document-position-path start))
        (end-path (doc:document-position-path end)))
    (when (and (> (length start-path) 1)
               (= (length start-path) (length end-path))
               (equalp (subseq start-path 0 (1- (length start-path)))
                       (subseq end-path 0 (1- (length end-path))))
               (zerop (doc:document-position-offset start))
               (zerop (doc:document-position-offset end)))
      (let* ((depth (length start-path))
             (parent-path (subseq start-path 0 (1- depth)))
             (parent (if (= depth 2)
                         (doc:document-node-at document (aref parent-path 0))
                         (doc:document-node-at-path document parent-path)))
             (from (aref start-path (1- depth)))
             (to (aref end-path (1- depth))))
        (when (and parent (< from to))
          (let ((children (doc:node-children parent)))
            (when (and (<= to (length children)))
              (coerce (subseq children from to) 'list))))))))

(defun document-copy-fragment-for-range (document range)
  "The copy value for RANGE: a string, a fragment, or the whole-node fallback.

When an endpoint lies inside an inline object, ask the object to clip that side
and combine it with the text/nodes around it.  A compound formula path returns
NIL from the object, and the caller falls back to the ordinary fragment so a
mixed selection never silently loses content."
  (let* ((start (doc:document-range-start range))
         (end (doc:document-range-end range))
         (start-internal (and start (doc:document-position-internal start)))
         (end-internal (and end (doc:document-position-internal end)))
         (start-index (and start (doc:document-position-index start)))
         (end-index (and end (doc:document-position-index end)))
         (nodes (doc:document-nodes document)))
    (let ((nested (%document-nested-sibling-nodes document start end)))
      (when nested
        (return-from document-copy-fragment-for-range
          (doc:make-document-fragment :nodes nested))))
    (cond
      ((and start-internal end-internal (= start-index end-index))
       (let* ((node (nth start-index nodes))
              (object (and (eq (doc:node-kind node) :inline-object)
                           (doc:node-object node)))
              (copy (and object
                         (inline-object-copy-object
                          object start-internal end-internal))))
         (cond ((stringp copy) copy)
               (copy (doc:make-document-fragment
                      :nodes (list (doc:make-inline-object copy))))
               (t (doc:document-fragment document range)))))
      ((or start-internal end-internal)
       (let* ((start-node (nth start-index nodes))
              (end-node (nth end-index nodes))
              (start-value
                (if start-internal
                    (let* ((object (doc:node-object start-node))
                           (copy (inline-object-copy-object object start-internal nil)))
                      (cond ((stringp copy) (list (doc:make-text-run copy)))
                            (copy (list (doc:make-inline-object copy)))
                            (t nil)))
                    (let ((text (doc:node-text start-node)))
                      (when (> (length text) (doc:document-position-offset start))
                        (list (doc:make-text-run
                               (subseq text (doc:document-position-offset start))
                               :attributes (doc:node-attributes start-node)))))))
              (end-value
                (if end-internal
                    (let* ((object (doc:node-object end-node))
                           (copy (inline-object-copy-object object nil end-internal)))
                      (cond ((stringp copy) (list (doc:make-text-run copy)))
                            (copy (list (doc:make-inline-object copy)))
                            (t nil)))
                    (let ((text (doc:node-text end-node))
                          (offset (doc:document-position-offset end)))
                      (when (plusp offset)
                        (list (doc:make-text-run
                               (subseq text 0 (min offset (length text)))
                               :attributes (doc:node-attributes end-node))))))))
         (if (or (null start-value) (null end-value))
             (doc:document-fragment document range)
             (doc:make-document-fragment
              :nodes (append start-value
                             (subseq nodes (1+ start-index) end-index)
                             end-value)))))
      (t (doc:document-fragment document range)))))

(defun document-surface-copy (pane)
  "把当前选区复制成 document fragment 并放入 kill ring；没有选区给 NIL。

只读 session 也能复制：`:COPY` 不是编辑操作，`ENSURE-DOCUMENT-OPERATION` 对它不看
可编辑门。
"
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (state (and session (base:session-view-state session)))
         (range (and state (base:view-state-selection state))))
    (when (and session range (not (doc:range-empty-p range)))
      (base:ensure-document-operation session :copy)
      (let* ((document (base:session-document session))
             (normalized (%document-surface-normalize-range document range))
             (start (doc:document-range-start normalized))
             (end (doc:document-range-end normalized))
             (start-internal (doc:document-position-internal start))
             (end-internal (doc:document-position-internal end)))
        ;; A selection inside one inline object may have internal endpoints even
        ;; though the document nodes only see "the whole object".  Ask the object
        ;; to clip; a string goes to the ring as text, a value as a node fragment.
        (when (and start-internal end-internal
                   (= (doc:document-position-index start)
                      (doc:document-position-index end)))
          (let* ((index (doc:document-position-index start))
                 (node (doc:document-node-at document index))
                 (object (and (eq (doc:node-kind node)
                                  :inline-object)
                              (doc:node-object node)))
                 (copy (and object
                            (inline-object-copy-object
                             object start-internal end-internal))))
            (cond
              ((stringp copy)
               (base:kill-ring-push copy)
               (return-from document-surface-copy (base:kill-ring-current)))
              (copy
               (base:kill-ring-push
                (doc:make-document-fragment
                 :nodes (list (doc:make-inline-object copy))))
               (return-from document-surface-copy (base:kill-ring-current))))))
        ;; 块内部分选区：document fragment 只接受根级边界，降级成纯文本
        ;; 字符串（整块兄弟选区仍由 DOCUMENT-COPY-FRAGMENT-FOR-RANGE 处理）。
        (when (and (or (> (length (doc:document-position-path start)) 1)
                       (> (length (doc:document-position-path end)) 1))
                   (null (%document-nested-sibling-nodes document start end)))
          (let ((text (eikonal.editor.surface:document-surface-range-plain-text document normalized)))
            (when (plusp (length text))
              (base:kill-ring-push text)
              (return-from document-surface-copy (base:kill-ring-current)))))
        (let ((value (document-copy-fragment-for-range document normalized)))
          (base:kill-ring-push value)
          value)))))
