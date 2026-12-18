;;; `:include` 块与生成块声明（BK1 P2）。
;;;
;;; 格式机制（不是某个 style 的特权）：
;;;   * `:include` 块只存 `:path`（相对包含它的文件）与可选 `:title`，children 是
;;;     加载后的正文；保存只写声明，绝不把正文摊进父页。
;;;   * 缺文件/循环 → 块级占位 + `:include-status`/`:include-error`，整本书仍可编辑。
;;;   * 生成块（`:toc` / `:title-page`）只存声明和属性，children 不落盘。
;;; 运行时状态（status/error/字段/style）不进文件；见 `EIKON-SAVE-ELEMENTS`。
(cl:in-package #:eikonal.eikon)

(defparameter *eikon-auto-load-includes* t
  "打开页面时是否自动加载顶层 include。

P2 还没有视口/预算（P5），默认全部加载，保证「打开书就能编辑」；把
`M-x eikon-load-include-blocks` 留给绑定该变量为 NIL 的场景与显式重载。加载
递归时绑定 NIL，由 `EIKON-INCLUDE-LOAD` 带着路径栈加载子页，循环因此可检测。")

(defparameter +eikon-include-runtime-keys+
  '(:include-status :include-error :include-fields :include-style-name)
  "只活在内存里的 include 属性；保存时必须剥掉。")

;;; ---------------------------------------------------------------------------
;;; 查询
;;; ---------------------------------------------------------------------------

(defun eikon-include-block-p (node)
  "NODE 是 `:include` 块吗？"
  (and (typep node 'eikonal.document:block)
       (eq (eikonal.document:node-block-kind node) :include)))

(defun eikon-generated-block-p (node)
  "NODE 是生成块（`:toc` / `:title-page`）吗？"
  (and (typep node 'eikonal.document:block)
       (member (eikonal.document:node-block-kind node)
               '(:toc :title-page :list-of-figures :list-of-tables :label-index
                 :bibliography)
               :test #'eq)))

(defun eikon-include-path (node)
  "INCLUDE 块声明的相对路径（字符串），没有 NIL。"
  (and (eikon-include-block-p node)
       (getf (eikonal.document:node-attributes node) :path)))

(defun eikon-include-status (node)
  "INCLUDE 块的运行时状态：:UNLOADED/:LOADED/:MISSING/:CYCLE/:ERROR。"
  (or (and (eikon-include-block-p node)
           (getf (eikonal.document:node-attributes node) :include-status))
      :unloaded))

(defun eikon-include-error (node)
  "INCLUDE 块失败/占位的原因（字符串），没有 NIL。"
  (and (eikon-include-block-p node)
       (getf (eikonal.document:node-attributes node) :include-error)))

(defun eikon-include-resolved-path (document node &optional base-path)
  "INCLUDE 的路径解析：相对**包含它的文件**（BASE-PATH，缺省 DOCUMENT 的路径）。"
  (let* ((relative (eikon-include-path node))
         (base (or base-path (base:tree-document-path document)))
         (directory (if base
                        (uiop:pathname-directory-pathname (pathname base))
                        *default-pathname-defaults*)))
    (and relative (merge-pathnames (pathname relative) directory))))

;;; ---------------------------------------------------------------------------
;;; 占位
;;; ---------------------------------------------------------------------------

(defun %strip-include-runtime-attributes (attributes)
  "去掉运行时属性；保留 :path/:title 与用户属性。"
  (loop for (key value) on attributes by #'cddr
        unless (member key +eikon-include-runtime-keys+ :test #'eq)
          append (list key value)))

(defun %include-attributes (block &key status error fields style-name)
  "原块的持久属性 + 运行时属性（新 plist）。"
  (let ((attributes (%strip-include-runtime-attributes
                     (eikonal.document:node-attributes block))))
    (setf attributes (list* :include-status status attributes))
    (when error
      (setf attributes (list* :include-error error attributes)))
    (when fields
      (setf attributes (list* :include-fields fields attributes)))
    (when style-name
      (setf attributes (list* :include-style-name style-name attributes)))
    attributes))

(defun %include-placeholder-child (text)
  (list (api:make-text-run text)))

(defun %include-failure-block (block status message)
  "缺文件/循环/读取失败：保留声明，加一个可读占位 + 原因。"
  (api:make-block :include
                  (%include-placeholder-child (format nil "▶ include ~a（~a）"
                                                      (or (eikon-include-path block)
                                                          "?")
                                                      message))
                  :attributes (%include-attributes block
                                                   :status status
                                                   :error message)))

(defun %include-loaded-block (block child relative)
  "加载成功：children 是真子页顶层节点，运行属性带上子页的字段/style。"
  (declare (ignore relative))
  (api:make-block :include
                  (coerce (eikonal.document:document-nodes child) 'list)
                  :attributes (%include-attributes
                               block
                               :status :loaded
                               :fields (copy-list
                                        (eikon-document-header-fields child))
                               :style-name (eikon-document-style-name child))))

(defun eikon-prepare-include-node (node)
  "读页面后给未加载的 include 一个可见占位；已带状态的原样。"
  (if (and (eikon-include-block-p node)
           (null (getf (eikonal.document:node-attributes node)
                       :include-status)))
      (api:make-block
       :include
       (%include-placeholder-child
        (format nil "▶ include ~a（未加载；M-x eikon-load-include-blocks）"
                (or (eikon-include-path node) "?")))
       :attributes (%include-attributes node :status :unloaded))
      node))

;;; ---------------------------------------------------------------------------
;;; 加载
;;; ---------------------------------------------------------------------------

(defun eikon-include-load (document block &key (stack '()))
  "把 BLOCK 的 `:path` 读进它的 children；递归加载子页 include。

STACK 是加载栈（绝对路径字符串），同一路径已在栈里 → `:cycle` 块级占位，不阻断
整本书。返回加载后的块；故障/缺文件时返回 NIL（块已替换成占位）。
"
  (let* ((index (position block
                          (coerce (eikonal.document:document-nodes document) 'list)
                          :test #'eq))
         (relative (eikon-include-path block))
         (resolved (and relative (eikon-include-resolved-path document block))))
    (unless index
      (return-from eikon-include-load nil))
    (multiple-value-bind (new-block loaded-p)
        (cond
          ((null relative)
           (values (%include-failure-block block :missing "include 没有 :path") nil))
          ((and resolved
                (member (namestring resolved) stack :test #'string=))
           (values (%include-failure-block
                    block :cycle
                    (format nil "循环 include：~a" (namestring resolved)))
                   nil))
          ((not (and resolved (probe-file resolved)))
           (values (%include-failure-block
                    block :missing
                    (format nil "缺文件：~a" (namestring (or resolved relative))))
                   nil))
          (t
           (handler-case
               (progn
                 (base:ensure-document-open-size resolved)
                 (let* ((*eikon-auto-load-includes* nil)
                        (child (eikon-document-load resolved)))
                   ;; 子页自己的 include 由这里带栈加载，而不是让 EIKON-DOCUMENT-LOAD
                   ;; 用空栈自动加载（那会丢掉循环检测）。
                   (eikon-load-includes child
                                        :stack (cons (namestring resolved) stack))
                   (values (%include-loaded-block block child relative) t)))
             (error (condition)
               (values (%include-failure-block
                        block :error
                        (format nil "读不了 include：~a" condition))
                       nil)))))
      ;; 加载/占位都不是用户编辑：不进 undo，也不把该章标脏。
      (let ((eikonal.document:*document-undo-recording* nil))
        (eikonal.document:document-swap-node document index new-block))
      (base:tree-document-clear-dirty-root document index)
      (when loaded-p new-block))))

(defvar *eikon-include-load-budget* nil
  "可选的 include 加载预算（字节，nil = 不限）。超过预算的 include 变成 :budget 占位，
不会解析；用 M-x eikon-load-include-blocks 或无预算重开可强制加载。")

(defvar *eikon-include-loaded-bytes* 0
  "本次加载已读入的 include 字节数；由 EIKON-DOCUMENT-LOAD 在顶层重置。")

(defun eikon-include-file-size (path)
  (and path (probe-file path)
       (ignore-errors
         (with-open-file (in path :element-type '(unsigned-byte 8))
           (file-length in)))))

(defun eikon-load-includes (document &key (stack '()))
  "加载 DOCUMENT 里所有未加载的顶层 include；返回加载成功的个数。

`*EIKON-INCLUDE-LOAD-BUDGET*` 非 NIL 时，按文件字节数计数；放不下的 include
替换成 `:budget` 占位（保留声明），不读入、不递归。"
  (let ((count 0))
    (loop for node in (coerce (eikonal.document:document-nodes document) 'list)
          for index from 0
          when (and (eikon-include-block-p node)
                    (member (eikon-include-status node) '(:unloaded :budget)
                            :test #'eq))
            do (let* ((resolved (eikon-include-resolved-path document node))
                      (size (eikon-include-file-size resolved))
                      (budget *eikon-include-load-budget*))
                 (if (and budget size
                          (> (+ *eikon-include-loaded-bytes* size) budget))
                     (let ((new-block
                             (%include-failure-block
                              node :budget
                              (format nil "超出加载预算 ~d 字节（已用 ~d）"
                                      budget *eikon-include-loaded-bytes*))))
                       (let ((eikonal.document:*document-undo-recording* nil))
                         (eikonal.document:document-swap-node document index new-block))
                       (base:tree-document-clear-dirty-root document index))
                     (when (eikon-include-load document node :stack stack)
                       (incf *eikon-include-loaded-bytes* (or size 0))
                       (incf count)))))
    ;; 章加载会推进 revision；引用索引随之失效，cross-reference 的 identity 重解。
    (when (and (plusp count) (fboundp 'relink-cross-references))
      (relink-cross-references document))
    count))

;;; ---------------------------------------------------------------------------
;;; 保存
;;; ---------------------------------------------------------------------------

(defun eikon-unload-include (document block &key force)
  "把已加载的 BLOCK 退回未加载声明（保留 path/title/用户属性）。

本章有未保存改动时默认拒绝（FORCE 丢弃）；卸载不写盘、不丢子章文件。
返回新的未加载块；BLOCK 不是已加载 include 时给 NIL。
"
  (let* ((index (position block
                          (coerce (eikonal.document:document-nodes document) 'list)
                          :test #'eq))
         ;; 只认「整篇有没有未保存改动」：章内编辑的顶层下标映射仍有边界，用比
         ;; dirty-roots 更保守的判据，宁可多拒绝一次也不丢编辑。
         (dirty (base:tree-document-modified-p document)))
    (unless (and index (eq (eikon-include-status block) :loaded))
      (return-from eikon-unload-include nil))
    (when (and dirty (not force))
      (error "这一章有未保存改动；先保存，或用 FORCE 丢弃。"))
    (let ((new-block
            (api:make-block
             :include
             (%include-placeholder-child
              (format nil "▶ include ~a（未加载；M-x eikon-load-include-blocks）"
                      (or (eikon-include-path block) "?")))
             :attributes (%include-attributes block :status :unloaded))))
      (let ((eikonal.document:*document-undo-recording* nil))
        (eikonal.document:document-swap-node document index new-block))
      (base:tree-document-clear-dirty-root document index)
      new-block)))

(defun eikon-unload-all-includes (document &key force)
  "卸载 DOCUMENT 里所有已加载的顶层 include；返回卸载数量。

有未保存改动且 FORCE 为 NIL 时第一处卸载就报错（不会只卸一半后悄悄停下）。
"
  (let ((count 0))
    (loop for node in (coerce (eikonal.document:document-nodes document) 'list)
          when (and (eikon-include-block-p node)
                    (eq (eikon-include-status node) :loaded))
            do (when (eikon-unload-include document node :force force)
                 (incf count)))
    count))

(defun eikon-save-include (block path)
  "把已加载的 BLOCK children 写成 PATH 上的 `.eikon` 页面（保留子页字段/style）。"
  (let* ((attributes (eikonal.document:node-attributes block))
         (style-name (getf attributes :include-style-name))
         (style (and style-name (find-eikon-style style-name)))
         (child (make-eikon-document
                 :nodes (coerce (eikonal.document:node-children block) 'list)
                 :path path
                 :format (base:document-format-for-type "eikon")
                 :fields (copy-list (getf attributes :include-fields))
                 :style style
                 :style-name style-name
                 :style-missing-p (and style-name (null style)))))
    (base:tree-document-save child path)))

(defun eikon-save-dirty-includes (document &optional path)
  "保存 DOCUMENT 里「已加载且脏」的 include；PATH 是父页这次要写的路径。

只写脏章：未修改的 include 文件不碰（mtime 不变）。返回写出的章数。"
  (let* ((roots (base:tree-document-dirty-roots document))
         (all (eq roots :all))
         (count 0))
    (loop for node in (coerce (eikonal.document:document-nodes document) 'list)
          for index from 0
          when (and (eikon-include-block-p node)
                    (eq (eikon-include-status node) :loaded)
                    (or all (member index roots)))
            do (let ((resolved (eikon-include-resolved-path document node path)))
                 (when resolved
                   (eikon-save-include node resolved)
                   (incf count))))
    count))

(defun %eikon-save-element (element)
  "递归处理一个页面元素：图块能折回旧 figure-object 就折，否则保留块形式。"
  (if (and (consp element) (eq (first element) :block))
      (let* ((kind (getf (rest element) :kind))
             (attributes (getf (rest element) :attributes))
             (children (getf (rest element) :children)))
        (cond
          ((member kind '(:include :toc :title-page) :test #'eq)
           (api:make-block-page
            kind '()
            :attributes (%strip-include-runtime-attributes attributes)))
          ((eq kind :figure)
           (or (figure-block-page-object kind element)
               (api:make-block-page
                kind
                (%eikon-save-elements children)
                :attributes attributes)))
          (t
           (api:make-block-page
            kind
            (%eikon-save-elements children)
            :attributes attributes))))
      element))

(defun %eikon-save-elements (elements)
  "把一串页面元素逐个过 %EIKON-SAVE-ELEMENT；块孩子递归处理。"
  (mapcar #'%eikon-save-element elements))

(defun eikon-save-elements (elements)
  "写盘前的页面元素：include/生成块只留声明，children 不落盘，运行时属性剥掉。

嵌套块也递归：图块里的题注是纯文字时折回 figure-object，保留旧页面的
`(figure … :caption "…")` 写法；有行内对象/样式时留着块形式。"
  (%eikon-save-elements elements))

;;; ---------------------------------------------------------------------------
;;; 标题骨架
;;; ---------------------------------------------------------------------------

(defun eikon-heading-skeleton (document)
  "按文档顺序列标题：`(:path :kind :level :text)`；include 块本身也列一条。

未加载的 include 只给 `:title`/路径与状态（P3 的 TOC 用骨架；加载后同一条 walk
就能拿到真子树，不做第二套扫描器）。"
  (let ((entries '())
        (used (make-hash-table :test #'equal)))
    (labels ((emit (entry) (push entry entries))
             (walk (nodes path)
               (loop for node in nodes
                     for index from 0
                     for node-path = (append path (list index))
                     do (when (typep node 'eikonal.document:block)
                          (case (eikonal.document:node-block-kind node)
                            (:heading
                             (emit (list :path node-path :kind :heading
                                         :level (getf (eikonal.document:node-attributes node)
                                                      :heading-level)
                                         :id (eikon-heading-id node used)
                                         :text (eikonal.document:node-plain-text node))))
                            (:include
                             (emit (list :path node-path :kind :include
                                         :title (or (getf (eikonal.document:node-attributes node)
                                                          :title)
                                                    (eikon-include-path node))
                                         :path-string (eikon-include-path node)
                                         :status (eikon-include-status node)))
                             (when (eq (eikon-include-status node) :loaded)
                               (walk (coerce (eikonal.document:node-children node) 'list)
                                     node-path)))
                            (t nil))))))
      (walk (coerce (eikonal.document:document-nodes document) 'list) '()))
    (nreverse entries)))
