;;; 节点渲染注册表：一个 document 节点怎么变成像素。
;;;
;;; 编辑区的 fundamental view 有自己的行布局（segment / row / line-layout），它画的是
;;; Cluffer 的 item；document 视图画的是节点。两者必须用**同一条**文本/对象绘制路径，
;;; 否则同一段富文本在编辑区和面板里会不一样。所以这里定义：
;;;
;;;   * `NODE-METRICS` / `RENDER-NODE`：按节点类型分派（core 提供 text-run、
;;;     line-break、inline-object、block；插件给新节点类加方法）；
;;;   * `RENDER-TEXT` / `RENDER-INLINE-OBJECT`：两者共用的绘制原语，编辑区的
;;;     DRAW-TEXT-SEGMENT 与 DRAW-LINE 也走它们；
;;;   * `DRAW-DOCUMENT`：把一个 document 从节点序列直接画到一个流上，注解按 span
;;;     解析成上下文（样式/颜色/底色/presentation）。
;;;
;;; 这里**不**缓存、不复制正文：每次绘制都通过 `DOCUMENT-NODES` 读节点，所以同一个
;;; document 可以在编辑区、聊天、帮助各画一份，正文只有一份。
;;;
;;; 还没有做的：块级节点的排版（block 的 metrics 有，DRAW-DOCUMENT 还不排它；
;;; 缓冲区里也还没有 block 节点）、软换行（编辑区有，document 视图还没有）。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 渲染上下文
;;; ---------------------------------------------------------------------------

(defvar *document-layout-texts* nil
  "When bound, block rendering pushes text-run boxes for hit testing.")
(defvar *document-layout-record-text-p* nil
  "True while DRAW-DOCUMENT wants text boxes.  A separate flag because
*DOCUMENT-LAYOUT-TEXTS* starts as NIL (the empty accumulator), which cannot
also mean \"recording is off\".")
(defvar *document-layout-message* nil
  "Top-level block index the current box belongs to (chat message index).")

(defstruct (render-context
             (:constructor make-render-context
                 (&key text-style ink background-ink presentation link
                       strikethrough)))
  "一次绘制里节点的属性。NIL 表示「用节点自己的属性，再不行用流/视图的默认值」。"
  (text-style nil)
  (ink nil)
  (background-ink nil)
  (presentation nil)
  (link nil)
  (strikethrough nil))

(defun render-context-attributes (context)
  "CONTEXT 作为属性表；给只认属性表的旧代码用。"
  (remove nil
          (list :text-style (render-context-text-style context)
                :ink (render-context-ink context)
                :background-ink (render-context-background-ink context)
                :presentation (render-context-presentation context)
                :link (render-context-link context)
                :strikethrough (render-context-strikethrough context))))

(defun %node-attribute (node key context-value)
  "节点属性里的 KEY；上下文给了值就先用上下文。"
  (or context-value (getf (eikonal.document:node-attributes node) key)))

(defun %node-text-style (node context stream)
  "节点/上下文的文字样式；节点属性里的 :BOLD / :ITALIC / :CODE 再叠一层。

document 层是 CLIM 无关的：MESSAGE-NODE 这类生产者只写 :BOLD T / :CODE T，由这里翻成
CLIM 的 family/face。显式的 :TEXT-STYLE 仍然是底。"
  (let* ((attributes (eikonal.document:node-attributes node))
         (base (or (%node-attribute node :text-style (render-context-text-style context))
                   (eikonal.clim:medium-text-style stream)))
         (bold (getf attributes :bold))
         (italic (getf attributes :italic))
         (code (getf attributes :code))
         (image (getf attributes :image))
         (heading (getf attributes :heading-level))
         (size (eikonal.clim:text-style-size base))
         (heading-size
           (and heading (numberp size)
                (round (* size
                          (case heading
                            (1 1.6) (2 1.45) (3 1.3)
                            (4 1.18) (5 1.08) (t 1.0)))))))
    (if (or bold italic code image heading)
        (eikonal.clim:make-text-style
         (if code :fix (eikonal.clim:text-style-family base))
         (cond ((and bold italic) :bold-italic)
               (bold :bold)
               (italic :italic)
               (image :italic)
               (heading :bold)
               (t (eikonal.clim:text-style-face base)))
         (or heading-size size))
        base)))

;;; ---------------------------------------------------------------------------
;;; 两种节点共用的绘制原语
;;; ---------------------------------------------------------------------------

