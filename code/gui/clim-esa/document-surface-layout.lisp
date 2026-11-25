;;; 布局缓存：typeset metrics、annotation key、layout 与内容高度。
;;; pane 类见 DOCUMENT-SURFACE.LISP。
(cl:in-package #:eikonal.editor.base)

(defun document-surface-default-paragraph-style (nodes width)
  "默认段落样式：DISPLAY 行内对象（公式）单独一段并居中。

   TYPESET-DOCUMENT 已经把 display 对象切成独立段；这里只给那一段指定居中和
   可用宽度。普通段落返回 NIL，继续走全局左对齐。"
  (when (and (= (length nodes) 1)
             (eq (doc:node-kind (first nodes)) :inline-object)
             (eikonal.typesetting:typeset-display-object-p
              (doc:node-object (first nodes))))
    (list :align :center :align-width width)))

;;; ---------------------------------------------------------------------------
;;; 布局缓存
;;; ---------------------------------------------------------------------------

(defun document-surface-invalidate-layout (pane &key keep-metrics)
  "丢掉 PANE 的版面缓存；下一次 display / 命中测试重新量。

KEEP-METRICS 给“行内对象内容变了、正文字体/字号没变”的编辑用：版面对象要重建
（行高/换行可能变），但字符度量（TYPESET-METRICS）可以留着。公式每键都走这条路，
丢度量会让整页的字符宽度重新问一遍 CLIM。

重建不等于全排：TYPESET-DOCUMENT 的段落缓存按节点/对象编辑指纹复用，只有被改对象
的段落重排。500 段文档（含一个公式）headless 热排约 0.6ms/键。"
  (setf (document-surface-pane-layout pane) nil
        (slot-value pane 'layout-document) nil
        (slot-value pane 'layout-revision) :none
        (slot-value pane 'layout-epoch) :none
        (slot-value pane 'layout-width) :none
        (slot-value pane 'layout-annotation-count) :none
        (slot-value pane 'layout-typeset-p) nil
        (slot-value pane 'layout-line-break) :none
        (slot-value pane 'layout-justify) :none
        (slot-value pane 'layout-cjk-spacing) :none
        (slot-value pane 'layout-hidden-key) :none)
  ;; 度量缓存也一起丢：字号/字体/主题变了，旧的 metrics 对象会一直量回旧值。
  ;; 只改行内对象内容时 KEEP-METRICS 把它留下。
  (unless keep-metrics
    (setf (slot-value pane 'typeset-metrics) nil))
  ;; 版面重排/换 session 后旧动画链作废；下一次显示重新登记并排时钟。
  (incf (document-surface-animation-generation pane))
  (setf (document-surface-animation-pending-p pane) nil
        (document-surface-animation-objects pane) nil)
  pane)

(defun document-surface-typeset-metrics (pane)
  (or (slot-value pane 'typeset-metrics)
      (setf (slot-value pane 'typeset-metrics) (make-clim-metrics pane))))

;;; ---------------------------------------------------------------------------
;;; 文字样式：typeset 也要按节点属性量字
;;; ---------------------------------------------------------------------------
;;;
;;; 以前 TYPESET-DOCUMENT 不带 STYLE-CONTEXT，text-box 的 style 全是 NIL：粗体/斜体/
;;; 行内代码/标题都按正文字体量、按正文字体画，只有行内对象（链接/公式/图片）自带
;;; 样式。于是 document 模型接手聊天转录之后，Markdown 一下子变回纯文本 —— 这正是
;;; 用户 2026-11-03 报的「换了 document 模型之后又变了」。这里把渲染器的属性→样式
;;; 规则接到 typeset 上，度量与绘制用同一套，标题的字号才真的进盒宽/行高。

(defvar *document-surface-style-stream* nil
  "量版面时 STYLE-CONTEXT 用的流；由 DOCUMENT-SURFACE-LAYOUT 动态绑定。

版面缓存按 metrics 对象区分（每个窗格一份，里面就是这条流），所以这个动态变量
不会让两个窗格的版面串味。")

(defparameter +code-block-line-height-ratio+ 0.78
  "代码块行高相对字体 ascent+descent 的倍数。

等宽字体的 ascent 把行距全吃进去（26pt 的 fix 字体 ascent≈26、descent=0），
同样字号下代码行看起来比正文松一大截。0.78 是下限：再低头部/带 descender 的行
会碰在一起（g/p/q 实测行间只剩 1px）。正文不动。")

(defvar *document-surface-style-base-context* nil
  "本次排版的基准 render-context（正文族/面 + 数字字号）。

每次段落都重建一遍没意义：STYLE-CONTEXT 会按空白/CJK 切成很多段调用，
一份上下文一次排版就够。")

(defun document-surface-base-text-style (stream)
  "正文的基准 text style：流的 medium 族/面 + 一个**数字**字号。

数字字号是标题缩放的前提（`TEXT-STYLE-SIZE` 给 :NORMAL 时算不出 1.6 倍），
所以 medium 的大小不是数字就退到 `*FONT-SIZE*`。"
  (let* ((medium (eikonal.clim:medium-text-style stream))
         (size (eikonal.clim:text-style-size medium))
         (size (if (numberp size) size *font-size*)))
    (eikonal.clim:make-text-style
     (eikonal.clim:text-style-family medium)
     (eikonal.clim:text-style-face medium)
     size)))

(defun document-surface-style-context (node start end attributes)
  "TYPESET 的 STYLE-CONTEXT：把合并后的 ATTRIBUTES 解成 :TEXT-STYLE / :INK。

NODE/START/END 只为签名保留；规则在 TEXT-ATTRIBUTES-TEXT-STYLE / -INK，和
直接渲染器（DRAW-DOCUMENT）共用，两条路不会再各长一套。"
  (declare (ignore node start end))
  (let* ((stream *document-surface-style-stream*)
         (context (or *document-surface-style-base-context*
                      (make-render-context
                       :text-style (document-surface-base-text-style stream))))
         (style (text-attributes-text-style attributes context stream))
         (line-metrics (and (getf attributes :code-block)
                            (with-noted-errors ()
                              (+ (eikonal.clim:text-style-ascent style stream)
                                 (eikonal.clim:text-style-descent style stream)))))
         ;; 行内代码铺一层很淡的底色：dsh web 的行内代码是 chip，不是只换等宽字体。
         ;; 块级代码不铺（它有自己的卡底色），否则卡片里再叠一层。
         (background (when (and (getf attributes :code)
                                (not (getf attributes :code-block)))
                       (with-noted-errors ()
                        (theme:face-ink :markdown-code-inline :background nil))))
         (line-height (and line-metrics
                           (plusp line-metrics)
                           (round (* line-metrics
                                     +code-block-line-height-ratio+)))))
    (list* :text-style style
           :ink (text-attributes-ink attributes context)
           :background-ink background
           :line-height line-height
           :underline (text-attributes-underline-p attributes)
           attributes)))

(defun %document-surface-annotation-key (document)
  "版面缓存用的注解指纹：位置变了就得重排（样式按 span 生效）。"
  (mapcar (lambda (annotation)
            (list (doc:document-position-index
                   (doc:annotation-start annotation))
                  (doc:document-position-offset
                   (doc:annotation-start annotation))
                  (doc:document-position-index
                   (doc:annotation-end annotation))
                  (doc:document-position-offset
                   (doc:annotation-end annotation))))
          (doc:document-annotations document)))

(defun document-surface-layout (pane)
  "PANE 的版面；document 身份 / revision / 宽度 / 注解指纹没变就复用上一次的。

版面量在内容原点（x = inset, y = 0）；滚动只改绘制原点，所以滚动一格不会重新排版。
document 身份也必须进缓存键：流式刷新会换一个 revision 仍为 0 的新 document，
只看 revision 会命中旧几何；注解决定样式，span 位置变了也要重排。
"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (section-numbering-p
           (and session
                (let ((mode (base:session-mode session)))
                  (and mode
                       (member :block.heading.numbered
                               (base:mode-document-capabilities mode)))))))
    (when document
      (let* ((revision (doc:document-revision document))
             (width (document-surface-wrap-width pane))
             (annotation-key (%document-surface-annotation-key document))
             (fold-state (and session (block-fold-state session)))
             ;; 缓存命中时只算折叠指纹，不扫整篇文档建隐藏表。
             (hidden-key (if fold-state
                             (block-fold-hidden-key fold-state)
                             "")))
        (let* ((old-layout (document-surface-pane-layout pane))
               (old-width (slot-value pane 'layout-width))
               (old-state (and session (base:session-view-state session)))
               (old-scroll (and old-state (base:view-state-scroll old-state)))
               (old-pane-height (and old-layout (document-surface-view-height pane)))
               (old-bottom-p
                 (and old-layout old-scroll old-pane-height
                      (>= old-scroll
                          (max 0 (- (document-surface-content-height-for old-layout)
                                    old-pane-height))))))
          (if (and old-layout
                 (eq document (slot-value pane 'layout-document))
                 (eql revision (slot-value pane 'layout-revision))
                 (eql (doc:document-edit-epoch document)
                      (slot-value pane 'layout-epoch))
                 (equal width (slot-value pane 'layout-width))
                 (equal annotation-key
                        (slot-value pane 'layout-annotation-count))
                 (eql *document-surface-line-break*
                      (slot-value pane 'layout-line-break))
                 (eql *document-surface-justify-p*
                      (slot-value pane 'layout-justify))
                 (eql *document-surface-cjk-spacing-p*
                      (slot-value pane 'layout-cjk-spacing))
                 (equal hidden-key
                        (slot-value pane 'layout-hidden-key)))
            (document-surface-pane-layout pane)
            (let* ((metrics (document-surface-typeset-metrics pane))
                   (stream (clim-metrics-stream metrics))
                   (*document-surface-style-stream* stream)
                   (*document-surface-style-base-context*
                     (make-render-context
                      :text-style (document-surface-base-text-style stream)))
                   (hidden-nodes nil)
                   (hidden-p nil)
                   (layout
                     (progn
                       (when fold-state
                         (multiple-value-setq (hidden-nodes hidden-key)
                           (block-fold-hidden-nodes document fold-state))
                         (when (plusp (hash-table-count hidden-nodes))
                           (setf hidden-p
                                 (lambda (node) (gethash node hidden-nodes)))))
                     (let ((eikonal.typesetting:*typeset-hidden-node-p* hidden-p)
                           (eikonal.typesetting:*typeset-hidden-key* hidden-key)
                           (eikonal.typesetting:*typeset-section-numbers-p*
                             section-numbering-p))
                       (eikonal.typesetting:typeset-document
                        document
                        metrics
                        :width (or width 800)
                        :style-context #'document-surface-style-context
                        :line-break *document-surface-line-break*
                        :justify *document-surface-justify-p*
                        :cjk-spacing *document-surface-cjk-spacing-p*
                        :paragraph-style (document-surface-paragraph-style pane))))))
              (setf (document-surface-pane-layout pane) layout
                    ;; 文档/宽度/注解变了：旧的软换行边界可能已经不在，别把上一版的
                    ;; 「下一行行首」一侧带过来（编辑后光标应回到默认的上一行行尾）。
                    (document-surface-caret-affinity pane) nil
                    (slot-value pane 'layout-document) document
                    (slot-value pane 'layout-revision) revision
                    (slot-value pane 'layout-epoch)
                    (doc:document-edit-epoch document)
                    (slot-value pane 'layout-width) width
                    (slot-value pane 'layout-typeset-p) t
                    (slot-value pane 'layout-annotation-count) annotation-key
                    (slot-value pane 'layout-line-break)
                    *document-surface-line-break*
                    (slot-value pane 'layout-justify)
                    *document-surface-justify-p*
                    (slot-value pane 'layout-cjk-spacing)
                    *document-surface-cjk-spacing-p*
                    (slot-value pane 'layout-hidden-key) hidden-key)
              ;; The chat column opening/closing changes the editor width and can
              ;; make the reflowed page taller.  If the old view was already at
              ;; the bottom, keep the physical bottom anchored instead of leaving
              ;; the absolute scroll offset halfway up the new page (user
              ;; 2026-11-25: opening the panel changed the visible page end).
              (when (and old-bottom-p old-state
                         (not (equal width old-width)))
                (let ((pane-height (document-surface-view-height pane)))
                  (setf (base:view-state-scroll old-state)
                        (max 0 (- (document-surface-content-height-for layout)
                                  pane-height)))))
              layout)))))))

(defun document-surface-content-height-for (layout)
  (+ (eikonal.typesetting:layout-height layout)
     (* 2 (document-surface-content-origin-x))))

