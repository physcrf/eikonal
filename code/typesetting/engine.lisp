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

(defparameter *cjk-latin-spacing* 4.0
  "CJK 与拉丁字母/数字之间的间距（像素）；:CJK-SPACING T 时生效。")

(defun %latin-char-p (character)
  (and (not (%cjk-char-p character))
       (or (alpha-char-p character)
           (digit-char-p character))))

(defun %cjk-latin-boundary-p (left right)
  "LEFT 的末字符与 RIGHT 的首字符是不是 CJK <-> 拉丁/数字的边界。"
  (and (text-box-p left)
       (text-box-p right)
       (plusp (length (text-box-string left)))
       (plusp (length (text-box-string right)))
       (let ((a (char (text-box-string left)
                      (1- (length (text-box-string left)))))
             (b (char (text-box-string right) 0)))
         (or (and (%cjk-char-p a) (%latin-char-p b))
             (and (%latin-char-p a) (%cjk-char-p b))))))

(defun %split-cjk-latin-box (box)
  "把 text-box 按 CJK <-> 拉丁/数字边界切成若干盒（宽度按原 offsets）。"
  (let* ((string (text-box-string box))
         (offsets (text-box-offsets box))
         (length (length string))
         (start 0)
         (result '()))
    (labels ((emit (end)
               (when (< start end)
                 (let* ((base (aref offsets start))
                        (width (- (aref offsets end) base)))
                   (push (make-text-box
                          :string (subseq string start end)
                          :style (text-box-style box)
                          :context (text-box-context box)
                          :ink (text-box-ink box)
                          :width width
                          :height (box-height box)
                          :depth (box-depth box)
                          :offsets (map 'vector (lambda (x) (- x base))
                                        (subseq offsets start (1+ end)))
                          :node-index (text-box-node-index box)
                          :start (+ (text-box-start box) start)
                          :end (+ (text-box-start box) end))
                         result)))))
      (loop for index from 1 below length
            do (let ((a (char string (1- index)))
                     (b (char string index)))
                 (when (or (and (%cjk-char-p a) (%latin-char-p b))
                           (and (%latin-char-p a) (%cjk-char-p b)))
                   (emit index)
                   (setf start index))))
      (emit length))
    (nreverse result)))

(defun %insert-cjk-latin-spaces (boxes)
  "把 CJK/拉丁混排的 text-box 切开，并在 CJK <-> 拉丁/数字交界插零字符间距盒。"
  (let ((result '()))
    (flet ((add (piece)
             (when (and result (%cjk-latin-boundary-p (first result) piece))
               (push (make-text-box :string "" :width *cjk-latin-spacing*
                                    :offsets (vector 0.0))
                     result))
             (push piece result)))
      (dolist (box boxes)
        (if (and (text-box-p box) (plusp (length (text-box-string box))))
            (dolist (piece (%split-cjk-latin-box box))
              (add piece))
            (add box))))
    (nreverse result)))

(defun %boxes-for-nodes (nodes context &key (base-index 0))
  (let ((boxes '()))
    (loop for node in nodes
          for node-index from base-index
          do (case (doc:node-kind node)
               (:text
                (dolist (box (%text-boxes
                              node
                              (typeset-context-metrics context)
                              context
                              node-index
                              (and (typeset-context-boundaries context)
                                   (gethash node-index
                                            (typeset-context-boundaries context)))))
                  (push box boxes)))
               (:inline-object
                (let ((box (typeset-node node context)))
                  ;; 对象盒也记住节点下标：命中/选区不再按对象身份反查（同一对象可挂多个节点）。
                  (setf (box-node-index box) node-index)
                  (push box boxes)))
               (t
                (error "段落里出现 ~s 节点。" (doc:node-kind node)))))
    (let ((boxes (nreverse boxes)))
      (if (typeset-context-cjk-spacing context)
          (%insert-cjk-latin-spaces boxes)
          boxes))))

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
                        (text-box-node-index box)
                        (text-box-context box))
                       results)
                 (setf start index current 0))
               (incf current advance))
      (when (< start (length string))
        (push (%make-text-box
               metrics (text-box-style box)
               start (length string) (subseq string start)
               (text-box-node-index box)
               (text-box-context box))
              results)))
    (nreverse results)))

