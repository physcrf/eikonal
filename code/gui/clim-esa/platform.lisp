;;; 2026-11-02 LF1：本文件保留平台的只读查询面与命令元数据；
;;; 命令调用、provider 与 page/query 分派见 PLATFORM-COMMAND.LISP。
;;; platform.lisp --- 平台的只读查询面
;;;
;;; C-h 的数据源（help-data）之上的一层组合：把「命令 / 模式 / 缓冲区 / 选区 /
;;; 节点 / 文档摘要」整理成 plist，供编辑器 UI、帮助与 agent 工具共用。
;;;
;;; 约定：
;;;   * 不写缓冲区、不开窗口、不弹提示；
;;;   * 能拿对象的函数（buffer/document）显式接收对象，便于无 frame 的审计；
;;;     只读当前上下文的包装（*-at-point / selection）才读 FRAME；
;;;   * 数据是 plist，渲染留给调用方（chat harness / help）。
;;;
;;; 见 eikonal.harness 的 docs/platform-introspection-plan.md（E1b）与
;;; docs/platform-contract.md。

(cl:in-package #:eikonal.editor.platform)

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defun platform-position-pair (position)
  "DOCUMENT-POSITION → (INDEX OFFSET)；NIL → NIL。"
  (when position
    (list (doc:document-position-index position)
          (doc:document-position-offset position))))

(defun platform-range-pairs (range)
  "DOCUMENT-RANGE → ((START) (END))；NIL → NIL。"
  (when range
    (list (platform-position-pair (doc:document-range-start range))
          (platform-position-pair (doc:document-range-end range)))))

(defun platform-current-pane (frame)
  (and frame (with-noted-errors () (eikonal.editor.surface:document-surface-pane-of-frame frame))))

(defun platform-current-session (frame)
  (let ((pane (platform-current-pane frame)))
    (and pane (with-noted-errors () (eikonal.editor.surface:document-surface-session pane)))))

(defun platform-current-state (frame)
  (let ((session (platform-current-session frame)))
    (and session (with-noted-errors () (base:session-view-state session)))))

(defun platform-current-document (frame)
  (let ((session (platform-current-session frame)))
    (and session (with-noted-errors () (base:session-document session)))))

;;; ---------------------------------------------------------------------------
;;; 查询 schema
;;; ---------------------------------------------------------------------------
;;;
;;; 每个平台查询结果都带 `:schema-version`：字段增删时升这个整数，消费方（agent 工具、
;;; 审计）据此判断自己认不认识这份 plist，而不是靠「字段恰好都在」猜。

(defparameter +platform-schema-version+ 4
  "平台查询 plist 的字段版本；增删字段时 +1。")

;;; ---------------------------------------------------------------------------
;;; 缓冲区
;;; ---------------------------------------------------------------------------

(defun platform-buffer-state (&optional buffer)
  "一块缓冲区的状态 plist：名字、路径、脏、格式、主/次模式。

不给 BUFFER 时用当前编辑区的缓冲区。"
  (let ((buffer (or buffer (with-noted-errors () (current-buffer)))))
    (when buffer
      (list :schema-version +platform-schema-version+
            :name (with-noted-errors () (eikonal.clim.esa.utils:name buffer))
            :path (let ((path (with-noted-errors () (buffer-filepath buffer))))
                    (and path (namestring path)))
            :modified (not (null (with-noted-errors () (base:buffer-modified-p buffer))))
            :format (with-noted-errors () (base:buffer-file-format buffer))
            :major-mode (let ((mode (with-noted-errors () (base:buffer-mode buffer))))
                          (and mode (with-noted-errors () (base:mode-name mode))))
            :minor-modes (mapcar (lambda (mode)
                                   (or (with-noted-errors () (base:mode-name mode)) mode))
                                 (with-noted-errors () (base:active-minor-modes buffer)))
            ;; PA1.4：Lisp 缓冲区把 paredit-mode 的 AI 平衡约束也报出来，模型不用
            ;; 只从 PAREDIT_UNBALANCED 的报错里猜状态。
            :paredit (when (eq (with-noted-errors () (base:buffer-mode buffer))
                               eikonal.lisp-mode:lisp-mode)
                       (with-noted-errors ()
                         (eikonal.lisp-mode:paredit-status buffer)))))))

