;;; 扁平位置、行/词/段移动与选区命令。
;;; 光标像素见 DOCUMENT-SURFACE-HIT-TEST.LISP。
(cl:in-package #:eikonal.editor.base)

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
"
  (let* ((path (eikonal.document:document-position-path position))
         (flat 0)
         (node nil))
    (dotimes (level (length path))
      (let ((index (aref path level)))
        (if (zerop level)
            (loop for i below (min index
                                   (eikonal.document:document-node-count document))
                  do (incf flat
                           (length (eikonal.document:node-plain-text
                                    (eikonal.document:document-node-at document i)))))
            (let ((children (eikonal.document:node-children node)))
              (loop for i below (min index (length children))
                    do (incf flat
                             (length (eikonal.document:node-plain-text
                                      (nth i children)))))))
        (setf node (if (zerop level)
                       (and (< index (eikonal.document:document-node-count document))
                            (eikonal.document:document-node-at document index))
                       (nth index (eikonal.document:node-children node))))))
    (+ flat (eikonal.document:document-position-offset position))))

(defun document-surface-position-from-flat (document offset)
  "字符偏移 OFFSET 对应的 document 位置（越界给末尾）。

按**路径**走：`.md` 树文档的代码块/表格是 block 节点，偏移落在块里要回答
`#(块 行 格 文本)`。只折成 `(块下标, 块内偏移)` 的话，搜索/词移动拿到的是块起点，
`LAYOUT-PATH-CARET` 也画不到格子里。

整篇末尾用协议的唯一写法 `DOCUMENT-END-POSITION`（`(node-count . 0)`）。
`DOCUMENT-SURFACE-CARET` 会把它折成能画的位置（末节点是文字就是那个文字节点的
末尾，否则保留 `(count,0)`），所以单节点文档（文本输入）的 C-e 不会跑回行首；
不需要在这里先写一个非规范的 `(最后一个文本节点, length)`。"
  (let ((remaining (max 0 offset)))
    (labels ((advance (node path)
               "把 REMAINING 放进 NODE；放不下就只消耗 NODE 的纯文本长度。"
               (case (eikonal.document:node-kind node)
                 (:text
                  (let ((length (length (eikonal.document:node-text node))))
                    (if (< remaining length)
                        (eikonal.document:make-document-position-path path remaining)
                        (progn (decf remaining length) nil))))
                 (:line-break
                  (if (zerop remaining)
                      (eikonal.document:make-document-position-path path 0)
                      (progn (decf remaining) nil)))
                 (:block
                  ;; 块的纯文本 = 子节点纯文本拼接（协议默认方法），所以子节点一定能把
                  ;; 这一段长度走完。
                  (loop for child in (eikonal.document:node-children node)
                        for i from 0
                        for position = (advance child
                                                (concatenate 'vector path (vector i)))
                        when position
                          do (return position)))
                 (t
                  (let ((length (length (eikonal.document:node-plain-text node))))
                    (if (zerop remaining)
                        (eikonal.document:make-document-position-path path 0)
                        (progn (decf remaining length) nil)))))))
      (loop for index below (eikonal.document:document-node-count document)
            for position = (advance (eikonal.document:document-node-at document index)
                                    (vector index))
            when position
              do (return position)
            finally (return (eikonal.document:document-end-position document))))))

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
  (let* ((frame (with-noted-errors ("document-surface-input-pending-p:frame")
                    (eikonal.clim:pane-frame pane)))
         (queue (and frame
                     (with-noted-errors ("document-surface-input-pending-p:queue")
                       (eikonal.clim:sheet-event-queue
                        (eikonal.clim:frame-top-level-sheet frame)))))
         (events (and queue
                      (with-noted-errors ("document-surface-input-pending-p:head")
                        (eikonal.clim.internals::queue-head queue)))))
    (> (count-if (lambda (event)
                   (typep event 'eikonal.clim:keyboard-event))
                 events)
       1)))

(defun document-surface-apply-motion (pane position)
  "把 PANE 的光标移到 POSITION（有 mark 时扩展选区），返回新位置。

有按键在排队时只改模型、不重画：中间帧没人看，攒到队列空再画一次。
"
  (let ((pending (document-surface-input-pending-p pane))
        (old-rect (document-surface-caret-rect pane))
        (old-scroll (and (document-surface-session pane)
                         (base:view-state-scroll
                          (base:session-view-state
                           (document-surface-session pane))))))
    (document-surface-set-caret pane position)
    ;; 队列非空时连滚动也不用跟：最后一个键会从最终位置一次 ensure + 重画。
    (if pending
        ;; 记下「有一帧欠着」：中间帧没画，OLD-RECT 不再是屏幕上那一格。
        (setf (document-surface-caret-repaint-deferred-p pane) t)
        (progn
          (document-surface-ensure-caret-visible pane)
          (let ((new-scroll (and (document-surface-session pane)
                                 (base:view-state-scroll
                                  (base:session-view-state
                                   (document-surface-session pane))))))
            (if (and old-rect
                     (not (document-surface-caret-repaint-deferred-p pane))
                     (null (document-surface-mark pane))
                     (eql old-scroll new-scroll))
                ;; C-a/C-e/C-左/C-右：只重画旧/新光标那两小块，不重放整块 surface。
                (document-surface-repaint-rect
                 pane old-rect (document-surface-caret-rect pane))
                ;; 跳帧过（或滚动/选区变了）：整块重画，顺带清掉欠下的残影。
                (document-surface-refresh pane))))))
  position)

(defun document-surface-motion-context (pane)
  "移动要用的 (values document text 扁平偏移)；缺东西给 NIL。"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (caret (and session (document-surface-caret pane))))
    (when (and document caret)
      (values document
              (eikonal.document:document-plain-text document)
              (document-surface-flat-position document caret)))))

(defun document-surface-line-edge (pane edge)
  "C-a / C-e：**视觉行**的行首（:START）/ 行尾（:END）。

软换行只发生在排版层，所以这里问 layout：光标所在的视觉行两端各对应哪个 document
位置（`LAYOUT-LINE-EDGE-AT`），再把光标放到那里。源码很长、窗口折成几行时，C-a 停在
这一折的行首、C-e 停在行尾，而不是跳到整段的头尾。

行首还要把 `DOCUMENT-SURFACE-CARET-AFFINITY` 记成 :NEXT：软断点两侧共用一个位置
（CJK 断行）时，光标才画在这一行的行首而不是上一行行尾。

没有版面、或版面里找不到光标（布局刚失效）时退回按源码行（`#\Newline`）算 —— 与旧行为
一致，line view 不受影响。"
  (labels ((by-text ()
             (multiple-value-bind (document text offset)
                 (document-surface-motion-context pane)
               (when document
                 (document-surface-apply-motion
                  pane (document-surface-position-from-flat
                        document
                        (if (eq edge :start)
                            (document-surface-line-start-offset text offset)
                            (document-surface-line-end-offset text offset))))))))
    (let* ((layout (ignore-errors (document-surface-layout pane)))
           (caret (document-surface-caret pane))
           (session (document-surface-session pane))
           (document (and session (base:session-document session)))
           (node (and document caret
                      (< (eikonal.document:document-position-index caret)
                         (eikonal.document:document-node-count document))
                      (eikonal.document:document-node-at
                       document
                       (eikonal.document:document-position-index caret))))
           ;; 光标落在 LINE-BREAK 节点上时，文档语义是「上一行的行尾」；旧的按源码行
           ;; 逻辑已经把这一情形定成行为基准（见 CHECK-DOCUMENT-EDITOR-WINDOW 的
           ;; C-k 用例），视觉行映射不要覆盖它。
           (hard-line-p (and node
                             (eq (eikonal.document:node-kind node) :line-break))))
      (if (and layout caret (not hard-line-p))
          (multiple-value-bind (index offset)
              (eikonal.typesetting:layout-line-edge-at
               layout caret edge
               :prefer-next-line (eq (document-surface-caret-affinity pane) :next))
            (if index
                (progn
                  (document-surface-set-caret
                   pane (eikonal.document:make-document-position index offset))
                  (setf (document-surface-caret-affinity pane)
                        (if (eq edge :start) :next nil))
                  (document-surface-ensure-caret-visible pane)
                  (document-surface-refresh pane))
                (by-text)))
          (by-text)))))

(defun document-surface-move-by-word (pane direction)
  "C-左 / C-右：按词移动。

KIND 由 mode 的意见（Markdown 围栏内是 :CODE）和光标所在节点类型决定，
见 `DOCUMENT-WORD-BOUNDARY-KIND`。"
  (multiple-value-bind (document text offset) (document-surface-motion-context pane)
    (when document
      (let* ((session (document-surface-session pane))
             (mode (and session (base:session-mode session)))
             (kind (document-word-boundary-kind
                    mode document (document-surface-caret pane) text offset))
             ;; WB1 可选 :subword：只对 :CODE 标识符生效，mode 说要才开。
             (subword (and (eq kind :code)
                           (mode-word-boundary-subword-p mode))))
        (document-surface-apply-motion
         pane (document-surface-position-from-flat
               document (document-surface-word-offset
                         text offset direction :kind kind :subword subword)))))))

(defun document-surface-move-by-paragraph (pane direction)
  "C-上 / C-下：按段移动。"
  (multiple-value-bind (document text offset) (document-surface-motion-context pane)
    (when document
      (document-surface-apply-motion
       pane (document-surface-position-from-flat
             document (document-surface-paragraph-offset text offset direction))))))

(defun document-surface-select-all (pane)
  "把整篇 document 选上：mark 在开头，caret 在末尾；返回选区。"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session))))
    (when document
      (base:ensure-document-operation session :select)
      (let ((start (eikonal.document:make-document-position 0 0))
            (end (eikonal.document:document-end-position document)))
        (setf (document-surface-mark pane) start)
        (document-surface-set-caret pane end)
        (document-surface-selection pane)))))

