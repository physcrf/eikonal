;;; TEXT-DOCUMENT-EDIT-MIXED：含行内对象的行也能做文本编辑。
;;;
;;; TEXT-DOCUMENT 的节点序列允许 `:inline-object`（行宽/列/位置换算在
;;; TEXT-DOCUMENT.LISP 里早就算 1 列）；TEXT-DOCUMENT-EDIT 的纯文本快路径按
;;; 「整行重建为 text-run」工作，会丢对象。这里补一条混合节点路径：
;;;
;;;   * 插入：把目标行的内容节点按列拆开，文本插进对应列；对象原样保留。
;;;   * 删除：保留首行前缀与末行后缀（对象按列判断是否落在区间内），
;;;     中间的行（含 line-break）整段丢掉。
;;;
;;; 换行仍由插入文本里的 `#\Newline` 生成 line-break 节点；行索引在
;;; DOCUMENT-REPLACE 的 :after 里失效，下次查询时重建。注解/装饰仍由
;;; TEXT-DOCUMENT-EDIT 用同一组 (行, 列) 映射函数处理。
(cl:in-package #:eikonal.buffer)

(declaim (special *text-document-node-edit*))

;;; ---------------------------------------------------------------------------
;;; 编辑前后的 (行, 列) annotation 快照映射（text-buffer 的 decorations 是投影）
;;; ---------------------------------------------------------------------------

(defun %annotation-locations (document)
  "编辑前的 (annotation start-line start-col end-line end-col) 快照。"
  (loop for annotation in (doc:document-annotations document)
        collect (multiple-value-bind (start-line start-column)
                    (document-position-line-column
                     document (doc:annotation-start annotation))
                  (multiple-value-bind (end-line end-column)
                      (document-position-line-column
                       document (doc:annotation-end annotation))
                    (list annotation start-line start-column
                          end-line end-column)))))

(defun %map-annotations (document locations mapper)
  "按 MAPPER 把快照里的 (行, 列) 端点映射到编辑后的文档，重建注解列表。

MAPPER 是 (lambda (line column advance) ...)，start 端点传 ADVANCE T、end 传 NIL；
与装饰的规则相同：在 span 起点打字，新文字留在 span 外。
空 span（两端重合）丢掉，和 buffer 删除装饰的规则一致。

span 唯一存储在 annotations；调用方（%INSERT-TEXT / %DELETE-TEXT /
%INSERT-OBJECT-AT-POSITION）已用外层事务把这次重建包进同一个编辑里。"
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

(defun %node-column-width (node)
  (case (doc:node-kind node)
    (:text (length (doc:node-text node)))
    (:inline-object 1)
    (t 0)))

(defun %line-content-nodes (document line)
  "LINE 的内容节点（不含行尾那个 line-break）。"
  (let* ((starts (%line-starts document))
         (start (%line-start starts line))
         (end (%line-end-index starts line)))
    (loop for index from start below end
          collect (doc:document-node-at document index))))

(defun %coalesce-text-runs (nodes)
  "合并相邻 text-run、丢掉空 run；对象顺序不变。"
  (let ((out '()))
    (dolist (node nodes)
      (if (and (eq (doc:node-kind node) :text)
               (plusp (length (doc:node-text node)))
               (consp out)
               (eq (doc:node-kind (first out)) :text))
          (setf (first out)
                (doc:make-text-run
                 (concatenate 'string
                              (doc:node-text (first out))
                              (doc:node-text node))))
          (unless (and (eq (doc:node-kind node) :text)
                       (zerop (length (doc:node-text node))))
            (push node out))))
    (nreverse out)))

(defun %nodes-before-column (nodes column)
  "NODES 中列范围严格在 COLUMN 之前的部分；落在 text-run 内部就切开。"
  (let ((out '())
        (col 0))
    (block done
      (dolist (node nodes)
        (let ((width (%node-column-width node)))
          (cond
            ((<= (+ col width) column)
             (push node out))
            ((and (eq (doc:node-kind node) :text)
                  (< col column)
                  (< column (+ col width)))
             (push (doc:make-text-run
                    (subseq (doc:node-text node) 0 (- column col)))
                   out))
            (t (return-from done nil)))
          (incf col width))))
    (%coalesce-text-runs (nreverse out))))

(defun %nodes-after-column (nodes column)
  "NODES 中列范围在 COLUMN 及之后的部分；落在 text-run 内部就切开。"
  (let ((out '())
        (col 0)
        (started nil))
    (dolist (node nodes)
      (let ((width (%node-column-width node)))
        (cond
          (started (push node out))
          ((<= (+ col width) column)
           ;; 整个节点在删除范围内；继续。
           nil)
          ((and (eq (doc:node-kind node) :text)
                (< col column)
                (< column (+ col width)))
           (push (doc:make-text-run
                  (subseq (doc:node-text node) (- column col)))
                 out)
           (setf started t))
          (t
           (push node out)
           (setf started t)))
        (incf col width)))
    (%coalesce-text-runs (nreverse out))))

(defun %insert-text-into-nodes (nodes column text)
  "把 TEXT 插到 NODES 的 COLUMN 处；对象保留，换行变成 line-break 节点。"
  (let ((inserted (%text-nodes text))
        (out '())
        (col 0)
        (done nil))
    (dolist (node nodes)
      (let ((width (%node-column-width node)))
        (cond
          (done (push node out))
          ((and (eq (doc:node-kind node) :text)
                (< col column)
                (< column (+ col width)))
           (let ((text (doc:node-text node))
                 (offset (- column col)))
             (push (doc:make-text-run (subseq text 0 offset)) out)
             (dolist (new (reverse inserted)) (push new out))
             (push (doc:make-text-run (subseq text offset)) out))
           (setf done t))
          ((<= column col)
           (dolist (new (reverse inserted)) (push new out))
           (push node out)
           (setf done t))
          (t (push node out)))
        (incf col width)))
    (unless done
      (dolist (new (reverse inserted))
        (push new out)))
    (%coalesce-text-runs (nreverse out))))

(defun %insert-object-into-nodes (nodes column node)
  "把对象 NODE 插到 NODES 的 COLUMN 处；text-run 在列上切开，对象顺序保留。"
  (let ((out '())
        (col 0)
        (done nil))
    (dolist (existing nodes)
      (let ((width (%node-column-width existing)))
        (cond
          (done (push existing out))
          ((and (eq (doc:node-kind existing) :text)
                (< col column)
                (< column (+ col width)))
           (let ((text (doc:node-text existing))
                 (offset (- column col)))
             (push (doc:make-text-run (subseq text 0 offset)) out)
             (push node out)
             (push (doc:make-text-run (subseq text offset)) out))
           (setf done t))
          ((<= column col)
           (push node out)
           (push existing out)
           (setf done t))
          (t (push existing out)))
        (incf col width)))
    (unless done
      (push node out))
    (%coalesce-text-runs (nreverse out))))

(defun %insert-object-at-position (document line column node)
  "在 (LINE, COLUMN) 插入对象节点；返回对象之后的 document position。"
  (doc:with-document-edit (document)
    (let ((locations (%annotation-locations document)))
      (%replace-line-content
       document line line
       (%insert-object-into-nodes (%line-content-nodes document line) column node))
      ;; 对象在列模型里占 1 列；用同一套 endpoint 规则映射 span。
      (%map-annotations
       document locations
       (lambda (l c advance)
         (map-position-after-string-insertion
          l c line column " " :advance advance)))
      (text-document-position document line (1+ column)))))

(defun %line-range-has-objects-p (document start-line end-line)
  (loop for line from start-line to end-line
        thereis (some (lambda (node)
                        (not (member (doc:node-kind node)
                                     '(:text :line-break))))
                      (%line-content-nodes document line))))

(defun %replace-line-content (document start-line end-line nodes)
  "把 START-LINE..END-LINE 的内容节点（保留末行 line-break）换成 NODES。"
  (let* ((starts (%line-starts document))
         (start (%line-start starts start-line))
         (end (%line-end-index starts end-line)))
    (let ((*text-document-node-edit* t))
      (doc:document-replace
       document
       (doc:make-document-range
        (doc:make-document-position start 0)
        (doc:make-document-position end 0))
       nodes))))

(defun %insert-text-mixed (document line column text)
  "在含对象的 LINE 上插入 TEXT；返回插入后的 document position。"
  (let ((new-nodes (%insert-text-into-nodes
                    (%line-content-nodes document line) column text)))
    (%replace-line-content document line line new-nodes)
    (let* ((newlines (count #\Newline text))
           (last (if (plusp newlines)
                     (subseq text (1+ (position #\Newline text :from-end t)))
                     text))
           (end-line (+ line newlines))
           (end-column (+ column (length last))))
      (text-document-position document end-line end-column))))

(defun %delete-text-mixed (document start-line start-column end-line end-column)
  "删除含对象区间；返回删除起点（document position）。"
  (let* ((new-nodes
           (%coalesce-text-runs
            (append (%nodes-before-column
                     (%line-content-nodes document start-line)
                     start-column)
                    (%nodes-after-column
                     (%line-content-nodes document end-line)
                     end-column)))))
    (%replace-line-content document start-line end-line new-nodes)
    (text-document-position document start-line start-column)))