(defun platform-modes ()
  "所有已注册的模式：名字、类、文档、命令表。"
  (mapcar (lambda (mode)
            (list :schema-version +platform-schema-version+
                  :name (or (with-noted-errors () (base:mode-name mode))
                            (with-noted-errors () (class-name (class-of mode))))
                  :class (with-noted-errors () (class-name (class-of mode)))
                  :doc (or (with-noted-errors () (base:mode-documentation mode))
                           (with-noted-errors () (base:mode-description mode)))
                  :command-table (with-noted-errors () (base:mode-command-table mode))))
          (with-noted-errors () (base:all-registered-modes))))

;;; ---------------------------------------------------------------------------
;;; 命令策略：唯一来源是命令元数据
;;; ---------------------------------------------------------------------------
;;;
;;; 以前这里有一张 14 条的 `*PLATFORM-COMMAND-POLICY*` 业务表，加一条可调用命令要改
;;; 核心文件。现在策略只读命令层登记表（`EIKONAL.EDITOR.BASE:COMMAND-METADATA`）：
;;; 命令作者在 `DEFINE-USER-COMMAND` 上写 `:safety` / `:approval` / `:undo-group` /
;;; `:agent-callable` / `:condition`，或用 `REGISTER-COMMAND-METADATA` 单独登记。
;;;
;;; 缺省 fail-closed：没登记 → `:agent-callable :no`、`:approval :ask`、
;;; `:safety :write`，并标 `:declared nil`；内部命令即使误登记也永远不可调用。

(defun platform-command-policy (symbol)
  "SYMBOL 的策略 plist：读命令元数据；没声明就是 fail-closed 的缺省。

  返回值含 `:callable`（即 `:agent-callable`）、`:safety`、`:approval`、
  `:undo-group`、`:condition`、`:condition-predicate` 与 `:declared`。"
  (let ((metadata (and (symbolp symbol) (command-metadata symbol))))
    (cond
      ((null metadata)
       (list :callable :no :safety :write :approval :ask :undo-group nil
             :condition nil :condition-predicate nil :discards-unsaved nil
             :declared nil))
      (t
       (list :callable (if (user-command-p symbol)
                           (getf metadata :agent-callable)
                           :no)
             :safety (getf metadata :safety)
             :approval (getf metadata :approval)
             :undo-group (getf metadata :undo-group)
             :condition (getf metadata :condition)
             :condition-predicate (getf metadata :condition-predicate)
             :discards-unsaved (getf metadata :discards-unsaved)
             :declared t)))))

;;; ---------------------------------------------------------------------------
;;; 选区与节点
;;; ---------------------------------------------------------------------------

