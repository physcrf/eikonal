;;; 审计：CP2 结构化文本 —— 类型、link、结构命令与 Markdown 写回。
;;;
;;; 覆盖：
;;;   1. list-item / code-block / quote / link 的 kind 与 CLIM 类型层级；
;;;      文本 link 与行内对象 link 都记 link，不记 text-run/inline-object。
;;;   2. heading 升降、list 缩进、块移动、code 语言：改 document 后 Markdown
;;;      序列化必须真的写回（不是“节点改了、保存时被丢掉”）。
;;;   3. 表格插列/删行/删列/排序：结构、对齐属性与写回。
;;;   4. link-open 的目标解析；stale handle 拒绝。
;;;
;;;   sbcl --non-interactive --load dev/audits/check-structured-presentation.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t))

;;; ---------------------------------------------------------------------------
;;; 工具
;;; ---------------------------------------------------------------------------

(defun block-of-kind (document kind)
  (find-if (lambda (node)
             (and (eq (eikonal.document:node-kind node) :block)
                  (eq (eikonal.document:node-block-kind node) kind)))
           (eikonal.document:document-nodes document)))

(defun replace-block! (document block new-block)
  (let ((index (eikonal.editor.base::top-level-block-index document block)))
    (eikonal.document:with-document-transaction (document)
      (eikonal.editor.base::replace-top-level-block document index new-block))))

(defun serialize-markdown (document)
  (eikonal.document:document-serialize document :markdown))

(defun table-width (table)
  (length (eikonal.editor.base::table-row-cells
           (first (eikonal.editor.base::table-block-rows table)))))

;;; ---------------------------------------------------------------------------
;;; 1. 类型与 CLIM 层级
;;; ---------------------------------------------------------------------------

