;;;; formula-numbering.lisp — P7 自动编号与引用解析（文档级第一片）。
;;;;
;;;; XR1 起：文档内的交叉引用由 eikonal.eikon 的引用索引统一（identity + 文档图，
;;;; 编号在排版时派生）；这条命令降级为「冻结显式编号」的兼容入口，不再作为
;;;; 引用来源。公式内 (ref ...) v1 仍走本文件的替换式编号，与文档索引可能不同步。
;;;;
;;;; 纯逻辑：
;;;;   1. 按文档顺序给 display 公式编号（1..n），尊重显式 label；
;;;;   2. 把 (ref "label") 换成形如 "1" 的文本节点；找不到标签画 "??"。
;;;; 命令层只负责把新公式对象按原节点位置换回文档（每条一次 document 事务）。
(cl:in-package #:eikonal.math)

(defun display-formula-p (formula)
  "FORMULA 是 display 样式（或没显式选样式）吗？"
  (let ((style (formula-style formula)))
    (or (null style) (eq style :display))))

(defun map-formula-tree (node function)
  "对 NODE 的 formula-tree 参数递归应用 FUNCTION；非节点参数（metadata）原样保留。"
  (let ((new (funcall function node)))
    (if (eq new node)
        (node-from-arguments
         node
         (mapcar (lambda (argument)
                   (if (formula-tree-p argument)
                       (map-formula-tree argument function)
                       argument))
                 (node-arguments node)))
        new)))

(defun formula-with-number (formula number)
  "按 FORMULA 的排版属性造一个带 NUMBER 的新公式对象（不复制 identity）。"
  (let ((*math-mnsymbol-p* (formula-mnsymbol-p formula)))
    (make-math-formula (formula-node formula)
                       :scale (formula-scale formula)
                       :ink (formula-ink formula)
                       :label (formula-label formula)
                       :number number
                       :style (or (formula-style formula) :display)
                       :mnsymbol-p (formula-mnsymbol-p formula)
                       :mnsymbol-p-explicit
                       (formula-mnsymbol-p-explicit-p formula))))

(defun formula-resolve-references (formula label->number)
  "把 FORMULA 里的 math-reference 换成编号文本；返回新 FORMULA 对象。"
  (let* ((node (formula-node formula))
         (resolved (map-formula-tree
                    node
                    (lambda (subnode)
                      (if (typep subnode 'math-reference)
                          (let* ((label (first (node-arguments subnode)))
                                 (number (gethash label label->number)))
                            (text (or number "??")))
                          subnode)))))
    (if (node-equal node resolved)
        formula
        (let ((*math-mnsymbol-p* (formula-mnsymbol-p formula)))
          (make-math-formula resolved
                             :scale (formula-scale formula)
                             :ink (formula-ink formula)
                             :label (formula-label formula)
                             :number (formula-number formula)
                             :style (or (formula-style formula) :display)
                             :mnsymbol-p (formula-mnsymbol-p formula)
                             :mnsymbol-p-explicit
                             (formula-mnsymbol-p-explicit-p formula))))))

(defun number-formulas (formulas)
  "按顺序编号 FORMULAS（display 公式 1..n），返回 (values NEW-FORMULAS LABELS)。

- 显式 `formula-number` 仍会被顺序覆盖（自动编号是权威；需要固定编号就先不要跑）；
- label -> number 只收 display 且带 label 的公式；
- 引用节点替换成编号文本，缺失标签写 \"??\"。
"
  (let ((label->number (make-hash-table :test #'equal))
        (counter 0)
        (numbered '()))
    ;; 第一遍：编号 + 标签表。
    (dolist (formula formulas)
      (let* ((display (display-formula-p formula))
             (number (when display (incf counter))))
        (when (and display (formula-label formula))
          (setf (gethash (formula-label formula) label->number)
                (princ-to-string number)))
        (push (cons formula number) numbered)))
    (setf numbered (nreverse numbered))
    ;; 第二遍：填 number 并解析引用。
    (let ((result '()))
      (dolist (pair numbered)
        (let* ((formula (car pair))
               (number (cdr pair))
               (resolved (formula-resolve-references formula label->number))
               (with-number (if (and number
                                     (not (equal number (formula-number resolved))))
                                (formula-with-number resolved (princ-to-string number))
                                resolved)))
          (push with-number result)))
      (values (nreverse result) label->number))))

;;; ---------------------------------------------------------------------------
;;; 命令：把编号/引用写回当前文档（每条公式一次 document 事务）
;;; ---------------------------------------------------------------------------

(defun %collect-document-formulas (node path)
  "递归收集 NODE 里的 FORMULA 及其路径；PATH 是到 NODE 的 document 路径。"
  (case (eikonal.document:node-kind node)
    (:inline-object
     (let ((object (eikonal.document:node-object node)))
       (if (typep object 'formula)
           (list (cons object path))
           '())))
    (:block
     (loop for child in (eikonal.document:node-children node)
           for index from 0
           append (%collect-document-formulas
                   child (append path (list index)))))
    (t '())))

(defun %rebuild-numbered-node (node replacements)
  "按 REPLACEMENTS（old formula -> new formula）递归重建 NODE。

只有 inline-object 被换；祖先块用 DOC:MAKE-BLOCK 重建，属性原样保留。表格块
沿用 run 编辑的做法标 `:EDITED`，序列化时重建源码。
"
  (case (eikonal.document:node-kind node)
    (:inline-object
     (let* ((object (eikonal.document:node-object node))
            (new (gethash object replacements)))
       (if new (eikonal.editor.api:make-inline-object new) node)))
    (:block
     (let* ((old-children (eikonal.document:node-children node))
            (new-children (mapcar (lambda (child)
                                    (%rebuild-numbered-node child replacements))
                                  old-children)))
       (if (every #'eq old-children new-children)
           node
           (let ((attributes (eikonal.document:node-attributes node)))
             (when (eq (eikonal.document:node-block-kind node) :table)
               (setf attributes (list* :edited t
                                       (loop for (key value) on attributes by #'cddr
                                             unless (eq key :edited)
                                               append (list key value)))))
             (eikonal.document:make-block
              (eikonal.document:node-block-kind node)
              new-children
              :attributes attributes)))))
    (t node)))

(defun number-document-formulas (&key session)
  "给 SESSION（缺省当前）的顶层 display 公式自动编号并解析引用。

返回 (values COUNT LABELS)。顶层与块内公式都处理（按文档顺序），块重建走
`DOCUMENT-SWAP-NODE`，块属性与注解保留。所有替换在**一个** document 命令事务里，
一次 undo 可整体回退。
"
  (let* ((session (or session (api:current-document-session)))
         (document (and session (api:session-document session))))
    (unless document
      (error "自动编号需要一个 document session。"))
    (let* ((nodes (eikonal.document:document-nodes document))
           (entries (loop for index below (length nodes)
                          append (%collect-document-formulas
                                  (eikonal.document:document-node-at document index)
                                  (list index))))
           (formulas (mapcar #'car entries)))
      (multiple-value-bind (new-formulas labels) (number-formulas formulas)
        ;; 整条命令一个 document 事务：一次 undo 回到编号前，而不是每条公式一步。
        (let ((replacements (make-hash-table :test #'eq)))
          (loop for old in formulas
                for new in new-formulas
                unless (eq old new)
                  do (setf (gethash old replacements) new))
          (eikonal.document:call-with-document-command-transaction
           document
           (lambda ()
             (loop for index below (length nodes)
                   for new-node = (%rebuild-numbered-node
                                   (eikonal.document:document-node-at document index)
                                   replacements)
                   unless (eq new-node (eikonal.document:document-node-at
                                        document index))
                     do (eikonal.document:document-swap-node
                         document index new-node)))
           :owner session))
        (values (length formulas) labels)))))

(api:define-user-command (formula-number-document
                          :name "Number formulas in document"
                          :command-table api:global-table
                          :safety :write :approval :never
                          :agent-callable :yes) ()
  "给当前文档的 display 公式自动编号，并把 (ref label) 解析成编号（M-x）。"
  (handler-case
      (multiple-value-bind (count labels) (number-document-formulas)
        (api:refresh-current-pane eikonal.clim:*application-frame*)
        (api:display-message "已编号 ~d 条公式（~d 个标签）。"
                             count (hash-table-count labels)))
    (error (condition)
      (api:display-message "编号失败：~a" condition))))