(defun platform-page-name (session)
  "SESSION 的页面短名：缓冲区用 buffer 名，tree 页面用文件名。"
  (let ((document (base:session-document session)))
    (cond
      ((typep document 'base:buffer) (eikonal.clim.esa.utils:name document))
      ((base:session-pathname session)
       (file-namestring (base:session-pathname session)))
      (t "未命名页面"))))

(defun platform-selection (&optional frame)
  "当前 frame 的光标/选区/mark：全是 document position/range。

`:BUFFER` 现在是**页面短名**（缓冲区名或 tree 页面文件名），`:PAGE` 给完整的
`(:NAME :PATH :KIND :FORMAT :MODIFIED)`，tree 页面因此也能被 agent 指认。
"
  (let* ((state (platform-current-state frame))
         (session (platform-current-session frame))
         (caret (and state (with-noted-errors () (base:view-state-caret state))))
         (selection (and state (with-noted-errors () (base:view-state-selection state))))
         (mark (and state (with-noted-errors () (base:view-state-mark state))))
         (description (and frame (with-noted-errors () (eikonal.editor.chat:editor-page-description frame)))))
    (list :schema-version +platform-schema-version+
          :buffer (cond
                    ((and frame (eikonal.editor.chat:editor-page-buffer frame))
                     (with-noted-errors () (eikonal.clim.esa.utils:name (eikonal.editor.chat:editor-page-buffer frame))))
                    (session (platform-page-name session))
                    (t nil))
          :page description
          :point (platform-position-pair caret)
          :selection (platform-range-pairs selection)
          :mark (platform-position-pair mark))))

;;; ---------------------------------------------------------------------------
;;; Output-record tree
;;; ---------------------------------------------------------------------------
;;;
;;; 2026-12-11：对话区「光标重影」的根因是 history 里同时活着两条 `:CARET` 记录
;;; （一条被 CG5.2 的内容 wrapper 包住、一条在根上）。这是**记录层**的事实，看像素
;;; 只能看到结果。`platform-output-records` 把一棵 history 的类型计数、深度和高亮
;;; 记录的位置/父级一次列清楚，`editor {op:"records"}` 直接读它。

(defun platform-pane-for-name (frame name)
  "名字 → 窗格。:CURRENT 取当前焦点光标所在窗格，认不出来时回当前主 surface。"
  (case (or name :current)
    (:current
     (or (and frame
              (with-noted-errors ()
                (eikonal.editor.base:focus-target-caret-pane
                 (eikonal.editor.surface:focus-target frame))))
         (platform-current-pane frame)))
    (:transcript (and frame (with-noted-errors ()
                              (eikonal.editor.chat:chat-surface-pane frame))))
    (:input (and frame (with-noted-errors ()
                         (eikonal.editor.chat::frame-chat-input frame))))
    (:editor (and frame (with-noted-errors ()
                          (eikonal.editor.base:editor-window frame))))
    (otherwise nil)))

(defun platform-pane-name (frame pane)
  "PANE 在 frame 里的角色名（诊断文本用）。"
  (cond
    ((eq pane (with-noted-errors () (eikonal.editor.chat:chat-surface-pane frame)))
     :transcript)
    ((eq pane (with-noted-errors () (eikonal.editor.chat::frame-chat-input frame)))
     :input)
    ((eq pane (with-noted-errors () (eikonal.editor.base:editor-window frame)))
     :editor)
    (t :other)))

(defun platform-record-kind-name (record)
  "RECORD 的类名（字符串），报告里按它计数。"
  (let ((name (with-noted-errors () (class-name (class-of record)))))
    (if name (string name) "?")))

(defun platform-record-highlight-p (record)
  "RECORD 是不是光标/选区/候选高亮记录。"
  (typep record 'eikonal.typesetting.clim:typeset-highlight-record))

(defun platform-output-record-report (frame pane)
  "PANE 的 output history 概览：条数、深度、类型计数、高亮记录、段落复用键。

高亮记录带 `:depth` 与 `:parent`：`DOCUMENT-CONTENT-RECORD` 里的那条就是 CG5.2 的
内容 wrapper 吃进去的旧光标；同一个 ROLE 出现两次就是重影的直接证据。

段落记录（RK1）把内容键与放置键分开报：`:content-base` 是段首下标，
`:placement-first-x` 是第一行第一个盒的 x。同一内容键、不同 placement 的 two 条
记录如果同时留在 history 里，就是复用错位的直接线索。
"
  (when pane
    (let* ((history (with-noted-errors ()
                      (eikonal.clim:stream-output-history pane)))
           (counts (make-hash-table :test #'equal))
           (total 0)
           (max-depth 0)
           (highlights '())
           (paragraphs '()))
      (labels ((walk (record depth parent)
                 (incf total)
                 (setf max-depth (max max-depth depth))
                 (incf (gethash (platform-record-kind-name record) counts 0))
                 (when (typep record 'eikonal.editor.surface::document-paragraph-record)
                   (let ((content (with-noted-errors ()
                                    (eikonal.editor.surface::document-paragraph-record-content-key
                                     record)))
                         (placement (with-noted-errors ()
                                      (eikonal.editor.surface::document-paragraph-record-placement-key
                                       record))))
                     (push (list :content-base (and content (fourth content))
                                 :content-width (and content (first content))
                                 :placement-lines (and placement (length placement))
                                 :placement-first-x
                                 (and placement (car (first placement))))
                           paragraphs)))
                 (when (platform-record-highlight-p record)
                   (push (list :role (with-noted-errors ()
                                       (eikonal.typesetting.clim:typeset-highlight-record-role
                                        record))
                               :x (with-noted-errors ()
                                    (round (eikonal.typesetting.clim:typeset-highlight-record-x record)))
                               :y (with-noted-errors ()
                                    (round (eikonal.typesetting.clim:typeset-highlight-record-y record)))
                               :width (with-noted-errors ()
                                        (round (eikonal.typesetting.clim:typeset-highlight-record-width record)))
                               :height (with-noted-errors ()
                                         (round (eikonal.typesetting.clim:typeset-highlight-record-height record)))
                               :depth depth
                               :parent (and parent (platform-record-kind-name parent)))
                         highlights))
                 (when record
                   (dolist (child (with-noted-errors ()
                                    (coerce (eikonal.clim:output-record-children record)
                                            'list)))
                     (walk child (1+ depth) record)))))
        (when history
          (walk history 0 nil)))
      ;; CG6.3：caret/selection 已搬到 CLIM decoration 层；records 报告要把
      ;; 这一层也列出来，否则 `editor {op:"records"}` 会误报「没有光标记录」。
      (dolist (decoration (eikonal.clim:pane-decorations pane))
        (let ((region (eikonal.clim:decoration-region decoration)))
          (multiple-value-bind (x1 y1 x2 y2)
              (with-noted-errors ()
                (eikonal.clim:bounding-rectangle* region))
            (push (list :role (eikonal.clim:decoration-role decoration)
                        :x (round x1) :y (round y1)
                        :width (round (- x2 x1)) :height (round (- y2 y1))
                        :depth 0
                        :parent :decoration
                        :layer :decoration)
                  highlights))))
      (let* ((caret (with-noted-errors ()
                      (eikonal.editor.surface:document-surface-caret pane)))
             (caret-rect (with-noted-errors ()
                           (eikonal.editor.surface:document-surface-caret-rect pane)))
             (region (with-noted-errors ()
                       (multiple-value-list (eikonal.clim:bounding-rectangle* pane))))
             (roles (mapcar (lambda (highlight) (getf highlight :role)) highlights))
             (duplicates
               (loop for role in (remove-duplicates roles)
                     when (> (count role roles) 1)
                       collect role)))
        (list :schema-version +platform-schema-version+
              :pane (platform-pane-name frame pane)
              :region (and region
                           (list (round (- (third region) (first region)))
                                 (round (- (fourth region) (second region)))))
              :scroll (with-noted-errors ()
                        (eikonal.editor.surface::document-surface-scroll-value pane))
              :caret (and caret
                          (list (doc:document-position-index caret)
                                (doc:document-position-offset caret)))
              :caret-rect (and caret-rect
                               (mapcar #'round
                                       (multiple-value-list
                                        (eikonal.clim:bounding-rectangle* caret-rect))))
              :content-wrapper-p (and (with-noted-errors ()
                                        (eikonal.editor.surface::document-surface-content-wrapper
                                         pane))
                                      t)
              :records total
              :max-depth max-depth
              :kinds (loop for kind being the hash-keys of counts using (hash-value count)
                           collect (cons kind count))
              :highlights (nreverse highlights)
              :paragraphs (nreverse paragraphs)
              :duplicate-highlight-roles duplicates)))))

(defun platform-output-records (&optional frame pane)
  "PANE（默认当前焦点窗格）的 output-record 报告；:ALL 给所有挂着的 surface。"
  (let* ((name (or pane :current))
         (panes
           (if (eq name :all)
               (remove-duplicates
                (remove nil
                        (list (platform-pane-for-name frame :transcript)
                              (platform-pane-for-name frame :input)
                              (platform-pane-for-name frame :editor)
                              (platform-pane-for-name frame :current)))
                :test #'eq)
               (list (platform-pane-for-name frame name)))))
    (list :schema-version +platform-schema-version+
          :panes (loop for candidate in panes
                       for report = (platform-output-record-report frame candidate)
                       when report collect report))))

(defun platform-node-details (node object offset)
  "NODE/OBJECT 的内省字段：先问节点，再问节点里的对象。

文档里现在装的是对象（公式是 FORMULA，外面包一层 INLINE-OBJECT），所以对象那一问
才是今天真正会命中的；先问节点是为将来把公式节点（FORMULA-NODE）直接放进文档留的口。
两者都没有时返回 NIL。"
  (or (and node
           (doc:document-object-details node :offset offset))
      (and object
           (doc:document-object-details object :offset offset))))

(defun platform-node-at (document index offset)
  "DOCUMENT 第 INDEX 个节点、偏移 OFFSET 处的节点摘要。

返回 plist：:index :offset :kind :object-kind :type :text，再并入节点/对象自己给的
DOCUMENT-OBJECT-DETAILS（例如公式的 :formula-path）。核心不认识具体扩展包。"
  (when (and document index)
    (let* ((node (with-noted-errors () (doc:document-node-at document index)))
           (object (and node (with-noted-errors () (doc:node-object node))))
           (text (cond ((null node) nil)
                       ((with-noted-errors () (doc:node-text node)))
                       (t (with-noted-errors () (doc:node-plain-text node))))))
      (when node
        (append
         (list :schema-version +platform-schema-version+
               :index index
               :offset offset
               :kind (with-noted-errors () (doc:node-kind node))
               :object-kind (and object
                                 (with-noted-errors ()
                                   (doc:document-object-kind object)))
               :type (or (and object (type-of object))
                         (type-of node))
               :text (and text (subseq text 0 (min (length text) 200))))
         (platform-node-details node object offset))))))

(defun platform-node-at-point (&optional frame)
  "当前光标的节点摘要。"
  (let* ((state (platform-current-state frame))
         (caret (and state (with-noted-errors () (base:view-state-caret state))))
         (document (platform-current-document frame)))
    (when (and document caret)
      (platform-node-at document
                        (doc:document-position-index caret)
                        (doc:document-position-offset caret)))))

;;; ---------------------------------------------------------------------------
;;; 文档摘要
;;; ---------------------------------------------------------------------------

(defun platform-document-modified-p (document)
  "DOCUMENT 有没有未保存的改动。

BUFFER 用页面形式跟落盘那份比（`BUFFER-MODIFIED-P`）；tree document（`.eikon` /
`.eikon`）走 `TREE-DOCUMENT-MODIFIED-P` 的落盘快照对比。帮助/聊天这类内存投影没有
「盘上那份」，一律 NIL。

以前这里只调 `BUFFER-MODIFIED-P`：它只接受 buffer，tree document 进来会报错，又被
`IGNORE-ERRORS` 吞成 NIL —— `editor-document` 工具于是对 `.eikon` 页面永远报「未保存
NIL」，哪怕刚改过。"
  (not (null (with-noted-errors ()
               (base:document-modified-p document)))))

(defun platform-document-summary (document &key (full nil) (limit 200))
  "DOCUMENT 的摘要：节点数、按 kind 的计数、对象数、revision、脏标记。

FULL 为真时附 :nodes（最多 LIMIT 个，每个只有 index/kind/type/text 前 80 字）。"
  (when document
    (let* ((count (or (with-noted-errors ()
                                      (doc:document-node-count document))
                      0))
           (counts (make-hash-table :test #'eq))
           (objects 0)
           (nodes '()))
      (dotimes (index count)
        (let* ((node (with-noted-errors ()
                                     (doc:document-node-at document index)))
               (kind (and node (with-noted-errors ()
                                               (doc:node-kind node))))
               (object (and node (with-noted-errors ()
                                                 (doc:node-object node)))))
          (when kind (incf (gethash kind counts 0)))
          (when object (incf objects))
          (when (and full (< (length nodes) limit))
            (push (list :index index
                        :kind kind
                        :type (or (and object (type-of object))
                                  (and node (type-of node)))
                        :text (let ((text (and node
                                               (or (with-noted-errors ()
                                                     (doc:node-text node))
                                                   (with-noted-errors ()
                                                     (doc:node-plain-text node))))))
                                (and text (subseq text 0 (min (length text) 80)))))
                  nodes))))
      (list :schema-version +platform-schema-version+
            :nodes count
            :objects objects
            :kinds (loop for kind being the hash-keys of counts using (hash-value n)
                         collect (cons kind n))
            :revision (with-noted-errors ()
                        (doc:document-revision document))
            :modified (platform-document-modified-p document)
            :full (not (null full))
            :truncated (and full (> count limit))
            :node-list (nreverse nodes)))))

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(defun platform-command-keys (symbol)
  "命令 SYMBOL 的按键串列表（没有绑定给 NIL）。"
  (mapcar (lambda (binding)
            (help-sequence-string (help-binding-sequence binding)))
          (with-noted-errors () (help-command-bindings symbol))))

(defun platform-command-plist (symbol &key (frame nil))
  "一条用户命令的数据：名字、显示名、按键、来源、文档、可见性、策略。"
  (declare (ignore frame))
  (when (and symbol (fboundp symbol))
    (let ((policy (platform-command-policy symbol)))
      (list :schema-version +platform-schema-version+
            :name (string-downcase (symbol-name symbol))
            :display (with-noted-errors () (help-command-display-name symbol))
            :keys (platform-command-keys symbol)
            :source (with-noted-errors () (command-source-string symbol))
            :line (with-noted-errors () (help-command-source-line symbol))
            :doc (with-noted-errors () (documentation symbol 'function))
            :visibility (with-noted-errors () (command-visibility symbol))
            :user-command-p (not (null (with-noted-errors () (user-command-p symbol))))
            :safety (getf policy :safety)
            :approval (getf policy :approval)
            :undo-group (getf policy :undo-group)
            :agent-callable (getf policy :callable)
            :condition (getf policy :condition)
            :discards-unsaved (getf policy :discards-unsaved)
            :declared (getf policy :declared)))))

(defun platform-commands (&key filter)
  "全部用户命令的数据，按名字排序；FILTER 是名字/显示名的子串。"
  (let* ((symbols (with-noted-errors () (help-all-commands)))
         (rows
           (loop for symbol in symbols
                 when (and (with-noted-errors () (user-command-p symbol))
                           (with-noted-errors () (command-visible-p symbol)))
                   collect (platform-command-plist symbol))))
    (when (and filter (plusp (length filter)))
      (setf rows
            (remove-if-not (lambda (row)
                             (let ((needle (string-downcase filter)))
                               (or (search needle (or (getf row :name) "") :test #'char-equal)
                                   (search needle (or (getf row :display) "")
                                           :test #'char-equal))))
                           rows)))
    (sort rows #'string-lessp :key (lambda (row) (or (getf row :name) "")))))

(defun platform-command (name &key (frame nil))
  "按 M-x 名字/显示名/包限定名找一条用户命令；不是用户命令就给 NIL。"
  (let ((symbol (with-noted-errors () (help-find-symbol name :kind :function :frame frame))))
    (when (and symbol
               (with-noted-errors () (user-command-p symbol))
               (with-noted-errors () (command-visible-p symbol)))
      (platform-command-plist symbol))))

(defun platform-normalize-sequence (string)
  "键位串的规范形式：小写、去首尾空白、连续空白压成一个空格。"
  (when string
    (let* ((trimmed (string-trim '(#\Space #\Tab #\Return #\Newline) string))
           (lower (string-downcase trimmed))
           (out (make-string-output-stream)))
      (loop for char across lower
            for previous = nil then char
            do (cond ((member char '(#\Space #\Tab) :test #'char=)
                      (unless (eq previous #\Space)
                        (write-char #\Space out)))
                     (t (write-char char out))))
      (string-trim '(#\Space) (get-output-stream-string out)))))

(defun platform-where-is (sequence &key (frame nil))
  "键位串 → 命令；找不到给 NIL。返回 (:sequence :command :display :source)。"
  (declare (ignore frame))
  (let ((wanted (platform-normalize-sequence sequence)))
    (when (and wanted (plusp (length wanted)))
      (block found
        (dolist (symbol (with-noted-errors () (help-all-commands)))
          (when (and (with-noted-errors () (user-command-p symbol))
                     (with-noted-errors () (command-visible-p symbol)))
            (dolist (key (platform-command-keys symbol))
              (when (string= wanted (platform-normalize-sequence key))
                (return-from found
                  (list :schema-version +platform-schema-version+
                        :sequence (or key sequence)
                        :command (string-downcase (symbol-name symbol))
                        :display (with-noted-errors () (help-command-display-name symbol))
                        :source (with-noted-errors () (command-source-string symbol))))))))
        nil))))

