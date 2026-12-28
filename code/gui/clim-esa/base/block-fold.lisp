;;; 结构化文本折叠的纯逻辑：view-state 里的折叠状态、隐藏范围、layout 谓词。
;;;
;;; 折叠不是 document 的一部分：这里只读 document 节点，写 view-state 的包私有状态。
;;; 同一份 document 的两个窗格可以各折各的；保存/undo/序列化都不认识折叠。
(cl:in-package #:eikonal.editor.base)

(defparameter +block-fold-package-state-key+ :block-fold
  "VIEW-STATE-PACKAGE-STATE 里折叠状态的 key。")

(defun block-fold-state (session)
  "SESSION 的折叠状态；第一次访问时建一个（默认全展开）。

用 EQUAL 表：key 是 `(:block-id N)` 或 `(:node <block>)`；后者靠 EQUAL 的 EQ 退化，
块被编辑替换后自然失效，不会把折叠状态挂到新块上。"
  (let* ((view-state (base:session-view-state session))
         (state (base:view-state-package-state
                 view-state +block-fold-package-state-key+)))
    (or state
        (setf (base:view-state-package-state
               view-state +block-fold-package-state-key+)
              (eikonal.fold:make-fold-state :test #'equal :weakness nil)))))

(defun %block-fold-default-key (block)
  "BLOCK 的默认折叠 key：优先用稳定 :BLOCK-ID，否则用块对象本身。"
  (let ((id (getf (doc:node-attributes block) :block-id)))
    (if id
        (list :block-id id)
        (list :node block))))

(defstruct (block-fold-adapter (:constructor make-block-fold-adapter))
  "一个可折叠块种类的适配器。

FOLDABLE-P / KEY / HIDDEN-END 是函数；HIDDEN-END 收
\(DOCUMENT BLOCK INDEX NODES) 并返回隐藏区间结束下标（不含）。SUMMARY 可选，
收 BLOCK 返回一行摘要文本，供过程组等消费方使用。"
  (foldable-p (lambda (block) (declare (ignore block)) t) :read-only t)
  (key #'%block-fold-default-key :read-only t)
  (hidden-end (lambda (document block index nodes)
                (declare (ignore document block nodes))
                (1+ index))
              :read-only t)
  (summary nil :read-only t)
  ;; UD3.5：默认折着的块（例如聊天的过程组）在状态里 key 存在表示「已展开」；
  ;; 普通块的 key 存在表示「已折着」。翻的时候两边都调用 TOGGLE-FOLD。
  (default-folded-p nil :read-only t))

(defvar *block-fold-adapters* (make-hash-table :test #'eq)
  "块 kind -> BLOCK-FOLD-ADAPTER。")

(defun register-block-fold-adapter (kind &key foldable-p key hidden-end summary
                                             default-folded-p)
  "登记 KIND 块的可折叠适配器；返回 KIND。"
  (check-type kind keyword)
  (setf (gethash kind *block-fold-adapters*)
        (make-block-fold-adapter
         :foldable-p (or foldable-p (lambda (block) (declare (ignore block)) t))
         :key (or key #'%block-fold-default-key)
         :hidden-end (or hidden-end
                         (lambda (document block index nodes)
                           (declare (ignore document block nodes))
                           (1+ index)))
         :summary summary
         :default-folded-p default-folded-p))
  kind)

(defun unregister-block-fold-adapter (kind)
  "撤销 KIND 的折叠适配器；返回是否删除。"
  (remhash kind *block-fold-adapters*))

(defun block-fold-adapter-for (block)
  "BLOCK 的可折叠适配器（按块 kind 或行内对象 kind 查），没有给 NIL。

行内对象也能当折叠头（例如聊天输入框里 C-, 引用的 toggle 小块）：顶层节点是
`:inline-object` 时按对象的 document-object-kind 找适配器。"
  (let ((kind (case (doc:node-kind block)
                (:block (doc:node-block-kind block))
                (:inline-object (doc:document-object-kind
                                 (doc:node-object block)))
                (t nil))))
    (and kind (gethash kind *block-fold-adapters*))))

(defun block-fold-key (block)
  "BLOCK 的折叠 key（先问适配器）。"
  (let ((adapter (block-fold-adapter-for block)))
    (funcall (if adapter (block-fold-adapter-key adapter)
                 #'%block-fold-default-key)
             block)))

(defun block-foldable-p (block)
  "BLOCK 是否可折叠（由注册的块 kind 适配器回答）。"
  (let ((adapter (block-fold-adapter-for block)))
    (and adapter
         (funcall (block-fold-adapter-foldable-p adapter) block))))

(defun block-fold-summary (block)
  "适配器给 BLOCK 的折叠摘要，没有给 NIL。"
  (let* ((adapter (block-fold-adapter-for block))
         (summary (and adapter (block-fold-adapter-summary adapter))))
    (and summary (funcall summary block))))

(defun %block-fold-state-folded-p (state adapter key)
  "STATE 里 ADAPTER 对应的 KEY 块是否折着。

普通块在状态里记「折着」；默认折着的块记「已展开」。"
  (let ((marked (eikonal.fold:fold-expanded-p state key)))
    (if (block-fold-adapter-default-folded-p adapter)
        (not marked)
        marked)))

(defun block-folded-p (session block)
  "BLOCK 在 SESSION 里现在是折着的吗？"
  (let ((adapter (block-fold-adapter-for block)))
    (and adapter
         (funcall (block-fold-adapter-foldable-p adapter) block)
         (%block-fold-state-folded-p (block-fold-state session)
                                     adapter
                                     (funcall (block-fold-adapter-key adapter)
                                              block)))))

(defun block-fold-toggle (session block)
  "切换 BLOCK 的折叠状态，返回切换后是否折着。"
  (unless (block-foldable-p block)
    (error "这个块没有注册折叠适配器。"))
  (eikonal.fold:toggle-fold (block-fold-state session)
                            (block-fold-key block))
  (block-folded-p session block))

(defun block-fold-expanded-p (session block)
  "BLOCK 在 SESSION 里现在是展开的吗？（不可折叠块恒真）"
  (not (block-folded-p session block)))

(defun block-fold-level (block)
  (let ((level (getf (doc:node-attributes block) :level)))
    (if (and (integerp level) (<= 1 level 6)) level 1)))

(defun block-fold-indent (block)
  (or (getf (doc:node-attributes block) :indent) 0))

(defun %top-level-nodes (document)
  (coerce (doc:document-nodes document) 'vector))

(defun %heading-fold-end (nodes start level)
  "START 的标题折起来时，隐藏到下一个 level <= LEVEL 的标题之前。"
  (loop for index from (1+ start) below (length nodes)
        for node = (aref nodes index)
        when (and (eq (doc:node-kind node) :block)
                  (eq (doc:node-block-kind node) :heading)
                  (<= (block-fold-level node) level))
          return index
        finally (return (length nodes))))

(defun %list-item-fold-end (nodes start indent)
  "START 的列表项折起来时，隐藏后续嵌套项/续行，直到下一个同级或更外层的块。"
  (loop for index from (1+ start) below (length nodes)
        for node = (aref nodes index)
        when (eq (doc:node-kind node) :block)
          do (if (and (eq (doc:node-block-kind node) :list-item)
                      (> (block-fold-indent node) indent))
                 nil
                 (return index))
        finally (return (length nodes))))

(defun %block-fold-default-folded-adapter-present-p ()
  "有没有注册默认折着的块适配器。"
  (loop for adapter being the hash-values of *block-fold-adapters*
        thereis (block-fold-adapter-default-folded-p adapter)))

(defun block-fold-ranges (document state)
  "返回折叠隐藏区间列表 `(START END KEY)`；START 含、END 不含。

只对顶层块计算；多个折叠的区间可以重叠，调用方取并集。

**没有折叠时直接返回空**：`%TOP-LEVEL-NODES` 会把整篇节点 coerce 成 vector，
大文档下每个光标移动都会走到这里；2026-12-13 的 20k 节点文档实测无折叠查询
~0.47ms/次，提前返回后为 0。"
  (let ((folded (eikonal.fold:fold-expanded-keys state)))
    (if (and (null folded)
             (not (%block-fold-default-folded-adapter-present-p)))
        '()
        (let ((nodes (%top-level-nodes document))
              (ranges '()))
          (loop for index below (length nodes)
                for node = (aref nodes index)
                for adapter = (block-fold-adapter-for node)
                for key = (and adapter
                               (funcall (block-fold-adapter-key adapter) node))
                when (and adapter
                          key
                          (funcall (block-fold-adapter-foldable-p adapter) node)
                          (%block-fold-state-folded-p state adapter key))
                  do (let ((end (or (funcall
                                     (block-fold-adapter-hidden-end adapter)
                                     document node index nodes)
                                    (1+ index))))
                       (when (< (1+ index) end)
                         (push (list (1+ index) end key)
                               ranges))))
          (nreverse ranges)))))

(defun block-fold-hidden-key (state)
  "折叠状态的版面缓存指纹：状态内容变了才换的整数版本。

以前把 key 的打印表示排序拼串；key 里带聊天消息对象，每次布局/几何查询都要打印
一遍并排序。现在直接问 FOLD-STATE 的版本，O(1)，状态或内容变化时才变。"
  (eikonal.fold:fold-state-version state))

(defun block-fold-hidden-nodes (document state)
  "返回 `(values HIDDEN-NODES RANGES KEY)`。

HIDDEN-NODES 是 EQ 表：顶层节点 -> T（包括空行/正文段落）；RANGES 是折叠区间；
KEY 是给版面缓存用的指纹。"
  (let ((hidden (make-hash-table :test #'eq))
        (ranges (block-fold-ranges document state))
        (nodes (%top-level-nodes document)))
    (dolist (range ranges)
      (destructuring-bind (start end key) range
        (declare (ignore key))
        (loop for index from start below end
              do (setf (gethash (aref nodes index) hidden) t))))
    (values hidden ranges (block-fold-hidden-key state))))

(defun block-fold-hidden-node-p (hidden node)
  "HIDDEN 表里 NODE 是否被折叠隐藏。"
  (and hidden (gethash node hidden)))

(defun block-fold-hidden-index-p (ranges index)
  (some (lambda (range)
          (destructuring-bind (start end key) range
            (declare (ignore key))
            (<= start index (1- end))))
        ranges))

(defun block-fold-unfold-position (session position)
  "光标移到 POSITION 时，展开覆盖它顶层下标的折叠；返回是否改了状态。"
  (let ((state (block-fold-state session)))
    ;; 没有折叠时不要为每次光标移动扫描整篇文档。
    (when (and (null (eikonal.fold:fold-expanded-keys state))
               (not (%block-fold-default-folded-adapter-present-p)))
      (return-from block-fold-unfold-position nil))
    (let* ((document (base:session-document session))
           (path (doc:document-position-path position))
           (index (and path (plusp (length path)) (aref path 0)))
           (changed nil))
      (when (and document index)
        (loop
          (let* ((ranges (block-fold-ranges document state))
                 (covering
                   (find-if (lambda (range)
                              (destructuring-bind (start end key) range
                                (declare (ignore key))
                                (<= start index (1- end))))
                            ranges)))
            (unless covering (return))
            (destructuring-bind (start end key) covering
              (declare (ignore end))
              (let* ((nodes (%top-level-nodes document))
                     (block (aref nodes (max 0 (1- start))))
                     (adapter (and block (block-fold-adapter-for block))))
                ;; 普通块：key 清掉 = 展开；默认折着的块：key 记上 = 展开。
                (setf (eikonal.fold:fold-expanded-p state key)
                      (and adapter
                           (block-fold-adapter-default-folded-p adapter)))
                    changed t)))))
      changed)))

(defun block-fold-foldable-blocks (document)
  (remove-if-not #'block-foldable-p
                 (doc:document-nodes document)))

(defun block-fold-collapse-all-blocks (session)
  "把文档里所有可折叠块都折起来。"
  (let ((document (base:session-document session))
        (state (block-fold-state session)))
    (eikonal.fold:fold-state-clear state)
    (dolist (block (block-fold-foldable-blocks document) state)
      (let* ((adapter (block-fold-adapter-for block))
             (key (block-fold-key block)))
        (setf (eikonal.fold:fold-expanded-p state key)
              (and adapter
                   (not (block-fold-adapter-default-folded-p adapter))))))
    state))

(defun block-fold-expand-all-blocks (session)
  "展开所有折叠。"
  (let ((document (base:session-document session))
        (state (block-fold-state session)))
    (eikonal.fold:fold-state-clear state)
    (dolist (block (block-fold-foldable-blocks document) state)
      (let* ((adapter (block-fold-adapter-for block))
             (key (block-fold-key block)))
        (setf (eikonal.fold:fold-expanded-p state key)
              (and adapter
                   (block-fold-adapter-default-folded-p adapter)))))))

;;; ---------------------------------------------------------------------------
;;; 内置块适配器：标题按级别、列表项按缩进隐藏后续块。
;;; ---------------------------------------------------------------------------

(register-block-fold-adapter
 :heading
 :hidden-end (lambda (document block index nodes)
               (declare (ignore document))
               (%heading-fold-end nodes index (block-fold-level block))))

(register-block-fold-adapter
 :list-item
 :hidden-end (lambda (document block index nodes)
               (declare (ignore document))
               (%list-item-fold-end nodes index (block-fold-indent block))))
