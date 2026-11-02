;;; 2026-11-02 LF1：本文件保留文件头、盒上下文、节点排版与文本盒生成；
;;; CJK/断行算法见 ENGINE-LINES.LISP，段落/document 排版见
;;; ENGINE-DOCUMENT.LISP。
;;;; 排版引擎：document -> 盒/行/流。纯函数，不依赖 CLIM。
(cl:in-package #:eikonal.typesetting)

(defstruct (typeset-context
             (:constructor make-typeset-context
                 (&key metrics width style-context annotations boundaries
                       (line-break :greedy) justify cjk-spacing)))
  (metrics nil :read-only t)
  (width 0 :type real :read-only t)
  (style-context nil :read-only t)
  ;; :GREEDY（默认）或 :OPTIMAL（Knuth-Plass 风格最少余量平方和）。
  (line-break :greedy :read-only t)
  ;; 两端对齐：把除段末行外的行用空白拉开到 WIDTH。
  (justify nil :read-only t)
  ;; CJK 与拉丁字母/数字之间加一点间距。
  (cjk-spacing nil :read-only t)
  ;; NODE-INDEX -> 覆盖该节点的 (annotation start-index start-offset
  ;; end-index end-offset) 列表；引擎自己从 document 注解建。
  (annotations nil :read-only t)
  ;; NODE-INDEX -> 节点内注解端点偏移，样式按段解析。
  (boundaries nil :read-only t))

(defgeneric typeset-node (node context)
  (:documentation "扩展点：自定义节点返回一个盒。公式/图片由包在 T5/T9 接入。"))

(defmethod typeset-node ((node doc:inline-object) context)
  (declare (ignore node context))
  (error "typeset-node 没有为这个行内对象提供盒。"))

(defun %block-style (kind)
  "块的基本排版参数：quote/code/list；未知的块不额外留白。"
  (case kind
    (:quote (values 12.0 4.0 4.0 nil))
    (:code (values 8.0 4.0 4.0 :code))
    (:list (values 12.0 2.0 2.0 nil))
    (t (values 0.0 0.0 0.0 nil))))

(defun %split-table-row (text)
  "表格行优先按 | 切，其次按 Tab；去掉首尾空白。"
  (let ((delimiter (if (find #\| text) #\| #\Tab)))
    (mapcar (lambda (cell) (string-trim '(#\Space #\Tab #\Newline) cell))
            (loop with start = 0
                  for pos = (position delimiter text :start start)
                  collect (subseq text start pos)
                  while pos
                  do (setf start (1+ pos))))))

(defun %table-column-widths (paragraphs metrics)
  "内容宽策略：每列取所有行里最宽单元格；只量文本，不建单元格盒。"
  (let ((widths (make-array 0 :adjustable t :fill-pointer 0)))
    (dolist (paragraph paragraphs)
      (let ((text (with-output-to-string (out)
                    (dolist (node paragraph)
                      (when (eq (doc:node-kind node) :text)
                        (write-string (doc:node-text node) out))))))
        (when (plusp (length text))
          (loop for cell in (%split-table-row text)
                for index from 0
                for cell-width = (nth-value 0 (measure-run metrics nil cell))
                do (if (< index (length widths))
                       (setf (aref widths index)
                             (max (aref widths index) cell-width))
                       (vector-push-extend cell-width widths))))))
    (coerce widths 'vector)))

(defmethod typeset-node ((node doc:block) context)
  "默认块：把子节点按段落排成 block-box；quote/code/list 带缩进与间距。"
  (let* ((children (doc:node-children node))
         (paragraphs (%paragraphs children))
         (child-indices (make-hash-table :test #'eq))
         (lines '())
         (y 0.0)
         (width 0.0))
    (loop for child in children
          for index from 0
          do (setf (gethash child child-indices) index))
    (multiple-value-bind (indent before after background)
        (%block-style (doc:node-block-kind node))
      (incf y (+ before indent))
      (dolist (paragraph paragraphs)
        (let* ((paragraph-lines
                 (typeset-paragraph
                  paragraph
                  (typeset-context-metrics context)
                  (typeset-context-width context)
                  :style-context (typeset-context-style-context context)
                  :boundaries (typeset-context-boundaries context)
                  :line-break (typeset-context-line-break context)
                  :justify (typeset-context-justify context)
                  :base-index (gethash (first paragraph) child-indices 0)))
               (count (length paragraph-lines))
               (index 0))
          (dolist (line paragraph-lines)
            (push (%clone-line line y
                               (and (typeset-context-justify context)
                                    (< (incf index) count)
                                    (typeset-context-width context)))
                  lines)
            (incf y (line-box-height line))
            (setf width (max width (line-box-width line))))))
      (incf y (+ after indent))
      (make-block-box :children (nreverse lines)
                      :width (+ width indent indent)
                      :height y :depth 0.0
                      :block-kind (doc:node-block-kind node)
                      :padding 0 :indent indent
                      :spacing-before before :spacing-after after
                      :background background
                      :columns (if (eq (doc:node-block-kind node) :table)
                                   (%table-column-widths
                                    paragraphs (typeset-context-metrics context))
                                   #())))))

(defvar *layouts* (make-hash-table :test #'eq :weakness :key :synchronized t)
  "document -> 最近一次 layout；弱键，document 回收后缓存跟着回收。")

(defun layout-cache-clear ()
  (clrhash *layouts*))

(defun %annotation-covers-p (record index offset)
  (destructuring-bind (annotation si so ei eo) record
    (declare (ignore annotation))
    (and (or (> index si) (and (= index si) (<= so offset)))
         (or (< index ei) (and (= index ei) (< offset eo))))))

(defun %context-for (context node index start end)
  "节点片段 [START,END) 的样式 plist：节点属性叠注解属性，再交给 style-context。

STYLE-CONTEXT（可选）是函数 (NODE START END ATTRIBUTES) -> plist，GUI 用它把
face/链接色解析成 :text-style/:ink/...；不给就直接用属性表。"
  (let ((attributes (copy-list (doc:node-attributes node))))
    (dolist (record (and (typeset-context-annotations context)
                         (gethash index (typeset-context-annotations context))))
      (when (%annotation-covers-p record index start)
        (destructuring-bind (annotation si so ei eo) record
          (declare (ignore si so ei eo))
          (setf attributes
                (append (doc:annotation-attributes annotation) attributes)))))
    (let ((fn (typeset-context-style-context context)))
      (if fn
          (funcall fn node start end attributes)
          attributes))))

(defun %make-text-box (metrics style start end string node-index
                       &optional context)
  (multiple-value-bind (width ascent descent advances)
      (measure-run metrics style string)
    (let* ((length (length string))
           (offsets (make-array (1+ length) :initial-element 0.0))
           (x 0.0))
      (if advances
          (loop for index below length
                for advance across advances
                do (setf (aref offsets index) x)
                   (incf x advance))
          (setf x width))
      (setf (aref offsets length) x)
      (make-text-box
       :string string
       :style style
       :context context
       :width (if advances x width)
       :height ascent
       :depth descent
       :offsets offsets
       :node-index node-index
       :start start
       :end end))))

(defun %text-boxes-range (node metrics style node-index start end context)
  (let* ((text (doc:node-text node))
         (boxes '())
         (index start)
         (segment-start start))
    (labels ((emit (to)
               (when (< segment-start to)
                 (push (%make-text-box metrics style segment-start to
                                       (subseq text segment-start to)
                                       node-index context)
                       boxes))
               (setf segment-start to))
             (space-char-p (character)
               (member character '(#\Space #\Tab #\Newline))))
      (loop while (< index end)
            do (let ((character (char text index)))
                 (cond
                   ((space-char-p character)
                    (emit index)
                    (let ((next (or (position-if-not #'space-char-p text
                                                     :start index :end end)
                                    end)))
                      (emit next)
                      (setf index next)))
                   ((%cjk-char-p character)
                    (when (> index segment-start) (emit index))
                    (incf index))
                   (t (incf index)))))
      (emit end))
    (nreverse boxes)))

(defun %text-boxes (node metrics context node-index boundaries)
  "把 NODE 按注释边界切成段，每段用 %CONTEXT-FOR 解析样式后再按字符切。"
  (let* ((text (doc:node-text node))
         (length (length text))
         (cuts (sort (remove-duplicates
                      (remove-if (lambda (cut) (or (<= cut 0) (>= cut length)))
                                 boundaries))
                     #'<))
         (boxes '())
         (start 0))
    (dolist (end (append cuts (list length)))
      (when (< start end)
        (let ((style-context (%context-for context node node-index start end)))
          (dolist (box (%text-boxes-range
                        node metrics
                        (getf style-context :text-style)
                        node-index start end style-context))
            (push box boxes))))
      (setf start end))
    (nreverse boxes)))

