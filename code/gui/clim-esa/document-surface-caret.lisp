;;; 光标与选区：pixel、normalize、set/copy。
;;; 布局见 DOCUMENT-SURFACE-LAYOUT.LISP。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 光标与选区
;;; ---------------------------------------------------------------------------

(defun canonical-document-position (document position)
  "POSITION 在 DOCUMENT 里的规范拼法：下标 0..节点数，文本偏移不超长度，
非文本节点的偏移一律 0；块内路径（深度 > 1）原样保留，偏移交给路径/版面解释。

文档末尾保留协议的 `(count, 0)`；`DOCUMENT-SURFACE-CARET` 在读的时候才把它折成
「最后一个文字节点的末尾」供绘制/插入。写入时就规范，非法位置（例如落在一个
LINE-BREAK 内部的 `(1,1)`）不会躺进 view state 等读侧去猜。"
  (let ((count (eikonal.document:document-node-count document))
        (path (eikonal.document:document-position-path position))
        (index (eikonal.document:document-position-index position))
        (offset (eikonal.document:document-position-offset position))
        (internal (eikonal.document:document-position-internal position)))
    (cond
      ((> (length path) 1)
       (eikonal.document:make-document-position-path path (max 0 offset) internal))
      ((zerop count)
       (eikonal.document:make-document-position 0 0))
      ((>= index count)
       (eikonal.document:make-document-position count 0))
      (t
       (let ((node (eikonal.document:document-node-at document index)))
         (if (eq (eikonal.document:node-kind node) :text)
             (eikonal.document:make-document-position
              index (min (max 0 offset)
                         (length (eikonal.document:node-text node)))
              internal)
             (eikonal.document:make-document-position index 0 internal)))))))

(defun document-surface-caret (pane)
  "PANE 的光标，折成规范位置；空文档给 (0,0)。

**INDEX == 节点数是合法位置**（文档末尾）：BUFFER-DOCUMENT-POSITION 把「行尾」折成
下一个节点的下标，整篇末尾就是 `(count, 0)`。这里把末尾折成最后一个文字节点的末尾
（画在最后一个字**后面**），其他位置用 `CANONICAL-DOCUMENT-POSITION` 规范化；
块内路径（深度 > 1）不折。"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (state (and session (base:session-view-state session)))
         (raw (and state (base:view-state-caret state))))
    (when (and document state raw)
      (let* ((count (eikonal.document:document-node-count document))
             (caret (canonical-document-position document raw))
             (path (eikonal.document:document-position-path caret))
             (index (eikonal.document:document-position-index caret)))
        (if (and (= (length path) 1)
                 (plusp count)
                 (>= index count))
            (let* ((last (1- count))
                   (node (eikonal.document:document-node-at document last)))
              (if (eq (eikonal.document:node-kind node) :text)
                  (eikonal.document:make-document-position
                   last (length (eikonal.document:node-text node)))
                  (eikonal.document:make-document-position count 0)))
            caret)))))