(defun %box-node-index (box)
  (cond ((text-box-p box) (text-box-node-index box))
        ((minusp (box-node-index box)) 0)
        (t (box-node-index box))))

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

(defun %cjk-text-box-p (box)
  (and (text-box-p box)
       (plusp (length (text-box-string box)))
       (%cjk-char-p (char (text-box-string box)
                          (1- (length (text-box-string box)))))))

(defun %breakpoint-p (boxes index)
  "boxes[0..index) 之后能不能断行。"
  (let* ((count (length boxes))
         (before (and (plusp index) (nth (1- index) boxes)))
         (after (and (< index count) (nth index boxes))))
    (cond
      ((or (zerop index) (= index count)) t)
      ((or (%whitespace-box-p before) (%whitespace-box-p after)) t)
      ((or (%cjk-text-box-p before)
           (and (text-box-p after)
                (plusp (length (text-box-string after)))
                (%cjk-char-p (char (text-box-string after) 0)))) t)
      ((or (and before (not (text-box-p before)))
           (and after (not (text-box-p after)))) t)
      (t nil))))

(defun %trimmed-slack (boxes start end width)
  "从 START 到 END 的行：去掉首尾空白后的内容宽与余量。"
  (let ((first start)
        (last end))
    (loop while (and (< first last) (%whitespace-box-p (nth first boxes)))
          do (incf first))
    (loop while (and (< first last) (%whitespace-box-p (nth (1- last) boxes)))
          do (decf last))
    (let ((used (loop for index from first below last
                      sum (box-width (nth index boxes)))))
      (values (- width used) first last))))

