;;; 布局缓存：typeset metrics、annotation key、layout 与内容高度。
;;; pane 类见 DOCUMENT-SURFACE.LISP。
(cl:in-package #:eikonal.editor.surface)

(declaim (special *document-surface-style-stream*
                  *document-surface-style-base-context*))
(declaim (ftype (function (t) t) document-surface-body-padding))

(defmethod eikonal.typesetting:with-metrics-environment
    ((metrics eikonal.typesetting.clim:clim-metrics) thunk)
  "惰性盒恢复在绘制/查询之外发生时，重新绑定样式流和基准上下文。"
  (let ((*document-surface-style-stream* (eikonal.typesetting.clim:clim-metrics-stream metrics))
        (*document-surface-style-base-context* nil))
    (funcall thunk)))

;;; ---------------------------------------------------------------------------
;;; 垂直节奏：照 LaTeX / TeXmacs 的行距、段间距与块间距
;;; ---------------------------------------------------------------------------
;;;
;;; 以前 document 页只有一个「display 公式居中」的段落样式，其余全返回 NIL：每块
;;; 都紧贴着上一块排，行与行之间也只有字体自带的 ascent+descent。于是正文、公式、
;;; 标题挤成一片（用户 2026-11-26 报「不同内容的行间距不合理」）。
;;;
;;; 现在按 LaTeX article 10pt 与 TeXmacs 的默认排版给一套比例。**块间距以字号为
;;; 单位**（LaTeX 的 pt/ex/em 全以字号为基准，TeXmacs 的 fn 也是），标题放大不影响
;;; 基准；**段内行距**交给排版引擎的 *LINE-LEADING-RATIO*（相对行高，见那边的注释）。
;;;
;;;   * 行距 0.2 × 行高 —— TeXmacs 的 par-line-sep = 0.2fn；LaTeX 的
;;;     \baselineskip = 12pt 配 10pt 字号，也是 1.2 倍。
;;;   * 段间距 0.5 × 字号 —— 不缩进的页面靠半行空白分段；页面 style 显式要
;;;     `:PARAGRAPH-FIRST-INDENT` 时，段首缩进与这段间距并存。
;;;   * display 公式上下 1.0 × 字号 —— LaTeX 的 \abovedisplayskip =
;;;     \belowdisplayskip = 10pt，字号也是 10pt，正好一个 em。这两份留白和下面
;;;     段落的 :BEFORE 由引擎按「取大者」合并（不叠加），所以公式上下就是 1 个字号的
;;;     空气。
;;;   * 标题：\section 上方 3.5ex、下方 2.3ex；\subsection 3.25ex/1.5ex；
;;;     \subsubsection 2.5ex/1ex。1ex ≈ 0.43 字号（Computer Modern 10pt），
;;;     折算成字号倍数见下表。

(defparameter +document-paragraph-gap-ratio+ base:+paragraph-gap-ratio+
  "正文段间距，单位是**字号**。")

(defvar *document-first-line-indent-chars* 0.0
  "当前排版的段首缩进，单位是**英文字符数**（\\parindent）；默认 0（不缩进）。

值 N 表示缩进 N 个 `n` 的宽度（用正文字体实测，见
`DOCUMENT-SURFACE-FIRST-LINE-INDENT-PX`），不是 N 倍字号：字号 14px 时两倍字号
是 28px ≈ 四个多字符宽（用户 2026-12-17：「段首缩进只要两个英文字符」）。

不是全局策略：DOCUMENT-SURFACE-LAYOUT 排版前从页面 style 的 `:PAGE` 属性
`:PARAGRAPH-FIRST-INDENT` 绑定这个变量。numeric style 写 2，generic/plain
不写，所以只有显式设置过的页面才缩首行。")

(defparameter *document-first-line-indent-character* #\n
  "量「一个英文字符」用的小写字母：缩进 N 个字符就是 N 个它的宽度。")

(defun document-surface-first-line-indent-px (size)
  "段首缩进的像素数（*DOCUMENT-FIRST-LINE-INDENT-CHARS* 个英文字符的宽度）。

  宽度是正文字体里实测的 N 个 `n` 的像素宽（CLIM STREAM-STRING-WIDTH），不是
  「N × 字号」。量不出来（没有排版流，比如离屏探针/测试）时退回每字符 0.5 字号
  的估算。"
  (let ((count *document-first-line-indent-chars*))
    (when (and (numberp count) (plusp count) size)
      (round (or (let ((stream *document-surface-style-stream*))
                   (and stream
                        (with-noted-errors ()
                          (let ((style (document-surface-base-text-style stream)))
                            (and style
                                 (eikonal.clim:with-drawing-options
                                     (stream :text-style style)
                                   (eikonal.clim:stream-string-width
                                    stream
                                    (make-string (max 1 (round count))
                                                 :initial-element
                                                 *document-first-line-indent-character*))))))))
                 (* count 0.5 size))))))

(defvar *document-first-line-indent-start* 0
  "正文起点（节点下标）：小于它的段落属于版头（题名/作者/单位/摘要），首行不缩进。

DOCUMENT-SURFACE-LAYOUT 排版前按「第一个标题块的下标」绑定它（见
DOCUMENT-SURFACE-FRONT-MATTER-END）。")

(defun document-surface-page-style-property (document key default)
  "从 Eikonal 文档的页面 style `:PAGE` 属性取 KEY；不是 Eikonal 文档或没有给 DEFAULT。

GUI 不编译依赖 EIKONAL.EIKON（聊天/普通文档不是 eikonal-document）；和
`DOCUMENT-SURFACE-DISPLAY-IMAGE-P` 一样在运行期找符号，不把来源包编进 GUI。"
  (let* ((package (find-package "EIKONAL.EIKON"))
         (document-style (and package (find-symbol "EIKON-DOCUMENT-STYLE" package)))
         (style-page (and package (find-symbol "EIKON-STYLE-PAGE" package))))
    (if (and document-style style-page
             (fboundp document-style) (fboundp style-page))
        ; swallow-ok: 文档 surface 样式/度量探测回落；版面仍是同一份内容
        (let* ((style (ignore-errors (funcall document-style document)))
               (page (and style
                          ; swallow-ok: 文档 surface 样式/度量探测回落；版面仍是同一份内容
                          (ignore-errors (funcall style-page style)))))
          (if page (getf page key default) default))
        default)))

(defun document-surface-page-paragraph-first-indent (document)
  "页面 style 要求的段首缩进（英文字符数）；未声明或非法值按 0 处理。

`numeric` style 的 `:PAGE` 写 `:PARAGRAPH-FIRST-INDENT 2`；generic 不写，
所以 generic/plain 页面默认不缩进。"
  (let ((value (document-surface-page-style-property
                document :paragraph-first-indent 0.0)))
    (if (and (realp value) (>= value 0)) value 0.0)))

(defparameter +document-display-skip-ratio+ base:+display-skip-ratio+
  "display 公式上下的留白，单位是字号（LaTeX \\abovedisplayskip = 10pt @ 10pt）。")

(defparameter +document-heading-space-ratios+
  '((1 . (1.50 . 1.00))
    (2 . (1.40 . 0.65))
    (3 . (1.10 . 0.45))
    (4 . (0.85 . 0.30))
    (5 . (0.70 . 0.25))
    (6 . (0.60 . 0.20)))
  "标题（:BEFORE . :AFTER），单位是字号。

  1–3 级取 LaTeX 的 \\section 3.5ex/2.3ex、\\subsection 3.25ex/1.5ex、
  \\subsubsection 2.5ex/1ex（1ex ≈ 0.43 字号）；4–6 级 LaTeX 没有对应，
  按级数等比收小。")

(defun document-surface-body-font-size ()
  "正文字号（数字，像素）；量不出来给 NIL。

  用排版时绑定的 *DOCUMENT-SURFACE-STYLE-STREAM* 和正文的基准 text style，
  和 TYPESET 量文字是同一套。headless 测试/没有流时返回 NIL，调用方就不编造间距。"
  (let ((stream *document-surface-style-stream*))
    (when stream
      (with-noted-errors ()
        (let ((style (document-surface-base-text-style stream))
              (size nil))
          (setf size (eikonal.clim:text-style-size style))
          (and (numberp size) (plusp size) size))))))

(defun %px-of-ratio (size ratio)
  "SIZE × RATIO 取整像素；SIZE 量不出来时给 NIL（不编造间距）。"
  (and size (round (* size ratio))))

(defun document-surface-prose-base-p ()
  "当前排版基准样式是不是比例正文（决定段距档）。"
  (let ((context *document-surface-style-base-context*))
    (and context
         (let* ((style (render-context-text-style context))
                (family (and style (eikonal.clim:text-style-family style))))
           (and family
                (document-surface-proportional-profile-p family))))))

(defun document-surface-display-image-p (object)
  "OBJECT 是不是图片/绘图对象。本系统不依赖 EIKONAL.IMAGE（它由伞系统带进来），
  所以按包与类名认，读代码时不硬引用那个包。"
  (let* ((package (find-package "EIKONAL.IMAGE"))
         (symbol (and package (find-symbol "IMAGE-OBJECT" package)))
         (class (and symbol (find-class symbol nil))))
    (and class (typep object class))))

(defun document-surface-front-matter-end (document)
  "版头（题名/作者/单位/摘要）在 DOCUMENT 里的结束下标：第一个标题块的节点下标。

没有标题的页给 0：整篇都算正文（是否缩进首行仍由页面 style 的
:PARAGRAPH-FIRST-INDENT 决定）。"
  (let ((nodes (doc:document-nodes document)))
    ;; DOCUMENT-NODES 的契约是**列表**（见 EIKONAL.DOCUMENT 的 generic）；
    ;; 用 ACROSS 会报 "not of type VECTOR when binding #:V1"（聊天记录这种
    ;; 上万节点的文档一刷新就炸）。
    (or (loop for node in nodes
              for index from 0
              when (and (eq (doc:node-kind node) :block)
                        (eq (doc:node-block-kind node) :heading))
                return index)
        0)))

(defun document-surface-default-paragraph-style (nodes width &optional base)
  "默认段落样式：display 公式居中、正文分段、标题留白，按页面 style 缩首行。

  TYPESET-DOCUMENT 已经把 display 对象切成独立段；这里给那一段指定居中、可用
  宽度和上下留白。标题块（:BLOCK :HEADING）按 :LEVEL 取 LaTeX 的节标题间距。
  正文段落给段间距；页面 style 的 `:PAGE :PARAGRAPH-FIRST-INDENT` 非零时再加
  `:FIRST-INDENT`（由 DOCUMENT-SURFACE-LAYOUT 绑进
  *DOCUMENT-FIRST-LINE-INDENT-CHARS*）；行距交给引擎默认值（*LINE-LEADING-RATIO*）。
  BASE 是这段首节点在文档里的下标，比 *DOCUMENT-FIRST-LINE-INDENT-START* 小的段
  是版头，不缩进。"
  (let* ((size (document-surface-body-font-size))
         (attributes (and nodes (doc:node-attributes (first nodes))))
         (block-kind (and nodes
                          (eq (doc:node-kind (first nodes)) :block)
                          (doc:node-block-kind (first nodes))))
         (heading (and (eq block-kind :heading)
                       (let ((level (getf attributes :level)))
                         (if (and (integerp level) (<= 1 level 6)) level 1))))
         (display-p (and (= (length nodes) 1)
                         (eq (doc:node-kind (first nodes)) :inline-object)
                         (let ((object (doc:node-object (first nodes))))
                           (or (eikonal.typesetting:typeset-display-object-p object)
                               ;; 图片/绘图独占一段时按 display 对象排：居中 + display
                               ;; 上下留白（用户 2026-12-17：mnd.eikon 里的图应该居中）。
                               (document-surface-display-image-p object)))))
         ;; 段落级对齐：首节点（文本 run）属性里带 :ALIGN（:LEFT/:CENTER/:RIGHT）
         ;; 时覆盖默认左对齐，页面里写作
         ;; (make-text-run "…" :attributes (list :align :center))。
         (align (let ((a (getf attributes :align)))
                  (and (member a '(:left :center :right)) a)))
         ;; 摘要标题「Abstract」独占一段（页头 `:LINE "Abstract"` 折成一行）：按
         ;; LaTeX/REVTeX 的版式居中。页头行内文本没有逐行属性可带，所以按整段
         ;; 唯一的文本节点判定（用户 2026-12-16 报「Abstract 这个词居中」）。
         (abstract-title-p
          (and (= (length nodes) 1)
               (eq (doc:node-kind (first nodes)) :text)
               ; swallow-ok: 文档 surface 样式/度量探测回落；版面仍是同一份内容
               (let ((text (ignore-errors (doc:node-text (first nodes)))))
                 (and (stringp text)
                      (string-equal (string-trim '(#\Space #\Tab) text)
                                    "Abstract")))))
         ;; 表格块与显示公式/图片一样独占一段并居中；块自身在表块内再把网格居中
         ;; （见 %TYPESET-TABLE-BLOCK），两条合起来保证「题注撑满页宽、网格居中」
         ;; 和「表格比页面窄、整块居中」两种情况都居中。
         (table-p
          (and (= (length nodes) 1)
               (eq (doc:node-kind (first nodes)) :block)
               (eq (doc:node-block-kind (first nodes)) :table))))
    (cond
      (display-p
       (list :align :center :align-width width
             :before (%px-of-ratio size +document-display-skip-ratio+)
             :after (%px-of-ratio size +document-display-skip-ratio+)
             ;; 公式盒自带高度，行距会把上下拉得更松；LaTeX 的 display skip
             ;; 里也没有额外的基线距。
             :leading 0))
      (heading
       ;; 表里是 (:BEFORE . :AFTER) 点对，不是两元素列表；SECOND 在点对上会
       ;; 直接报 "0.85 is not of type LIST"（启动时页面一有标题就炸）。
       (let ((ratios (or (cdr (assoc heading +document-heading-space-ratios+))
                         '(0.6 . 0.2))))
         (list :before (%px-of-ratio size (car ratios))
               :after (%px-of-ratio size (cdr ratios)))))
      (t
       (let ((gap (%px-of-ratio
                   size
                   (if (document-surface-prose-base-p)
                       (ui-prose-paragraph-gap)
                       +document-paragraph-gap-ratio+)))
             ;; 段首缩进：只有正文文字段落缩，块（列表/代码/表格/引用）、
             ;; 居中行（:ALIGN / Abstract 标题）和版头（BASE 小于正文起点）不缩。
             (first-indent
               (and (null block-kind)
                    (not align)
                    (not abstract-title-p)
                    (not (and (integerp base)
                              (integerp *document-first-line-indent-start*)
                              (< base *document-first-line-indent-start*)))
                    (document-surface-first-line-indent-px size))))
         (cond
           ((or align abstract-title-p table-p)
            (list :align (or align :center) :align-width width :before gap))
           ((and first-indent (plusp first-indent))
            (list :before gap :first-indent first-indent))
           (t (list :before gap))))))))

;;; ---------------------------------------------------------------------------
;;; 布局缓存
;;; ---------------------------------------------------------------------------

(defvar *document-surface-previous-layout*
  (make-hash-table :test #'eq :weakness :key)
  "PANE → 上一次被 `DOCUMENT-SURFACE-INVALIDATE-LAYOUT' 丢掉的版面（编辑前那一份）。

编辑后的局域重画（`DOCUMENT-SURFACE-EDIT-BAND'）靠它和当前版面逐行比对，算出这次
编辑到底改了哪几行；比对完就 REMHASH，不留引用。")

(defvar *document-surface-painted-scroll*
  (make-hash-table :test #'eq :weakness :key)
  "PANE → 上一次局域重画落帧时的滚动值。

`DOCUMENT-SURFACE-REPAINT-EDIT' 用它判断屏幕上的行位置是否还成立：编辑顺带把滚动值
改了（光标顶到视口边、删行后被夹紧）时整页都挪了位，行带就不够用，得整块可见区重画。")

(defvar *document-surface-displayed-layout*
  (make-hash-table :test #'eq :weakness :key)
  "PANE → 屏幕当前那一帧实际画出来的版面。

RD8 的连打尾帧靠它：中间键会把 PANE 的版面重排好几次（ENSURE-CARET-VISIBLE
也会），`DOCUMENT-SURFACE-PREVIOUS-LAYOUT` 只记得最后一次编辑前的那一刻，而屏幕
还停在更早的落帧上。行带必须和**屏幕上那一帧的版面**比，才不会把旧行留在屏上或
漏画已移动的行。只在实际把整块可见区/行带画上屏的路径更新它。")

(defun document-surface-note-displayed-layout
    (pane &optional (layout (document-surface-pane-layout pane)))
  "记下 PANE 的屏幕现在对应 LAYOUT（默认当前版面），并同步已画滚动值。"
  (when (and pane layout)
    (setf (gethash pane *document-surface-displayed-layout*) layout
          (gethash pane *document-surface-painted-scroll*)
          (document-surface-scroll-value pane)))
  layout)

(defun document-surface-invalidate-layout (pane &key keep-metrics)
  "丢掉 PANE 的版面缓存；下一次 display / 命中测试重新量。

KEEP-METRICS 给“行内对象内容变了、正文字体/字号没变”的编辑用：版面对象要重建
（行高/换行可能变），但字符度量（TYPESET-METRICS）可以留着。公式每键都走这条路，
丢度量会让整页的字符宽度重新问一遍 CLIM。

重建不等于全排：TYPESET-DOCUMENT 的段落缓存按节点/对象编辑指纹复用，只有被改对象
的段落重排。500 段文档（含一个公式）headless 热排约 0.6ms/键。"
  ;; 旧版面留给编辑后的局域重画逐行比对（见 DOCUMENT-SURFACE-EDIT-BAND）。
  (let ((old (document-surface-pane-layout pane)))
    (when old
      (setf (gethash pane *document-surface-previous-layout*) old)))
  (setf (document-surface-pane-layout pane) nil
        ;; 版面要变了：旧的软换行「下一行行首」一侧与旧 goal 列都不再可信，
        ;; 下一次按键从默认侧/当前位置起算。
        (document-surface-caret-affinity pane) nil
        (document-surface-caret-goal pane) nil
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

(defvar *document-surface-view-style-function* nil
  "本次排版的每视图样式覆盖函数 (NODE START END ATTRIBUTES) -> plist；没有就 NIL。

由 DOCUMENT-SURFACE-LAYOUT 按 session 绑定；和 *DOCUMENT-SURFACE-STYLE-STREAM*
一样是每窗格一份，不会串到同一 document 的另一块分区。")

(defvar *document-surface-style-base-context* nil
  "本次排版的基准 render-context（正文族/面 + 数字字号）。

每次段落都重建一遍没意义：STYLE-CONTEXT 会按空白/CJK 切成很多段调用，
一份上下文一次排版就够。")

(defun document-surface-font-profile-name (pane session)
  "PANE 这块视图当前选的 font profile 名。

优先级：视图显式选的 → buffer-local 的编辑器变量 `font-profile`（它自己会再往
major/minor mode、全局表回落）→ tree 文档的 session 模式 → 窗格 medium 的 family
（角色默认：编辑区 :fix、聊天 :chat、界面 :ui）。"
  (let ((name
          (or (and session
                   (base:view-font-profile (base:session-view-state session)))
              (and session
                   (let ((document (base:session-document session)))
                     (and (typep document 'base:buffer)
                          (base:editor-variable document :font-profile))))
              (and session
                   (let ((mode (base:session-mode session)))
                     (and mode (base:mode-variable mode :font-profile))))
              (eikonal.clim:text-style-family (eikonal.clim:pane-text-style pane))
              :fix)))
    ;; 字体缺失/主题正在换族时 :PROSE / :CHAT / :UI 可能还没注册：回 :FIX，
    ;; 不让一页文档变成无字体（TF1：主题启停与 frame 重画可以并发）。
    (if (and (member name '(:prose :chat :chat-code :ui) :test #'eq)
             (null (font-profile name)))
        :fix
        name)))

(defun document-surface-proportional-profile-p (profile-name)
  "这个 profile 是不是比例字体（决定行距档）。"
  (let ((profile (font-profile profile-name)))
    (and profile (eq (font-profile-metrics profile) :proportional))))

(defun document-surface-line-leading (profile-name)
  "比例字体用 :PROSE-LINE-LEADING，等宽仍用 :LINE-LEADING。"
  (if (document-surface-proportional-profile-p profile-name)
      (ui-prose-line-leading)
      (ui-line-leading)))

(defun document-surface-chat-transcript-pane-p (pane)
  "PANE 是不是对话区的转录窗格。

按类名查（`EIKONAL.EDITOR.CHAT` 在 SURFACE 之后编译，读时不能引用它的符号）。"
  (let* ((package (find-package "EIKONAL.EDITOR.CHAT"))
         (name (and package
                    (find-symbol "CHAT-TRANSCRIPT-SURFACE-PANE" package)))
         (class (and name (find-class name nil))))
    (and class (typep pane class))))

(defun document-surface-profile-ink (pane)
  "这个窗格的正文基准墨色；NIL = 跟随窗格前景（主题 `default` face）。

对话区转录窗格用纯黑：实时流式回答本来就画 +BLACK+（见 CHAT-LIVE-PANE），
定稿落进转录文档后若退回主题默认的 #1f2328，读起来就是「正式回复文字变淡了」
（用户 2026-12-16 报）。链接蓝、显式 :INK 属性仍优先（TEXT-ATTRIBUTES-INK）。"
  (when (document-surface-chat-transcript-pane-p pane)
    eikonal.clim:+black+))

(defun document-surface-base-text-style (stream &optional session)
  "正文的基准 text style：profile 的 family + 流的 medium 面 + **数字**字号。

字号沿用流的 medium（`C-+` 按窗格改），族由 profile 决定；没注册的 profile 名
原样当 family（与 P0 前一致）。导出层没有 session，按自己的 base style 走。"
  ;; 以 PANE-TEXT-STYLE 为准，不读 medium：medium 是 CLIM 的绘制缓存，历史上
  ;; 多次出现“pane 是 :FIX、medium 还是 :SANS-SERIF”的脱同步；布局不该依赖它。
  (let* ((base (if (typep stream 'eikonal.clim:basic-pane)
                   (eikonal.clim:pane-text-style stream)
                   (eikonal.clim:medium-text-style stream)))
         (family (or (font-profile-family-name
                      (document-surface-font-profile-name stream session))
                     :fix))
         (size (eikonal.clim:text-style-size base))
         (size (if (numberp size) size *font-size*)))
    (eikonal.clim:make-text-style family
                                  (eikonal.clim:text-style-face base)
                                  size)))

(defun document-surface-style-context (node start end attributes)
  "TYPESET 的 STYLE-CONTEXT：把合并后的 ATTRIBUTES 解成 :TEXT-STYLE / :INK。

先跑视图的样式覆盖函数（R-font-scopes P3）：同一份 document 在两个分区里可以有
不同的逐段样式，document/annotation 本身不动。覆盖函数出错时退回原 attributes，
不让一条坏规则把整页排版打断。

EX1.1 起规则在 `EIKONAL.TYPESETTING.CLIM:CLIM-STYLE-CONTEXT`（标题字号、
行内代码底色、代码块行高），屏幕与导出层是同一套；这里只提供 GUI 绑定的流与
基准上下文。"
  (let ((attributes
          (if *document-surface-view-style-function*
              (or (with-noted-errors ()
                    (funcall *document-surface-view-style-function*
                             node start end attributes))
                  attributes)
              attributes)))
    (eikonal.typesetting.clim:clim-style-context
     node start end attributes
     :stream *document-surface-style-stream*
     :base-context *document-surface-style-base-context*
     :base-font-size *font-size*)))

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

(defun document-surface-style-key (pane session)
  "版面样式的唯一键：profile、字体/样式代数、base style、视图样式。

三层缓存（窗格 layout / typeset 外层 / 段落）都拿这个键，避免再出现“补了外层
忘段落”。BASE 直接是解析后的 text-style，family/face/size 任一变化都换键。"
  (let* ((profile-name (document-surface-font-profile-name pane session))
         (base (document-surface-base-text-style pane session)))
    (list profile-name
          *font-epoch*
          *style-epoch*
          (eikonal.clim:text-style-family base)
          (eikonal.clim:text-style-face base)
          (eikonal.clim:text-style-size base)
          (let ((profile (font-profile profile-name)))
            (and profile (font-profile-code-family profile)))
          (and session
               (base:view-style-epoch
                (base:session-view-state session)))
          ;; 行距/标题倍率也影响行盒高度，必须进版面缓存键。
          (document-surface-line-leading profile-name)
          (ui-heading-scale))))

(define-condition document-surface-cache-mismatch (eikonal.conditions:eikonal-bug)
  ((document :initarg :document :reader document-surface-cache-mismatch-document)
   (expected :initarg :expected :reader document-surface-cache-mismatch-expected)
   (actual :initarg :actual :reader document-surface-cache-mismatch-actual))
  (:report (lambda (condition stream)
             (format stream
                     "版面缓存命中但节点数从 ~d 变成 ~d（revision/epoch 未变）：document 缓存键失配。"
                     (document-surface-cache-mismatch-expected condition)
                     (document-surface-cache-mismatch-actual condition))))
  (:documentation "缓存键说命中，但文档节点数已变；这是内部不变量失败，不是用户错误。"))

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
             (font-key (document-surface-style-key pane session))
             (fold-state (and session (block-fold-state session)))
             ;; 缓存命中时只算折叠指纹，不扫整篇文档建隐藏表。
             (hidden-key (if fold-state
                             (block-fold-hidden-key fold-state)
                             "")))
        (let* ((old-layout (document-surface-pane-layout pane))
               (old-width (slot-value pane 'layout-width))
               (old-state (and session (base:session-view-state session)))
               (old-scroll (and old-state (base:view-state-scroll old-state)))
               (old-pane-height (and old-layout (eikonal.editor.surface:document-surface-view-height pane)))
               (old-bottom-p
               (and old-layout old-scroll old-pane-height
                      (>= old-scroll
                          (max 0 (- (document-surface-content-height-for old-layout pane)
                                    old-pane-height))))))
          (if (and old-layout
                 (eq document (slot-value pane 'layout-document))
                 (eql revision (slot-value pane 'layout-revision))
                 ;; 行内对象的原地编辑（公式打字）只推进 DOCUMENT-OBJECT-EDIT-EPOCH，
                 ;; revision 与 edit-epoch 都不动；只比 edit-epoch 会命中旧版面，
                 ;; 后继文字 run 停在旧 x 上，公式的新字形就压到正文上
                 ;; （2026-12-25 用户报「数学模式和正文重叠了」）。
                 (equal (list (doc:document-edit-epoch document)
                              (doc:document-object-edit-epoch document))
                        (slot-value pane 'layout-epoch))
                 (equal width (slot-value pane 'layout-width))
                 (equal annotation-key
                        (slot-value pane 'layout-annotation-count))
                 (equal font-key
                        (slot-value pane 'layout-font-key))
                 (eql *document-surface-line-break*
                      (slot-value pane 'layout-line-break))
                 (eql *document-surface-justify-p*
                      (slot-value pane 'layout-justify))
                 (eql *document-surface-cjk-spacing-p*
                      (slot-value pane 'layout-cjk-spacing))
                 (equal hidden-key
                        (slot-value pane 'layout-hidden-key)))
            (progn
              (let ((expected (slot-value pane 'layout-node-count))
                    (actual (doc:document-node-count document)))
                (unless (eql expected actual)
                  (error 'document-surface-cache-mismatch
                         :document document :expected expected :actual actual)))
              (document-surface-pane-layout pane))
            (let* ((metrics (document-surface-typeset-metrics pane))
                   (stream (clim-metrics-stream metrics))
                   (*document-surface-style-stream* stream)
                   (*document-surface-view-style-function*
                     (and session
                          (base:view-style-function
                           (base:session-view-state session))))
                   (font-profile-name
                     (document-surface-font-profile-name pane session))
                   (eikonal.typesetting.clim:*code-font-family*
                     (let ((profile (font-profile font-profile-name)))
                       (or (and profile (font-profile-code-family profile))
                           :fix)))
                   (*document-surface-style-base-context*
                     (make-render-context
                      :text-style (document-surface-base-text-style stream session)
                      :ink (document-surface-profile-ink pane)))
                   (hidden-nodes nil)
                   (hidden-p nil)
                   (layout
                     (progn
                       (when fold-state
                         (multiple-value-bind (nodes ranges key)
                             (block-fold-hidden-nodes document fold-state)
                           (declare (ignore ranges))
                           ;; BLOCK-FOLD-HIDDEN-NODES returns
                           ;; (values HIDDEN-NODES RANGES KEY); only the third
                           ;; value is the layout cache fingerprint.  Binding
                           ;; the second value as HIDDEN-KEY made every layout
                           ;; miss again (and, with no folds, rewrote the cache
                           ;; key to NIL on every pass).
                           (setf hidden-nodes nodes
                                 hidden-key key))
                         (when (plusp (hash-table-count hidden-nodes))
                           (setf hidden-p
                                 (lambda (node) (gethash node hidden-nodes)))))
                     (let ((eikonal.typesetting:*line-leading-ratio*
                           (document-surface-line-leading font-profile-name))
                           (eikonal.typesetting.clim:*heading-scale* (ui-heading-scale))
                           (eikonal.typesetting:*typeset-hidden-node-p* hidden-p)
                           (eikonal.typesetting:*typeset-hidden-key* hidden-key)
                           (eikonal.typesetting:*typeset-section-numbers-p*
                             section-numbering-p)
                           ;; 版头（题名/作者/单位/摘要）不缩进首行：正文从第一个
                           ;; 标题块开始（用户 2026-12-17 报「段首缩进两个字符」）。
                           (*document-first-line-indent-start*
                             (document-surface-front-matter-end document))
                           ;; 段首缩进是页面 style 的显式属性：numeric=2，generic/
                           ;; plain 默认 0（这里不设全局默认值）。
                           (*document-first-line-indent-chars*
                             (document-surface-page-paragraph-first-indent document)))
                       (eikonal.typesetting:typeset-document
                        document
                        metrics
                        :width (or width 800)
                        :style-context #'document-surface-style-context
                        :line-break *document-surface-line-break*
                        :justify *document-surface-justify-p*
                        :cjk-spacing *document-surface-cjk-spacing-p*
                        ;; 页面上的 display 公式按文档顺序带 (1)、(2)……；号排在
                        ;; 正文右边缘，是排版产物，不写进 document（见
                        ;; TYPESET-DOCUMENT 的 :EQUATION-NUMBERS）。聊天投影不传这个
                        ;; 开关，消息里的公式不带号。
                        :equation-numbers t
                        ;; typeset-document 的缓存键：profile/epoch/字号/视图样式
                        ;; 任一变化都要重排，不能只靠窗格自己的缓存键。
                        :view-style-key font-key
                        :paragraph-style (document-surface-paragraph-style pane)))))
                   ;; DE1.3：连续视图在正文之后显示一块只读注文区。它是
                   ;; DOCUMENT-DISPLAY-ENDNOTES 返回的派生文档；不进入正文 layout
                   ;; 的行/位置，因此光标、选区、行号都碰不到它。
                   (endnotes-document
                     (with-noted-errors ()
                       (eikonal.document:document-display-endnotes document)))
                   (endnotes-layout
                     (and endnotes-document
                          (with-noted-errors ()
                            (let ((eikonal.typesetting:*line-leading-ratio*
                                   (document-surface-line-leading font-profile-name))
                                  (eikonal.typesetting.clim:*heading-scale*
                                   (ui-heading-scale))
                                  (eikonal.typesetting:*typeset-hidden-node-p* nil)
                                  (eikonal.typesetting:*typeset-hidden-key* nil)
                                  (eikonal.typesetting:*typeset-section-numbers-p* nil)
                                  (*document-first-line-indent-start* nil)
                                  (*document-first-line-indent-chars* 0))
                              (eikonal.typesetting:typeset-document
                               endnotes-document metrics
                               :width (or width 800)
                               :style-context #'document-surface-style-context
                               :line-break *document-surface-line-break*
                               :justify *document-surface-justify-p*
                               :cjk-spacing *document-surface-cjk-spacing-p*
                               :equation-numbers nil
                               :view-style-key font-key
                               :paragraph-style nil))))))
              ;; 旧版面留给编辑后的局域重画逐行比对（见 DOCUMENT-SURFACE-EDIT-BAND）。
              ;; 编辑不经过 INVALIDATE-LAYOUT（版面是按 revision 惰性重建的），所以
              ;; 存点在这里，而不是只放在 invalidate 里。
              (let ((previous (document-surface-pane-layout pane)))
                (when (and previous (not (eq previous layout)))
                  (setf (gethash pane *document-surface-previous-layout*) previous)))
              (setf (document-surface-pane-layout pane) layout
                    (document-surface-endnotes-layout pane) endnotes-layout
                    ;; 软换行侧（:NEXT）不在重排时清：方向键的一次移动里，取旧光标矩形 /
                    ;; ensure-visible 都可能触发**首次**排版，清在这里会把刚算出的侧丢掉，
                    ;; 下一次按键又从上一行行尾起算 —— 边界位置连按 ↓ 原地不动
                    ;; （2026-12-08）。真正改变版面的事件走
                    ;; DOCUMENT-SURFACE-INVALIDATE-LAYOUT / SET-CARET，由它们清。
                    (slot-value pane 'layout-document) document
                    (slot-value pane 'layout-revision) revision
                    (slot-value pane 'layout-node-count)
                    (doc:document-node-count document)
                    (slot-value pane 'layout-epoch)
                    (list (doc:document-edit-epoch document)
                          (doc:document-object-edit-epoch document))
                    (slot-value pane 'layout-width) width
                    (slot-value pane 'layout-typeset-p) t
                    (slot-value pane 'layout-annotation-count) annotation-key
                    (slot-value pane 'layout-font-key) font-key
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
                (let ((pane-height (eikonal.editor.surface:document-surface-view-height pane)))
                  (setf (base:view-state-scroll old-state)
                        (max 0 (- (document-surface-content-height-for layout pane)
                                  pane-height)))))
              ;; 宽度变了（唤起/收起编辑面板、拖窗口）会重折行：旧像素滚动量在新版面上
              ;; 指向完全不同的内容，显示的东西离光标很远（用户 2026-12-16 报「唤起编辑
              ;; 面板后显示内容离光标很远，应该锚定在光标的位置」）。不在底部时按光标
              ;; 锚定：光标在新版面里仍停在同一屏幕高度。
              (when (and old-layout old-state old-scroll
                         (not (equal width old-width))
                         (not old-bottom-p))
                (let ((caret (eikonal.editor.surface:document-surface-caret pane)))
                  (when caret
                    (let* ((affinity (document-surface-caret-affinity pane))
                           (index (doc:document-position-index caret))
                           (offset (doc:document-position-offset caret))
                           (old-y
                             (nth-value 1
                                        (eikonal.editor.surface:document-surface-caret-pixels
                                         pane old-layout index offset affinity)))
                           (new-y
                             (nth-value 1
                                        (eikonal.editor.surface:document-surface-caret-pixels
                                         pane layout index offset affinity))))
                      (when (and old-y new-y)
                        (let* ((content (document-surface-content-height-for layout pane))
                               (pane-height (eikonal.editor.surface:document-surface-view-height pane))
                               (limit (round (max 0 (- content pane-height)))))
                          (setf (base:view-state-scroll old-state)
                                (max 0 (min limit
                                            (round (+ old-scroll (- new-y old-y))))))))))))
              layout)))))))

(defun document-surface-endnotes-height (pane)
  "正文之后只读注文区的高度（含与正文的间距）；没有给 0。"
  (let ((layout (eikonal.editor.surface::document-surface-endnotes-layout pane)))
    (if layout
        (+ (ui-body-padding) (eikonal.typesetting:layout-height layout))
        0)))

(defun document-surface-content-height-for (layout &optional pane)
  "内容可滚动高度：版面高 + 上下留白 + 标题带 + 文末只读注文区。"
  (let ((padding (if pane
                     (document-surface-body-padding pane)
                     (ui-body-padding))))
    (+ (eikonal.typesetting:layout-height layout)
       (* 2 padding)
       (if pane (eikonal.editor.surface:document-surface-title-band-height pane) 0)
       (if pane (eikonal.editor.surface::document-surface-endnotes-height pane) 0))))
