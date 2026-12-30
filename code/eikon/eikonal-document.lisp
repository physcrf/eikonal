;;; EIKON-DOCUMENT：`.eikon` 页面以 document tree 为内容真相。
;;;
;;; 基类 `EIKONAL.BASE:TREE-DOCUMENT` 提供路径、只读标志、格式与「落盘那份」；
;;; 这里只加 eikon 的页面 codec（见 NODE.LISP）与 v1 页头/写法。打开 `.eikon` 是
;;; 读页面 → 页面元素 → 节点；保存是节点 → 页面元素 → 页面形式。
;;;
;;; 页面版本：v1（EF1）—— 页头声明版本/provider，真 reader + 白名单 + 占位。
;;; 更早的 v1/v2/v3 编号属于已删的旧格式，没有迁移分支。
(cl:in-package #:eikonal.eikon)

;; INCLUDE.LISP（后加载）里的函数：FK1 P2 的每页保存/加载钩子。
(declaim (special *eikon-auto-load-includes*))
(declaim (ftype (function (t) t) eikon-prepare-include-node))
(declaim (ftype (function (t &key (:stack t)) (integer 0 *)) eikon-load-includes))
(declaim (ftype (function (t) list) eikon-save-elements))
(declaim (ftype (function (t &key (:only-changed t)) (integer 0 *))
                eikon-update-generated-blocks))
(declaim (ftype (function (t &optional t) (integer 0 *)) eikon-save-dirty-includes))

(defclass eikon-document (base:tree-document)
  (;; 导言字段（preamble 的 :style / :title 等）：已知字段按注册表读，未知字段原样保留并写回。
   (%fields :initarg :fields :initform nil :accessor eikon-document-header-fields)
   ;; style 对象（BK1 P1）；NIL 表示页面声明了未加载的 style（只读）或 plain 回退。
   (%style :initarg :style :initform nil :accessor eikon-document-style)
   (%style-name :initarg :style-name :initform nil :accessor eikon-document-style-name)
   (%style-missing-p :initarg :style-missing-p :initform nil
                     :accessor eikon-document-style-missing-p)
   ;; BK1 P4：页头 bibliography 载入的数据库（会话级之外的书级作用域）。
   (%bibliography-database :initform nil :accessor eikon-document-bibliography-database)
   ;; PF1.3/1.2：从页面读来的 definitions / pagedata，写回时按原顺序重出。
   (%definitions :initarg :definitions :initform nil :accessor eikon-document-definitions)
   (%pagedata :initarg :pagedata :initform nil :accessor eikon-document-pagedata)
   ;; DE1.3：派生视图文档（脚注正文、文末注文区）引用主文档做交叉引用/文献索引解析；
   ;; 不是页面字段，也不序列化。
   (%display-host :initform nil :accessor eikon-document-display-host)
   ;; DE2.3：标题槽结果缓存（按槽、节点、上下文 schema 字段与函数配置）；不序列化。
   (%display-slot-cache :initform (make-hash-table :test #'equal)
                        :accessor eikon-document-display-slot-cache))
  (:documentation
   "`.eikon` 的内容真相：TREE-DOCUMENT 的节点/事务/撤销，加上 eikon 页面 codec、
页头字段与 style 解释（BK1）。"))

(defmethod eikonal.editor.surface:document-surface-document-measure-cap-p
    ((document eikon-document))
  "`.eikon` 页面按窗格宽度排，不吃 60em 阅读版心。

用户 2026-12-28：打开的 `.eikon` 文档内容宽度看起来被固定了，应随页面宽度调整。
这里是页面文档（公式、图表、代码块占满页宽），不是连续阅读栏；保留 :prose
比例字体，只取消封顶/居中的阅读版心。"
  (declare (ignore document))
  nil)

(defun eikon-document-field (document name &optional default)
  "DOCUMENT 的导言字段 NAME（大小写不敏感）的值；没有给 DEFAULT。

调用方仍可用历史 `eikonal-` 前缀查询；字段本身按不带前缀的小写名存。"
  (let* ((key (string-downcase (string name)))
         (bare (if (and (>= (length key) 8)
                        (string= "eikonal-" key :end2 8))
                   (subseq key 8)
                   key)))
    ;; 标题字段的真相是树里第一个顶层节点（带 :title t 的标题块）：光标能进去改字，
    ;; 字段跟着节点走（用户 2026-12-24「标题应该和 sec 一样是个块」）。
    (when (and (string= bare "title") (typep document 'eikon-document))
      ;; 只取第一个顶层节点。DOCUMENT-NODES 在 SIMPLE-DOCUMENT 上会把整份节点
      ;; 表复制成 list；标题带每次布局/滚动都会查一次标题字段，这个复制会随文档
      ;; 规模线性放大（2026-12-30 RD10：1629 节点文档每步因此多分配约 1.5MB）。
      (when (plusp (eikonal.document:document-node-count document))
        (let ((first (eikonal.document:document-node-at document 0)))
          (when (and (eq (eikonal.document:node-kind first) :block)
                     (eq (eikonal.document:node-block-kind first) :heading)
                     (getf (eikonal.document:node-attributes first) :title))
            (return-from eikon-document-field
              (string-trim '(#\Space #\Tab #\Newline)
                           (eikonal.document:node-plain-text first)))))))
    (let* ((fields (eikon-document-header-fields document))
           (entry (or (assoc key fields :test #'string=)
                      (assoc bare fields :test #'string=)
                      (assoc (concatenate 'string "eikonal-" bare)
                             fields :test #'string=))))
      (if entry (cdr entry) default))))

(defun (setf eikon-document-field) (value document name)
  "写一个导言字段；VALUE 为 NIL 时删掉它。未知字段也允许（原样写回）。

键统一存**不带 `eikonal-` 前缀**的小写名；设置 `eikonal-title` 与 `title` 是同一个
字段。"
  (let* ((key (string-downcase (string name)))
         (bare (if (and (>= (length key) 8) (string= "eikonal-" key :end2 8))
                   (subseq key 8)
                   key))
         (aliases (list key bare (concatenate 'string "eikonal-" bare)))
         (fields (remove-if (lambda (entry)
                              (member (car entry) aliases :test #'string=))
                            (eikon-document-header-fields document))))
    (setf (eikon-document-header-fields document)
          (if (null value) fields (acons bare value fields)))
    value))

(defun %resolve-eikon-style (fields)
  "从页头字段解析 style：返回 (values style 名 是否未知)。

没有 `eikonal-style` 时按 generic 解释（generic 未加载则退回内核 plain，不写头）。"
  (let* ((explicit (or (assoc "eikonal-style" fields :test #'string=)
                       (assoc "style" fields :test #'string=)))
         (name (if explicit
                   (string-downcase (string (cdr explicit)))
                   (if (find-eikon-style "generic") "generic" "plain")))
         (style (find-eikon-style name)))
    (values style name (and explicit (null style)))))

(defun %eikon-title-block-p (node)
  "NODE 是文档标题块吗（页头 `:title` 在文档树里的节点）。"
  (and node
       (eq (eikonal.document:node-kind node) :block)
       (eq (eikonal.document:node-block-kind node) :heading)
       (getf (eikonal.document:node-attributes node) :title)))

(defun eikon-title-block (title)
  "把页头 TITLE 造成标题块节点：和章节标题同一套块、光标、样式，但没有编号
（`:title t'，编号层跳过它），写盘时再收回导言 `:title'（用户 2026-12-24：
「标题本质上应该是和 sec 类似的一个块，光标应该能进去」）。"
  (eikonal.document:make-block
   :heading
   (list (eikonal.document:make-text-run title))
   :attributes (list :level 1 :title t)))

(defun eikon-title-node (document)
  "DOCUMENT 的标题块节点（第一个顶层节点且带 `:title t'）；没有给 NIL。"
  (when (typep document 'eikon-document)
    (let ((nodes (eikonal.document:document-nodes document)))
      (and (plusp (length nodes))
           (let ((first (elt nodes 0)))
             (and (%eikon-title-block-p first) first))))))

(defun %eikon-blank-node-p (node)
  "空行节点：`:line-break' 或零长度 text run（块与块之间的那一行空白）。"
  (and node
       (or (eq (eikonal.document:node-kind node) :line-break)
           (and (eq (eikonal.document:node-kind node) :text)
                (zerop (length (eikonal.document:node-text node)))))))

(defun %eikon-shift-annotations (annotations count)
  "注解按顶层下标记；前面插（COUNT > 0）或删（COUNT < 0）节点就整体挪。"
  (let ((list (coerce annotations 'list)))
    (if (null list)
        annotations
        (let ((shifted (if (plusp count)
                           (append (make-list count) list)
                           (nthcdr (- count) list))))
          (if (vectorp annotations)
              (coerce shifted 'vector)
              shifted)))))

(defun make-eikon-document (&key nodes annotations path read-only format
                                 fields style style-name style-missing-p
                                 definitions pagedata)
  "造一个 EIKON-DOCUMENT；NODES 已经按 document 节点序列给好。

页头的 `:title' 在这里物化成第一个顶层节点（标题块 + 它后面的空行），这样标题和章节
标题一样是文档节点：光标进得去、能改字。字段与节点同一个真相：`EIKON-DOCUMENT-FIELD'
读 `title' 时以节点正文为准，写盘时标题块再收回导言 `:title'。

PAGE-USE 是页头的 `eikonal-use`（有序小写包名表）；保存时据此写短名并保留
import 头。"
  (let* ((nodes (coerce nodes 'vector))
         (header-title
           (let ((value (or (cdr (assoc "eikonal-title" fields :test #'string=))
                            (cdr (assoc "title" fields :test #'string=)))))
             (and (stringp value)
                  (string-trim '(#\Space #\Tab #\Newline) value))))
         (header-title (and header-title (plusp (length header-title)) header-title))
         (add-title-p (and header-title
                           (not (and (plusp (length nodes))
                                     (%eikon-title-block-p (elt nodes 0)))))))
    (when add-title-p
      (setf nodes (concatenate 'vector
                               (list (eikon-title-block header-title)
                                     (eikonal.document:make-line-break))
                               nodes)
            annotations (%eikon-shift-annotations annotations 2)))
    (make-instance 'eikon-document
                   :nodes nodes
                   :annotations annotations
                   :path path
                   :read-only read-only
                   :fields fields
                   :style style
                   :style-name style-name
                   :style-missing-p style-missing-p
                   :definitions definitions
                   :pagedata pagedata
                   :format (or format (base:document-format-for-type "eikon")))))

(defun eikon-document-from-page (page &key path)
  "页面 → EIKON-DOCUMENT；保留页面的只读 header。

页面元素到节点只有核心那一套映射（UD2），块也在里面：`.eikon` 的 tree 后端是块页面
唯一合法的存储；text-buffer 装不下块，页面 codec 会明确拒绝。"
  (let* ((fields (copy-list (eikonal.page:document-fields page)))
         (style-name nil)
         (style nil)
         (missing-p nil))
    (multiple-value-setq (style style-name missing-p)
      (%resolve-eikon-style fields))
    (let ((document (make-eikon-document
                     :nodes (mapcar #'eikon-prepare-include-node
                                    (eikon-figure-objects-as-blocks
                                     (base:document-nodes-from-page-elements
                                      (api:document-elements page))))
                     :path path
                     :fields fields
                     :style style
                     :style-name style-name
                     :style-missing-p missing-p
                     :definitions (eikonal.page:document-definitions page)
                     :pagedata (eikonal.page:document-pagedata page)
                     :annotations (eikonal.page:document-annotations page)
                     ;; 未知 style：只读打开 + 明确提示（BK1 §3.2）。
                     :read-only (or (api:document-read-only-p page) missing-p))))
      (when missing-p
        (api:display-message
         "页面声明了未加载的 style ~a：只读打开；M-x eikon-load-style 加载后重开。"
         style-name))
      (when (eikonal.page:document-field-placeholders-p page)
        (api:display-message
         "页面字段引用了未加载的 provider：只读打开；加载 provider 后重新打开。"))
      (base:ensure-document-element-budget document :path path)
      (base:tree-document-note-saved document)
      document)))

(defun %call-with-load-transaction (document function)
  "Run generated-block work for a freshly loaded DOCUMENT.

When loading happens inside a command transaction on another document (opening
a page from chat/a buffer), that outer transaction must not surround edits to
the new document: suspend it while the new document commits its own generated
updates.  With no outer transaction, or an outer transaction on DOCUMENT, just
run FUNCTION.
"
  (let ((transaction (eikonal.document:current-document-transaction)))
    (if (and transaction
             (not (eq (eikonal.document:document-transaction-document transaction)
                      document)))
        (eikonal.document:call-with-document-transaction-suspended
         function document)
        (funcall function))))

(defun eikon-document-load (path)
  "载入 PATH 上的 `.eikon` 树文档页面，返回 EIKON-DOCUMENT。

页面里的对象原样保留；`*DEFAULT-PATHNAME-DEFAULTS*` 绑在文档目录，于是相对路径的
图片/嵌入文档在载入时解析到文档旁边。"
  (let* ((path (pathname path))
         (*default-pathname-defaults* (uiop:pathname-directory-pathname path))
         (*load-pathname* path)
         (page (base:load-document path))
         (field-placeholders-p
           (eikonal.page:document-field-placeholders-p page))
         (document (eikon-document-from-page page :path path)))
    (when *eikon-auto-load-includes*
      ;; 根路径先进加载栈：a 包含 b、b 又包含 a 时在 b 的 include 上就判循环。
      (let ((*eikon-include-loaded-bytes* 0))
        (eikon-load-includes document :stack (list (namestring path)))))
    ;; BK1 P4 / XR1 X4：先把页头 bibliography 装进文档级 database。引用索引
    ;; 是“citation label/号”的输入，必须在生成块和 relink 之前就绪，否则会缓存
    ;; 一份 :no-database 的索引。载入失败不阻断页面打开（缺库时仍显示 [key?]）。
    (when (and (find-package "EBIB")
               (fboundp 'eikon-load-document-bibliography)
               (eikon-document-field document "eikonal-bibliography"))
      ; swallow-ok: 文档加载时 bibliography 载入失败不阻断页面（设计明确允许）
      (ignore-errors (eikon-load-document-bibliography document)))
    ;; 生成块（TOC/标题页/参考文献）内容按当前 style 算在内存里；写盘仍只写声明。
    ;; 缺 provider 的字段页面只读打开，跳过求值，避免布局前就把函数跑崩。
    ;; 从命令里打开另一个页面时外层事务属于旧缓冲区；生成块更新是新文档自己的
    ;; 事务，必须先挂起外层（否则 document 层拒绝跨文档嵌套事务）。
    (unless field-placeholders-p
      (%call-with-load-transaction
       document
       (lambda () (eikon-update-generated-blocks document))))
    ;; XR1 X2：整棵树（含已加载章）建完后统一按 label 补 identity；前向引用
    ;; 因此一次解析。UNDO/REDO 不需要（identity 还在）。
    (when (fboundp 'relink-cross-references)
      (relink-cross-references document))
    document))

(defun %writer-element-value (element)
  "写端把 INLINE-OBJECT 节点还原成它包的对象（页面元素有时两者混用）。"
  (if (typep element 'eikonal.document:inline-object)
      (eikonal.document:node-object element)
      element))

(defun %writer-element-form (element)
  "正文里一个元素的页面形式；INLINE-OBJECT 节点补回 (make-inline-object …)。"
  (if (typep element 'eikonal.document:inline-object)
      (list 'eikonal.document:make-inline-object
            (eikonal.page:element-form
             (eikonal.document:node-object element)))
      (eikonal.page:element-form element)))

(defun %writer-command-requires (commands)
  "导言命令体里用到的 provider；命令没被正文用到也要保住它的 requires。

命令体里允许出现尚未登记的操作符（读入时只有真被展开才会落占位），所以这里
收集失败时返回 NIL，不让写盘替用户的命令定义做白名单判决。"
  (handler-case
      (let ((eikonal.page:*page-commands*
              (eikonal.page:page-command-table commands)))
        (loop for command in commands
              append (eikonal.page:page-form-providers
                      (eikonal.page:page-command-body command))))
    (error () nil)))

(defun %writer-requires (elements definitions commands &optional display-providers)
  "写端导言的 requires：正文元素 + 定义值 + 导言命令体 + 展示函数/helper。"
  (let* ((providers
           (append
            (eikonal.page:collect-page-providers
             (append (mapcar #'%writer-element-value elements)
                     (mapcar (lambda (entry)
                               (%writer-element-value (cdr entry)))
                             definitions)))
            (%writer-command-requires commands)
            display-providers))
         (unique (remove-duplicates providers :test #'string-equal)))
    (sort unique #'string-lessp)))

(defun %document-page-commands (document)
  "DOCUMENT 导言 :COMMANDS 解析出的命令表；字段缺失或坏掉给 NIL。"
  (handler-case
      (eikonal.page:parse-page-commands
       (eikon-document-field document "commands"))
    (error () nil)))

(defun %page-local-symbol-p (symbol)
  "SYMBOL 是否来自某个页面命名空间（命令名、命令参数这类页面局部符号）？"
  (let ((package (and (symbolp symbol) (symbol-package symbol))))
    (and package
         (or (member package eikonal.page:*page-packages* :test #'eq)
             (let ((name (package-name package))
                   (prefix "EIKONAL.PAGE.NAMESPACE."))
               (and (>= (length name) (length prefix))
                    (string= prefix name :end2 (length prefix))))))))

(defun %resymbolize-page-local (form package)
  "把页面局部符号按名字搬到写出时的页面包 PACKAGE。

命令名/参数名读自旧页面包；写端每次保存会建新的页面包。若直接 PRINT 旧包符号，
导言里会写成 EIKONAL.PAGE.NAMESPACE.n:名字，页面的正文短名就对不上了。"
  (cond
    ((symbolp form)
     (if (%page-local-symbol-p form)
         (intern (symbol-name form) package)
         form))
    ((stringp form)
     form)
    ((consp form)
     (cons (%resymbolize-page-local (car form) package)
           (%resymbolize-page-local (cdr form) package)))
    ((vectorp form)
     (map 'vector (lambda (element)
                    (%resymbolize-page-local element package))
          form))
    (t form)))

(defun %writer-command-form (form commands print-package)
  "把等于某个导言命令体的子形式写回命令短名 `(NAME)`。

  页面文件是给人读和给 diff 看的：命令体在导言里定义一次，正文保留短名。
  命令体自己不再压缩，否则导言里会出现 `(Hop (Hop))` 这样的自引用。
  QUOTE 子树不进去：那是数据，不是可求值的页面形式。"
  (if (null commands)
      form
      (labels ((command-for (x)
                 (loop for command in commands
                       when (eikonal.page:document-form-equal
                             x (eikonal.page:page-command-body command))
                         return command))
               (walk (x)
                 (cond
                   ((not (consp x)) x)
                   ((eq (car x) 'quote) x)
                   (t
                    (let ((command (command-for x)))
                      (if command
                          (list (%resymbolize-page-local
                                 (eikonal.page:page-command-name command)
                                 print-package))
                          (cons (walk (car x)) (walk (cdr x)))))))))
        (walk form))))

(defun %definition-name-for-element (element definitions)
  "ELEMENT 与某个定义值结构相等时返回定义名，否则 NIL。"
  (let ((form (eikonal.page:document-value-form
               (%writer-element-value element))))
    (loop for (name . value) in definitions
          when (eikonal.page:document-form-equal
                form (eikonal.page:document-value-form value))
            return name)))

(defun %write-page-name (name stream package)
  "Write NAME as a page symbol: `payload-1' normally, `|My Name|' when needed.

PF1 定义名读时 intern 在页面命名空间，写端原用 `~(~a~)'，会把 `|My Name|' 压成
`my name'，读回换了符号（RF1.5）。普通名字（读入时已被 upcase）照旧写小写；
需要转义的名字交给 WRITE，保留大小写与竖线。"
  (let* ((string (symbol-name name))
         (ordinary (every (lambda (char)
                            (or (alphanumericp char)
                                (member char '(#\- #\* #\+ #\_ #\/ #\? #\! #\.))))
                          string)))
    (if (and ordinary (string= string (string-upcase string)))
        (write-string (string-downcase string) stream)
        (progn
          ;; CL 的 WRITE 只有 :UPCASE/:DOWNCASE/:CAPITALIZE，没有「原样」；混大小写
          ;; 的名字（|My Name|）只能自己写竖线，否则读回会变样（RF1.5）。
          (write-char #\| stream)
          (loop for char across string
                do (when (member char '(#\| #\\))
                     (write-char #\\ stream))
                   (write-char char stream))
          (write-char #\| stream)))))

(defun %eikon-save-body-nodes (document)
  "写进 `(document …)' 的节点序列：标题块（和它后面那行空行）收回导言 `:title'。

标题在树里是第一个顶层节点（见 MAKE-EIKON-DOCUMENT），但文件里它写在页头字段，
不进正文：不摘掉就会多写一个 `(block :heading … :title t)'，读回时和 `:title'
重复。摘掉和读入时补上的那两个节点一一对应，读写往返不变。"
  (let ((nodes (eikonal.document:document-nodes document)))
    (if (and (plusp (length nodes)) (%eikon-title-block-p (elt nodes 0)))
        (let ((start (if (and (> (length nodes) 1)
                              (%eikon-blank-node-p (elt nodes 1)))
                         2
                         1)))
          (subseq nodes start))
        nodes)))

(defun eikon-page-elements-for-save (document)
  "写盘用的页面元素：先把内存里的旧 figure/caption 表示在临时副本上迁移。

这样即使文档是程序化构造的、还没经过页面读入迁移，保存时也只写规范
figure block / `:CAPTION` 块；annotations 按同一顶层下标带过去。"
  (let* ((all-nodes (eikonal.document:document-nodes document))
         (nodes (%eikon-save-body-nodes document))
         (dropped (- (length all-nodes) (length nodes)))
         (migrated (eikon-figure-objects-as-blocks nodes))
         (annotations (%eikon-shift-annotations
                       (eikonal.document:document-annotations document)
                       (- dropped))))
    (base:document-page-elements
     (eikonal.document:make-simple-document
      :nodes migrated
      :annotations annotations))))

(defun write-eikon-document-to-stream (document stream)
  "把 DOCUMENT 写成一个 v1 `.eikon` 页面：`(preamble …)` + `(document …)`。

PF1.4 起写端产新格式：requires 从元素推导，正文在页面命名空间里打印（登记过的
操作符写短名）；旧 `;;;` 头不再写出。style/title 写进导言。"
  (let* ((elements (eikon-save-elements
                    (eikon-page-elements-for-save document)))
         (definitions (eikon-document-definitions document))
         (commands (%document-page-commands document))
         (requires (%writer-requires
                   elements definitions commands
                   (when (fboundp 'eikon-display-required-providers)
                     (eikon-display-required-providers document))))
         (print-package (eikonal.page:make-page-namespace requires))
         (style-name (eikon-document-style-name document))
         (title (or (eikon-document-field document "title")
                        (eikon-document-field document "eikonal-title")))
         (bare-field-name (lambda (key)
                            (let ((key (string-downcase (string key))))
                              (if (and (>= (length key) 8)
                                       (string= "eikonal-" key :end2 8))
                                  (subseq key 8)
                                  key))))
         (extra-fields
           (loop for (key . value) in (eikon-document-header-fields document)
                 for bare = (funcall bare-field-name key)
                 unless (member bare '("style" "title" "version" "requires"
                                       "use" "read-only")
                                :test #'string=)
                   append (list (intern (string-upcase bare) :keyword)
                                (if (member bare '("commands" "functions" "helpers")
                                            :test #'string=)
                                    (%resymbolize-page-local value print-package)
                                    value))))
         (fields (append (when (and style-name
                                    (not (string-equal style-name "plain")))
                           (list :style (intern (string-upcase style-name)
                                                :keyword)))
                         (when title (list :title title))
                         extra-fields))
         (*package* print-package)
         (payload-table (make-hash-table :test #'equal))
         (payloads '())
         (payload-counter 0)
         ;; SBCL 2.6 在 *PRINT-READABLY* 下把 simple-base-string 印成
         ;; #A((n) BASE-CHAR . "…")；页面要的是普通 "…"，所以这里只保留
         ;; 转义（*PRINT-ESCAPE* 默认 T），不要求 readably。
         (*print-readably* nil)
         (*print-pretty* nil)
         (*print-case* :downcase)
         ;; 逐元素写时每个元素单独一次 WRITE；页面语义不依赖共享对象身份。
         (*print-circle* nil)
         ;; 定义名与 payload 名共用页面命名空间：用户定义 `payload-1` 时，写端
         ;; 不能再把第一张图叫 `payload-1`，否则读回时 `(definition payload-1)`
         ;; 与 `(data-ref payload-1)` 撞成同一个符号（RF1.5）。
         (payload-name-taken (make-hash-table :test #'equal)))
    (dolist (entry definitions)
      (setf (gethash (string-upcase (symbol-name (car entry)))
                     payload-name-taken)
            t))
    (labels ((next-payload-name ()
               (loop for candidate = (intern (format nil "PAYLOAD-~d"
                                                     (incf payload-counter))
                                             print-package)
                     unless (gethash (string-upcase (symbol-name candidate))
                                     payload-name-taken)
                       do (setf (gethash
                                 (string-upcase (symbol-name candidate))
                                 payload-name-taken)
                                t)
                          (return candidate)))
             (collect-payload (format bytes)
               (let* ((key (cons format (coerce bytes 'list)))
                      (entry (gethash key payload-table)))
                 (if entry
                     (list 'eikonal.page:data-ref (first entry))
                     (let ((entry (list (next-payload-name) format bytes)))
                       (setf (gethash key payload-table) entry)
                       (push entry payloads)
                       (list 'eikonal.page:data-ref (first entry)))))))
      (let ((eikonal.page:*page-payload-collector* #'collect-payload))
        (eikonal.page:write-page-preamble
         stream :requires requires :fields fields
         :read-only-p (base:document-read-only document))
        (when definitions
          (format stream "(definitions~%")
          (dolist (entry definitions)
            (write-string "  (" stream)
            (%write-page-name (car entry) stream print-package)
            (write-char #\Space stream)
            (eikonal.page:write-page-form
             (eikonal.page:document-value-form
              (%writer-element-value (cdr entry))) stream)
            (format stream ")~%"))
          (format stream ")~%"))
        (format stream ";; eikonal 文档（.eikon v1）：一个页面。~%")
        (format stream ";; 载入时只有登记过的构造器会运行；跑不了的形式变成占位对象。~%")
        (write-char #\( stream)
        (write (find-symbol "DOCUMENT" print-package)
               :stream stream :case :downcase)
        (dolist (element elements)
          (write-char #\Newline stream)
          ;; WRITE-PAGE-FORM 而不是 WRITE：字符原子要写成 #\∑，不能由 SBCL 印成
          ;; #\N-ARY_SUMMATION（EC 方言 2026-12-04）。
          (let ((name (and definitions
                            (%definition-name-for-element element definitions))))
            (if name
                ;; 定义名读时 intern 在**读取时**的页面包里；写端命名空间是另一个
                ;; 包，直接 WRITE 符号会带全名。定义名是页面词汇，按名字写。
                (progn
                  (write-string "(definition " stream)
                  (%write-page-name name stream print-package)
                  (write-char #\) stream))
                (eikonal.page:write-page-form
                 (%writer-command-form (%writer-element-form element)
                                       commands print-package)
                 stream))))
        (write-char #\) stream)
        (terpri stream))
    ;; PF2 G2: document annotations are an optional fifth section; no annotations
    ;; writes nothing, so pages without them stay byte-identical.
    (eikonal.page:write-page-annotations
     stream (eikonal.document:document-annotations document))
    (eikonal.page:write-page-pagedata stream (nreverse payloads))
    document)))

(defun eikon-document-save (document &optional path)
  "写回父页与脏章：先写已加载且脏的 include，再写 DOCUMENT 本身。

TREE-DOCUMENT-SAVE 负责原子写与落盘快照；include 文件只写脏的（未修改的章 mtime
不变），父页只写 include 声明（见 `EIKON-SAVE-ELEMENTS`）。"
  ;; XR1 X2：被引用但没 label 的目标在保存前物化（脚本/手写页面兜底）。
  (when (fboundp 'ensure-cross-reference-labels)
    (ensure-cross-reference-labels document))
  (eikon-save-dirty-includes document path)
  (base:tree-document-save document path))

(defun eikon-document-modified-p (document)
  (base:tree-document-modified-p document))