(defun %optimal-break-lines (boxes width metrics)
  "Knuth-Plass 风格断行：在合法断点里最小化行尾余量的平方和。

只处理左对齐（ragging）的坏度；两端对齐/连字符以后再说。盒数或断点太多时
退回贪心（%WRAP-BOXES），避免 O(n²) 的 DP 拖慢长段落。"
  (let* ((count (length boxes))
         (breakpoints (loop for index from 0 to count
                            when (%breakpoint-p boxes index)
                              collect index))
         (positions (coerce breakpoints 'vector))
         (node-count (length positions)))
    (if (or (> node-count 1500)
            (some (lambda (box) (> (box-width box) width)) boxes))
        (%wrap-boxes boxes width metrics)
        (let ((best (make-array node-count
                                :initial-element most-positive-double-float))
              (previous (make-array node-count :initial-element nil)))
          (setf (aref best 0) 0.0)
          (loop for b from 1 below node-count
                for end = (aref positions b)
                do (loop for a below b
                         for start = (aref positions a)
                         when (< (aref best a) most-positive-double-float)
                           do (multiple-value-bind (slack first last)
                                  (%trimmed-slack boxes start end width)
                                (when (and (>= slack 0) (< first last))
                                  (let ((cost (+ (aref best a)
                                                 (* slack slack))))
                                    (when (< cost (aref best b))
                                      (setf (aref best b) cost
                                            (aref previous b) a)))))))
          (let ((lines '())
                (index (1- node-count)))
            (loop while (and (> index 0) (aref previous index))
                  do (let* ((a (aref previous index))
                            (start (aref positions a))
                            (end (aref positions index)))
                       (multiple-value-bind (slack first last)
                           (%trimmed-slack boxes start end width)
                         (declare (ignore slack))
                         (push (%line-box (subseq boxes first last)) lines))
                       (setf index a)))
            (or lines (%wrap-boxes boxes width metrics)))))))

(defun typeset-paragraph (nodes metrics width &key style-context annotations
                                                   boundaries (base-index 0)
                                                   (line-break :greedy)
                                                   justify cjk-spacing)
  "把一段节点排成 line-box 列表。BASE-INDEX 是这段首节点在整个 document 里的下标。

LINE-BREAK 是 :GREEDY（默认）或 :OPTIMAL；后者用 %OPTIMAL-BREAK-LINES。"
  (let* ((context (make-typeset-context :metrics metrics :width width
                                        :style-context style-context
                                        :annotations annotations
                                        :boundaries boundaries
                                        :line-break line-break
                                        :justify justify
                                        :cjk-spacing cjk-spacing))
         (boxes (%boxes-for-nodes nodes context :base-index base-index)))
    (if (eq line-break :optimal)
        (%optimal-break-lines boxes width metrics)
        (%wrap-boxes boxes width metrics))))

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

(defun %paragraph-key (width style-context nodes base line-break justify cjk-spacing)
  "段落缓存键：宽度/样式/节点/段首下标之外，断行与间距开关也必须算进去。

BASE 是这段首节点在**整个 document** 里的下标。少了它，在上方插入节点后段落内容
不变、下标整体后移，缓存里的行盒仍带旧 NODE-INDEX，光标/命中会错位。"
  (list width style-context nodes base line-break justify cjk-spacing))

(defun %clone-line (line y &optional justify-width)
  "复制一份按 Y 定位的行；JUSTIFY-WIDTH 给了就把空白拉开到该宽度（段末行别传）。"
  (let* ((boxes (line-box-boxes line))
         (natural (line-box-width line))
         (gaps (count-if #'%whitespace-box-p boxes)))
    (let ((x 0.0))
      (dolist (box boxes)
        (setf (box-x box) x)
        (incf x (box-width box))))
    ;; gaps 是**数**：0 在 CL 里是真值，光 `gaps` 挡不住除零（没有空白的行会
    ;; 崩在 (/ SLACK 0)）。
    (when (and justify-width (plusp gaps) (> justify-width natural))
      (let ((per (/ (- justify-width natural) gaps)))
        (loop with gap = 0
              for box in boxes
              do (when (plusp gap)
                   (incf (box-x box) (* per gap)))
                 (when (%whitespace-box-p box)
                   (incf gap)))))
    (make-line-box
   :boxes (line-box-boxes line)
   :width (line-box-width line)
   :height (line-box-height line)
   :ascent (line-box-ascent line)
   :descent (line-box-descent line)
   :node-first (line-box-node-first line)
   :node-last (line-box-node-last line)
   :y y)))

(defun %annotation-key (document)
  "版面缓存里的注解指纹：位置 + 属性。只扫注解，不展开每条注解覆盖的节点区间。"
  (mapcar (lambda (annotation)
            (list (doc:document-position-index (doc:annotation-start annotation))
                  (doc:document-position-offset (doc:annotation-start annotation))
                  (doc:document-position-index (doc:annotation-end annotation))
                  (doc:document-position-offset (doc:annotation-end annotation))
                  (doc:annotation-attributes annotation)))
          (doc:document-annotations document)))

(defun %annotation-tables (document)
  "回答 (values ANNOTATIONS BOUNDARIES)：节点→注解记录、节点→注解端点。"
  (let ((annotations (make-hash-table :test #'eql))
        (boundaries (make-hash-table :test #'eql)))
    (dolist (annotation (doc:document-annotations document))
      (let* ((start (doc:annotation-start annotation))
             (end (doc:annotation-end annotation))
             (si (doc:document-position-index start))
             (so (doc:document-position-offset start))
             (ei (doc:document-position-index end))
             (eo (doc:document-position-offset end)))
        (push so (gethash si boundaries))
        (push eo (gethash ei boundaries))
        (loop for index from si to ei
              do (push (list annotation si so ei eo)
                       (gethash index annotations)))))
    (values annotations boundaries)))

(defun %shift-line-x (line dx)
  "把一行的所有盒右移 DX（右对齐用；y 不变）。"
  (when (and dx (plusp dx))
    (dolist (box (line-box-boxes line))
      (incf (box-x box) dx))
    (incf (box-x line) dx))
  line)

(defun %typeset-document (document metrics width style-context line-break justify
                                  cjk-spacing annotations boundaries old
                                  paragraph-style)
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
    (let ((pending '())
          (pending-group :none)
          (pending-align :left)
          (pending-align-width width))
      (labels ((flush ()
                 ;; 同一 GROUP 的段落（聊天里是一条消息的所有行）一起右对齐：
                 ;; 每行左边缘对齐到「可用宽 - 这段最宽行」，不是逐行右对齐。
                 (when pending
                   (let ((group-lines (nreverse pending)))
                     (when (eq pending-align :right)
                       (let* ((natural (loop for line in group-lines
                                             maximize (line-box-width line)))
                              (dx (- pending-align-width natural)))
                         (dolist (line group-lines)
                           (%shift-line-x line dx))))
                     (dolist (line group-lines)
                       (push line lines)))
                   (setf pending '()
                         pending-group :none))))
        (dolist (paragraph paragraphs)
          (let* ((style (and paragraph-style
                             (funcall paragraph-style paragraph width)))
                 (group (getf style :group))
                 (wrap-width (or (getf style :width) width))
                 (before (or (getf style :before) 0)))
            ;; 组变了（或本来就不分组）先把上一组落下去。
            (when (or (null group)
                      (not (equal group pending-group)))
              (flush))
            (incf y before)
            (let* ((base (gethash (first paragraph) node-indices 0))
                   (key (%paragraph-key wrap-width style-context paragraph base
                                        line-break justify cjk-spacing))
                   (cached (and old-cache (gethash key old-cache)))
                   (paragraph-lines
                     (or cached
                         (if (and (= (length paragraph) 1)
                                  (eq (doc:node-kind (first paragraph)) :block))
                             (let* ((context (make-typeset-context
                                             :metrics metrics :width wrap-width
                                             :style-context style-context
                                             :annotations annotations
                                             :boundaries boundaries
                                             :line-break line-break
                                             :justify justify
                                             :cjk-spacing cjk-spacing))
                                    (box (typeset-node (first paragraph) context)))
                               (list (make-line-box
                                      :boxes (list box)
                                      :width (box-width box)
                                      :height (+ (box-height box) (box-depth box))
                                      :ascent (box-height box)
                                      :descent (box-depth box))))
                             (typeset-paragraph paragraph metrics wrap-width
                                               :style-context style-context
                                               :annotations annotations
                                               :boundaries boundaries
                                               :line-break line-break
                                               :justify justify
                                               :cjk-spacing cjk-spacing
                                               :base-index base)))))
              (setf (gethash key new-cache) paragraph-lines)
              (setf pending-group group
                    pending-align (getf style :align :left)
                    pending-align-width (or (getf style :align-width) width))
              (let ((count (length paragraph-lines))
                    (index 0))
                (dolist (line paragraph-lines)
                  (let ((cloned (%clone-line
                                 line y
                                 (and justify (< (incf index) count) wrap-width))))
                    (push cloned pending)
                    (incf y (line-box-height line))
                    (setf max-width (max max-width (line-box-width line))))))
              ;; 不分组（普通 document）每段自己结束，避免把全篇当一组。
              (unless group
                (flush))))
      (flush))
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
                   :paragraph-cache new-cache))))))

(defun typeset-document (document metrics &key (width 800) style-context
                                               (line-break :greedy) justify
                                               cjk-spacing from-node paragraph-style)
  "排 DOCUMENT；同 document/revision/宽度/度量/样式函数/注解位置/断行策略
返回同一个 layout。LINE-BREAK 是 :GREEDY（默认）或 :OPTIMAL。

PARAGRAPH-STYLE 是 `(lambda (nodes width) ...)`，返回这一段的
`(:width :align :align-width :group :before)` 或 NIL；聊天用它把用户消息按主题的
最大宽度右对齐、给消息之间留间距。不给就是原来的全局宽度/左对齐。"
  (declare (ignore from-node))
  (let* ((annotation-key (%annotation-key document))
         (key (list (doc:document-revision document) width metrics
                    style-context annotation-key line-break justify cjk-spacing
                    paragraph-style))
         (old (gethash document *layouts*)))
    (if (and old (equal key (layout-cache-key old)))
        old
        ;; 只有缓存不命中才把每条注解展开到覆盖的节点；命中时只付 O(注解数) 的指纹。
        (multiple-value-bind (annotations boundaries)
            (%annotation-tables document)
          (let ((layout (%typeset-document document metrics width style-context
                                           line-break justify cjk-spacing
                                           annotations boundaries old
                                           paragraph-style)))
            (setf (layout-cache-key layout) key
                  (layout-version layout) (if old (1+ (layout-version old)) 1)
                  (gethash document *layouts*) layout)
            layout)))))

(defun layout-invalidate (layout &optional from-node to-node)
  "丢掉 LAYOUT 的段落缓存；FROM/TO 预留给后续按节点失效。"
  (declare (ignore from-node to-node))
  (clrhash (layout-paragraph-cache layout))
  (setf (layout-version layout) (1+ (layout-version layout)))
  layout)

(defun layout-invalidate-all ()
  (clrhash *layouts*)
  nil)