(defun text-render-metrics (text stream text-style)
  "TEXT 用 TEXT-STYLE 的 (values 宽 ascent descent)。"
  (let ((style (or text-style (eikonal.clim:medium-text-style stream))))
    (eikonal.clim:with-drawing-options (stream :text-style style)
      (values (eikonal.clim:stream-string-width stream text)
              (eikonal.clim:text-style-ascent style stream)
              (eikonal.clim:text-style-descent style stream)))))

(defun render-text (stream text x baseline
                    &key text-style ink background-ink presentation
                      width ascent descent strikethrough)
  "在 STREAM 上画 TEXT：左缘 X、基线 BASELINE，先填底色再写字，最后按需记一条
presentation。回答 (values 宽 ascent descent)。

WIDTH / ASCENT / DESCENT 可给调用方已经量好的值（编辑区的 segment 与 DRAW-DOCUMENT
都有），省掉每帧重量一次；不给就现场量。

编辑区的文本 segment 与 document 的 text-run 都走这里 —— 这是「text-run renderer」
真正的那一份实现。"
  (multiple-value-bind (width ascent descent)
      (if (and width ascent descent)
          (values width ascent descent)
          (text-render-metrics text stream text-style))
    (when background-ink
      (eikonal.clim:draw-rectangle* stream
                                    x (- baseline ascent)
                                    (+ x width) (+ baseline descent)
                                    :filled t :ink background-ink))
    (eikonal.clim:with-drawing-options (stream :text-style (or text-style
                                                               (eikonal.clim:medium-text-style stream)))
      (if ink
          (eikonal.clim:with-drawing-options (stream :ink ink)
            (eikonal.clim:draw-text* stream text x baseline))
          (eikonal.clim:draw-text* stream text x baseline)))
    (when strikethrough
      (let ((line-y (- baseline (round ascent 2))))
        (if ink
            (eikonal.clim:with-drawing-options (stream :ink ink)
              (eikonal.clim:draw-line* stream x line-y (+ x width) line-y))
            (eikonal.clim:draw-line* stream x line-y (+ x width) line-y))))
    (when presentation
      (present-text-span presentation stream
                        x (- baseline ascent)
                        (+ x width) (+ baseline descent)))
    (values width ascent descent)))

(defun render-inline-object (object stream x baseline ascent)
  "把 OBJECT 当行内对象画在 (X, BASELINE)。编辑区与 document 视图共用。

PRESENT-INLINE-OBJECT 自己会先画、再记 presentation（见 INLINE-OBJECT.LISP）；
这里只是一层名字，让两条绘制路径在代码里看得出是同一个入口。"
  (present-inline-object object stream x baseline ascent))

;;; ---------------------------------------------------------------------------
;;; 节点协议
;;; ---------------------------------------------------------------------------

