;;;; 文本样式解析与绘制原语（EX1.1 从 eikonal.editor.base 下沉）。
;;;;
;;;; `TEXT-ATTRIBUTES-TEXT-STYLE` / `TEXT-ATTRIBUTES-INK` 把文档属性翻译成
;;;; CLIM text style / ink；`RENDER-TEXT` 是编辑区、typeset 盒与导出层共用的
;;;; 唯一文本绘制原语。presentation 记录通过泛型钩子交给 GUI，导出层不记。
(cl:in-package #:eikonal.typesetting.clim)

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

(defvar *heading-scale* 1.0
  "标题字号比例的整体倍率；编辑器按外观设置 :HEADING-SCALE 绑定。")

(defvar *code-font-family* :fix
  "`:CODE' 文字 run 用哪个 family。默认 :FIX（文档的等宽族）；聊天窗格绑定成
  自己的族（:CHAT），否则聊天里的代码块会被拉回文档正文字体。")

(defparameter +script-size-ratio+ 0.7
  "正文上下标相对正文的字号比例（`TEXT-RUN` 的 `:SCRIPT` 属性）。")

(defparameter +script-super-rise+ 0.35
  "正文上标相对基线的抬升，按正文字号算（em）。")

(defparameter +script-sub-rise+ 0.15
  "正文下标相对基线的下沉，按正文字号算（em）。")

(defun text-attributes-text-style (attributes context stream)
  "Translate a text-run's :BOLD / :ITALIC / :CODE / :IMAGE / heading / :SCRIPT
attributes into a CLIM text style; fall back to CONTEXT, then the stream style.

ATTRIBUTES is the merged plist (node + annotation), so callers that already
have it do not need to build a node."
  (let* ((base (or (getf attributes :text-style)
                   (render-context-text-style context)
                   (clim:medium-text-style stream)))
         ;; 表头单元格用背景色 + 粗体区分；粗体是**显示样式**，不写进节点属性，
         ;; 否则 `TREE-INLINE-MARKDOWN` 会把表头重建成 `**a**`，编辑表格时污染源码。
         (bold (or (getf attributes :bold)
                   (getf attributes :table-header)))
         (italic (getf attributes :italic))
         (code (getf attributes :code))
         (image (getf attributes :image))
         (heading (getf attributes :heading-level))
         (size (clim:text-style-size base))
         (heading-size
           (and heading (numberp size)
                (round (* size *heading-scale*
                          ;; T2: a book/page uses the document ramp (1.50/1.30/1.15);
                          ;; a chat node keeps the restrained ramp (1.15/1.08), so
                          ;; `## 原因` in a conversation still does not look like a
                          ;; chapter title.
                         (or (cdr (assoc heading
                                          (if (getf attributes :message)
                                              base:+type-heading-ratios-chat+
                                              base:+type-heading-ratios+)))
                              1.0)))))
         (node-size (or heading-size size))
         (script (member (getf attributes :script) '(:super :sub)))
         (style-size (if (and script (numberp node-size))
                         (max 1 (round (* node-size +script-size-ratio+)))
                         node-size)))
    (if (or bold italic code image heading script)
        (clim:make-text-style
         (if code *code-font-family* (clim:text-style-family base))
         (cond ((and bold italic) :bold-italic)
               (bold :bold)
               (italic :italic)
               (image :italic)
               (heading :bold)
               (t (clim:text-style-face base)))
         style-size)
        base)))

(defun text-attributes-ink (attributes context)
  "A text-run's :INK wins, then a :LINK run's link blue, then the context's
base ink.  A base ink (e.g. chat prose纯黑) must not paint links black."
  (or (getf attributes :ink)
      (and (getf attributes :link)
           (or (with-noted-errors () (theme:face-ink :link :foreground nil))
               clim:+blue+))
      (render-context-ink context)))

(defun text-attributes-underline-p (attributes)
  "ATTRIBUTES 是否要画下划线：显式 :UNDERLINE，或链接文字（:LINK）。"
  (or (getf attributes :underline) (and (getf attributes :link) t)))

(defun text-string-width (stream text style)
  "量 TEXT 的宽度：流优先用 STREAM-STRING-WIDTH，MEDIUM 退到逐字符宽度。

块框画语言标签时拿到的可能是 medium（离屏导出）；CLIM 的 STREAM-STRING-WIDTH
只接受 stream，但 TEXT-STYLE-CHARACTER-WIDTH 接受 medium。GUI 走第一条分支，
量法与以前一致。"
  (handler-case
      (clim:stream-string-width stream text :text-style style)
    (error ()
      (loop for character across (string text)
            sum (climb:text-style-character-width style stream character)))))

(defun text-render-metrics (text stream text-style)
  "TEXT 用 TEXT-STYLE 的 (values 宽 ascent descent)。"
  (let ((style (or text-style (clim:medium-text-style stream))))
    (values (text-string-width stream text style)
            (clim:text-style-ascent style stream)
            (clim:text-style-descent style stream))))

(defvar *render-text-transform-glyphs* nil
  "RENDER-TEXT 是否为 DRAW-TEXT* 打开 :TRANSFORM-GLYPHS。

GUI 的 scale 是 1，字形位置与大小同比例；离屏设备用 scale>1 导出时，medium
只变换位置、不变换字形（CLIM 默认），所以必须打开它，否则字距会越走越大。")

(defgeneric note-painted-text-presentation (stream presentation x1 y1 x2 y2)
  (:documentation
   "RENDER-TEXT 要记 presentation 时调它；GUI 特化成 PRESENT-TEXT-SPAN。

导出层没有 presentation 概念，默认什么都不做（也不该付代价）。")
  (:method (stream presentation x1 y1 x2 y2)
    (declare (ignore stream presentation x1 y1 x2 y2))
    nil))

(defun draw-text-background (stream x top bottom width ink radius inset)
  "在 (X, TOP)-(X+WIDTH, BOTTOM) 填一块圆角底色；RADIUS 放不下时退回直角。

TOP/BOTTOM 已含文字盒的 ascent/descent；INSET 是上下各收的像素。行内代码 chip
与清单的 chip 都走这一处，圆角只在整段底色外侧出现一次。"
  (let* ((top (+ top (or inset 0)))
         (bottom (- bottom (or inset 0)))
         (radius (and radius
                      (plusp radius)
                      (<= (* 2 radius) (- bottom top))
                      (<= (* 2 radius) width)
                      radius)))
    (when (and ink (plusp width) (< top bottom))
      (if radius
          (eikonal.clim.extensions:draw-rounded-rectangle*
           stream x top (+ x width) bottom
           :radius radius :filled t :ink ink)
          (clim:draw-rectangle* stream x top (+ x width) bottom
                                :filled t :ink ink)))))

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
      (draw-text-background stream x (- baseline ascent)
                            (+ baseline descent)
                            width background-ink background-radius
                            background-inset))
    (clim:with-drawing-options (stream :text-style (or text-style
                                                      (clim:medium-text-style stream)))
      (if ink
          (clim:with-drawing-options (stream :ink ink)
            (clim:draw-text* stream text x baseline
                             :transform-glyphs *render-text-transform-glyphs*))
          (clim:draw-text* stream text x baseline
                           :transform-glyphs *render-text-transform-glyphs*)))
    (when underline
      (let ((line-y (+ baseline (max 1 (round (max 1 descent) 4)))))
        (if ink
            (clim:with-drawing-options (stream :ink ink)
              (clim:draw-line* stream x line-y (+ x width) line-y))
            (clim:draw-line* stream x line-y (+ x width) line-y))))
    (when strikethrough
      (let ((line-y (- baseline (round ascent 2))))
        (if ink
            (clim:with-drawing-options (stream :ink ink)
              (clim:draw-line* stream x line-y (+ x width) line-y))
            (clim:draw-line* stream x line-y (+ x width) line-y))))
    (when presentation
      (note-painted-text-presentation stream presentation
                                      x (- baseline ascent)
                                      (+ x width) (+ baseline descent)))
    (values width ascent descent)))
