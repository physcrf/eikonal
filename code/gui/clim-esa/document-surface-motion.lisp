;;; 扁平位置、行/词/段移动与选区命令。
;;; 光标像素见 DOCUMENT-SURFACE-HIT-TEST.LISP。
(cl:in-package #:eikonal.editor.surface)

;;; ---------------------------------------------------------------------------
;;; 逐行/逐词/逐段的移动（只读 surface 与聊天面板共用）
;;; ---------------------------------------------------------------------------
;;;
;;; 移动按 document 的**纯文本**算：LINE-BREAK 节点的纯文本就是换行符，所以行/词/段的
;;; 判定与 Emacs 一致，也不用为每种节点树写一套。位置 <-> 扁平偏移是 O(节点数) 的一次
;;; 扫描，只在按键时发生。

(defun document-surface-flat-position (document position)
  "POSITION（路径 + 偏移）在整篇纯文本里的字符偏移。

按路径累加：块内位置要把同块里排在前面的兄弟也算进去。只拿 `(根下标, 偏移)` 算的话，
表格第二行第一格会被当成块起点，词移动/isearch 的起点都会偏。

tree document 走 EL1 P3 的纯文本索引（O(log n) 定位，不每次扫全篇）；buffer 文档仍按
路径累加。
"
  (when (typep document 'base:tree-document)
    (return-from document-surface-flat-position
      (base:tree-document-flat-offset document position)))
  (let* ((path (doc:document-position-path position))
         (flat 0)
         (node nil))
    (dotimes (level (length path))
      (let ((index (aref path level)))
        (if (zerop level)
            (loop for i below (min index
                                   (doc:document-node-count document))
                  do (incf flat
                           (length (doc:node-plain-text
                                    (doc:document-node-at document i)))))
            (let ((children (doc:node-children node)))
              (loop for i below (min index (length children))
                    do (incf flat
                             (length (doc:node-plain-text
                                      (nth i children)))))))
        (setf node (if (zerop level)
                       (and (< index (doc:document-node-count document))
                            (doc:document-node-at document index))
                       (nth index (doc:node-children node))))))
    (+ flat (doc:document-position-offset position))))

(defun document-surface-position-from-flat (document offset)
  "字符偏移 OFFSET 对应的 document 位置（越界给末尾）。

按**路径**走：`.md` 树文档的代码块/表格是 block 节点，偏移落在块里要回答
`#(块 行 格 文本)`。只折成 `(块下标, 块内偏移)` 的话，搜索/词移动拿到的是块起点，
`LAYOUT-PATH-CARET` 也画不到格子里。

整篇末尾用协议的唯一写法 `DOCUMENT-END-POSITION`（`(node-count . 0)`）。
`DOCUMENT-SURFACE-CARET` 会把它折成能画的位置（末节点是文字就是那个文字节点的
末尾，否则保留 `(count,0)`），所以单节点文档（文本输入）的 C-e 不会跑回行首；
不需要在这里先写一个非规范的 `(最后一个文本节点, length)`。"
  (when (typep document 'base:tree-document)
    (return-from document-surface-position-from-flat
      (base:tree-document-position-from-flat document offset)))
  (let ((remaining (max 0 offset)))
    (labels ((advance (node path)
               "把 REMAINING 放进 NODE；放不下就只消耗 NODE 的纯文本长度。"
               (case (doc:node-kind node)
                 (:text
                  (let ((length (length (doc:node-text node))))
                    (if (< remaining length)
                        (doc:make-document-position-path path remaining)
                        (progn (decf remaining length) nil))))
                 (:line-break
                  (if (zerop remaining)
                      (doc:make-document-position-path path 0)
                      (progn (decf remaining) nil)))
                 (:block
                  ;; 块的纯文本 = 子节点纯文本拼接（协议默认方法），所以子节点一定能把
                  ;; 这一段长度走完。
                  (loop for child in (doc:node-children node)
                        for i from 0
                        for position = (advance child
                                                (concatenate 'vector path (vector i)))
                        when position
                          do (return position)))
                 (t
                  (let ((length (length (doc:node-plain-text node))))
                    (if (zerop remaining)
                        (doc:make-document-position-path path 0)
                        (progn (decf remaining length) nil)))))))
      (loop for index below (doc:document-node-count document)
            for position = (advance (doc:document-node-at document index)
                                    (vector index))
            when position
              do (return position)
            finally (return (doc:document-end-position document))))))

(defun document-surface-line-start-offset (text offset)
  "行首：上一换行之后。"
  (let ((newline (position #\Newline text :end (min offset (length text)) :from-end t)))
    (if newline (1+ newline) 0)))

(defun document-surface-line-end-offset (text offset)
  "行尾：下一换行之前。"
  (or (position #\Newline text :start (min offset (length text)))
      (length text)))

(defun document-surface-word-offset (text offset direction &key (kind :prose) subword)
  "按词移动的字符偏移（DIRECTION 是 :FORWARD / :BACKWARD）。

判定已经收进 `NEXT-WORD-BOUNDARY` 的 provider（BASE/WORD-BOUNDARY.LISP）：
surface、聊天输入框、帮助、line view 都是 document surface，共用这一条边界；
KIND 选 :PROSE / :CODE / :PATH / :CELL（WB1 Stage 3）。
"
  (word-boundary-offset text offset direction :kind kind :subword subword))

(defun document-surface-paragraph-offset (text offset direction)
  "按段移动的字符偏移：段 = 空行隔开；DIRECTION 是 :FORWARD / :BACKWARD。"
  (ecase direction
    (:forward
     (let ((blank (search (format nil "~%~%") text :start2 (min offset (length text)))))
       (if blank (+ blank 2) (length text))))
    (:backward
     ;; 段首 = 0 与每个空行之后。取严格在当前偏移之前的那一个 —— 站在段首再按 C-上
     ;; 要回到**上一段**的段首，而不是原地不动。
     (let ((starts (list 0))
           (cursor 0)
           (separator (format nil "~%~%")))
       (loop for position = (search separator text :start2 cursor)
             while position
             do (push (+ position 2) starts)
                (setf cursor (+ position 2)))
       (or (loop for start in starts
                 when (< start (min offset (length text)))
                   maximize start)
           0)))))

(defun document-surface-input-pending-p (pane)
  "PANE 所在 frame 的队列里是否还有**不止当前这一个**键盘事件。

光标移动每键都 `REDISPLAY-FRAME-PANE :FORCE-P T`。长会话 + 流式刷新时，一次重画
排在按键后面，连按方向键的队列越积越长，手停下后光标还会「滑行」很久
（用户 2026-11-16 报）。队列里还有后续键时先不画；只剩当前键（或只剩鼠标事件）
时照常画，保证最后一定落帧。

不看 `CHAT-PENDING-INPUT-P` 的「任意事件」：鼠标移动/滚轮也会让队列非空，拿它
当「有人在按键」会漏掉最后一帧。"
  (let* ((frame (with-noted-errors ()
                    (eikonal.clim:pane-frame pane)))
         (queue (and frame
                     (with-noted-errors ()
                       (eikonal.clim:sheet-event-queue
                        (eikonal.clim:frame-top-level-sheet frame)))))
         (events (and queue
                      (with-noted-errors ()
                        (eikonal.clim.internals::queue-head queue)))))
    (> (count-if (lambda (event)
                   (typep event 'eikonal.clim:keyboard-event))
                 events)
       1)))

(defun document-surface-request-refresh (pane)
  "请求整块重画，但把连击合并到键盘队列空后的最后一帧（RD1.0）。

编辑/结构/公式命令用它替代直接 `DOCUMENT-SURFACE-REFRESH`：队列里还有后续键盘
事件时只置 `REFRESH-PENDING-P`、当前键改完模型就返回；最后一个键（或随后一次
光标/滚动落帧）看到队列空，整块画一次。一次连打因此最多「首帧 + 尾帧」两次整块
刷新，中间帧只改模型。

强制重画（换 session、主题、窗口 expose、强制命令）仍用
`DOCUMENT-SURFACE-REFRESH`。"
  (when pane
    (if (document-surface-input-pending-p pane)
        (progn
          (setf (document-surface-refresh-pending-p pane) t)
          (when *document-surface-refresh-instrumentation*
            (incf *document-surface-refresh-defer-count*))
          nil)
        (progn
          (document-surface-refresh pane)
          t))))

(defun document-surface-range-plain-text (document range)
  "RANGE 的纯文本（按扁平偏移截取）；嵌套选区也能取。

document 原语只接受根级边界，块内片段的 kill-ring 因此存纯文本字符串；
富文本属性在这条路径上会丢，但不会像 `DOCUMENT-FRAGMENT` 那样报
boundary error，也不会把整块当成一个范围。
"
  (let* ((text (doc:document-plain-text document))
         (start (document-surface-flat-position
                 document (doc:document-range-start range)))
         (end (document-surface-flat-position
               document (doc:document-range-end range)))
         (from (max 0 (min start end (length text))))
         (to (max 0 (min (max start end) (length text)))))
    (subseq text from to)))

(defun document-surface-motion-context (pane)
  "移动要用的 (values document text 扁平偏移)；缺东西给 NIL。"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (caret (and session (eikonal.editor.surface:document-surface-caret pane))))
    (when (and document caret)
      (values document
              (doc:document-plain-text document)
              (document-surface-flat-position document caret)))))

(defun document-surface-line-edge-target (pane edge)
  "C-a / C-e 的目标位置与软换行侧；返回 (values POSITION SIDE)。

- 有版面：问路径版 `LAYOUT-LINE-EDGE-PATH-AT`，块内也按这一折回答；
- 光标在 LINE-BREAK 上、或没有版面：退回按源码行算（`#\Newline`）。
"
  (labels ((by-text ()
             (multiple-value-bind (document text offset)
                 (document-surface-motion-context pane)
               (when document
                 (values (document-surface-position-from-flat
                          document
                          (if (eq edge :start)
                              (document-surface-line-start-offset text offset)
                              (document-surface-line-end-offset text offset)))
                         nil)))))
    (let* ((layout (with-noted-errors () (document-surface-layout pane)))
           (caret (eikonal.editor.surface:document-surface-caret pane))
           (session (document-surface-session pane))
           (document (and session (base:session-document session)))
           ;; 用**路径**取节点：块内光标的第一段只是块下标，拿它去
           ;; DOCUMENT-NODE-AT 只能看到整块，看不出光标其实在 LINE-BREAK 上。
           (node (and document caret
                      (with-noted-errors ()
                        (doc:document-node-at-path
                         document (doc:document-position-path caret)))))
           (hard-line-p (and node
                             (eq (doc:node-kind node) :line-break))))
      (if (and layout caret (not hard-line-p))
          (multiple-value-bind (path offset)
              (eikonal.typesetting:layout-line-edge-path-at
               layout caret edge
               :prefer-next-line (eq (document-surface-caret-affinity pane) :next))
            (if path
                (values (doc:make-document-position-path path offset)
                        (and (eq edge :start) :next))
                (by-text)))
          (by-text)))))

(eikonal.editor.surface:register-document-surface-motion-unit
 :line-edge
 (lambda (pane edge &key goal-x)
   (declare (ignore goal-x))
   (document-surface-line-edge-target pane edge)))

(defun document-surface-line-edge (pane edge)
  "C-a / C-e：**视觉行**的行首（:START）/ 行尾（:END）。

先把键交给光标处的行内对象（公式落到整条公式的首/末内容格）；对象没吃才走
统一的 `:LINE-EDGE` 单位。这与方向键的 `INLINE-OBJECT-MOVE` 是同一个「对象先吃键」
规则，命令层不再为公式单独分支。
"
  (unless (document-surface-try-inline-object-line-edge pane edge)
    (eikonal.editor.surface:document-surface-move pane :line-edge edge)))

(defun document-surface-word-target (pane direction)
  "C-左 / C-右 的目标位置。

KIND 由 mode 的意见（Markdown 围栏内是 :CODE）和光标所在节点类型决定，
见 `DOCUMENT-WORD-BOUNDARY-KIND`。
"
  (multiple-value-bind (document text offset)
      (document-surface-motion-context pane)
    (when document
      (let* ((session (document-surface-session pane))
             (mode (and session (base:session-mode session)))
             (kind (document-word-boundary-kind
                    mode document (eikonal.editor.surface:document-surface-caret pane) text offset))
             ;; WB1 可选 :subword：只对 :CODE 标识符生效，mode 说要才开。
             (subword (and (eq kind :code)
                           (mode-word-boundary-subword-p mode))))
        (document-surface-position-from-flat
         document (document-surface-word-offset
                   text offset direction :kind kind :subword subword))))))

(eikonal.editor.surface:register-document-surface-motion-unit
 :word
 (lambda (pane direction &key goal-x)
   (declare (ignore goal-x))
   (document-surface-word-target pane direction)))

(defun document-surface-move-by-word (pane direction)
  "C-左 / C-右：按词移动。"
  (eikonal.editor.surface:document-surface-move pane :word direction))

(defun document-surface-paragraph-target (pane direction)
  "C-上 / C-下 的目标位置。"
  (multiple-value-bind (document text offset)
      (document-surface-motion-context pane)
    (when document
      (document-surface-position-from-flat
       document
       (document-surface-paragraph-offset text offset direction)))))

(eikonal.editor.surface:register-document-surface-motion-unit
 :paragraph
 (lambda (pane direction &key goal-x)
   (declare (ignore goal-x))
   (document-surface-paragraph-target pane direction)))

(defun document-surface-move-by-paragraph (pane direction)
  "C-上 / C-下：按段移动。

公式焦点先退出（对象返回 NIL 让文档继续走），避免“文档光标动了、公式状态还藏着”
（CM2.2）。"
  (unless (document-surface-try-inline-object-paragraph pane direction)
    (eikonal.editor.surface:document-surface-move pane :paragraph direction)))

(defun document-surface-select-all (pane)
  "把整篇 document 选上：mark 在开头，caret 在末尾；返回选区。"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session))))
    (when document
      (base:ensure-document-operation session :select)
      (let ((start (doc:make-document-position 0 0))
            (end (doc:document-end-position document)))
        (setf (document-surface-mark pane) start)
        (eikonal.editor.surface:document-surface-set-caret pane end)
        (eikonal.editor.surface:document-surface-selection pane)))))

(defun document-surface-node-range (pane)
  "光标所在**节点**的范围（没有 document/光标时 NIL）。

surface 上一条消息是一个 block 节点；聊天面板因此可以「复制这一条消息」 —— 旧窗格
的 C-c C-w 在无选区时复制当前行，surface 的对应物就是这么一条。"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (caret (and session (eikonal.editor.surface:document-surface-caret pane))))
    (when (and document caret)
      (let* ((count (doc:document-node-count document))
             (index (min (doc:document-position-index caret)
                         (max 0 (1- count))))
             (node (and (plusp count)
                        (doc:document-node-at document index))))
        (when node
          (doc:make-document-range
           (doc:make-document-position index 0)
           (doc:make-document-position
            index (length (or (doc:node-plain-text node) "")))))))))

(defgeneric document-surface-unit-range (pane)
  (:documentation
   "复制「当前单位」的范围：默认是光标所在节点。

聊天 surface 特化它 —— 摊平投影里一个字符算一个节点，但用户要的「一条」是一条消息。")
  (:method ((pane document-surface-pane))
    (document-surface-node-range pane)))