(defgeneric node-metrics (node stream context)
  (:documentation
   "NODE 在 STREAM 上、按 CONTEXT 绘制时的 (values 宽 ascent descent)。
ascent 在基线以上，descent 在基线以下。")
  (:method ((node t) stream context)
    (declare (ignore stream context))
    (error "没有 ~s 节点的度量方法（NODE-METRICS）。" (type-of node))))

(defgeneric render-node (node stream context x baseline)
  (:documentation
   "把 NODE 画在 STREAM 上：左缘 X、基线 BASELINE。回答 (values 宽 ascent descent)。
调用方负责按 NODE-METRICS 排位置；render-node 只画自己。")
  (:method ((node t) stream context x baseline)
    (declare (ignore stream context x baseline))
    (error "没有 ~s 节点的绘制方法（RENDER-NODE）。" (type-of node))))

;;; 文本 run：节点自己的属性是底，上下文（来自注解）覆盖它。

(defmethod node-metrics ((node eikonal.document:text-run) stream context)
  (text-render-metrics (eikonal.document:node-text node)
                       stream
                       (%node-text-style node context stream)))

(defun %node-ink (node context)
  "节点/上下文给的 ink；链接没有显式颜色时用蓝色。"
  (or (%node-attribute node :ink (render-context-ink context))
      (and (getf (eikonal.document:node-attributes node) :link)
           eikonal.clim:+blue+)))

(defmethod render-node ((node eikonal.document:text-run) stream context x baseline)
  (render-text stream (eikonal.document:node-text node) x baseline
               :text-style (%node-text-style node context stream)
               :ink (%node-ink node context)
               :background-ink (%node-attribute node :background-ink
                                                (render-context-background-ink context))
               :presentation (%node-attribute node :presentation
                                              (render-context-presentation context))
               :strikethrough (%node-attribute node :strikethrough
                                               (render-context-strikethrough context))))

;;; 换行：只占位置，不画东西。真正的行推进由调用方（DRAW-DOCUMENT 或视图）做。

(defmethod node-metrics ((node eikonal.document:line-break) stream context)
  (declare (ignore node stream context))
  (values 0 0 0))

(defmethod render-node ((node eikonal.document:line-break) stream context x baseline)
  (declare (ignore node stream context x baseline))
  nil)

;;; 行内对象：度量与绘制都交给既有的行内对象协议，公式/图片因此不需要新方法。

(defmethod node-metrics ((node eikonal.document:inline-object) stream context)
  (declare (ignore context))
  (inline-object-metrics (eikonal.document:node-object node) stream))

(defmethod render-node ((node eikonal.document:inline-object) stream context
                        x baseline)
  (declare (ignore context))
  (let ((object (eikonal.document:node-object node)))
    (multiple-value-bind (width ascent descent)
        (inline-object-metrics object stream)
      (declare (ignore width descent))
      (render-inline-object object stream x baseline ascent)
      (inline-object-metrics object stream))))

;;; 块：子节点按行排（行内横排，LINE-BREAK 换行）。

(defun %block-line-height (stream context)
  "块里空行的高度：取上下文/默认文字样式的一行。"
  (eikonal.clim:text-style-height
   (or (render-context-text-style context)
       (eikonal.clim:medium-text-style stream))
   stream))

(defmethod node-metrics ((node eikonal.document:block) stream context)
  "块的行内节点横排、LINE-BREAK 换行；宽取最宽行，高是各行 ascent+descent 之和。

空行（连续 LINE-BREAK、或块里只有 LINE-BREAK）按一行默认文字高度算。
"
  (let ((max-width 0)
        (height 0)
        (line-width 0)
        (line-ascent 0)
        (line-descent 0)
        (line-any nil))
    (labels ((finish-line ()
               (cond (line-any
                      (setf max-width (max max-width line-width))
                      (incf height (+ line-ascent line-descent)))
                     (t
                      (incf height (%block-line-height stream context))))
               (setf line-width 0
                     line-ascent 0
                     line-descent 0
                     line-any nil)))
      (dolist (child (eikonal.document:node-children node))
        (if (eq (eikonal.document:node-kind child) :line-break)
            (finish-line)
            (multiple-value-bind (child-width child-ascent child-descent)
                (node-metrics child stream context)
              (incf line-width child-width)
              (setf line-ascent (max line-ascent child-ascent)
                    line-descent (max line-descent child-descent)
                    line-any t))))
      (when line-any (finish-line))
      (values max-width height 0))))

(defmethod render-node ((node eikonal.document:block) stream context x baseline)
  (multiple-value-bind (width height)
      (node-metrics node stream context)
    (let ((top (- baseline height))
          (line '())
          (line-ascent 0)
          (line-descent 0)
          (line-any nil)
          (char-offset 0)
          (line-number 0))
      (labels ((flush-line ()
                 (cond
                   (line-any
                    (let ((line-baseline (+ top line-ascent))
                          (cursor-x x))
                      (dolist (item (reverse line))
                        (destructuring-bind (child child-width child-ascent
                                             child-descent child-offset)
                            item
                          (render-node child stream context cursor-x line-baseline)
                          (when (and *document-layout-record-text-p*
                                     *document-layout-message*
                                     (eq (eikonal.document:node-kind child) :text))
                            (push (list *document-layout-message*
                                        child-offset
                                        (+ child-offset
                                           (length (eikonal.document:node-text child)))
                                        cursor-x
                                        (- line-baseline child-ascent)
                                        child-width
                                        (+ child-ascent child-descent)
                                        line-number
                                        (eikonal.document:node-text child)
                                        (getf (eikonal.document:node-attributes
                                               child)
                                              :link))
                                  *document-layout-texts*))
                          (incf cursor-x child-width)))
                      (incf top (+ line-ascent line-descent))))
                   (t
                    (incf top (%block-line-height stream context))))
                 (setf line '()
                       line-ascent 0
                       line-descent 0
                       line-any nil)
                 (incf line-number)))
        (dolist (child (eikonal.document:node-children node))
          (if (eq (eikonal.document:node-kind child) :line-break)
              (progn (incf char-offset) (flush-line))
              (multiple-value-bind (child-width child-ascent child-descent)
                  (node-metrics child stream context)
                (let ((start char-offset))
                  (push (list child child-width child-ascent child-descent start)
                        line)
                  (incf char-offset
                        (max 1 (length (eikonal.document:node-plain-text child))))
                  (setf line-ascent (max line-ascent child-ascent)
                        line-descent (max line-descent child-descent)
                        line-any t)))))
        (when line-any (flush-line))
        (values width height 0)))))

;;; ---------------------------------------------------------------------------
;;; 从一个 document 直接画
;;; ---------------------------------------------------------------------------

(defun %run-breakpoints (node index annotations)
  "文本 run 里属性可能变化的偏移（升序，含 0 与长度）。"
  (let* ((length (length (eikonal.document:node-text node)))
         (points (list 0 length)))
    (dolist (annotation annotations)
      (let ((start-index (eikonal.document:document-position-index
                          (eikonal.document:annotation-start annotation)))
            (end-index (eikonal.document:document-position-index
                        (eikonal.document:annotation-end annotation))))
        ;; An annotation inside one node has START-INDEX = END-INDEX = INDEX;
        ;; the condition has to include that case, not only multi-node spans.
        (when (or (< index end-index)
                  (and (= start-index index) (= end-index index)))
          (let ((start-offset (if (= start-index index)
                                  (eikonal.document:document-position-offset
                                   (eikonal.document:annotation-start annotation))
                                  0))
                (end-offset (if (= end-index index)
                                (eikonal.document:document-position-offset
                                 (eikonal.document:annotation-end annotation))
                                length)))
            (push start-offset points)
            (push end-offset points)))))
    (sort (remove-duplicates
           (remove-if-not (lambda (offset) (<= 0 offset length)) points))
          #'<)))

(defun %render-context-at (node index offset annotations)
  "把节点属性与覆盖 (INDEX, OFFSET) 的注解属性合成一个 RENDER-CONTEXT。"
  (let ((attributes (eikonal.document:annotation-attributes-at
                     annotations
                     (eikonal.document:make-document-position index offset))))
    (make-render-context
     :text-style (or (getf attributes :text-style)
                     (getf (eikonal.document:node-attributes node) :text-style))
     :ink (or (getf attributes :ink)
              (getf (eikonal.document:node-attributes node) :ink)
              (and (getf (eikonal.document:node-attributes node) :link)
                   eikonal.clim:+blue+))
     :background-ink (or (getf attributes :background-ink)
                         (getf (eikonal.document:node-attributes node)
                               :background-ink))
     :presentation (or (getf attributes :presentation)
                       (getf (eikonal.document:node-attributes node)
                             :presentation))
     :link (getf (eikonal.document:node-attributes node) :link)
     :strikethrough (or (getf attributes :strikethrough)
                        (getf (eikonal.document:node-attributes node)
                              :strikethrough)))))

(defun %flush-document-line (stream items line-x line-top default-height)
  "Draw one line's ITEMS (in reverse) starting at LINE-X; answer (values 宽 新 line-top)。

先在 items 上量出这一行的 ascent/descent/宽，再从 line-top + ascent 的基线画，
所以不等高的文本与行内对象也排得对；空行按 DEFAULT-HEIGHT 占一行。"
  (let ((ascent 0)
        (descent 0)
        (width 0))
    (dolist (item items)
      (destructuring-bind (kind payload context item-width item-ascent item-descent)
          item
        (declare (ignore kind payload context))
        (setf ascent (max ascent item-ascent)
              descent (max descent item-descent)
              width (+ width item-width))))
    (when (null items)
      (setf ascent default-height))
    (let ((baseline (+ line-top ascent))
          (cursor-x line-x))
      (dolist (item (reverse items))
        (destructuring-bind (kind payload context item-width item-ascent item-descent)
            item
          (declare (ignore item-descent))
          (ecase kind
            (:text
             (render-text stream payload cursor-x baseline
                          :text-style (render-context-text-style context)
                          :ink (render-context-ink context)
                          :background-ink (render-context-background-ink context)
                          :presentation (render-context-presentation context)
                          :strikethrough (render-context-strikethrough context))
             (incf cursor-x item-width))
            (:object
             (render-inline-object payload stream cursor-x baseline item-ascent)
             (incf cursor-x item-width))))))
    (values width (+ line-top ascent descent))))

(defun draw-document (document stream &key (x 0) (y 0) annotations width)
  "把 DOCUMENT 画在 STREAM 上，左上角 (X, Y)；回答 (values 宽 高)。

WIDTH 给了就做软换行：文本按词断开，词比整行还宽时按字符断；行内对象尽量不拆，
放不下就换行。WIDTH 为 NIL 时一行到底（审计与旧的调用方式）。

ANNOTATIONS 缺省用 DOCUMENT 自己的注解；它们按节点位置解析成每一段的样式/颜色/
底色/presentation。文本 run 会在注解端点处切开，所以同一个 run 里可以有多段样式。

块级节点先封口当前行，再按自己的 METRICS/RENDER-NODE 整块占位（块内部的行由块自己
排，不受这里的 WIDTH 影响）。"
  (let* ((annotations (or annotations
                          (eikonal.document:document-annotations document)))
         (boxes '())
         (*document-layout-texts* '())
         (*document-layout-record-text-p* t)
         (default-style (eikonal.clim:medium-text-style stream))
         (default-height (eikonal.clim:text-style-height default-style stream))
         (line-items '())              ; 这一行待画的东西（倒序）
         (line-width 0)
         (line-x x)
         (line-top y)
         (max-width 0))
    (flet ((flush ()
             (multiple-value-bind (drawn-width new-top)
                 (%flush-document-line stream line-items line-x line-top
                                       default-height)
               (setf max-width (max max-width drawn-width)
                     line-top new-top
                     line-items '()
                     line-width 0))))
      (labels ((space-char-p (character)
                 (member character '(#\Space #\Tab) :test #'char=))
               (chunks (text)
                 "按「词 + 尾随空白」切 TEXT；开头的空白自己成一个 chunk。"
                 (let ((result '())
                       (length (length text)))
                   (loop with start = 0
                         while (< start length)
                         do (let* ((word-end (or (position-if #'space-char-p text
                                                              :start start)
                                                 length))
                                   (chunk-end (if (< word-end length)
                                                  (or (position-if-not
                                                       #'space-char-p text
                                                       :start word-end)
                                                      length)
                                                  length)))
                              (push (subseq text start chunk-end) result)
                              (setf start chunk-end)))
                   (nreverse result)))
               (push-item (text context item-width ascent descent)
                 (push (list :text text context item-width ascent descent)
                       line-items)
                 (incf line-width item-width))
               (push-chunk (chunk context)
                 (let* ((style (render-context-text-style context))
                        (chunk-width (nth-value
                                      0 (text-render-metrics chunk stream style))))
                   (cond ((<= (+ line-width chunk-width) width)
                          (multiple-value-bind (item-width ascent descent)
                              (text-render-metrics chunk stream style)
                            (push-item chunk context item-width ascent descent)))
                         ((and line-items (plusp line-width))
                          (flush)
                          (push-chunk chunk context))
                         (t
                          ;; 词比整行还宽：按字符断。
                          (loop for character across chunk
                                do (let ((piece (string character)))
                                     (multiple-value-bind
                                           (item-width ascent descent)
                                         (text-render-metrics piece stream style)
                                       (when (and line-items
                                                  (> (+ line-width item-width) width))
                                         (flush))
                                       (push-item piece context item-width
                                                  ascent descent))))))))
               (push-text (text context)
                 (let* ((style (render-context-text-style context))
                        (text-width (nth-value
                                     0 (text-render-metrics text stream style))))
                   (if (or (null width)
                           (<= (+ line-width text-width) width))
                       (multiple-value-bind (item-width ascent descent)
                           (text-render-metrics text stream style)
                         (push-item text context item-width ascent descent))
                       (dolist (chunk (chunks text))
                         (push-chunk chunk context))))))
        (loop for node in (eikonal.document:document-nodes document)
              for index from 0
              do (ecase (eikonal.document:node-kind node)
                   (:text
                    (let* ((text (eikonal.document:node-text node))
                           (breakpoints (%run-breakpoints node index annotations)))
                      (loop for (start end) on breakpoints
                            while end
                            do (let* ((segment (subseq text start end))
                                      (context (%render-context-at node index start
                                                                   annotations)))
                                 (push-text segment context)))))
                   (:line-break
                    (flush))
                   (:inline-object
                    (let ((object (eikonal.document:node-object node)))
                      (multiple-value-bind (object-width object-ascent object-descent)
                          (inline-object-metrics object stream)
                        (when (and width line-items
                                   (> (+ line-width object-width) width))
                          (flush))
                        (push (list :object object nil object-width
                                    object-ascent object-descent)
                              line-items)
                        (incf line-width object-width))))
                   (:block
                    (when line-items (flush))
                    (let ((context (%render-context-at node index 0 annotations)))
                      (multiple-value-bind (block-width block-ascent block-descent)
                          (node-metrics node stream context)
                        (declare (ignore block-descent))
                        (push (list index node line-x line-top
                                    block-width block-ascent)
                              boxes)
                        (let ((*document-layout-message* index))
                          (render-node node stream context line-x
                                       (+ line-top block-ascent)))
                        (setf max-width (max max-width block-width))
                        (incf line-top block-ascent))))))
        (flush)
        (values max-width (- line-top y) (nreverse boxes)
                (nreverse *document-layout-texts*))))))