(defun document-surface-node-range (pane)
  "光标所在**节点**的范围（没有 document/光标时 NIL）。

surface 上一条消息是一个 block 节点；聊天面板因此可以「复制这一条消息」 —— 旧窗格
的 C-c C-w 在无选区时复制当前行，surface 的对应物就是这么一条。"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (caret (and session (document-surface-caret pane))))
    (when (and document caret)
      (let* ((count (eikonal.document:document-node-count document))
             (index (min (eikonal.document:document-position-index caret)
                         (max 0 (1- count))))
             (node (and (plusp count)
                        (eikonal.document:document-node-at document index))))
        (when node
          (eikonal.document:make-document-range
           (eikonal.document:make-document-position index 0)
           (eikonal.document:make-document-position
            index (length (or (eikonal.document:node-plain-text node) "")))))))))

(defgeneric document-surface-unit-range (pane)
  (:documentation
   "复制「当前单位」的范围：默认是光标所在节点。

聊天 surface 特化它 —— 摊平投影里一个字符算一个节点，但用户要的「一条」是一条消息。")
  (:method ((pane document-surface-pane))
    (document-surface-node-range pane)))

(defun document-surface-copy-selection-or-node (pane)
  "有选区复制选区；没有就复制光标所在的节点（聊天里是整条消息）。"
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session))))
    (when session
      (let ((range (and state (base:view-state-selection state))))
        (when (or (null range) (eikonal.document:range-empty-p range))
          ;; An inline object may have an internal selection even though the
          ;; document has none (a formula with a marked subexpression).  Ask it
          ;; before falling back to "copy the whole node".
          (multiple-value-bind (object node)
              (document-surface-inline-object-at-caret pane)
            (declare (ignore node))
            (when object
              (let ((copy (inline-object-copy-object object)))
                (cond
                  ((stringp copy)
                   (base:kill-ring-push copy)
                   (return-from document-surface-copy-selection-or-node
                     (base:kill-ring-current)))
                  (copy
                   (base:kill-ring-push
                    (eikonal.document:make-document-fragment
                     :nodes (list (eikonal.document:make-inline-object copy))))
                   (return-from document-surface-copy-selection-or-node
                     (base:kill-ring-current)))))))
          (setf range (document-surface-unit-range pane))
          (when range
            (document-surface-set-selection pane range)))
        (when range
          (document-surface-copy pane))))))