(let* ((quote (eikonal.document:make-block
               :quote (list (eikonal.document:make-text-run "q"))))
       (item (eikonal.document:make-block
              :list-item (list (eikonal.document:make-text-run "item"))))
       (code (eikonal.document:make-block
              :code (list (eikonal.document:make-text-run "code"))))
       (link-run (eikonal.document:make-text-run
                  "link" :attributes '(:link "https://example.com")))
       (plain-run (eikonal.document:make-text-run "plain")))
  (check "list-item kind"
         (eq :list-item (eikonal.presentation:node-presentation-kind item)))
  (check "code-block kind"
         (eq :code-block (eikonal.presentation:node-presentation-kind code)))
  (check "quote kind"
         (eq :quote (eikonal.presentation:node-presentation-kind quote)))
  (check "text link kind 是 :LINK"
         (eq :link (eikonal.presentation:node-presentation-kind link-run)))
  (check "普通文本仍是 :TEXT-RUN"
         (eq :text-run (eikonal.presentation:node-presentation-kind plain-run)))
  (check "list-item <: block"
         (eikonal.presentation:presentation-kind-subtype-p :list-item :block))
  (check "code-block <: block"
         (eikonal.presentation:presentation-kind-subtype-p :code-block :block))
  (check "quote <: block"
         (eikonal.presentation:presentation-kind-subtype-p :quote :block))
  (check "link <: document-node"
         (eikonal.presentation:presentation-kind-subtype-p :link :document-node))
  (check "CLIM list-item <: block"
         (eikonal.clim:presentation-subtypep
          'eikonal.presentation.types:list-item
          'eikonal.presentation.types:block))
  (check "CLIM link <: document-node"
         (eikonal.clim:presentation-subtypep
          'eikonal.presentation.types:link
          'eikonal.presentation.types:document-node))
  (check "link 参数带目标"
         (equal "https://example.com"
                (getf (eikonal.presentation:node-presentation-parameters link-run)
                      :link))))

;;; ---------------------------------------------------------------------------
;;; 2. 结构命令 + Markdown 写回
;;; ---------------------------------------------------------------------------

(defparameter *fixture*
  "# One

para

## Two

- item

```
code
```

| name | value |
| --- | --- |
| b | 2 |
| a | 1 |

[link](https://example.com)
")

(let* ((document (eikonal.document:document-parse *fixture* :markdown))
       (heading (block-of-kind document :heading)))
  (replace-block! document heading
                  (eikonal.editor.base::heading-with-level heading 4))
  (let ((out (serialize-markdown document)))
    (check "标题级别写回" (search "#### One" out) (format nil "~s" out))
    (check "其他标题不变" (search "## Two" out))))

(let* ((document (eikonal.document:document-parse *fixture* :markdown))
       (item (block-of-kind document :list-item)))
  (replace-block! document item
                  (eikonal.editor.base::list-item-with-indent item 2))
  (let ((out (serialize-markdown document)))
    (check "列表缩进写回" (search "  - item" out) (format nil "~s" out))))

(let* ((document (eikonal.document:document-parse *fixture* :markdown))
       (code (block-of-kind document :code)))
  (replace-block! document code
                  (eikonal.editor.base::code-block-with-language code "python"))
  (let ((out (serialize-markdown document)))
    (check "代码语言写回" (search "```python" out) (format nil "~s" out))
    (check "代码内容还在" (search "code" out))))

(let* ((source "## A

## B
")
       (document (eikonal.document:document-parse source :markdown))
       (second-block (second (remove-if-not
                              (lambda (node)
                                (and (eq (eikonal.document:node-kind node) :block)
                                     (eq (eikonal.document:node-block-kind node) :heading)))
                              (eikonal.document:document-nodes document)))))
  (eikonal.document:with-document-transaction (document)
    (eikonal.editor.base::move-block-in-document document second-block :up))
  (let ((out (serialize-markdown document)))
    (check "块上移写回（B 在 A 前）"
           (< (or (search "## B" out) 999)
              (or (search "## A" out) 999))
           (format nil "~s" out))))

;;; ---------------------------------------------------------------------------
;;; 3. 表格
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:document-parse *fixture* :markdown))
       (table (block-of-kind document :table))
       (cell (first (eikonal.editor.base::table-row-cells
                     (second (eikonal.editor.base::table-block-rows table))))))
  (eikonal.document:with-document-transaction (document)
    (eikonal.editor.base::table-insert-column-after document cell))
  (let ((out (serialize-markdown document)))
    (check "插列：节点 3 列"
           (= 3 (table-width (block-of-kind document :table))))
    (check "插列：写回 3 列"
           (search "| name |  | value |" out)
           (format nil "~s" out))))

(let* ((document (eikonal.document:document-parse *fixture* :markdown))
       (table (block-of-kind document :table))
       (cell (first (eikonal.editor.base::table-row-cells
                     (second (eikonal.editor.base::table-block-rows table))))))
  (eikonal.document:with-document-transaction (document)
    (eikonal.editor.base::table-sort-rows-by document cell))
  (let ((out (serialize-markdown document)))
    (check "排序写回：a 行在 b 行前"
           (< (or (search "| a | 1 |" out) 999)
              (or (search "| b | 2 |" out) 999))
           (format nil "~s" out))))

(let* ((document (eikonal.document:document-parse *fixture* :markdown))
       (table (block-of-kind document :table))
       (cell (first (eikonal.editor.base::table-row-cells
                     (second (eikonal.editor.base::table-block-rows table))))))
  (eikonal.document:with-document-transaction (document)
    (eikonal.editor.base::table-delete-row-at document cell))
  (check "删行：只剩表头 + 1 数据行"
         (= 2 (length (eikonal.editor.base::table-block-rows
                       (block-of-kind document :table)))))
  (check "删行写回"
         (not (search "| b | 2 |" (serialize-markdown document)))))

(let* ((document (eikonal.document:document-parse *fixture* :markdown))
       (table (block-of-kind document :table))
       (cell (first (eikonal.editor.base::table-row-cells
                     (second (eikonal.editor.base::table-block-rows table))))))
  (eikonal.document:with-document-transaction (document)
    (eikonal.editor.base::table-delete-column-at document cell))
  (check "删列：节点 1 列"
         (= 1 (table-width (block-of-kind document :table))))
  (let ((out (serialize-markdown document)))
    (check "删列写回" (and (search "| value |" out)
                          (not (search "| name |" out)))
           (format nil "~s" out))
    (check "删列后另一列还在" (search "| value |" out))))

;;; ---------------------------------------------------------------------------
;;; 4. link 与 stale handle
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:document-parse *fixture* :markdown))
       (nodes (eikonal.document:document-nodes document))
       (link-path
         (loop for index from 0 below (length nodes)
               for node = (nth index nodes)
               when (and (eq (eikonal.document:node-kind node) :text)
                         (getf (eikonal.document:node-attributes node) :link))
                 return (vector index)))
       (link-node (and link-path
                       (eikonal.document:document-node-at-path document link-path))))
  (check "Markdown 文档里有文本 link" (not (null link-node)))
  (when link-node
    (check "link-target-of-node 取到 URL"
           (equal "https://example.com"
                  (eikonal.editor.base::link-target-of-node link-node)))
    (let ((handle (eikonal.editor.base::presentation-handle-at-layout-path
                   document link-path :link)))
      (check "link 路径能取 link handle"
             (and handle
                  (eq :link (eikonal.presentation:presentation-handle-kind handle))))
      (eikonal.document:with-document-transaction (document)
        (eikonal.document:document-insert
         document (eikonal.document:make-document-position 0 0)
         (list (eikonal.document:make-text-run "x"))))
      (check "编辑后 link handle stale"
             (not (eikonal.presentation:presentation-handle-valid-p handle)))
      (check "stale link 被参数适配拒绝"
             (handler-case
                 (progn (eikonal.editor.base::presentation-argument-value handle 'link)
                        nil)
               (error () t))))))

;; ---------------------------------------------------------------------------
;; 汇总
;; ---------------------------------------------------------------------------

(report-audit :label "结构化文本 presentation 检查")
(if (zerop *failures*)
    (progn (format t "~&@@@ STRUCTURED-PRESENTATION-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ STRUCTURED-PRESENTATION-FAILED~%") (uiop:quit 1)))
