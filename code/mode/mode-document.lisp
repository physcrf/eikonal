;;; document 能力关键字与 codec 默认实现。
;;; 模式类见 MODE.LISP。
(cl:in-package #:eikonal.mode)

;;; ---------------------------------------------------------------------------
;;; document 能力与 codec
;;; ======================
;;;
;;; 一个 mode 同时是它的文档的**能力边界**：允许哪些节点、允许哪些操作、怎么
;;; 解析/序列化、用哪个 surface。命令层不认具体 mode 类，只问能力关键字
;;; （见 documentation/mode-system.md）。
;;;
;;; 能力是**允许集合**，不是 UI 提示：SESSION-EDIT 在执行前用
;;; MODE-ALLOWS-OPERATION-P 检查，不满足就报 DOCUMENT-OPERATION-NOT-ALLOWED，
;;; 不产生半截事务。不能靠「命令表里没绑键」充当能力边界。

(defparameter +document-capability-keywords+
  '(:text.edit
    :text.markup
    :inline.link
    :inline.image
    :inline.object
    :object.edit
    :block.heading
    :block.list
    :block.quote
    :block.code
    :code.execute
    :block.table
    :block.edit
    :document.read-only
    :selection
    :copy)
  "document 能力的全部关键字；见 `+DOCUMENT-OPERATION-CAPABILITIES+`。

能力用关键字表示，surface 与命令只问关键字，不认具体 mode 类，于是 text / markdown
/ eikon 三档可以只在能力集合上不同。")

(defparameter +default-document-capabilities+
  '(:text.edit :selection :copy)
  "没有声明 document 能力的模式拿到的默认集合：纯文本编辑、选区、复制。

这就是 fundamental 行为：txt 不是另一种架构，只是这个最小集合。")

(defparameter +document-operation-capabilities+
  '((:insert-text . :text.edit)
    (:delete-text . :text.edit)
    (:replace-text . :text.edit)
    (:wrap-inline . :text.markup)
    (:unwrap-inline . :text.markup)
    (:insert-link . :inline.link)
    (:insert-image . :inline.image)
    (:insert-object . :inline.object)
    (:insert-block . :block.edit)
    (:edit-object . :object.edit)
    (:set-heading . :block.heading)
    (:insert-list . :block.list)
    (:wrap-quote . :block.quote)
    (:insert-code-block . :block.code)
    (:insert-code-cell . :block.code)
    (:execute-code-cell . :code.execute)
    (:clear-code-output . :code.execute)
    (:insert-table . :block.table)
    (:edit-block . :block.edit)
    (:select . :selection)
    (:copy . :copy))
  "document 操作 → 它需要的能力关键字。

没列出的操作一律拒绝：能力是白名单，新操作必须同时在这里登记，不能默默放行。")

(defun document-operation-capability (operation)
  "OPERATION 需要的能力关键字；未知操作给 NIL。"
  (cdr (assoc operation +document-operation-capabilities+ :test #'eq)))

(defun document-node-capability (node)
  "插入或保留 NODE 需要的能力关键字；未知节点类型给 NIL。

文本与换行归 `:TEXT.EDIT`；行内对象按对象种类细分（链接、图片、其他对象）；块按块
种类细分。细分的目的是让 mode 能声明「允许 markdown 的链接和图片，但不允许任意
对象」这种边界。

**具体的 kind → 能力映射由插件登记**（`REGISTER-DOCUMENT-OBJECT-KIND … :CAPABILITY`）；
core 只知道通用的 `:INLINE.OBJECT`，不再硬编码 :LINK / :IMAGE。"
  (case (doc:node-kind node)
    ((:text :line-break) :text.edit)
    (:inline-object
     (or (doc:document-object-kind-capability (doc:document-object-kind node))
         :inline.object))
    (:block
     (case (doc:node-block-kind node)
       (:heading :block.heading)
       ((:list :ordered-list :unordered-list :task-list) :block.list)
       (:quote :block.quote)
       (:code :block.code)
       ((:code-cell :code-output) :code.execute)
       (:table :block.table)
       (t :block.edit)))
    (t nil)))

(defgeneric mode-document-capabilities (mode)
  (:documentation
   "MODE 允许的 document 能力关键字列表。默认 `+DEFAULT-DOCUMENT-CAPABILITIES+`。

特化它来声明一个模式的编辑能力；返回的是**允许集合**，不是偏好。"))

(defgeneric mode-document-editable-p (mode)
  (:documentation
   "MODE 的 document 是否可以编辑。只读面板把它特化成 NIL。

它与能力集合分开：只读模式也可以有 `:SELECTION` / `:COPY`，但 SESSION-EDIT 不会
因为能力表里还留着 `:TEXT.EDIT` 就放行。"))

(defgeneric mode-parse-document (mode source &key path)
  (:documentation
   "按 MODE 把 SOURCE 解析成 document；PATH 给需要看后缀/目录的 codec。

默认是纯文本：文本 run + line-break。markdown / eikon 特化它。"))

(defgeneric mode-serialize-document (mode document &key path)
  (:documentation
   "按 MODE 把 DOCUMENT 序列化成源文本；默认返回纯文本投影。"))

(defgeneric mode-allows-operation-p (mode operation &key node)
  (:documentation
   "MODE 是否允许 document OPERATION；NODE 给了就同时检查节点种类。

默认按 `+DOCUMENT-OPERATION-CAPABILITIES+` 查能力集合。未知操作给 NIL —— 白名单
语义，扩展必须先登记操作。"))

(defmethod mode-document-capabilities ((mode mode))
  +default-document-capabilities+)

(defmethod mode-document-capabilities ((mode null))
  +default-document-capabilities+)

(defmethod mode-document-editable-p ((mode mode))
  (declare (ignore mode))
  t)

(defmethod mode-document-editable-p ((mode null))
  (declare (ignore mode))
  t)

(defmethod mode-parse-document ((mode mode) source &key path)
  (declare (ignore mode path))
  (doc:make-text-document source))

(defmethod mode-parse-document ((mode null) source &key path)
  (declare (ignore mode path))
  (doc:make-text-document source))

(defmethod mode-serialize-document ((mode mode) document &key path)
  (declare (ignore mode path))
  (doc:document-plain-text document))

(defmethod mode-serialize-document ((mode null) document &key path)
  (declare (ignore mode path))
  (doc:document-plain-text document))

(defun %mode-allows-document-operation-p (capabilities operation node)
  "CAPABILITIES 是否同时允许 OPERATION 与 NODE（NODE 为 NIL 时只看操作）。"
  (let ((operation-capability (document-operation-capability operation)))
    (and operation-capability
         (member operation-capability capabilities :test #'eq)
         (or (null node)
             (let ((node-capability (document-node-capability node)))
               (and node-capability
                    (member node-capability capabilities :test #'eq))))
         t)))

(defmethod mode-allows-operation-p ((mode mode) operation &key node)
  (%mode-allows-document-operation-p
   (mode-document-capabilities mode) operation node))

(defmethod mode-allows-operation-p ((mode null) operation &key node)
  (%mode-allows-document-operation-p
   +default-document-capabilities+ operation node))
