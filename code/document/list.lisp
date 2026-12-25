;;;; LIST.LISP --- 文档模型的列表组件。
;;;;
;;;; 列表是 Eikonal 文档自己的概念，不依赖任何导出格式：:list-item 块按顺序
;;;; 相邻成段；是否有序（:ordered）、是否有显式 :marker、是否是任务项
;;;; （:checked）都在节点属性里；自动编号项的序号由所在列表段现算，节点上
;;;; 不存编号数字，增删项后自动重排。显示层和导出格式（LaTeX/Markdown）都
;;;; 只使用这里的切分与序号，不各自定义列表语义。

(in-package #:eikonal.document)

(defun list-item-p (node)
  "NODE 是 :list-item 块时非 NIL。"
  (and (eq (node-kind node) :block)
       (eq (node-block-kind node) :list-item)))

(defun list-item-auto-numbered-p (node)
  "NODE 是自动编号列表项时非 NIL：:ordered，无显式 :marker，不是任务项。"
  (let ((attributes (node-attributes node)))
    (and (list-item-p node)
         (getf attributes :ordered)
         (null (getf attributes :marker))
         (eq (getf attributes :checked :eikonal-absent) :eikonal-absent))))

(defun list-item-explicit-marker-p (node)
  "NODE 是带显式自定义 :marker 的列表项时非 NIL。

显式 marker 是存在、非空、且不是无序圆点别名（`-` `*` `+`）的 :marker；
任务项（带 :checked）和自动编号项（:ordered 无 :marker）都不算。
"
  (and (list-item-p node)
       (let* ((attributes (node-attributes node))
              (marker (getf attributes :marker)))
         (and (eq (getf attributes :checked :eikonal-absent) :eikonal-absent)
              (stringp marker)
              (plusp (length marker))
              (not (member marker '("-" "*" "+") :test #'string=))))))

(defun list-item-ordinal (document node)
  "NODE 在 DOCUMENT 的自动编号列表段里的序号（1 起）；非自动编号项为 NIL。

序号从文档树现算：往回数到 NODE 为止，连续的同缩进自动编号项计数（中间的
:line-break 不算断开），遇到别的节点清零。
"
  (when (list-item-auto-numbered-p node)
    (let ((indent (getf (node-attributes node) :indent))
          (count 0)
          (ordinal 1))
      (loop for i below (document-node-count document)
            for current = (document-node-at document i)
            do (cond
                 ((eq current node)
                  (setf ordinal (1+ count))
                  (return))
                 ((eq (node-kind current) :line-break)
                  nil)
                 ((and (list-item-auto-numbered-p current)
                       (eql (getf (node-attributes current) :indent) indent))
                  (incf count))
                 (t (setf count 0))))
      ordinal)))

(defun list-run (nodes)
  "从 NODES 头部取一个自动编号列表段：返回 (values ITEMS REST)。

ITEMS 是 NODES 头部连续的同缩进自动编号 :list-item（项之间的 :line-break
跳过，末尾的 :line-break 留给 REST）；头部不是自动编号项时 ITEMS 为 NIL、
REST 是 NODES 本身。
"
  (let ((rest (coerce nodes 'list))
        (items '())
        (indent nil))
    (when (and rest (list-item-auto-numbered-p (first rest)))
      (setf indent (getf (node-attributes (first rest)) :indent))
      (loop while (and rest
                       (list-item-auto-numbered-p (first rest))
                       (eql (getf (node-attributes (first rest)) :indent) indent))
            do (push (pop rest) items)
               (loop while (and rest
                                (eq (node-kind (first rest)) :line-break)
                                (second rest)
                                (list-item-auto-numbered-p (second rest))
                                (eql (getf (node-attributes (second rest)) :indent)
                                     indent))
                     do (pop rest))))
    (values (nreverse items) rest)))
