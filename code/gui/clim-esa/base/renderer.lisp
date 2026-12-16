;;; 节点渲染注册表：一个 document 节点怎么变成像素。
;;;
;;; 编辑区的 fundamental view 有自己的行布局（segment / row / line-layout），它画的是
;;; buffer 行里的 item；document 视图画的是节点。两者必须用**同一条**文本/对象绘制路径，
;;; 否则同一段富文本在编辑区和面板里会不一样。所以这里定义：
;;;
;;;   * `NODE-METRICS` / `RENDER-NODE`：按节点类型分派（core 提供 text-run、
;;;     line-break、inline-object、block；插件给新节点类加方法）；
;;;   * `RENDER-TEXT` / `RENDER-INLINE-OBJECT`：两者共用的绘制原语，编辑区的
;;;     DRAW-TEXT-SEGMENT 与 typeset 的 text-box 绘制也走它们。
;;;
;;; 整篇 document 现在由 `eikonal.typesetting` 排版（块、软换行、页面都在那里），
;;; 旧的 `DRAW-DOCUMENT` 直接绘制入口已随 T8 删除；这里保留节点 → 像素的原语与
;;; `NODE-METRICS` / `RENDER-NODE` 分派，供编辑区与对象绘制复用。
;;;
;;; 这里**不**缓存、不复制正文：每次绘制都通过 `DOCUMENT-NODES` 读节点，所以同一个
;;; document 可以在编辑区、聊天、帮助各画一份，正文只有一份。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 渲染上下文
;;; ---------------------------------------------------------------------------

(defun %node-attribute (node key context-value)
  "节点属性里的 KEY；上下文给了值就先用上下文。"
  (or context-value (getf (doc:node-attributes node) key)))

;;; 属性 → 样式/墨色的翻译也是 **typeset** 要用的：TYPESET-DOCUMENT 在量每一段之前
;;; 会先问 style-context，所以标题字号、等宽宽度这些几何也才对。规则留在这一处，
;;; 直接渲染器和 typeset 渲染器就不会再各长一套。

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

(defun render-inline-object (object stream x baseline ascent)
  "把 OBJECT 当行内对象画在 (X, BASELINE)。编辑区与 document 视图共用。"
  (present-inline-object object stream x baseline ascent))

(defun %text-run-script-rise (node context style)
  "正文 text-run 的 :SCRIPT 抬升；没有脚本或样式非数字时 0。"
  (eikonal.typesetting.clim:text-attributes-script-rise
   (doc:node-attributes node) style
   (render-context-text-style context)))

(defmethod node-metrics ((node doc:text-run) stream context)
  (let* ((style (content-text-style node context stream))
         (rise (%text-run-script-rise node context style)))
    (multiple-value-bind (width ascent descent)
        (text-render-metrics (doc:node-text node) stream style)
      (values width
              (max 0.0 (+ ascent rise))
              (max 0.0 (- descent rise))))))

(defmethod render-node ((node doc:text-run) stream context x baseline)
  (let* ((style (content-text-style node context stream))
         (rise (%text-run-script-rise node context style)))
    (render-text stream (doc:node-text node) x (- baseline rise)
               :text-style style
               :ink (content-ink node context)
               :background-ink (%node-attribute node :background-ink
                                                (render-context-background-ink context))
               :presentation (%node-attribute node :presentation
                                              (render-context-presentation context))
               :strikethrough (%node-attribute node :strikethrough
                                               (render-context-strikethrough context))
               :underline (text-attributes-underline-p
                           (doc:node-attributes node)))))

;;; 换行：只占位置，不画东西。真正的行推进由调用方（typeset 或视图）做。

(defmethod node-metrics ((node doc:line-break) stream context)
  (declare (ignore node stream context))
  (values 0 0 0))

(defmethod render-node ((node doc:line-break) stream context x baseline)
  (declare (ignore node stream context x baseline))
  nil)

;;; 行内对象：度量与绘制都交给既有的行内对象协议，公式/图片因此不需要新方法。

(defmethod node-metrics ((node doc:inline-object) stream context)
  (declare (ignore context))
  (inline-object-metrics (doc:node-object node) stream))

(defmethod render-node ((node doc:inline-object) stream context
                        x baseline)
  (declare (ignore context))
  (let ((object (doc:node-object node)))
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

(defmethod node-metrics ((node doc:block) stream context)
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
      (dolist (child (doc:node-children node))
        (if (eq (doc:node-kind child) :line-break)
            (finish-line)
            (multiple-value-bind (child-width child-ascent child-descent)
                (node-metrics child stream context)
              (incf line-width child-width)
              (setf line-ascent (max line-ascent child-ascent)
                    line-descent (max line-descent child-descent)
                    line-any t))))
      (when line-any (finish-line))
      (values max-width height 0))))

(defmethod render-node ((node doc:block) stream context x baseline)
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
                        (destructuring-bind (child child-width)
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
        (dolist (child (doc:node-children node))
          (if (eq (doc:node-kind child) :line-break)
              (progn (incf char-offset) (flush-line))
              (multiple-value-bind (child-width child-ascent child-descent)
                  (node-metrics child stream context)
                (let ((start char-offset))
                  (push (list child child-width child-ascent child-descent start)
                        line)
                  (incf char-offset
                        (max 1 (length (doc:node-plain-text child))))
                  (setf line-ascent (max line-ascent child-ascent)
                        line-descent (max line-descent child-descent)
                        line-any t)))))
        (when line-any (flush-line))
        (values width height 0)))))