(defgeneric document-surface-caret-moved (pane direction)
  (:documentation
   "光标真的移动之后调用的旁路通知；DIRECTION 是 :LEFT/:RIGHT/:UP/:DOWN。
默认不做事。聊天面板用它做两件事：往上走就停跟底，以及给流式刷新让路。")
  (:method ((pane t) direction)
    (declare (ignore pane direction))
    nil)
  (:method ((pane document-surface-pane) direction)
    "任何 surface 上移光标都算「人在动」：流式刷新据此让路（见 `CHAT-CARET-BUSY-P`）。

以前只有聊天输入框/对话区记这个时刻，于是**在编辑区**按方向键时流式刷新仍是 60ms
一次整段重排（20~30ms/次）：按键排在重排后面，一按一卡；手停下来时队列里还有一串
键在走，看上去就是光标「滑行」（用户 2026-11-16 报的「思考的时候光标移动卡顿」）。"
    (declare (ignore direction))
    (let ((frame (with-noted-errors ("document-surface-caret-moved:activity")
                    (eikonal.clim:pane-frame pane))))
      (when (typep frame 'eikonal)
        (setf (frame-chat-caret-activity-at frame) (get-internal-real-time))))))

(defun document-surface-caret-boundary-p (pane)
  "光标是否正好落在**软换行边界**上（同一个 offset 既是上一行行尾、又是下一行行首）。"
  (let ((layout (document-surface-layout pane))
        (caret (document-surface-caret pane)))
    (and layout caret
         (nth-value 4 (eikonal.typesetting:layout-caret layout caret)))))

(defparameter +inline-object-caret-gap+ 3.0
  "文档光标紧跟在一个行内对象后面时，向右让出的像素。

公式/图片最后一个字形正好在对象右缘；方块光标从右缘起画会贴住甚至盖住最后一笔
（用户 2026-11-24：sqrt{ss+2} 从右边退出后光标和 2 挨得太近）。只影响文档边界
光标，公式内部的结构光标不变。")

(defun document-surface-caret-pixels (pane layout node-index offset
                                      &optional prefer-next-line position)
  "光标像素位置（typeset layout）。

PREFER-NEXT-LINE 见 `LAYOUT-CARET`：软换行边界上把光标画到下一行行首。

空文档没有行，LAYOUT-CARET 给 NIL；这里按窗格字体的 ascent/descent 造一个行高，
否则空缓冲区里根本看不见光标（连点进去都不知道该往哪打字）。"
  (if (or (null layout)
          (zerop (length (eikonal.typesetting:layout-lines layout))))
      (let ((style (ignore-errors (eikonal.clim:medium-text-style pane))))
        (values +document-surface-inset+
                0
                (or (and style
                         (ignore-errors
                           (eikonal.clim:text-style-ascent style pane)))
                    0)
                (or (and style
                         (ignore-errors
                           (eikonal.clim:text-style-descent style pane)))
                    0)))
      (let* ((position (or position
                           (let ((caret (and pane (document-surface-caret pane))))
                             (and caret
                                  (= node-index
                                     (eikonal.document:document-position-index caret))
                                  (= offset
                                     (eikonal.document:document-position-offset caret))
                                  caret))))
             (path (and position (eikonal.document:document-position-path position)))
             (nested (and path (> (length path) 1) path))
             (object-gap
               (if (and (not nested) (zerop offset) (plusp node-index))
                   (let* ((session (document-surface-session pane))
                          (document (and session
                                         (base:session-document session)))
                          (count (and document
                                      (eikonal.document:document-node-count
                                       document))))
                     (if (and count (< (1- node-index) count)
                              (eq (eikonal.document:node-kind
                                   (eikonal.document:document-node-at
                                    document (1- node-index)))
                                  :inline-object))
                         +inline-object-caret-gap+
                         0))
                   0)))
        (if nested
            (multiple-value-bind (x y ascent descent)
                (eikonal.typesetting:layout-path-caret
                 layout nested offset :prefer-next-line prefer-next-line)
              (values (and x (+ x +document-surface-inset+)) y ascent descent))
            (multiple-value-bind (x y ascent descent)
                (eikonal.typesetting:layout-caret
                 layout (eikonal.document:make-document-position node-index offset)
                 :prefer-next-line prefer-next-line)
              (values (and x (+ x +document-surface-inset+ object-gap))
                      y ascent descent))))))

(defun %document-surface-ordered-range (first second)
  (if (eikonal.document:position<= first second)
      (eikonal.document:make-document-range first second)
      (eikonal.document:make-document-range second first)))

(defun document-surface-selection (pane)
  (let ((session (document-surface-session pane)))
    (and session (base:view-state-selection (base:session-view-state session)))))

(defun document-surface-set-selection (pane range)
  "直接设置选区；调用方负责 range 合法。"
  (let ((session (document-surface-session pane)))
    (when session
      (base:ensure-document-operation session :select)
      (setf (base:view-state-selection (base:session-view-state session)) range)
      range)))

(defun %document-surface-sync-buffer-point (session position)
  "把 buffer 的 document point 挪到 POSITION；实现收在 BASE 的 SESSION 层。

GUI 以前自己算扁平偏移/行列；undo/redo 等非 GUI 路径不会经过它，point 就分叉。
现在唯一实现是 EIKONAL.BASE::%SESSION-SYNC-BUFFER-POINT，GUI 只做转发。"
  (eikonal.base::%session-sync-buffer-point session position))

(defun document-surface-set-caret (pane position)
  "移动光标；有 mark 时把选区更新为 mark..POSITION，否则清掉选区。

从外面（点击、搜索、命令）设光标时把软换行边界的那一侧复位到默认（上一行行尾）；
方向键自己跨边界时会在调用之后重新设 `DOCUMENT-SURFACE-CARET-AFFINITY'。"
  (let* ((session (document-surface-session pane))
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
        (document-surface-invalidate-layout pane))
      (setf (document-surface-caret-affinity pane) nil
            (base:view-state-caret state) position)
      (%document-surface-sync-buffer-point session position)
      (let ((mark (document-surface-mark pane)))
        (setf (base:view-state-selection state)
              (and mark (%document-surface-ordered-range mark position)))))
    position))

(defun document-surface-set-mark (pane)
  "把选区锚点放到当前光标；返回 mark。"
  (let ((session (document-surface-session pane)))
    (when session
      (base:ensure-document-operation session :select)
      (let ((mark (document-surface-caret pane)))
        (setf (document-surface-mark pane) mark
              (base:view-state-selection (base:session-view-state session)) nil)
        mark))))

(defun document-surface-clear-mark (pane)
  (let ((session (document-surface-session pane)))
    (setf (document-surface-mark pane) nil)
    (when session
      (setf (base:view-state-selection (base:session-view-state session)) nil))
    pane))

(defun document-surface-select-object (pane index)
  "只选中 INDEX 处的节点（不进入对象编辑）。"
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session)))
         (start (eikonal.document:make-document-position index 0))
         (end (eikonal.document:make-document-position (1+ index) 0)))
    (when state
      (base:ensure-document-operation session :select)
      (eikonal.base::%session-note-caret session start)
      (setf (base:view-state-selection state)
            (eikonal.document:make-document-range start end)
            (document-surface-mark pane) nil))
    start))

(defun %document-surface-normalize-position (document position)
  "选区端点折成 fragment 合法的节点边界（行尾 = 下一节点 0）。"
  (let ((index (eikonal.document:document-position-index position))
        (offset (eikonal.document:document-position-offset position)))
    (let ((node (and (< index (eikonal.document:document-node-count document))
                     (eikonal.document:document-node-at document index))))
      (cond
        ((and node (eq (eikonal.document:node-kind node) :text))
         (if (>= offset (length (eikonal.document:node-text node)))
             (eikonal.document:make-document-position (1+ index) 0)
             (eikonal.document:make-document-position index offset)))
        ((and node (plusp offset))
         (eikonal.document:make-document-position index 0))
        (t position)))))

(defun %document-surface-normalize-range (document range)
  (let* ((start (%document-surface-normalize-position
                 document (eikonal.document:document-range-start range)))
         (end (%document-surface-normalize-position
               document (eikonal.document:document-range-end range))))
    (if (eikonal.document:position<= start end)
        (eikonal.document:make-document-range start end)
        (eikonal.document:make-document-range end start))))

(defun document-copy-fragment-for-range (document range)
  "The copy value for RANGE: a string, a fragment, or the whole-node fallback.

When an endpoint lies inside an inline object, ask the object to clip that side
and combine it with the text/nodes around it.  A compound formula path returns
NIL from the object, and the caller falls back to the ordinary fragment so a
mixed selection never silently loses content."
  (let* ((start (eikonal.document:document-range-start range))
         (end (eikonal.document:document-range-end range))
         (start-internal (and start (eikonal.document:document-position-internal start)))
         (end-internal (and end (eikonal.document:document-position-internal end)))
         (start-index (and start (eikonal.document:document-position-index start)))
         (end-index (and end (eikonal.document:document-position-index end)))
         (nodes (eikonal.document:document-nodes document)))
    (cond
      ((and start-internal end-internal (= start-index end-index))
       (let* ((node (nth start-index nodes))
              (object (and (eq (eikonal.document:node-kind node) :inline-object)
                           (eikonal.document:node-object node)))
              (copy (and object
                         (inline-object-copy-object
                          object start-internal end-internal))))
         (cond ((stringp copy) copy)
               (copy (eikonal.document:make-document-fragment
                      :nodes (list (eikonal.document:make-inline-object copy))))
               (t (eikonal.document:document-fragment document range)))))
      ((or start-internal end-internal)
       (let* ((start-node (nth start-index nodes))
              (end-node (nth end-index nodes))
              (start-value
                (if start-internal
                    (let* ((object (eikonal.document:node-object start-node))
                           (copy (inline-object-copy-object object start-internal nil)))
                      (cond ((stringp copy) (list (eikonal.document:make-text-run copy)))
                            (copy (list (eikonal.document:make-inline-object copy)))
                            (t nil)))
                    (let ((text (eikonal.document:node-text start-node)))
                      (when (> (length text) (eikonal.document:document-position-offset start))
                        (list (eikonal.document:make-text-run
                               (subseq text (eikonal.document:document-position-offset start))
                               :attributes (eikonal.document:node-attributes start-node)))))))
              (end-value
                (if end-internal
                    (let* ((object (eikonal.document:node-object end-node))
                           (copy (inline-object-copy-object object nil end-internal)))
                      (cond ((stringp copy) (list (eikonal.document:make-text-run copy)))
                            (copy (list (eikonal.document:make-inline-object copy)))
                            (t nil)))
                    (let ((text (eikonal.document:node-text end-node))
                          (offset (eikonal.document:document-position-offset end)))
                      (when (plusp offset)
                        (list (eikonal.document:make-text-run
                               (subseq text 0 (min offset (length text)))
                               :attributes (eikonal.document:node-attributes end-node))))))))
         (if (or (null start-value) (null end-value))
             (eikonal.document:document-fragment document range)
             (eikonal.document:make-document-fragment
              :nodes (append start-value
                             (subseq nodes (1+ start-index) end-index)
                             end-value)))))
      (t (eikonal.document:document-fragment document range)))))

(defun document-surface-copy (pane)
  "把当前选区复制成 document fragment 并放入 kill ring；没有选区给 NIL。

只读 session 也能复制：`:COPY` 不是编辑操作，`ENSURE-DOCUMENT-OPERATION` 对它不看
可编辑门。
"
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session)))
         (range (and state (base:view-state-selection state))))
    (when (and session range (not (eikonal.document:range-empty-p range)))
      (base:ensure-document-operation session :copy)
      (let* ((document (base:session-document session))
             (normalized (%document-surface-normalize-range document range))
             (start (eikonal.document:document-range-start normalized))
             (end (eikonal.document:document-range-end normalized))
             (start-internal (eikonal.document:document-position-internal start))
             (end-internal (eikonal.document:document-position-internal end)))
        ;; A selection inside one inline object may have internal endpoints even
        ;; though the document nodes only see "the whole object".  Ask the object
        ;; to clip; a string goes to the ring as text, a value as a node fragment.
        (when (and start-internal end-internal
                   (= (eikonal.document:document-position-index start)
                      (eikonal.document:document-position-index end)))
          (let* ((index (eikonal.document:document-position-index start))
                 (node (eikonal.document:document-node-at document index))
                 (object (and (eq (eikonal.document:node-kind node)
                                  :inline-object)
                              (eikonal.document:node-object node)))
                 (copy (and object
                            (inline-object-copy-object
                             object start-internal end-internal))))
            (cond
              ((stringp copy)
               (base:kill-ring-push copy)
               (return-from document-surface-copy (base:kill-ring-current)))
              (copy
               (base:kill-ring-push
                (eikonal.document:make-document-fragment
                 :nodes (list (eikonal.document:make-inline-object copy))))
               (return-from document-surface-copy (base:kill-ring-current))))))
        (let ((value (document-copy-fragment-for-range document normalized)))
          (base:kill-ring-push value)
          value)))))

