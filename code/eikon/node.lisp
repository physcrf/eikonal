;;; 页面元素 ↔ 节点，以及 `.eikon` 的嵌入文档对象。
;;;
;;; 页面 codec 在 eikon 包：核心只留通用的 tree document 基类与格式注册表，
;;; 具体元素语义属于 eikon 包。
;;; 嵌入文档第一版按**引用**保存 path/title：不内联页面，不在保存时同步内容。
(cl:in-package #:eikonal.eikon)

;;; ---------------------------------------------------------------------------
;;; 嵌入文档对象
;;; ---------------------------------------------------------------------------

(defclass embedded-document-object ()
  ((%path :initarg :path :reader embedded-document-path
          :documentation "相对/绝对路径；保存时原样写回，不改成绝对路径。")
   (%title :initarg :title :initform nil :accessor embedded-document-title
           :documentation "显示用的标题；没有就用文件名。")
   (%read-only-p :initarg :read-only :initform t
                 :reader embedded-document-read-only-p
                 :documentation "第一版嵌入文档只读预览。")
   (%resolved :initform nil :reader embedded-document-resolved-path
              :documentation "创建时按 *DEFAULT-PATHNAME-DEFAULTS* 解出的路径。"))
  (:documentation
   "一个嵌入文档引用：页面里保存 path/title，显示只读预览，C-c C-o 打开。

它不是整页快照：保存只写引用；M-x eikon-import-document 才把内容铺平插入。"))

(defun embedded-document-object-p (object)
  (typep object 'embedded-document-object))

(defun make-embedded-document (&key path title (read-only t))
  "造一个嵌入文档引用；PATH 相对于当前文档目录（载入时绑定）。"
  (unless path
    (error "嵌入文档需要 :path。"))
  (let ((instance (make-instance 'embedded-document-object
                                 :path path :title title
                                 :read-only read-only)))
    (setf (slot-value instance '%resolved)
          (merge-pathnames (pathname path) *default-pathname-defaults*))
    instance))

(defun embedded-document (&key path title (read-only t))
  "MAKE-EMBEDDED-DOCUMENT 的 Lisp 短构造器。

`MAKE-EMBEDDED-DOCUMENT` 仍是 Lisp 构造器，但不再是页面操作符：旧页面写 `make-embedded-document` 会得到占位，
读入时打一次退役告警；迁移脚本见 `tools/migrate-page-dialect.py`。
"
  (make-embedded-document :path path :title title :read-only read-only))

(defun embed (&key path title (read-only t))
  "页面写法 `(embed :path …)` 的构造器；Lisp 侧仍可用 EMBEDDED-DOCUMENT。"
  (embedded-document :path path :title title :read-only read-only))

(defun embedded-document-label (object)
  (or (embedded-document-title object)
      (file-namestring (embedded-document-path object))))

(defun embedded-document-missing-p (object)
  (not (probe-file (embedded-document-resolved-path object))))

(defmethod print-object ((object embedded-document-object) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~s~@[ (~a)~]"
            (embedded-document-path object)
            (embedded-document-title object))))

;;; ---------------------------------------------------------------------------
;;; 行内对象协议
;;; ---------------------------------------------------------------------------

(defmethod api:document-object-kind ((object embedded-document-object))
  :embedded-document)

(defmethod api:document-object-plain-text ((object embedded-document-object))
  (format nil "[document: ~a]" (embedded-document-label object)))

(defmethod api:inline-object-p ((object embedded-document-object))
  t)

(defmethod api:inline-object-metrics ((object embedded-document-object) stream)
  (declare (ignore object stream))
  (values 220 16 4))

(defun embedded-document-ink ()
  ; swallow-ok: 嵌入文档链接主题 ink 查询回落默认颜色
  (or (ignore-errors (api:theme-face-ink :link :foreground nil))
      (clim:make-rgb-color 0.20 0.35 0.75)))

(defmethod api:draw-inline-object ((object embedded-document-object)
                                   stream x y ascent)
  "画一个只读引用框：文件名/标题、路径与缺失提示。"
  (declare (ignore ascent))
  (let* ((style (clim:medium-text-style stream))
         (label (format nil "▶ ~a" (embedded-document-label object)))
         (path (namestring (embedded-document-path object)))
         (missing (embedded-document-missing-p object))
         (ink (if missing
                  (clim:make-rgb-color 0.75 0.25 0.20)
                  (embedded-document-ink))))
    (clim:draw-rectangle* stream (- x 2) (- y 13) (+ x 218) (+ y 6)
                          :filled nil :ink ink)
    (clim:with-drawing-options (stream :ink ink :text-style style)
      (clim:draw-text* stream label (+ x 4) (- y 8))
      (clim:draw-text* stream path (+ x 12) (+ y 2)
                       :ink (clim:make-rgb-color 0.45 0.45 0.45)))
    (when missing
      (clim:draw-text* stream "（缺文件）" (+ x 150) (- y 8) :ink ink))))

(defmethod api:insert-document-object (buffer cursor
                                       (object embedded-document-object))
  "嵌入文档是一个 buffer item；插入/复制/删除时按一个整体移动。"
  (api:insert-nodes-at-cursor buffer cursor (list (api:make-inline-object object)))
  :object)

(defmethod make-load-form ((object embedded-document-object) &optional environment)
  (declare (ignore environment))
  `(embed
    :path ,(api:document-value-form (embedded-document-path object))
    :title ,(api:document-value-form (embedded-document-title object))
    :read-only ,(api:document-value-form (embedded-document-read-only-p object))))

;;; 核心的对象种类表是数据；eikon 包加载时登记自己的 kind。
(api:register-document-object-kind :embedded-document
                                       :package (find-package :eikonal.eikon)
                                       :documentation "内嵌文档：另一个 document 作为节点，eikon 序列化保存它。")

;;; ---------------------------------------------------------------------------
;;; 图片题注是可编辑块（figure block）
;;; ---------------------------------------------------------------------------
;;;
;;; 图的题注不再是一段藏在 figure-object 里的字符串：图是一个 `:figure` 块，孩子是
;;; 图片 inline-object 和 `:caption` 文本块（旧页面的 `:figure-caption` 读入时迁移）。
;;; 于是光标能按普通块的孩子路径走进题注，改字就是普通文档编辑，不用另开编辑器。
;;; 旧页面的 `(figure … :caption "…")` 仍由 page operator 造出 figure-object；载入时
;;; 展开成带 `:caption` 块的 figure block，保存时写规范块形式。

(defun figure-block-p (node)
  "NODE 是不是图片块（`:figure`）？"
  (and (typep node 'doc:block)
       (eq (doc:node-block-kind node) :figure)))

(defun figure-caption-block-p (node)
  "兼容名：NODE 是不是任意块里的可编辑题注块（:CAPTION / 旧 :FIGURE-CAPTION）？"
  (eikonal.document::caption-block-p node))

(defun figure-block-caption-node (node)
  "图片块 NODE 的题注块，没有给 NIL。"
  (eikonal.document::block-caption-node node))

(defun figure-block-caption-text (node)
  "图片块 NODE 的题注文字（不含生成的前缀），没有题注块给 NIL。"
  (eikonal.document::block-caption-text node))

(defun %figure-caption-lines (text)
  "按换行把 TEXT 拆成行；尾部换行也保留一个空行。"
  (let ((lines '())
        (start 0))
    (loop
      for newline = (position #\Newline text :start start)
      do (push (subseq text start (or newline (length text))) lines)
         (unless newline (return))
         (setf start (1+ newline)))
    (nreverse lines)))

(defun make-caption-node (caption)
  "把 CAPTION 字符串做成可编辑的 `:CAPTION` 块。

每行一个文本 run，行间是 LINE-BREAK。空题注也留一个空文本 run：块里没有文字时
光标进不去，用户就没法给块补题注。"
  (let* ((lines (%figure-caption-lines (or caption "")))
         (line-count (length lines))
         (children
           (loop for line in lines
                 for index from 0
                 append (list (doc:make-text-run line))
                 when (< index (1- line-count))
                   append (list (doc:make-line-break)))))
    (doc:make-block :caption children)))

(defun make-figure-caption-node (caption)
  "兼容名：把 CAPTION 字符串做成 figure 的 `:CAPTION` 子块。"
  (make-caption-node caption))

(defun make-figure-block-node (image label caption)
  "造一个图片块：IMAGE 是图片对象，CAPTION 是字符串，LABEL 是引用标签。"
  (doc:make-block
   :figure
   (list (doc:make-inline-object image)
         (make-caption-node caption))
   :attributes (when label (list :label label))))

(defgeneric figure-object-node (object)
  (:documentation
   "把旧式 figure-object 展开成可编辑的 figure block；不认识的 OBJECT 给 NIL。
由 eikonal.image 给 figure-object 实现，免得 eikon 核心依赖图片子系统。")
  (:method (object)
    (declare (ignore object))
    nil))

(defun %eikon-plist-without-key (plist key)
  (loop for (name value) on plist by #'cddr
        unless (eq name key)
          append (list name value)))

(defun %eikon-rename-caption-children (children)
  "把直接孩子里的旧 `:FIGURE-CAPTION` 块改名为规范 `:CAPTION`。
返回 (values 新孩子列表 是否变化)。"
  (let ((changed nil))
    (values
     (mapcar
      (lambda (child)
        (if (and (typep child 'doc:block)
                 (eq (doc:node-block-kind child) :figure-caption))
            (progn
              (setf changed t)
              (doc:make-block :caption
                              (doc:node-children child)
                              :attributes (doc:node-attributes child)))
            child))
      children)
     changed)))

(defun %eikon-migrate-block-caption (block children)
  "迁移 BLOCK 的题注表示，CHILDREN 是递归迁移后的孩子。

- 旧 `:FIGURE-CAPTION` 子块改名 `:CAPTION`；
- 图/表/代码/代码块的旧 `:CAPTION` 字符串属性合成可编辑 `:CAPTION` 子块：
  图放在孩子末尾，表/代码放在开头，并移除字符串属性；
- 已有 `:CAPTION` 子块时只移除旧字符串属性，不造第二个题注块；
- 规范孩子顺序：图的题注放末尾，表/代码的题注放开头（当前 style 的题注位置）。

返回 (values 新块 是否变化)。"
  (let* ((kind (doc:node-block-kind block))
         (attributes (doc:node-attributes block))
         (old-children (doc:node-children block))
         (new-children children)
         (new-attributes attributes)
         (changed (not (eq old-children new-children))))
    (multiple-value-bind (renamed renamed-p)
        (%eikon-rename-caption-children new-children)
      (when renamed-p
        (setf new-children renamed changed t)))
    (let* ((caption-present
             (not (eq (getf new-attributes :caption :missing) :missing)))
           (caption-value (getf new-attributes :caption))
           (caption-child
             (find-if #'eikonal.document::caption-block-p new-children)))
      (when (and (member kind '(:figure :table :code :code-block) :test #'eq)
                 caption-present
                 (or (null caption-value) (stringp caption-value)))
        (setf new-attributes
              (%eikon-plist-without-key new-attributes :caption)
              changed t)
        (when (and (null caption-child)
                   (stringp caption-value)
                   (plusp (length caption-value)))
          (let ((caption-node (make-caption-node caption-value)))
            (setf new-children
                  (if (eq kind :figure)
                      (append new-children (list caption-node))
                      (cons caption-node new-children)))
            (setf changed t)))))
    (let ((caption-child
            (find-if #'eikonal.document::caption-block-p new-children)))
      (when (and caption-child
                 (member kind '(:figure :table :code :code-block) :test #'eq))
        (let* ((index (position caption-child new-children :test #'eq))
               (last-index (1- (length new-children)))
               (wants-end (eq kind :figure)))
          (when (if wants-end
                    (< index last-index)
                    (plusp index))
            (let ((without
                    (remove caption-child new-children :test #'eq :count 1)))
              (setf new-children
                    (if wants-end
                        (append without (list caption-child))
                        (cons caption-child without)))
              (setf changed t))))))
    (values (if changed
                (doc:make-block kind new-children :attributes new-attributes)
                block)
            changed)))

(defun eikon-figure-objects-as-blocks (nodes)
  "递归迁移载入后的节点：旧 inline figure-object → 带 `:CAPTION` 的 figure block；
块内旧 `:FIGURE-CAPTION` 改名 `:CAPTION`；图/表/代码/代码块的旧 `:CAPTION` 字符串
属性合成规范的 `:CAPTION` 子块并移除属性。

块（包括 include 里的块）递归处理；表格单元格保持原样：单元格只允许文字和行内
对象，不能塞进块。"
  (let ((changed nil))
    (let ((result
            (mapcar
             (lambda (node)
               (cond
                 ((typep node 'doc:block)
                  (if (eq (doc:node-block-kind node) :table-cell)
                      node
                      (let* ((children (doc:node-children node))
                             (new-children
                               (eikon-figure-objects-as-blocks children)))
                        (multiple-value-bind (new-block caption-changed)
                            (%eikon-migrate-block-caption node new-children)
                          (when caption-changed (setf changed t))
                          new-block))))
                 ((typep node 'doc:inline-object)
                  (let ((replacement (figure-object-node (doc:node-object node))))
                    (if replacement
                        (progn (setf changed t) replacement)
                        node)))
                 (t node)))
             nodes)))
      (if changed result nodes))))

;;; ---------------------------------------------------------------------------
;;; 页面元素 ↔ 节点（UD2：唯一实现在 EIKONAL.BASE 的页面 codec）
;;; ---------------------------------------------------------------------------
;;;
;;; 这里曾经有一份自己的桥（EIKON-NODE-FROM-ELEMENT / EIKON-NODE-ELEMENTS），比核心
;;; 多认块；tree 与 buffer 两条读页面路径因此可以给出不同的节点序列。UD2 起只有一套：
;;; 读页面走 `BASE:DOCUMENT-NODES-FROM-PAGE-ELEMENTS`，写页面走
;;; `BASE:DOCUMENT-PAGE-ELEMENTS`。本包只保留自己的 document 子类与页面版本头。

(defun eikon-document-elements (document)
  "DOCUMENT 的页面元素序列；转发到核心的规范投影。"
  (base:document-page-elements document))

(defun eikon-document-form (document)
  "DOCUMENT 的页面形式 `(document 元素…)`；比较/写盘都用它。"
  (base:document-page-form document))

;;; 嵌入文档的页面写法是 `(embed …)`；写出 make-load-form 产出 EMBED。
(eval-when (:load-toplevel :execute)
  (eikonal.page:define-page-operator 'embed
                                     :provider :eikonal.eikon
                                     :documentation "造一个嵌入文档引用。"))

;;; ---------------------------------------------------------------------------
;;; 位置 → 行内对象（含块内嵌套）
;;; ---------------------------------------------------------------------------

(defun eikon-inline-object-at-position (document position)
  "Return the inline object at POSITION's full tree path in DOCUMENT, or NIL.

SESSION-OBJECT-AT only checks the root node; a footnote or formula inside a
block has a position path deeper than one segment.  This helper walks the node
path so object-edit commands can find nested inline objects too."
  (let ((path (eikonal.document:document-position-path position)))
    (when (plusp (length path))
      (let ((node (eikonal.document:document-node-at-path document path)))
        (and (typep node 'eikonal.document:inline-object)
             (eikonal.document:node-object node))))))
