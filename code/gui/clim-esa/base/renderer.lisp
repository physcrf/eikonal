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
  (or context-value (getf (doc:node-attributes node) key)))

;;; 属性 → 样式/墨色的翻译也是 **typeset** 要用的：TYPESET-DOCUMENT 在量每一段之前
;;; 会先问 style-context，所以标题字号、等宽宽度这些几何也才对。规则留在这一处，
;;; 直接渲染器和 typeset 渲染器就不会再各长一套。

(defun text-attributes-text-style (attributes context stream)
  "Translate a text-run's :BOLD / :ITALIC / :CODE / :IMAGE / heading attributes
into a CLIM text style; fall back to CONTEXT, then the stream style.

ATTRIBUTES is the merged plist (node + annotation), so callers that already
have it do not need to build a node."
  (let* ((base (or (getf attributes :text-style)
                   (eikonal.editor.base:render-context-text-style context)
                   (eikonal.clim:medium-text-style stream)))
         ;; 表头单元格用背景色 + 粗体区分；粗体是**显示样式**，不写进节点属性，
         ;; 否则 `TREE-INLINE-MARKDOWN` 会把表头重建成 `**a**`，编辑表格时污染源码。
         (bold (or (getf attributes :bold)
                   (getf attributes :table-header)))
         (italic (getf attributes :italic))
         (code (getf attributes :code))
         (image (getf attributes :image))
         (heading (getf attributes :heading-level))
         (size (eikonal.clim:text-style-size base))
         (heading-size
           (and heading (numberp size)
                (round (* size
                          ;; 标题只比正文**大一点**：1.6/1.45 那种在对话区里一格就比正文
                          ;; 高出一半，`## 原因` 这种小标题看着像大标题（用户 2026-11-03 要
                          ;; 求调小）。
                          (case heading
                            (1 1.18) (2 1.08) (3 1.04)
                            (4 1.02) (5 1.01) (t 1.0)))))))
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

(defun text-attributes-ink (attributes context)
  "A text-run's :INK wins, then the context; a :LINK run without explicit ink
uses link blue."
  (or (getf attributes :ink)
      (eikonal.editor.base:render-context-ink context)
      (and (getf attributes :link)
           (or (with-noted-errors () (theme:face-ink :link :foreground nil))
               eikonal.clim:+blue+))))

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
                      width ascent descent strikethrough underline
                      background-radius background-inset)
  "在 STREAM 上画 TEXT：左缘 X、基线 BASELINE，先填底色再写字，最后按需记一条
presentation。回答 (values 宽 ascent descent)。

WIDTH / ASCENT / DESCENT 可给调用方已经量好的值（编辑区的 segment 与 typeset
的 text-box 都有），省掉每帧重量一次；不给就现场量。

UNDERLINE 在基线下画一条与文字同色的线（链接文字由 :LINK 属性自动打开）。

BACKGROUND-RADIUS / BACKGROUND-INSET 只给行内代码 chip 用：chip 比整行文字矮一点、
四角圆一点，否则等宽字体的 ascent/descent 顶满行高，两行代码的灰底会贴在一起。"
  (multiple-value-bind (width ascent descent)
      (if (and width ascent descent)
          (values width ascent descent)
          (text-render-metrics text stream text-style))
    (when background-ink
      (let* ((top (+ (- baseline ascent) (or background-inset 0)))
             (bottom (- (+ baseline descent) (or background-inset 0)))
             (radius (and background-radius
                          (plusp background-radius)
                          background-radius
                          (<= (* 2 background-radius) (- bottom top))
                          (<= (* 2 background-radius) width)
                          background-radius)))
        (if radius
            (eikonal.clim.extensions:draw-rounded-rectangle*
             stream x top (+ x width) bottom
             :radius radius :filled t :ink background-ink)
            (eikonal.clim:draw-rectangle* stream
                                          x top (+ x width) bottom
                                          :filled t :ink background-ink))))
    (eikonal.clim:with-drawing-options (stream :text-style (or text-style
                                                               (eikonal.clim:medium-text-style stream)))
      (if ink
          (eikonal.clim:with-drawing-options (stream :ink ink)
            (eikonal.clim:draw-text* stream text x baseline))
          (eikonal.clim:draw-text* stream text x baseline)))
    (when underline
      (let ((line-y (+ baseline (max 1 (round (max 1 descent) 4)))))
        (if ink
            (eikonal.clim:with-drawing-options (stream :ink ink)
              (eikonal.clim:draw-line* stream x line-y (+ x width) line-y))
            (eikonal.clim:draw-line* stream x line-y (+ x width) line-y))))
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

(defmethod node-metrics ((node doc:text-run) stream context)
  (text-render-metrics (doc:node-text node) stream
                       (content-text-style node context stream)))

(defun text-attributes-underline-p (attributes)
  "ATTRIBUTES 是否要画下划线：显式 :UNDERLINE，或链接文字（:LINK）。"
  (or (getf attributes :underline) (and (getf attributes :link) t)))

(defmethod render-node ((node doc:text-run) stream context x baseline)
  (render-text stream (doc:node-text node) x baseline
               :text-style (content-text-style node context stream)
               :ink (content-ink node context)
               :background-ink (%node-attribute node :background-ink
                                                (render-context-background-ink context))
               :presentation (%node-attribute node :presentation
                                              (render-context-presentation context))
               :strikethrough (%node-attribute node :strikethrough
                                               (render-context-strikethrough context))
               :underline (text-attributes-underline-p
                           (doc:node-attributes node))))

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