(define-internal-command (com-document-surface-select-all
                          :name "Select the whole document"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (if (and pane (document-surface-select-all pane))
        (progn
          (document-surface-refresh pane)
          (mini:display-message "已全选"))
        (mini:display-message "没有 document"))))

(define-internal-command (com-document-surface-copy-selection-or-node
                          :name "Copy selection or the node at point"
                          :command-table document-surface-table)
    ()
  (let* ((pane (document-surface-current-pane))
         (fragment (and pane (document-surface-copy-selection-or-node pane))))
    (if fragment
        (mini:display-message "已复制 ~d 个字符到 kill ring"
                              (length (eikonal.document:document-fragment-plain-text
                                       fragment)))
        (mini:display-message "没有可选的内容"))))

(define-internal-command (com-document-surface-copy
                          :name "Copy document selection"
                          :command-table document-surface-table)
    ()
  (let* ((pane (document-surface-current-pane))
         (fragment (and pane (document-surface-copy pane))))
    (if fragment
        (mini:display-message "已复制 ~d 个字符到 kill ring"
                              (length (eikonal.document:document-fragment-plain-text
                                       fragment)))
        (mini:display-message "没有选区"))))


(bind-key 'document-surface-table '(#\n) 'com-document-surface-scroll-down)
(bind-key 'document-surface-table '(#\p) 'com-document-surface-scroll-up)
;; 翻页键有两个名字：CLIM II 的 :NEXT / :PRIOR，和 SDL2 后端实际交出来的
;; :PAGE-DOWN / :PAGE-UP（见 EIKONAL.CLIM/BACKENDS/SDL2/TEXT-INPUT.LISP）。只绑前者时
;; 真按 PageUp / PageDown 会掉到 UNBOUND-GESTURE-SEQUENCE；两个都绑，换后端也不丢键。
(bind-key 'document-surface-table '(:page-down) 'com-document-surface-page-down)
(bind-key 'document-surface-table '(:page-up) 'com-document-surface-page-up)
(bind-key 'document-surface-table '(:next) 'com-document-surface-page-down)
(bind-key 'document-surface-table '(:prior) 'com-document-surface-page-up)
(bind-key 'document-surface-table '(#\v :control) 'com-document-surface-page-down)
(bind-key 'document-surface-table '(#\v :meta) 'com-document-surface-page-up)
(bind-key 'document-surface-table '(#\Space) 'com-document-surface-page-down)
(bind-key 'document-surface-table '(#\Backspace) 'com-document-surface-page-up)
(bind-key 'document-surface-table '(:home) 'com-document-surface-scroll-top)
(bind-key 'document-surface-table '(:end) 'com-document-surface-scroll-bottom)
(bind-key 'document-surface-table '(:up) 'com-document-surface-up)
(bind-key 'document-surface-table '(:down) 'com-document-surface-down)
(bind-key 'document-surface-table '(:left) 'com-document-surface-left)
(bind-key 'document-surface-table '(:right) 'com-document-surface-right)
;; Shift+方向键 = 从头开始（或接着）扩选区。命令只收一个位置参数（:LEFT / :RIGHT /
;; :UP / :DOWN）；这样编辑区、帮助页和聊天面板（都继承 document-surface-table）一起得到。
(bind-key 'document-surface-table '(:left :shift)
          'com-document-surface-extend-selection :left)
(bind-key 'document-surface-table '(:right :shift)
          'com-document-surface-extend-selection :right)
(bind-key 'document-surface-table '(:up :shift)
          'com-document-surface-extend-selection :up)
(bind-key 'document-surface-table '(:down :shift)
          'com-document-surface-extend-selection :down)
(define-internal-command (com-document-surface-line-start
                          :name "Move to line start"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-line-edge pane :start))))

(define-internal-command (com-document-surface-line-end
                          :name "Move to line end"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-line-edge pane :end))))

(define-internal-command (com-document-surface-forward-paragraph
                          :name "Move forward by paragraph"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-move-by-paragraph pane :forward))))

(define-internal-command (com-document-surface-backward-paragraph
                          :name "Move backward by paragraph"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-move-by-paragraph pane :backward))))

(bind-key 'document-surface-table '(#\a :control) 'com-document-surface-line-start)
(bind-key 'document-surface-table '(#\e :control) 'com-document-surface-line-end)
;; C-左/右 与 M-@ 的词边界命令在 WORD-MOTION.LISP 里定义：surface 与纯文本缓冲区
;; 共用同一个 `NEXT-WORD-BOUNDARY`，旧的两套词判定已经删掉（WB1 Stage 2/5）。
(bind-key 'document-surface-table '(:up :control) 'com-document-surface-backward-paragraph)
(bind-key 'document-surface-table '(:down :control) 'com-document-surface-forward-paragraph)

(bind-key 'document-surface-table '(#\Space :control)
          'com-document-surface-set-mark)
(bind-key 'document-surface-table '(#\w :meta) 'com-document-surface-copy)
;; 与编辑区的 C-x h / C-c C-w 对齐：全选，以及「有选区复制选区、没有就复制当前节点」。
(bind-key 'document-surface-table '((#\x :control) (#\h :control))
          'com-document-surface-select-all)
(bind-key 'document-surface-table '((#\c :control) (#\w :control))
          'com-document-surface-copy-selection-or-node)
(bind-key 'document-surface-table '(#\g :control)
          'com-document-surface-clear-mark)

(defun %document-surface-move-path-position (document caret direction)
  "块内光标（路径多于一层）的左/右邻居；到块边界就回到顶层相邻节点。

回答一个 document position。扁平位置（路径一层）不归这里管。
"
  (let* ((path (eikonal.document:document-position-path caret))
         (offset (eikonal.document:document-position-offset caret))
         (last-index (1- (length path)))
         (prefix (subseq path 0 last-index))
         (child-index (aref path last-index))
         (top (aref path 0)))
    (flet ((child-count (node)
             (if node (length (eikonal.document:node-children node)) 0)))
      (case direction
        (:left
         (cond
           ((plusp offset)
            (eikonal.document:make-document-position-path path (1- offset)))
           ((plusp child-index)
            (let* ((sibling-path (concatenate 'vector prefix
                                              (vector (1- child-index))))
                   (node (eikonal.document:document-node-at-path
                          document sibling-path)))
              (cond
                ((null node)
                 (eikonal.document:make-document-position top 0))
                ((eq (eikonal.document:node-kind node) :text)
                 (eikonal.document:make-document-position-path
                  sibling-path (length (eikonal.document:node-text node))))
                (t (eikonal.document:make-document-position-path
                    sibling-path 0)))))
           ((plusp top)
            (let* ((previous (eikonal.document:document-node-at
                              document (1- top)))
                   (length (if (and previous
                                    (eq (eikonal.document:node-kind previous)
                                        :text))
                               (length (eikonal.document:node-text previous))
                               0)))
              (eikonal.document:make-document-position (1- top) length)))
           (t caret)))
        (:right
         (let ((node (eikonal.document:document-node-at-path document path)))
           (cond
             ((and node (eq (eikonal.document:node-kind node) :text)
                   (< offset (length (eikonal.document:node-text node))))
              (eikonal.document:make-document-position-path path (1+ offset)))
             ((< (1+ child-index)
                 (child-count (eikonal.document:document-node-at-path
                               document prefix)))
              (eikonal.document:make-document-position-path
               (concatenate 'vector prefix (vector (1+ child-index))) 0))
             (t (eikonal.document:make-document-position (1+ top) 0)))))
        (t caret)))))
