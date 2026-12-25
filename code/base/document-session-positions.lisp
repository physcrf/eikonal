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
         (index (doc:document-position-index position))
         (count (doc:document-node-count document)))
    (when (< -1 index count)
      (let ((node (doc:document-node-at document index)))
        (when (typep node 'doc:inline-object)
          (doc:node-object node))))))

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
    (if (> (length (doc:document-position-path start)) 1)
        ;; 块内位置：按路径取到的是 run 本身，别拿顶层下标去取到块（那会误判成
        ;; “不允许编辑块”）。
        (let ((node (doc:document-node-at-path
                     document (doc:document-position-path start))))
          (unless (member (doc:node-kind node) '(:text :line-break) :test #'eq)
            ;; 与顶层分支同一规则：文本以外的节点（块内的行内对象等）只要模式对
            ;; **那个节点**允许这个操作就放行。原来这里无条件拒绝块内非文本节点，
            ;; 列表项/标题/引用里的数学环境于是永远删不掉（用户 2026-12-25）。
            (unless (mode-allows-operation-p
                     (session-mode session) operation :node node)
              (error 'document-operation-not-allowed
                     :mode (session-mode session)
                     :operation operation
                     :node node
                     :capability (document-node-capability node)))))
        (loop for index from first to last-included
              when (and (>= index 0) (< index count))
                do (let ((node (doc:document-node-at document index)))
                     ;; 整块删除（选区跨过代码块/表格）是允许的，只要模式对**那个节点**
                     ;; 允许这个操作；文本以外的节点才需要额外能力检查。
                     (unless (member (doc:node-kind node) '(:text :line-break)
                                     :test #'eq)
                       (unless (mode-allows-operation-p
                                (session-mode session) operation :node node)
                         (error 'document-operation-not-allowed
                                :mode (session-mode session)
                                :operation operation
                                :node node
                                :capability (document-node-capability node)))))))))
