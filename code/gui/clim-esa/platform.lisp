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

(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defun platform-position-pair (position)
  "DOCUMENT-POSITION → (INDEX OFFSET)；NIL → NIL。"
  (when position
    (list (eikonal.document:document-position-index position)
          (eikonal.document:document-position-offset position))))

(defun platform-range-pairs (range)
  "DOCUMENT-RANGE → ((START) (END))；NIL → NIL。"
  (when range
    (list (platform-position-pair (eikonal.document:document-range-start range))
          (platform-position-pair (eikonal.document:document-range-end range)))))

(defvar *platform-query-error-sites* (make-hash-table :test #'equal)
  "已报过的查询位置：同一处只写一行，避免重画/循环里刷屏。")

(defmacro platform-query ((context) &body body)
  "像 IGNORE-ERRORS 一样返回 NIL，但同一 CONTEXT 第一次出错时写一行到 *error-output*。

平台查询是给 agent 的自述面：单个字段取不到不该让整条查询失败，但也不该无声无息。"
  `(handler-case (progn ,@body)
     (error (condition)
       (unless (gethash ,context *platform-query-error-sites*)
         (setf (gethash ,context *platform-query-error-sites*) t)
         (format *error-output* "~&platform 查询出错（~a）：~a~%" ,context condition))
       nil)))

(defun platform-current-pane (frame)
  (and frame (platform-query ("platform-current-pane:36") (document-surface-pane-of-frame frame))))

(defun platform-current-session (frame)
  (let ((pane (platform-current-pane frame)))
    (and pane (platform-query ("platform-current-session:40") (document-surface-session pane)))))

(defun platform-current-state (frame)
  (let ((session (platform-current-session frame)))
    (and session (platform-query ("platform-current-state:44") (base:session-view-state session)))))

(defun platform-current-document (frame)
  (let ((session (platform-current-session frame)))
    (and session (platform-query ("platform-current-document:48") (base:session-document session)))))

;;; ---------------------------------------------------------------------------
;;; 查询 schema
;;; ---------------------------------------------------------------------------
;;;
;;; 每个平台查询结果都带 `:schema-version`：字段增删时升这个整数，消费方（agent 工具、
;;; 审计）据此判断自己认不认识这份 plist，而不是靠「字段恰好都在」猜。

(defparameter +platform-schema-version+ 1
  "平台查询 plist 的字段版本；增删字段时 +1。")

;;; ---------------------------------------------------------------------------
;;; 缓冲区
;;; ---------------------------------------------------------------------------

(defun platform-buffer-state (&optional buffer)
  "一块缓冲区的状态 plist：名字、路径、脏、格式、主/次模式。

不给 BUFFER 时用当前编辑区的缓冲区。"
  (let ((buffer (or buffer (platform-query ("platform-buffer-state:68") (current-buffer)))))
    (when buffer
      (list :schema-version +platform-schema-version+
            :name (platform-query ("platform-buffer-state:71") (utils:name buffer))
            :path (let ((path (platform-query ("platform-buffer-state:72") (buffer-filepath buffer))))
                    (and path (namestring path)))
            :modified (not (null (platform-query ("platform-buffer-state:74") (base:buffer-modified-p buffer))))
            :format (platform-query ("platform-buffer-state:75") (base:buffer-file-format buffer))
            :major-mode (let ((mode (platform-query ("platform-buffer-state:76") (base:buffer-mode buffer))))
                          (and mode (platform-query ("platform-buffer-state:77") (base:mode-name mode))))
            :minor-modes (mapcar (lambda (mode)
                                   (or (platform-query ("platform-buffer-state:79") (base:mode-name mode)) mode))
                                 (platform-query ("platform-buffer-state:80") (base:active-minor-modes buffer)))))))

(defun platform-modes ()
  "所有已注册的模式：名字、类、文档、命令表。"
  (mapcar (lambda (mode)
            (list :schema-version +platform-schema-version+
                  :name (or (platform-query ("platform-modes:86") (base:mode-name mode))
                            (platform-query ("platform-modes:87") (class-name (class-of mode))))
                  :class (platform-query ("platform-modes:88") (class-name (class-of mode)))
                  :doc (or (platform-query ("platform-modes:89") (base:mode-documentation mode))
                           (platform-query ("platform-modes:89b") (base:mode-description mode)))
                  :command-table (platform-query ("platform-modes:90") (base:mode-command-table mode))))
          (platform-query ("platform-modes:91") (base:all-registered-modes))))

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
             :condition nil :condition-predicate nil :declared nil))
      (t
       (list :callable (if (user-command-p symbol)
                           (getf metadata :agent-callable)
                           :no)
             :safety (getf metadata :safety)
             :approval (getf metadata :approval)
             :undo-group (getf metadata :undo-group)
             :condition (getf metadata :condition)
             :condition-predicate (getf metadata :condition-predicate)
             :declared t)))))

;;; ---------------------------------------------------------------------------
;;; 选区与节点
;;; ---------------------------------------------------------------------------

(defun platform-selection (&optional frame)
  "当前 frame 的光标/选区/mark：全是 document position/range。"
  (let* ((state (platform-current-state frame))
         (caret (and state (platform-query ("platform-selection:133") (base:view-state-caret state))))
         (selection (and state (platform-query ("platform-selection:134") (base:view-state-selection state))))
         (mark (and state (platform-query ("platform-selection:135") (base:view-state-mark state)))))
    (list :schema-version +platform-schema-version+
          :buffer (let ((buffer (and frame (platform-query ("platform-selection:137") (editor-page-buffer frame)))))
                    (and buffer (platform-query ("platform-selection:138") (utils:name buffer))))
          :point (platform-position-pair caret)
          :selection (platform-range-pairs selection)
          :mark (platform-position-pair mark))))

(defun platform-node-details (node object offset)
  "NODE/OBJECT 的内省字段：先问节点，再问节点里的对象。

文档里现在装的是对象（公式是 FORMULA，外面包一层 INLINE-OBJECT），所以对象那一问
才是今天真正会命中的；先问节点是为将来把公式节点（FORMULA-NODE）直接放进文档留的口。
两者都没有时返回 NIL。"
  (or (and node
           (eikonal.document:document-object-details node :offset offset))
      (and object
           (eikonal.document:document-object-details object :offset offset))))

(defun platform-node-at (document index offset)
  "DOCUMENT 第 INDEX 个节点、偏移 OFFSET 处的节点摘要。

返回 plist：:index :offset :kind :object-kind :type :text，再并入节点/对象自己给的
DOCUMENT-OBJECT-DETAILS（例如公式的 :formula-path）。核心不认识具体扩展包。"
  (when (and document index)
    (let* ((node (platform-query ("platform-node-at:160") (eikonal.document:document-node-at document index)))
           (object (and node (platform-query ("platform-node-at:161") (eikonal.document:node-object node))))
           (text (cond ((null node) nil)
                       ((platform-query ("platform-node-at:163") (eikonal.document:node-text node)))
                       (t (platform-query ("platform-node-at:164") (eikonal.document:node-plain-text node))))))
      (when node
        (append
         (list :schema-version +platform-schema-version+
               :index index
               :offset offset
               :kind (platform-query ("platform-node-at:170") (eikonal.document:node-kind node))
               :object-kind (and object
                                 (platform-query ("platform-node-at:172")
                                   (eikonal.document:document-object-kind object)))
               :type (or (and object (type-of object))
                         (type-of node))
               :text (and text (subseq text 0 (min (length text) 200))))
         (platform-node-details node object offset))))))

(defun platform-node-at-point (&optional frame)
  "当前光标的节点摘要。"
  (let* ((state (platform-current-state frame))
         (caret (and state (platform-query ("platform-node-at-point:182") (base:view-state-caret state))))
         (document (platform-current-document frame)))
    (when (and document caret)
      (platform-node-at document
                        (eikonal.document:document-position-index caret)
                        (eikonal.document:document-position-offset caret)))))

;;; ---------------------------------------------------------------------------
;;; 文档摘要
;;; ---------------------------------------------------------------------------

(defun platform-document-modified-p (document)
  "DOCUMENT 有没有未保存的改动。

BUFFER 用页面形式跟落盘那份比（`BUFFER-MODIFIED-P`）；tree document（`.eikon` /
`.eik`）走 `TREE-DOCUMENT-MODIFIED-P` 的落盘快照对比。帮助/聊天这类内存投影没有
「盘上那份」，一律 NIL。

以前这里只调 `BUFFER-MODIFIED-P`：它只接受 buffer，tree document 进来会报错，又被
`IGNORE-ERRORS` 吞成 NIL —— `editor-document` 工具于是对 `.eikon` 页面永远报「未保存
NIL」，哪怕刚改过。"
  (cond ((typep document 'base:buffer)
         (not (null (platform-query ("platform-document-modified-p:204") (base:buffer-modified-p document)))))
        ((typep document 'base:tree-document)
         (not (null (platform-query ("platform-document-modified-p:206") (base:tree-document-modified-p document)))))
        (t nil)))

(defun platform-document-summary (document &key (full nil) (limit 200))
  "DOCUMENT 的摘要：节点数、按 kind 的计数、对象数、revision、脏标记。

FULL 为真时附 :nodes（最多 LIMIT 个，每个只有 index/kind/type/text 前 80 字）。"
  (when document
    (let* ((count (or (platform-query ("platform-document-summary:214")
                                      (eikonal.document:document-node-count document))
                      0))
           (counts (make-hash-table :test #'eq))
           (objects 0)
           (nodes '()))
      (dotimes (index count)
        (let* ((node (platform-query ("platform-document-summary:219")
                                     (eikonal.document:document-node-at document index)))
               (kind (and node (platform-query ("platform-document-summary:220")
                                               (eikonal.document:node-kind node))))
               (object (and node (platform-query ("platform-document-summary:221")
                                                 (eikonal.document:node-object node)))))
          (when kind (incf (gethash kind counts 0)))
          (when object (incf objects))
          (when (and full (< (length nodes) limit))
            (push (list :index index
                        :kind kind
                        :type (or (and object (type-of object))
                                  (and node (type-of node)))
                        :text (let ((text (and node
                                               (or (platform-query ("platform-document-summary:230")
                                                     (eikonal.document:node-text node))
                                                   (platform-query ("platform-document-summary:232")
                                                     (eikonal.document:node-plain-text node))))))
                                (and text (subseq text 0 (min (length text) 80)))))
                  nodes))))
      (list :schema-version +platform-schema-version+
            :nodes count
            :objects objects
            :kinds (loop for kind being the hash-keys of counts using (hash-value n)
                         collect (cons kind n))
            :revision (platform-query ("platform-document-summary:241")
                        (eikonal.document:document-revision document))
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
          (platform-query ("platform-command-keys:256") (help-command-bindings symbol))))

(defun platform-command-plist (symbol &key (frame nil))
  "一条用户命令的数据：名字、显示名、按键、来源、文档、可见性、策略。"
  (declare (ignore frame))
  (when (and symbol (fboundp symbol))
    (let ((policy (platform-command-policy symbol)))
      (list :schema-version +platform-schema-version+
            :name (string-downcase (symbol-name symbol))
            :display (platform-query ("platform-command-plist:265") (help-command-display-name symbol))
            :keys (platform-command-keys symbol)
            :source (platform-query ("platform-command-plist:267") (command-source-string symbol))
            :line (platform-query ("platform-command-plist:268") (help-command-source-line symbol))
            :doc (platform-query ("platform-command-plist:269") (documentation symbol 'function))
            :visibility (platform-query ("platform-command-plist:270") (command-visibility symbol))
            :user-command-p (not (null (platform-query ("platform-command-plist:271") (user-command-p symbol))))
            :safety (getf policy :safety)
            :approval (getf policy :approval)
            :undo-group (getf policy :undo-group)
            :agent-callable (getf policy :callable)
            :condition (getf policy :condition)
            :declared (getf policy :declared)))))

(defun platform-commands (&key filter)
  "全部用户命令的数据，按名字排序；FILTER 是名字/显示名的子串。"
  (let* ((symbols (platform-query ("platform-commands:281") (help-all-commands)))
         (rows
           (loop for symbol in symbols
                 when (and (platform-query ("platform-commands:284") (user-command-p symbol))
                           (platform-query ("platform-commands:285") (command-visible-p symbol)))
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
  (let ((symbol (platform-query ("platform-command:299") (help-find-symbol name :kind :function :frame frame))))
    (when (and symbol
               (platform-query ("platform-command:301") (user-command-p symbol))
               (platform-query ("platform-command:302") (command-visible-p symbol)))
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
  (let ((wanted (platform-normalize-sequence sequence)))
    (when (and wanted (plusp (length wanted)))
      (block found
        (dolist (symbol (platform-query ("platform-where-is:324") (help-all-commands)))
          (when (and (platform-query ("platform-where-is:325") (user-command-p symbol))
                     (platform-query ("platform-where-is:326") (command-visible-p symbol)))
            (dolist (key (platform-command-keys symbol))
              (when (string= wanted (platform-normalize-sequence key))
                (return-from found
                  (list :schema-version +platform-schema-version+
                        :sequence (or key sequence)
                        :command (string-downcase (symbol-name symbol))
                        :display (platform-query ("platform-where-is:333") (help-command-display-name symbol))
                        :source (platform-query ("platform-where-is:334") (command-source-string symbol))))))))
        nil))))

