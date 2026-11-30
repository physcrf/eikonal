;;; TEXT-DOCUMENT-EDIT：把光标位置的文本编辑翻译成「改哪几行」（DS1 P1）。
;;;
;;; document 协议的写原语接受 run 内位置（SIMPLE-DOCUMENT 自己拆 run，见
;;; simple-document-edit.lisp）；这里的 backend 负责把 (行, 列) 与位置互相换算，
;;; 改对应行，再把节点换回去；节点形状保持「每行一个 text-run + 行间 line-break」，
;;; 与 buffer 的投影逐项一致。
;;;
;;; 注解按 (行, 列) 映射，直接复用 buffer 装饰用的两个函数
;;; MAP-POSITION-AFTER-STRING-INSERTION / MAP-POSITION-AFTER-REGION-DELETION：
;;; 同一个编辑对 span 的影响只能有一份规则，否则两个 backend 的 conformance 会在
;;; 「在 span 起点打字算不算进 span」这种细节上分叉。
;;;
;;; *TEXT-DOCUMENT-NODE-EDIT* 是内部开关：替换整行时要用**节点级**原语把一段节点
;;; 换掉，不能让它们又拐回文本路径（会无限递归）。
(cl:in-package #:eikonal.buffer)

(defvar *text-document-node-edit* nil
  "T 时 DOCUMENT-INSERT/-DELETE 直接走 SIMPLE-DOCUMENT 的整节点原语。
只在 TEXT-DOCUMENT 自己替换整行时绑定。")

(defmacro %with-node-edit (&body body)
  `(let ((*text-document-node-edit* t))
     ,@body))

(defun %check-text-document-writable (document)
  "text-buffer 的只读标记在 document 写路径上也要生效（session 可能先建好）。"
  (when (typep document 'buffer)
    (check-buffer-writable document)))

(defun %text-nodes-p (nodes)
  (every (lambda (node) (member (doc:node-kind node) '(:text :line-break)))
         nodes))

(defun %text-document-nodes-text (nodes)
  "INSERT 节点序列的纯文本（text-run 原文，line-break 一个换行）。"
  (with-output-to-string (out)
    (dolist (node nodes)
      (case (doc:node-kind node)
        (:text (write-string (doc:node-text node) out))
        (:line-break (write-char #\Newline out))
        (t (error "TEXT-DOCUMENT 不能把 ~s 节点拼进文本（DS1 P3 才接对象）。"
                  (doc:node-kind node)))))))

(defun buffer-text-nodes-p (nodes)
  "Public wrapper for %TEXT-NODES-P."
  (%text-nodes-p nodes))

(defun buffer-text-nodes-text (nodes)
  "Public wrapper for %TEXT-DOCUMENT-NODES-TEXT."
  (%text-document-nodes-text nodes))

(defun %split-lines (text)
  "TEXT 按 #\Newline 切成的行字符串列表；末尾换行多出一个空行，空文本是一行。"
  (let ((lines '())
        (start 0)
        (length (length text)))
    (loop
      (let ((newline (position #\Newline text :start start)))
        (push (subseq text start (or newline length)) lines)
        (if newline
            (setf start (1+ newline))
            (return))))
    (nreverse lines)))

(defun %line-texts (document start-line end-line)
  (loop for line from start-line to end-line
        collect (text-document-line-text document line)))

(defun %update-line-starts (document old-starts start-line end-line node-start
                                     new-lines last-line delta)
  "增量更新行索引：前缀照抄，新行按节点偏移算，旧行尾部整体平移 DELTA。

不重扫全篇：100k 行时重扫是每次编辑多花几毫秒，而这里只复制一个 10 万量级的
小整数向量。"
  (let* ((new-line-count (length new-lines))
         (suffix-start (1+ end-line))
         (suffix-length (- (length old-starts) suffix-start))
         (new-starts (make-array (+ start-line new-line-count suffix-length))))
    (replace new-starts old-starts :start1 0 :start2 0 :end2 start-line)
    (let ((offset node-start)
          (position start-line))
      (loop for line in new-lines
            for index from 0
            do (setf (aref new-starts position) offset)
               (incf position)
               (unless (zerop (length line))
                 (incf offset))
               (when (or (< index (1- new-line-count)) (not last-line))
                 (incf offset))))
    (loop for index below suffix-length
          do (setf (aref new-starts (+ start-line new-line-count index))
                   (+ (aref old-starts (+ suffix-start index)) delta)))
    (setf (%text-document-line-starts document) new-starts
          (%text-document-line-index-fresh-p document) t)
    document))

(defun %replace-line-range (document start-line end-line new-lines)
  "把 START-LINE..END-LINE（含）换成 NEW-LINES 的行字符串。

行的节点范围包含 END-LINE 之后那个 line-break（除非它是最后一行），所以替换后
行数变化时断行仍然对。返回 T 表示真的改了。"
  (let ((old-lines (%line-texts document start-line end-line)))
    (unless (equal old-lines new-lines)
      (let* ((old-starts (%line-starts document))
             (lines (1- (length old-starts)))
             (last-line (= end-line (1- lines)))
             (node-start (%line-start old-starts start-line))
             (node-end (if last-line
                           (aref old-starts lines)
                           (aref old-starts (1+ end-line))))
             (count (length new-lines))
             (new-nodes
               (loop for line in new-lines
                     for index from 0
                     for last = (= index (1- count))
                     append (append (when (plusp (length line))
                                      (list (doc:make-text-run line)))
                                    (when (or (not last) (not last-line))
                                      (list (doc:make-line-break))))))
             (old-count (- node-end node-start))
             (delta (- (length new-nodes) old-count)))
        ;; 一次换行 = 一个事务：delete + insert 都加入同一份编辑日志，撤销只回退
        ;; 一步（否则一次插入会留下两条撤销）。
        (%with-node-edit
          (doc:with-document-edit (document)
            (cond
              ;; 常见路径（单行里改字符串、节点数不变）：一次 replace，少一次向量拷贝。
              ((and (= old-count 1) (= (length new-nodes) 1))
               (doc:document-replace
                document
                (doc:make-document-range
                 (doc:make-document-position node-start 0)
                 (doc:make-document-position node-end 0))
                new-nodes))
              (t
               (when (< node-start node-end)
                 (doc:document-delete
                  document
                  (doc:make-document-range
                   (doc:make-document-position node-start 0)
                   (doc:make-document-position node-end 0))))
               (when new-nodes
                 (doc:document-insert document
                                      (doc:make-document-position node-start 0)
                                      new-nodes))))))
        (%update-line-starts document old-starts start-line end-line
                             node-start new-lines last-line delta))
      t)))

;;; ---------------------------------------------------------------------------
;;; 注解映射
;;; ---------------------------------------------------------------------------

(defun %annotation-locations (document)
  "编辑前的 (annotation start-line start-col end-line end-col) 快照。"
  (loop for annotation in (doc:document-annotations document)
        collect (multiple-value-bind (start-line start-column)
                    (text-document-line-column document
                                               (doc:annotation-start annotation))
                  (multiple-value-bind (end-line end-column)
                      (text-document-line-column document
                                                 (doc:annotation-end annotation))
                    (list annotation start-line start-column
                          end-line end-column)))))

(defun %map-annotations (document locations mapper)
  "按 MAPPER 把快照里的 (行, 列) 端点映射到编辑后的文档，重建注解列表。

MAPPER 是 (lambda (line column advance) ...)，start 端点传 ADVANCE T、end 传 NIL；
与装饰的规则相同：在 span 起点打字，新文字留在 span 外。
空 span（两端重合）丢掉，和 buffer 删除装饰的规则一致。"
  (let ((annotations '()))
    (dolist (location locations)
      (destructuring-bind (annotation start-line start-column
                           end-line end-column)
          location
        (multiple-value-bind (new-start-line new-start-column)
            (funcall mapper start-line start-column t)
          (multiple-value-bind (new-end-line new-end-column)
              (funcall mapper end-line end-column nil)
            (let ((start (text-document-position document
                                                 new-start-line new-start-column))
                  (end (text-document-position document
                                               new-end-line new-end-column)))
              (when (doc:position< start end)
                (push (doc:make-annotation
                       start end (doc:annotation-attributes annotation))
                      annotations)))))))
    (setf (doc:document-annotations document) (nreverse annotations))))

;;; ---------------------------------------------------------------------------
;;; 插入/删除/替换的文本路径
;;; ---------------------------------------------------------------------------

(defun %insert-text (document position nodes)
  (let ((text (%text-document-nodes-text nodes)))
    (if (zerop (length text))
        position
        (multiple-value-bind (line column)
            (text-document-line-column document position)
          (if (%line-range-has-objects-p document line line)
              ;; 含行内对象：走节点级重建，对象不丢。
              (let ((locations (%annotation-locations document))
                    (decorations (capture-buffer-decorations document)))
                (let ((after (%insert-text-mixed document line column text)))
                  (let ((mapper (lambda (l c advance)
                                  (map-position-after-string-insertion
                                   l c line column text :advance advance))))
                    (%map-annotations document locations mapper)
                    (map-buffer-decorations document decorations mapper))
                  after))
              (progn
                (let* ((locations (%annotation-locations document))
                       (decorations (capture-buffer-decorations document))
                       (old-text (text-document-line-text document line))
                       (combined (concatenate 'string
                                              (subseq old-text 0 column) text
                                              (subseq old-text column)))
                       (new-lines (%split-lines combined))
                       (newlines (count #\Newline text)))
                  (%replace-line-range document line line new-lines)
                  (let ((mapper (lambda (l c advance)
                                  (map-position-after-string-insertion
                                   l c line column text :advance advance))))
                    (%map-annotations document locations mapper)
                    (map-buffer-decorations document decorations mapper))
                  (let ((end-column
                          (if (zerop newlines)
                              (+ column (length text))
                              (let ((last (position #\Newline text :from-end t)))
                                (- (length text) (1+ last))))))
                    (text-document-position document (+ line newlines)
                                            end-column)))))))))

(defun %delete-text (document range)
  (let ((start (doc:document-range-start range))
        (end (doc:document-range-end range)))
    (if (doc:position= start end)
        start
        (multiple-value-bind (start-line start-column)
            (text-document-line-column document start)
          (multiple-value-bind (end-line end-column)
              (text-document-line-column document end)
            (if (%line-range-has-objects-p document start-line end-line)
                ;; 区间里有对象：节点级重建，对象按列判断删/留。
                (let ((locations (%annotation-locations document))
                      (decorations (capture-buffer-decorations document)))
                  (let ((after (%delete-text-mixed document start-line start-column
                                                   end-line end-column)))
                    (let ((mapper (lambda (l c advance)
                                    (declare (ignore advance))
                                    (map-position-after-region-deletion
                                     l c start-line start-column
                                     end-line end-column))))
                      (%map-annotations document locations mapper)
                      (map-buffer-decorations document decorations mapper))
                    after))
                (progn
                  (let* ((locations (%annotation-locations document))
                         (first-text (text-document-line-text document start-line))
                         (last-text (text-document-line-text document end-line))
                         (decorations (capture-buffer-decorations document))
                         (combined
                           (concatenate 'string
                                        (subseq first-text 0 (min start-column
                                                                  (length first-text)))
                                        (subseq last-text (min end-column
                                                               (length last-text))))))
                    (%replace-line-range document start-line end-line
                                         (%split-lines combined))
                    (let ((mapper (lambda (l c advance)
                                    (declare (ignore advance))
                                    (map-position-after-region-deletion
                                     l c start-line start-column
                                     end-line end-column))))
                      (%map-annotations document locations mapper)
                      (map-buffer-decorations document decorations mapper))
                    (text-document-position document start-line
                                            start-column)))))))))

;;; ---------------------------------------------------------------------------
;;; 协议方法：文本节点走文本路径，其余保持整节点原语
;;; ---------------------------------------------------------------------------

(defmethod doc:document-insert ((document text-document) position nodes)
  (unless *text-document-node-edit*
    (%check-text-document-writable document))
  (cond
    ;; 内部整行替换：直接落到 SIMPLE-DOCUMENT 的整节点原语。
    (*text-document-node-edit*
     (call-next-method))
    ;; 纯文本节点：任意位置（含 text-run 内部）都能插。
    ((and nodes (%text-nodes-p nodes))
     (%insert-text document position nodes))
    ;; 带对象的插入：借一个临时 document cursor，按列切开 text-run 后插节点，
    ;; 任意位置都支持（不再要求节点边界）。
    (t
     (let ((cursor (make-document-cursor document position)))
       (%document-cursor-insert-nodes document cursor nodes)
       (document-cursor-position cursor)))))

(defmethod doc:document-delete ((document text-document) range)
  (unless *text-document-node-edit*
    (%check-text-document-writable document))
  (if *text-document-node-edit*
      (call-next-method)
      (%delete-text document range)))

(defmethod doc:document-replace ((document text-document) range nodes)
  (unless *text-document-node-edit*
    (%check-text-document-writable document))
  (cond
    (*text-document-node-edit*
     (call-next-method))
    ((not (and nodes (%text-nodes-p nodes)))
     (call-next-method))
    ((doc:position= (doc:document-range-start range)
                    (doc:document-range-end range))
     (%insert-text document (doc:document-range-start range) nodes))
    ((zerop (length (%text-document-nodes-text nodes)))
     (%delete-text document range))
    (t
     ;; 与 buffer adapter 的 replace 同序：先删、再在删除起点插；注解映射同序。
     (doc:with-document-edit (document)
       (let ((position (%delete-text document range)))
         (%insert-text document position nodes))))))

;;; ---------------------------------------------------------------------------
;;; 让行索引跟着存储失效
;;; ---------------------------------------------------------------------------

(defmethod doc:document-insert :before
    ((document text-document) position nodes)
  (declare (ignore position nodes))
  (setf (%text-document-line-index-fresh-p document) nil))

(defmethod doc:document-delete :before
    ((document text-document) range)
  (declare (ignore range))
  (setf (%text-document-line-index-fresh-p document) nil))

(defmethod doc:document-replace :before
    ((document text-document) range nodes)
  (declare (ignore range nodes))
  (setf (%text-document-line-index-fresh-p document) nil))

(defmethod doc:document-insert :after
    ((document text-document) position nodes)
  (declare (ignore position nodes))
  ;; %INSERT-TEXT 已经用 %UPDATE-LINE-STARTS 更新过；它外层的 :AFTER 不能再把
  ;; 刚更新的索引清掉（2026-11-30 LR12：200k 行每次键入都重建一次 line-starts）。
  (if (%text-document-line-index-fresh-p document)
      (setf (%text-document-line-index-fresh-p document) nil)
      (%invalidate-line-index document)))

(defmethod doc:document-delete :after
    ((document text-document) range)
  (declare (ignore range))
  (if (%text-document-line-index-fresh-p document)
      (setf (%text-document-line-index-fresh-p document) nil)
      (%invalidate-line-index document)))

(defmethod doc:document-replace :after
    ((document text-document) range nodes)
  (declare (ignore range nodes))
  (if (%text-document-line-index-fresh-p document)
      (setf (%text-document-line-index-fresh-p document) nil)
      (%invalidate-line-index document)))

(defmethod doc:document-swap-node :after
    ((document text-document) index node &key remap-annotations)
  (declare (ignore index node remap-annotations))
  ;; SWAP-NODE bypasses INSERT/DELETE/REPLACE: it splices the node vector
  ;; directly.  Without this the line index keeps the old line structure
  ;; (2026-11-30, found while auditing LR12's freshness flag).
  (%invalidate-line-index document))

(defmethod doc:document-undo :after ((document text-document))
  (%invalidate-line-index document))

(defmethod doc:document-redo :after ((document text-document))
  (%invalidate-line-index document))

(defmethod doc:document-transaction-rollback :after
    ((document text-document) transaction)
  (declare (ignore transaction))
  (%invalidate-line-index document))

;;; 调试输出：行数/节点数（放在最后，避免加载时前向引用）。
(defmethod print-object ((document text-document) stream)
  (print-unreadable-object (document stream :type t)
    (format stream "~d line~:p, ~d node~:p"
            (text-document-line-count document)
            (doc:document-node-count document))))
