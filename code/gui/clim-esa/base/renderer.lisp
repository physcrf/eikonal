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

(defgeneric content-text-style (node context stream)
  (:documentation
   "Content text style for NODE.  The default is plain context style; the
core rich-text system specializes text-run to interpret :bold/:italic/:code/
:text-style/heading attributes.")
  (:method (node context stream)
    (declare (ignore node))
    (or (render-context-text-style context)
        (eikonal.clim:medium-text-style stream))))

(defgeneric content-ink (node context)
  (:documentation
   "Content ink for NODE.  Default is the context ink; rich-text specializes
text-run for :ink and link colors.")
  (:method (node context)
    (declare (ignore node))
    (render-context-ink context)))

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
都有），省掉每帧重量一次；不给就现场量。"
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
  "把 OBJECT 当行内对象画在 (X, BASELINE)。编辑区与 document 视图共用。"
  (present-inline-object object stream x baseline ascent))

(defmethod node-metrics ((node eikonal.document:text-run) stream context)
  (text-render-metrics (eikonal.document:node-text node) stream
                       (content-text-style node context stream)))

(defmethod render-node ((node eikonal.document:text-run) stream context x baseline)
  (render-text stream (eikonal.document:node-text node) x baseline
               :text-style (content-text-style node context stream)
               :ink (content-ink node context)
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

(defun draw-document (document stream &key (x 0) (y 0) annotations width)
  "把 DOCUMENT 画在 STREAM 上；几何由 LAYOUT-DOCUMENT（typeset）给出。"
  (let* ((layout (layout-document document stream :x x :y y
                                  :annotations annotations :width width))
         (boxes (document-layout-boxes layout))
         (text-boxes '())
         (block-boxes '()))
    (dolist (box boxes)
      (case (document-layout-box-kind box)
        (:text
         (let* ((context (document-layout-box-context box))
                (box-x (document-layout-box-x box))
                (box-y (document-layout-box-y box))
                (height (+ (document-layout-box-ascent box)
                           (document-layout-box-descent box))))
           (render-text stream (document-layout-box-text box)
                        box-x (+ box-y (document-layout-box-ascent box))
                        :text-style (render-context-text-style context)
                        :ink (render-context-ink context)
                        :background-ink (render-context-background-ink context)
                        :presentation (render-context-presentation context)
                        :strikethrough (render-context-strikethrough context)
                        :width (document-layout-box-width box)
                        :ascent (document-layout-box-ascent box)
                        :descent (document-layout-box-descent box))
           (push (list nil
                       (document-layout-box-start box)
                       (document-layout-box-end box)
                       box-x box-y
                       (document-layout-box-width box)
                       height nil
                       (document-layout-box-text box)
                       (render-context-link context))
                 text-boxes)))
        (:object
         (render-inline-object (document-layout-box-object box)
                               stream
                               (document-layout-box-x box)
                               (+ (document-layout-box-y box)
                                  (document-layout-box-ascent box))
                               (document-layout-box-ascent box)))
        (:block (push box block-boxes))))
    (values (document-layout-width layout)
            (document-layout-height layout)
            (nreverse block-boxes)
            (nreverse text-boxes))))
