;;;; 排版引擎：document -> 盒/行/流。纯函数，不依赖 CLIM。
(cl:in-package #:eikonal.typesetting)

(defstruct (typeset-context
             (:constructor make-typeset-context
                 (&key metrics width style-context)))
  (metrics nil :read-only t)
  (width 0 :type real :read-only t)
  (style-context nil :read-only t))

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
  (let* ((paragraphs (%paragraphs (doc:node-children node)))
         (lines '())
         (y 0.0)
         (width 0.0))
    (multiple-value-bind (indent before after background)
        (%block-style (doc:node-block-kind node))
      (incf y (+ before indent))
      (dolist (paragraph paragraphs)
      (dolist (line (typeset-paragraph
                     paragraph
                     (typeset-context-metrics context)
                     (typeset-context-width context)
                     :style-context (typeset-context-style-context context)))
        (push (%clone-line line y) lines)
        (incf y (line-box-height line))
        (setf width (max width (line-box-width line)))))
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

(defun %style (context node)
  (let ((fn (typeset-context-style-context context)))
    (and fn (funcall fn node))))

(defun %make-text-box (metrics style start end string node-index)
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
       :width (if advances x width)
       :height ascent
       :depth descent
       :offsets offsets
       :node-index node-index
       :start start
       :end end))))

(defun %text-boxes (node metrics style node-index)
  (let* ((text (doc:node-text node))
         (length (length text))
         (boxes '())
         (start 0)
         (index 0))
    (labels ((emit (end)
               (when (< start end)
                 (push (%make-text-box metrics style start end
                                       (subseq text start end) node-index)
                       boxes))
               (setf start end))
             (space-char-p (character)
               (member character '(#\Space #\Tab #\Newline))))
      (loop while (< index length)
            do (let ((character (char text index)))
                 (cond
                   ((space-char-p character)
                    (emit index)
                    (let ((end (or (position-if-not #'space-char-p text
                                                    :start index)
                                   length)))
                      (emit end)
                      (setf index end)))
                   ((%cjk-char-p character)
                    (when (> index start) (emit index))
                    (incf index))
                   (t (incf index)))))
      (emit length))
    (nreverse boxes)))

(defun %boxes-for-nodes (nodes context &key (base-index 0))
  (let ((boxes '()))
    (loop for node in nodes
          for node-index from base-index
          do (case (doc:node-kind node)
               (:text
                (dolist (box (%text-boxes node
                                          (typeset-context-metrics context)
                                          (%style context node)
                                          node-index))
                  (push box boxes)))
               (:inline-object
                (push (typeset-node node context) boxes))
               (t
                (error "段落里出现 ~s 节点。" (doc:node-kind node)))))
    (nreverse boxes)))

(defun %split-wide-text-box (box width metrics)
  "把超宽 text-box 按字符切到 WIDTH 内，返回盒列表。"
  (let ((string (text-box-string box))
        (results '()))
    (unless (plusp (length string))
      (return-from %split-wide-text-box (list box)))
    (let ((start 0)
          (current 0)
          (widths (text-box-offsets box)))
      (loop for index from 0 below (length string)
            for advance = (- (aref widths (1+ index)) (aref widths index))
            do (when (and (plusp current)
                          (> (+ current advance) width))
                 (push (%make-text-box
                        metrics (text-box-style box)
                        start index (subseq string start index)
                        (text-box-node-index box))
                       results)
                 (setf start index current 0))
               (incf current advance))
      (when (< start (length string))
        (push (%make-text-box
               metrics (text-box-style box)
               start (length string) (subseq string start)
               (text-box-node-index box))
              results)))
    (nreverse results)))

(defun %box-node-index (box)
  (if (text-box-p box) (text-box-node-index box) 0))

(defun %line-box (boxes)
  (let ((ascent 0.0)
        (descent 0.0)
        (width 0.0)
        (x 0.0))
    (dolist (box boxes)
      (setf (box-x box) x)
      (setf ascent (max ascent (box-height box))
            descent (max descent (box-depth box))
            width (+ width (box-width box)))
      (incf x (box-width box)))
    (make-line-box
     :boxes boxes
     :width width
     :height (+ ascent descent)
     :ascent ascent
     :descent descent
     :node-first (if boxes (%box-node-index (first boxes)) 0)
     :node-last (if boxes (%box-node-index (car (last boxes))) 0))))

(defun %whitespace-box-p (box)
  (and (text-box-p box)
       (plusp (length (text-box-string box)))
       (every (lambda (character)
                (member character '(#\Space #\Tab #\Newline)))
              (text-box-string box))))

(defun %trim-trailing-whitespace (boxes)
  (let ((reversed (nreverse boxes)))
    (loop while (and reversed (%whitespace-box-p (first reversed)))
          do (pop reversed))
    (nreverse reversed)))

(defun %wrap-boxes (boxes width metrics)
  "贪心断行；单个 text-box 超宽时按字符拆。行首/行尾空白不进盒。"
  (let ((lines '())
        (current '())
        (current-width 0.0))
    (labels ((flush ()
               (let ((items (%trim-trailing-whitespace (nreverse current))))
                 (when items
                   (push (%line-box items) lines)))
               (setf current '() current-width 0.0))
             (add (box)
               (cond ((and (null current) (%whitespace-box-p box))
                      nil)
                     ((and (> (box-width box) width)
                           (not (text-box-p box)))
                      ;; 对象宽于整行：独占一行，不拆对象。
                      (flush)
                      (push box current)
                      (flush))
                     ((> (box-width box) width)
                      (flush)
                      (dolist (piece (%split-wide-text-box box width metrics))
                        (add piece)))
                     ((and current (> (+ current-width (box-width box)) width))
                      (flush)
                      (unless (%whitespace-box-p box)
                        (push box current)
                        (incf current-width (box-width box))))
                     (t
                      (push box current)
                      (incf current-width (box-width box))))))
      (dolist (box boxes) (add box))
      (flush))
    (nreverse lines)))

(defun typeset-paragraph (nodes metrics width &key style-context (base-index 0))
  "把一段节点排成 line-box 列表。BASE-INDEX 是这段首节点在整个 document 里的下标。"
  (let* ((context (make-typeset-context :metrics metrics :width width
                                        :style-context style-context))
         (boxes (%boxes-for-nodes nodes context :base-index base-index)))
    (%wrap-boxes boxes width metrics)))

(defun %paragraphs (nodes)
  (let ((paragraphs '())
        (current '()))
    (labels ((flush ()
               (when current
                 (push (nreverse current) paragraphs)
                 (setf current '()))))
      (dolist (node nodes)
        (case (doc:node-kind node)
          (:line-break (flush))
          (:block (flush) (push (list node) paragraphs))
          (t (push node current))))
      (flush))
    (nreverse paragraphs)))

(defun %paragraph-key (width style-context nodes)
  (list width style-context nodes))

(defun %clone-line (line y)
  (let ((x 0.0))
    (dolist (box (line-box-boxes line))
      (setf (box-x box) x)
      (incf x (box-width box))))
  (make-line-box
   :boxes (line-box-boxes line)
   :width (line-box-width line)
   :height (line-box-height line)
   :ascent (line-box-ascent line)
   :descent (line-box-descent line)
   :node-first (line-box-node-first line)
   :node-last (line-box-node-last line)
   :y y))

(defun %typeset-document (document metrics width style-context old)
  (let* ((nodes (doc:document-nodes document))
         (paragraphs (%paragraphs nodes))
         (node-indices (make-hash-table :test #'eq))
         (old-cache (and old (layout-paragraph-cache old)))
         (new-cache (make-hash-table :test #'equal))
         (lines '())
         (y 0.0)
         (max-width 0.0))
    (loop for node in nodes
          for i from 0
          do (setf (gethash node node-indices) i))
    (dolist (paragraph paragraphs)
      (let* ((key (%paragraph-key width style-context paragraph))
             (cached (and old-cache (gethash key old-cache)))
             (base (gethash (first paragraph) node-indices 0))
             (paragraph-lines
               (or cached
                   (if (and (= (length paragraph) 1)
                            (eq (doc:node-kind (first paragraph)) :block))
                       (let* ((context (make-typeset-context
                                       :metrics metrics :width width
                                       :style-context style-context))
                              (box (typeset-node (first paragraph) context)))
                         (list (make-line-box
                                :boxes (list box)
                                :width (box-width box)
                                :height (+ (box-height box) (box-depth box))
                                :ascent (box-height box)
                                :descent (box-depth box))))
                       (typeset-paragraph paragraph metrics width
                                         :style-context style-context
                                         :base-index base)))))
        (setf (gethash key new-cache) paragraph-lines)
        (dolist (line paragraph-lines)
          (let ((cloned (%clone-line line y)))
            (push cloned lines)
            (incf y (line-box-height line))
            (setf max-width (max max-width (line-box-width line)))))))
    (let* ((line-vector (coerce (nreverse lines) 'vector))
           (index (make-array (length line-vector))))
      (loop for line across line-vector
            for i from 0
            do (setf (aref index i) (line-box-y line)))
      (make-layout :lines line-vector
                   :flows (vector line-vector)
                   :index index
                   :width max-width
                   :height y
                   :paragraph-cache new-cache))))

(defun typeset-document (document metrics &key (width 800) style-context
                                               from-node)
  "排 DOCUMENT；同 document/revision/宽度/度量/样式函数返回同一个 layout。"
  (declare (ignore from-node))
  (let* ((key (list (doc:document-revision document) width metrics style-context))
         (old (gethash document *layouts*)))
    (if (and old (equal key (layout-cache-key old)))
        old
        (let ((layout (%typeset-document document metrics width style-context old)))
          (setf (layout-cache-key layout) key
                (layout-version layout) (if old (1+ (layout-version old)) 1)
                (gethash document *layouts*) layout)
          layout))))

(defun layout-invalidate (layout &optional from-node to-node)
  "丢掉 LAYOUT 的段落缓存；FROM/TO 预留给后续按节点失效。"
  (declare (ignore from-node to-node))
  (clrhash (layout-paragraph-cache layout))
  (setf (layout-version layout) (1+ (layout-version layout)))
  layout)

(defun layout-invalidate-all ()
  (clrhash *layouts*)
  nil)
