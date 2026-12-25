;;; 对象命中与位置/节点规范化。
;;; session 类见 DOCUMENT-SESSION.LISP，tree 写路径见 DOCUMENT-SESSION-TREE.LISP。
(cl:in-package #:eikonal.base)


;;; ---------------------------------------------------------------------------
;;; 对象命中
;;; ---------------------------------------------------------------------------

(defgeneric session-object-at (session position)
  (:documentation
   "POSITION 所在节点如果是行内对象，返回那个对象；否则 NIL。

surface 的点击先经过这里，再决定交给 `INLINE-OBJECT-CLICK` 还是只选中对象。"))

(defmethod session-object-at ((session document-session) position)
  (let* ((document (session-document session))
         ;; 位置可能在块内（列表项/标题/引用里的公式/图片）。按顶层下标取节点会
         ;; 拿到外层块；用统一的 owner 解析，块内对象和顶层走同一规则。
         (node (doc:document-position-owner document position)))
    (when (typep node 'doc:inline-object)
      (doc:node-object node))))

;;; ---------------------------------------------------------------------------
;;; 位置与节点
;;;
;;; document position 的规范写法把「run 末尾」写成下一个节点的 offset 0，只有
;;; text-run 内部才有非零 offset。界面层的光标常常存成 offset = 长度，这里统一折回
;;; 规范写法；buffer backend 的映射函数也只接受规范位置。
;;; ---------------------------------------------------------------------------

(defun %canonical-document-position (document position)
  "把 POSITION 折成规范的 document 位置；越界或非法位置报 boundary error。

规则由 DOCUMENT-POSITION-CANONICAL 唯一决定：所有深度都把 run 末尾折成同一个
容器里的下一个缝隙。base 不再维护第二套“块内不折”的规则。"
  (doc:document-position-canonical document position))

(defun %canonical-document-range (document range)
  "把 RANGE 的两端都折成规范位置，并确认 START 不晚于 END。"
  (let ((start (%canonical-document-position
                document (doc:document-range-start range)))
        (end (%canonical-document-position
              document (doc:document-range-end range))))
    (unless (doc:position<= start end)
      (error 'doc:document-boundary-error :document document :position start))
    (doc:make-document-range start end)))

(defun %coerce-session-nodes (nodes)
  "把 NODES 化成 document 节点表。

接受 NIL、单个节点、字符串（→ 一个 text-run）或它们的列表。命令层可以直接写
字符串，不必自己造 text-run。"
  (let ((list (cond ((null nodes) '())
                    ((typep nodes 'doc:node) (list nodes))
                    ((stringp nodes) (list nodes))
                    ((listp nodes) nodes)
                    (t (error "~s 不是 document 节点、字符串或它们的表。" nodes)))))
    ;; 空 text-run 没有内容也没有内部缝隙；先丢掉，插入/替换的位置才不会把它算进去。
    (remove-if (lambda (node)
                 (and (typep node 'doc:text-run)
                      (zerop (length (doc:node-text node)))))
               (loop for node in list
                     collect (cond ((typep node 'doc:node) node)
                                   ((stringp node) (doc:make-text-run node))
                                   (t (error "~s 不是 document 节点。" node)))))))

(defun %ensure-text-nodes (session operation nodes)
  "NODES 只能含文本 run / line-break；否则报操作不允许。

`:INSERT-TEXT` / `:REPLACE-TEXT` 是文本操作，混进 inline object 或 block 会在打开
事务之前被拒绝 —— text-mode 的边界就是靠这里落到实处的。"
  (dolist (node nodes)
    (unless (member (doc:node-kind node) '(:text :line-break) :test #'eq)
      (error 'document-operation-not-allowed
             :mode (session-mode session)
             :operation operation
             :node node
             :capability (document-node-capability node)))))

(defun %ensure-editable-node (session operation node)
  "NODE 参与 OPERATION 时必须由模式允许（文本/换行不需额外能力）。"
  (when (and node
             (not (member (doc:node-kind node) '(:text :line-break) :test #'eq))
             (not (mode-allows-operation-p
                   (session-mode session) operation :node node)))
    (error 'document-operation-not-allowed
           :mode (session-mode session)
           :operation operation
           :node node
           :capability (document-node-capability node))))

(defun %ensure-text-range (session operation range)
  "RANGE 覆盖的节点只能含文本 run / line-break；否则报操作不允许。

RANGE 已经规范化过，所以「end 在某个节点之前」就是 end offset 为 0，那个节点不
算被删除，也不该被检查。"
  (let* ((document (session-document session))
         (count (doc:document-node-count document))
         (start (doc:document-range-start range))
         (end (doc:document-range-end range))
         (first (doc:document-position-index start))
         (last (doc:document-position-index end))
         (last-included (if (plusp (doc:document-position-offset end))
                            last
                            (1- last))))
    (cond
      ;; 同一容器内的范围（顶层或某个块内）统一用 document fragment 的节点序列；
      ;; 它已经处理了尾隙、end offset=0 不属于范围、以及首尾文本的截断。
      ((doc:document-position-same-container-p start end)
       (dolist (node (doc:document-fragment-nodes
                      (doc:document-fragment document range)))
         (%ensure-editable-node session operation node)))
      ;; 跨容器的历史兼容路径：端点分属不同块/层级时，顶层范围按块节点检查，
      ;; 块内起点/终点用 owner 检查。保留这条路径是因为 word-range/跨块删除的
      ;; 端点本就可落在不同 parent；新增的同容器快路径不会改变它们的语义。
      ((> (length (doc:document-position-path start)) 1)
       (let* ((start-node (doc:document-position-owner document start))
              (end-node (and (plusp (doc:document-position-offset end))
                             (doc:document-position-owner document end))))
         (%ensure-editable-node session operation start-node)
         (unless (eq start-node end-node)
           (%ensure-editable-node session operation end-node))))
      (t
       (loop for index from first to last-included
             when (and (>= index 0) (< index count))
               do (let ((node (doc:document-node-at document index)))
                    ;; 整块删除（选区跨过代码块/表格）是允许的，只要模式对**那个节点**
                    ;; 允许这个操作；文本以外的节点才需要额外能力检查。
                    (%ensure-editable-node session operation node)))))))
