;;; tree backend：SIMPLE-DOCUMENT 的写路径与 run 内编辑的注解平移。
;;; 位置规范化见 DOCUMENT-SESSION-POSITIONS.LISP。
(cl:in-package #:eikonal.base)

;;; ---------------------------------------------------------------------------
;;; tree backend：SIMPLE-DOCUMENT 的写路径
;;;
;;; SIMPLE-DOCUMENT 的 insert/delete/replace 只收整节点边界，而 document position
;;; 允许落在 text-run 内部。这里把内部位置拆成前后两个 run，再调用整节点的替换；
;;; 于是 caret 的 `(节点下标, run 内偏移)` 在 tree backend 上也能编辑，不必让每个
;;; 命令自己拼节点。
;;; ---------------------------------------------------------------------------

(defun %text-run-with-attributes (text node)
  "造一个 TEXT，属性沿用 NODE —— 拆 run 不该顺手丢掉行内样式。"
  (doc:make-text-run text :attributes (doc:node-attributes node)))

;;; ---------------------------------------------------------------------------
;;; tree backend：run 内编辑时的注解平移
;;;
;;; DOCUMENT-REPLACE / -DELETE 只认整节点边界（SIMPLE-DOCUMENT 的 check-node-boundary），
;;; 所以这里把 run 拆成 prefix/nodes/suffix、以整节点替换来做 run 内编辑。问题是
;;; SIMPLE-DOCUMENT 的注解映射只看节点下标：整节点替换会把覆盖该 run 的注解折叠成空
;;; （map-position-after-deletion 的第三支），于是「在粗体/链接 span 里打一个字」会
;;; 丢掉整个 span，而 buffer backend 上同样的编辑是对的。
;;;
;;; 这里在替换/删除**之前**记下注解，按 run 内偏移重新算一遍再写回去。规则与
;;; document 层的 map-annotation-after-insertion / -deletion 一致：
;;;   * 在 span 起点插入时，起点让到插入内容之后；在终点插入时，终点不动；
;;;   * 删除只让 span 收缩/截断，span 里被删掉的部分并到删除点。
;;; 写回发生在同一个事务里，提交快照因此拿到的是新注解；撤销仍按事务快照恢复。
;;; ---------------------------------------------------------------------------

(defun %run-insert-endpoint (index offset inserted-count position advance)
  "POSITION 在「(INDEX, OFFSET) 处插入 INSERTED-COUNT 个节点」之后的位置。

把一个 run 拆成 prefix + 新节点 + suffix，节点数从 1 变成 INSERTED-COUNT + 2，
所以这个 run **之后**的位置整体后移 INSERTED-COUNT + 1。ADVANCE 为真表示这是 span
的起点（插在起点上的内容算在 span 外，起点后移）；为假表示终点（终点停在原处，
不把插入内容并进来）。"
  (let ((position-index (doc:document-position-index position))
        (position-offset (doc:document-position-offset position))
        (delta (1+ inserted-count)))
    (cond
      ((< position-index index) position)
      ((> position-index index)
       (doc:make-document-position (+ position-index delta) position-offset))
      ((or (< position-offset offset)
           (and (= position-offset offset) (not advance)))
       position)
      (t
       (if (> position-offset offset)
           (doc:make-document-position
            (+ index 1 inserted-count) (- position-offset offset))
           (doc:make-document-position (+ index 1 inserted-count) 0))))))

(defun %run-insert-annotation (annotation index offset inserted-count)
  "ANNOTATION 在 run 内插入之后的版本；完全被挤掉时 NIL。"
  (let ((start (%run-insert-endpoint index offset inserted-count
                                     (doc:annotation-start annotation) t))
        (end (%run-insert-endpoint index offset inserted-count
                                   (doc:annotation-end annotation) nil)))
    (when (doc:position< start end)
      (doc:make-annotation start end (doc:annotation-attributes annotation)))))

(defun %run-delete-endpoint (start-index start-offset end-index end-offset
                             replacement-count position)
  "POSITION 在删除一段之后的版本。

同一 run 内删除（START-INDEX = END-INDEX）与跨 run 删除（END-INDEX > START-INDEX）
分开算：前者保留 prefix 与 suffix 的相对偏移，后者把中间节点与两端被删的片段并到
替换后的起点。REPLACEMENT-COUNT 是替换后新节点数（0 = 整段删掉）。"
  (let ((position-index (doc:document-position-index position))
        (position-offset (doc:document-position-offset position)))
    (if (= start-index end-index)
        ;; 同一个 run 内：prefix 还在 index，suffix 紧跟其后（replacement-count = 1）。
        (cond
          ((< position-index start-index) position)
          ((> position-index start-index)
           (if (plusp replacement-count)
               position
               (doc:make-document-position (1- position-index)
                                           position-offset)))
          ((<= position-offset start-offset) position)
          ((>= position-offset end-offset)
           (if (plusp replacement-count)
               (doc:make-document-position
                start-index (- position-offset (- end-offset start-offset)))
               (doc:make-document-position start-index 0)))
          (t (doc:make-document-position start-index start-offset)))
        (let* ((last-index (if (plusp end-offset) end-index (1- end-index)))
               (prefix-p (plusp start-offset))
               (suffix-index (if prefix-p (1+ start-index) start-index)))
          (cond
            ((< position-index start-index) position)
            ((> position-index last-index)
             (doc:make-document-position
              (- position-index (- (1+ last-index) start-index replacement-count))
              position-offset))
            ;; 起点 run 里、prefix 范围内的端点不动。
            ((and (= position-index start-index)
                  prefix-p
                  (<= position-offset start-offset))
             position)
            ;; 终点 run 里、suffix 范围内的端点跟到 suffix。
            ((and (= position-index end-index)
                  (plusp end-offset)
                  (>= position-offset end-offset))
             (doc:make-document-position
              suffix-index (- position-offset end-offset)))
            (t (doc:make-document-position start-index start-offset)))))))

(defun %run-delete-annotation (annotation start-index start-offset
                                          end-index end-offset replacement-count)
  "ANNOTATION 在 run 内删除之后的版本；完全被删掉时 NIL。"
  (let ((start (%run-delete-endpoint start-index start-offset
                                     end-index end-offset replacement-count
                                     (doc:annotation-start annotation)))
        (end (%run-delete-endpoint start-index start-offset
                                   end-index end-offset replacement-count
                                   (doc:annotation-end annotation))))
    (when (doc:position< start end)
      (doc:make-annotation start end (doc:annotation-attributes annotation)))))

(defun %canonical-tree-annotation-position (document position)
  "把注解端点折成规范位置：text-run 末尾写成下一个节点的 offset 0。

注解是我们自己造的（不经过 %CANONICAL-DOCUMENT-POSITION），插入/删除后很容易留下
`offset = run 长度` 这种写法。同一个缝隙两种写法会让 FRAGMENT 切片（要求
offset < 长度）与 position< 比较出错，所以写回前统一折一次。"
  (let ((index (doc:document-position-index position))
        (offset (doc:document-position-offset position))
        (count (doc:document-node-count document)))
    (cond
      ((>= index count) (doc:make-document-position count 0))
      ((and (typep (doc:document-node-at document index) 'doc:text-run)
            (>= offset (length (doc:node-text (doc:document-node-at document index)))))
       (doc:make-document-position (1+ index) 0))
      (t position))))

(defun %remap-tree-annotations (document annotations mapper)
  "把 ANNOTATIONS（编辑前的快照）逐个过 MAPPER 再写回 DOCUMENT；MAPPER 返回 NIL 的丢掉。"
  (setf (doc:document-annotations document)
        (loop for annotation in annotations
              for mapped = (funcall mapper annotation)
              when mapped
                collect (let ((start (%canonical-tree-annotation-position
                                      document (doc:annotation-start mapped)))
                              (end (%canonical-tree-annotation-position
                                    document (doc:annotation-end mapped))))
                          (when (doc:position< start end)
                            (doc:make-annotation
                             start end
                             (doc:annotation-attributes mapped))))))
  document)

(defun %tree-document-insert (document position nodes)
  "在 POSITION 插入 NODES，返回插入后的位置；POSITION 可以在 run 内部。"
  (let* ((position (%canonical-document-position document position))
         (index (doc:document-position-index position))
         (offset (doc:document-position-offset position)))
    (if (zerop offset)
        (doc:document-insert document position nodes)
        (let* ((node (doc:document-node-at document index))
               (text (doc:node-text node))
               (annotations (doc:document-annotations document))
               (count (length nodes))
               (prefix (%text-run-with-attributes (subseq text 0 offset) node))
               (suffix (%text-run-with-attributes (subseq text offset) node)))
          (doc:document-replace document
                                (doc:make-document-range
                                 (doc:make-document-position index 0)
                                 (doc:make-document-position (1+ index) 0))
                                (append (list prefix) nodes (list suffix)))
          (%remap-tree-annotations
           document annotations
           (lambda (annotation)
             (%run-insert-annotation annotation index offset count)))
          (doc:make-document-position (+ index 1 count) 0)))))

(defun %tree-document-delete (document range)
  "删除 RANGE 覆盖的节点与 run 片段，返回删除发生的位置。"
  (let* ((range (%canonical-document-range document range))
         (start (doc:document-range-start range))
         (end (doc:document-range-end range))
         (start-index (doc:document-position-index start))
         (start-offset (doc:document-position-offset start))
         (end-index (doc:document-position-index end))
         (end-offset (doc:document-position-offset end))
         ;; 快照要在编辑**之前**取：整节点替换会先把注解折叠掉（见上面那节）。
         (annotations (doc:document-annotations document)))
    (cond
      ;; 同一个 run 内部（含从 run 开头到中间）：替换成 prefix + suffix。
      ((= start-index end-index)
       (if (= start-offset end-offset)
           start
           (let* ((node (doc:document-node-at document start-index))
                  (text (doc:node-text node))
                  (new-text (concatenate 'string
                                         (subseq text 0 start-offset)
                                         (subseq text end-offset)))
                  (replacement (if (zerop (length new-text))
                                   '()
                                   (list (%text-run-with-attributes
                                          new-text node))))
                  (replacement-count (if replacement 1 0)))
             (if replacement
                 (doc:document-replace
                  document
                  (doc:make-document-range
                   (doc:make-document-position start-index 0)
                   (doc:make-document-position (1+ start-index) 0))
                  replacement)
                 (doc:document-delete
                  document
                  (doc:make-document-range
                   (doc:make-document-position start-index 0)
                   (doc:make-document-position (1+ start-index) 0))))
             (%remap-tree-annotations
              document annotations
              (lambda (annotation)
                (%run-delete-annotation annotation
                                        start-index start-offset
                                        end-index end-offset
                                        replacement-count)))
             (doc:make-document-position start-index start-offset))))
      (t
       ;; 跨 run：保留 start run 的 prefix 与 end run 的 suffix。
       (let* ((last-index (if (plusp end-offset) end-index (1- end-index)))
              (prefix (when (plusp start-offset)
                        (%text-run-with-attributes
                         (subseq (doc:node-text
                                  (doc:document-node-at document start-index))
                                 0 start-offset)
                         (doc:document-node-at document start-index))))
              (suffix (when (plusp end-offset)
                        (%text-run-with-attributes
                         (subseq (doc:node-text
                                  (doc:document-node-at document end-index))
                                 end-offset)
                         (doc:document-node-at document end-index))))
              (replacement (remove nil (list prefix suffix)))
              (affected (doc:make-document-range
                         (doc:make-document-position start-index 0)
                         (doc:make-document-position (1+ last-index) 0))))
         (when (<= start-index last-index)
           (if replacement
               (doc:document-replace document affected replacement)
               (doc:document-delete document affected))
           (%remap-tree-annotations
            document annotations
            (lambda (annotation)
              (%run-delete-annotation annotation
                                      start-index start-offset
                                      end-index end-offset
                                      (length replacement)))))
         (doc:make-document-position start-index start-offset))))))

(defun %tree-document-replace (document range nodes)
  "用 NODES 替换 RANGE；先删后插，两步在同一个外层事务里。"
  (let ((position (%tree-document-delete document range)))
    (if (null nodes)
        position
        (%tree-document-insert document position nodes))))

