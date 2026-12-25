;;;; HEADING.LISP --- 文档模型的标题组件。
;;;;
;;;; 标题的级别、标签槽位在显示层（eikonal.eikon）与编号引擎里解析；这里只放
;;;; 它们共用的文档语义：什么算标题、附录切换标记（`:appendix t`）以及文档
;;;; 文档序里第一个附录标题。编号、显示、结构视图和导出格式都按同一个谓词
;;;; 判断，不再各自读 `:appendix` 属性。

(in-package #:eikonal.document)

(defun heading-block-p (node)
  "NODE 是 :heading 块时非 NIL。"
  (and (eq (node-kind node) :block)
       (eq (node-block-kind node) :heading)))

(defun heading-appendix-p (node)
  "NODE 是带 `:appendix t` 起始标记的标题块时非 NIL。

附录是 Eikonal 文档自己的编号概念：第一个带标记的标题把后续标题切到附录
编号（A、A.1、B…）；后面的标记留在同一附录序列里，不算新的起点。"
  (and (heading-block-p node)
       (not (null (getf (node-attributes node) :appendix)))))

(defun document-appendix-start-heading (document)
  "DOCUMENT 文档序里第一个带 `:appendix t` 的标题，没有给 NIL。

文档序与编号一致：顶层节点顺序，`:include` 块的子节点（已加载的被包含页的
顶层节点）按位置展开。
"
  (labels ((walk (nodes)
             (dolist (node (coerce nodes 'list))
               (cond
                 ((heading-appendix-p node)
                  (return-from document-appendix-start-heading node))
                 ((and (eq (node-kind node) :block)
                       (eq (node-block-kind node) :include))
                  (walk (node-children node)))))))
    (walk (document-nodes document))
    nil))
