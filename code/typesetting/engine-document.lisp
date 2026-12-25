;;; 段落与 document 排版、增量缓存失效。
;;; 断行见 ENGINE-LINES.LISP。
(cl:in-package #:eikonal.typesetting)

(defun typeset-paragraph (nodes metrics width &key style-context annotations
                                                   boundaries (base-index 0)
                                                   (base-path #())
                                                   (line-break :greedy)
                                                   justify cjk-spacing
                                                   document (position-document document)
                                                   numbering
                                                   first-indent)
  "把一段节点排成 line-box 列表。BASE-INDEX 是这段首节点在整个 document 里的下标。

LINE-BREAK 是 :GREEDY（默认）或 :OPTIMAL；后者用 %OPTIMAL-BREAK-LINES。
FIRST-INDENT 是首行缩进（像素）：第一行按 WIDTH - FIRST-INDENT 断行，续行仍按
WIDTH（段落样式的 :FIRST-INDENT，见 %TYPESET-PARAGRAPH-FLOW）。"
  (let* ((context (make-typeset-context :metrics metrics :width width
                                        :style-context style-context
                                        :annotations annotations
                                        :boundaries boundaries
                                        :line-break line-break
                                        :justify justify
                                        :cjk-spacing cjk-spacing
                                        :document document
                                        :numbering numbering))
(boxes (%boxes-for-nodes nodes context :base-index base-index
                                         :base-path base-path)))
    (let ((lines (if (eq line-break :optimal)
                     (%optimal-break-lines boxes width metrics
                                           :first-indent first-indent)
                     (%wrap-boxes boxes width metrics
                                  :first-indent first-indent))))
      ;; CM3 T2：成行时写入行的第一个/最后一个文档缝隙（包装行保持 NIL）。
      (%assign-line-positions lines nodes base-path base-index position-document))))

(defparameter *preserve-blank-lines* t
  "Whether blank source lines occupy a visual line.

Chat projections deliberately contain blank separator lines and rely on paragraph
spacing for the gap; rendering them as extra blank lines double-spaces the panel.
Projections are recognised by their `:MESSAGE` node attribute (see
%TYPESET-DOCUMENT), so source text and Markdown keep their blank lines.")

(defparameter *line-leading-ratio* 0.32
  "行距（leading）相对行高的比例：0.32 = 每行再多三成二。

  0.2 照 TeXmacs 的 par-line-sep（正文默认 0.2fn）和 LaTeX 的 \\baselineskip
  （10pt 字号配 12pt 基线距，即 1.2 倍）取；2026-11-29 的排印档把它抬到 0.32
  （基线距 1.32 倍，比原来松一成），中文长文与文档版面不再显得挤在一起。引擎
  只认行高、不认字号，所以按比例算；段落样式可以用 :LEADING 直接给像素（0 表示
  不要额外行距 —— display 公式、代码块就是这么关掉的）。

  以前每行只前进 ascent+descent，行与行是「贴」在一起的：中文尤其明显，
  TeX/TeXmacs 的正文都比它松两成。")

(defparameter *intra-paragraph-leading-scale* 0.4
  "折行（同一段内的续行）行距相对段间行距的比例：0.4 = 续行只吃四成行距。

  行距本身是**段与段之间**那一档（`:LEADING` 或行高 × `*LINE-LEADING-RATIO*`）：
  段内续行如果吃满同一档，一段长文的每一行看上去和「另起一段」一样松，读者分不出
  「这句话还没说完」和「换段了」（用户 2026-12-08 报「长行换行的时候，这种换行的
  行间距比正常行的行间距还大」——截图里折行两行的字间空白 20px，而列表/代码里的
  正常行只有 7~12px）。段内取换算后的一小部分，段间仍是整档。

  0 = 续行完全贴合（等同单倍行距）；1 = 旧行为（段内段间同档）。样式用 :LEADING 直接
  给像素时同样按这个比例摊，所以代码块 / display 公式（:LEADING 0）不受影响。")

(defun %line-requests-height-p (line)
  "这一行自己指定了行高吗（代码块的 :LINE-HEIGHT，见 %LINE-BOX）？

  代码块的等宽字 ascent 把行距全吃掉，样式那边已经把它压到 0.78 倍；再叠 20%
  行距就把那次调校抵回去了，所以这种行不加行距。"
  (some (lambda (box)
          (and (text-box-p box)
               (plusp (or (getf (text-box-context box) :line-height) 0))))
        (line-box-boxes line)))

(defun %paragraph-leading (style lines)
  "这一段每行额外的行距（像素）。

  STYLE 给了 :LEADING 就用它（0 = 不要行距），否则按首行高度 ×
  *LINE-LEADING-RATIO*。整段统一取首行：行内公式把某一行撑高时，行距跟着那行
  变会让整段的行距忽大忽小。代码块（自己指定行高的行）不加行距。"
  (cond ((null lines) 0)
        ((and (getf style :leading) (>= (getf style :leading) 0))
         (getf style :leading))
        ((%line-requests-height-p (first lines)) 0)
        ;; 块（目录、代码卡、引用、表格）自己撑高度，行距按它的高度算会得到
        ;; 「块有多高、下面就空多高的一成」—— 目录 30 行、782px，底下就空出
        ;; 259px 的空白（用户 2026-11-30 报「目录下面的空行太多」）。块的段后
        ;; 间距由样式的 :BEFORE 管，不在这里按比例摊。
        ((some (lambda (box) (typep box 'block-box))
               (line-box-boxes (first lines)))
         0)
        (t (round (* *line-leading-ratio*
                     (line-box-height (first lines)))))))

(defun %paragraphs (nodes)
  "Split NODES into paragraphs; a blank line becomes an EMPTY-PARAGRAPH marker.

Earlier versions dropped empty paragraphs entirely, so `a\n\nb` laid out as two
adjacent lines and a caret on the blank line was drawn on the previous line.
"
  (let ((paragraphs '())
        (current '())
        (index 0)
        (previous-break-p t)
        ;; 最后一个 LINE-BREAK 是否已经生成过空段：块以换行结尾时，这个换行本身
        ;; 就代表末尾空行，结尾逻辑不能再补一条。
        (last-line-break-empty-p nil))
    (labels ((flush-current ()
               (when current
                 (push (nreverse current) paragraphs)
                 (setf current '()))))
      (dolist (node nodes)
        (case (doc:node-kind node)
          (:line-break
           (if current
               (progn
                 (flush-current)
                 (setf last-line-break-empty-p nil))
               (if (and *preserve-blank-lines* previous-break-p)
                   (progn
                     (push (make-empty-paragraph index) paragraphs)
                     (setf last-line-break-empty-p t))
                   (setf last-line-break-empty-p nil)))
           (setf previous-break-p t))
          (:block
           (flush-current)
           (push (list node) paragraphs)
           ;; 块后的 LINE-BREAK 在源码文档里就是**空行**（tree codec 的 :BLANK），
           ;; 要保留成一行；聊天投影关掉 *PRESERVE-BLANK-LINES*，块间靠消息/块段距，
           ;; 不吃空行。以前这里无条件置 NIL，`# H\n\nbody` 的空行被吞掉，标题紧贴
           ;; 正文（2026-11-16 GUI 审查 §2.4）。
           (setf previous-break-p *preserve-blank-lines*
                 last-line-break-empty-p nil))
          (:inline-object
           (if (typeset-display-object-p (doc:node-object node))
               ;; display 对象自己一段：前后文字都不能和它同一行。这里不往
               ;; document 里塞 LINE-BREAK，版面独占一行即可；源码位置/事务
               ;; 不变（用户 2026-11-24：display 公式应单独一行并居中）。
               (progn
                 (flush-current)
                 (push (list node) paragraphs)
                 (setf previous-break-p nil
                       last-line-break-empty-p nil))
               (progn
                 (push node current)
                 (setf previous-break-p nil
                       last-line-break-empty-p nil))))
          (t
           (push node current)
           (setf previous-break-p nil
                 last-line-break-empty-p nil)))
        (incf index))
      (flush-current)
      (when (and *preserve-blank-lines*
                 (null current)
                 (not last-line-break-empty-p)
                 (or (null nodes)
                     (eq :line-break (doc:node-kind (car (last nodes))))))
        ;; 文档末尾的换行后还有一个空行（`a\n` 是两行），空文档也占一行。
        ;; 最后一个 LINE-BREAK 已经生成过空段时不能再补（块以换行结尾的那种）。
        (push (make-empty-paragraph (length nodes)) paragraphs))
      (coerce (nreverse paragraphs) 'vector))))

(defun %display-paragraph-p (paragraph)
  "PARAGRAPH 是独占一段的 display 对象吗（与 %PARAGRAPHS 的切分一致）？"
  (and (listp paragraph)
       (= (length paragraph) 1)
       (eq (doc:node-kind (first paragraph)) :inline-object)
       (typeset-display-object-p (doc:node-object (first paragraph)))))

(defun %continuation-paragraph-p (paragraphs index)
  "PARAGRAPHS[INDEX] 是段内 display 公式后面那半段文字吗？

  %PARAGRAPHS 把段内的 display 公式切成独立一段，公式后面接着的文字于是成了
  下一段；它在文档里还是同一个段落，不是新段落 —— 段首缩进（\\parindent）只给
  真正的段落起点。判定：前一段是 display 对象段，再前一段是文字段（不是块、
  不是空行、也不是另一条公式）。用户 2026-12-17 报「段内公式后面的行不是新
  段落，不应该缩进」。"
  (and (> index 0)
       (%display-paragraph-p (aref paragraphs (1- index)))
       (let ((host (and (> index 1) (aref paragraphs (- index 2)))))
         (and host
              (not (typep host 'empty-paragraph))
              (not (%display-paragraph-p host))
              (not (eq (doc:node-kind (first host)) :block))
              t))))

(defun %paragraph-object-key (document nodes)
  "The in-place edit fingerprint of NODES' inline objects, or NIL.

Object edits keep the node object EQ, so the node list alone cannot tell the
paragraph cache that an object's box changed.  The document-wide object epoch
covers callers that cannot name the node; per-node revisions let an edit that
names its node invalidate only that object's paragraph."
  (labels ((inline-objects (item)
             "ITEM 及其（块）子节点里的行内对象。
块节点整段只有它自己一个节点进段，公式和文字都缩在块里面，只看顶层会把
列表项里的行内公式漏掉 —— 于是原地改公式后段落缓存键不变、宽度留在旧值。"
             (case (doc:node-kind item)
               (:inline-object (list item))
               (:block (loop for child in (doc:node-children item)
                             append (inline-objects child)))
               (t nil))))
    (let ((inline (loop for node in nodes
                        append (inline-objects node))))
      (when inline
        (list (doc:document-object-edit-epoch document)
              (loop for node in inline
                    collect (cons node
                                  (doc:document-object-node-revision
                                   document node))))))))

(declaim (inline %paragraph-annotation-key)
         (ftype (function (hash-table fixnum fixnum) list)
                %paragraph-annotation-key))
(defun %paragraph-annotation-key (annotations base count)
  "本段覆盖范围内的注解记录；不再用全篇 annotation-key 让所有段一起 miss。"
  (loop for index from base below (+ base count)
        append (gethash index annotations)))

(defun %paragraph-key (document width style-context nodes base line-break justify
                       cjk-spacing view-style-key annotation-key annotations
                       first-indent)
  "段落缓存键：宽度/样式/节点/段首下标之外，断行与间距开关也必须算进去。

BASE 是这段首节点在**整个 document** 里的下标。少了它，在上方插入节点后段落内容
不变、下标整体后移，缓存里的行盒仍带旧 NODE-INDEX，光标/命中会错位。

FIRST-INDENT 也在键里：它改变了第一行的断行位置，缩进量变了必须重排这一段。

含行内对象的段落还带对象编辑指纹（见 %PARAGRAPH-OBJECT-KEY）；文本段落不带，
继续命中缓存。"
  (list width first-indent style-context nodes base line-break justify cjk-spacing
        *typeset-section-numbers-p* view-style-key
        ;; 段落只要自己的注解子集；全篇 key 仍用于整版面失效。
        ;; 注意：ANNOTATIONS 表存在但本段没有注解时，局部键就是 NIL，
        ;; 不能再回落到全篇 ANNOTATION-KEY（否则所有段又一起 miss）。
        (if annotations
            (%paragraph-annotation-key annotations base (length nodes))
            annotation-key)
        (%paragraph-object-key document nodes)))

(defun %clone-line (line y &optional justify-width paragraph-key)
  "复制一份按 Y 定位的行；JUSTIFY-WIDTH 给了就把空白拉开到该宽度（段末行别传）。

**盒是拷贝出来的，不是共享的** —— 这是 2026-12-11 用户气泡「文字跑到最左」的根因。
这里会把每个盒的 X 重排成从 0 起的累计宽，`%SHIFT-LINE-X` 之后再叠组对齐位移；如果盒
对象是共享的（段落缓存里的行，以及用同一段落缓存排出来的**已经发布出去的版面**），
这两步就把别人手上的几何改写了。帧线程画到一半的那一帧于是气泡按新坐标、正文按旧坐标：
气泡在右边、字在最左边。实测（2026-12-11，活窗，未修前）：

    :LINE-X 114.0  :FIRST-BOX-X 114.0
    :AFTER-CLONE 0.0        ← 「克隆」把活版面的首盒 X 从 114 改成 0
    :RESTORED 114.0

拷贝之后每个版面拥有自己的盒，排版再也不能改写别人的几何。"
  (flet ((copy-box (box)
           (let* ((type (type-of box))
                  (copier (find-symbol (concatenate 'string "COPY-" (symbol-name type))
                                       (symbol-package type))))
             (if (and copier (fboundp copier))
                 (funcall copier box)
                 (error "盒类型 ~s 没有 copier；%CLONE-LINE 不能共享盒对象（见函数说明）。"
                        type)))))
    (let* ((boxes (mapcar #'copy-box (line-box-boxes line)))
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
       :boxes boxes
       :path (line-box-path line)
       ;; 行尾那串被裁掉的空白也要带过来：光标落在里面时要靠它算 x（见 LAYOUT-CARET）。
       :trailing (mapcar #'copy-box (line-box-trailing line))
       :width (line-box-width line)
       :height (line-box-height line)
       :ascent (line-box-ascent line)
       :descent (line-box-descent line)
       :node-first (line-box-node-first line)
       :node-last (line-box-node-last line)
       ;; CM3 T2：克隆行必须带上文档缝隙，否则折行/组合之后几何层看不到位置。
       :start-position (line-box-start-position line)
       :end-position (line-box-end-position line)
       :paragraph-key paragraph-key
       :y y))))

(defun %equation-label-pieces (value)
  (cond
    ((stringp value) (list (list value nil)))
    ((typep value 'doc:text-run)
     (list (list (doc:node-text value) value)))
    ((typep value 'doc:line-break)
     (list (list " " nil)))
    ((typep value 'doc:node)
     (list (list (doc:node-plain-text value) nil)))
    ((listp value)
     (loop for item in value append (%equation-label-pieces item)))
    (t (list (list (princ-to-string value) nil)))))

(defun %equation-label-piece-style (node text style-context)
  (when (and style-context node)
    ; swallow-ok: 公式编号样式探测回落；编号文本仍按默认样式排版
    (ignore-errors
      (getf (funcall style-context node 0 (length text)
                     (doc:node-attributes node))
            :text-style))))

(defun %equation-label-boxes (value metrics width style-context)
  (if (stringp value)
      (let ((box (%make-decoration-text-box metrics nil value :equation-number)))
        (setf (box-x box) (max 0 (- width (box-width box))))
        box)
      (let ((boxes '())
            (x 0.0)
            (height 0.0)
            (depth 0.0))
        (dolist (piece (%equation-label-pieces value))
          (let ((text (first piece))
                (node (second piece)))
            (when (and text (plusp (length text)))
              (let* ((style (if node
                                (%equation-label-piece-style
                                 node text style-context)
                                nil))
                     (box (%make-decoration-text-box
                           metrics style text :equation-number)))
                (setf (box-x box) x)
                (incf x (box-width box))
                (setf height (max height (box-height box))
                      depth (max depth (box-depth box)))
                (push box boxes)))))
        (let ((hbox (make-hbox
                     :children (nreverse boxes)
                     :width x :height height :depth depth
                     :source :equation-number)))
          (setf (box-x hbox) (max 0 (- width x)))
          hbox))))

(defun %paragraph-line-clones (paragraph-lines metrics style width indent
                               justify number paragraph-key first-indent
                               style-context)
  "把 PARAGRAPH-LINES（带盒）克隆成可按 Y 放置的行；缩进/两端对齐/公式编号都算好。

INDENT 是整段缩进（每一行都让），FIRST-INDENT 只加在**第一行**（LaTeX 的
\\parindent：段首缩进两字符，续行回到左边距）。
INITIAL 的逐行处理与惰性恢复共用这一处，保证恢复出来的盒与首次排版逐像素一致。
返回的 Y 一律是 0，调用方放置时再设 Y。"
  (let ((count (length paragraph-lines))
        (index 0)
        (line-number 0)
        (clones '()))
    (dolist (line paragraph-lines)
      (let ((cloned (%clone-line line 0
                                 (and justify (< (incf index) count) width)
                                 paragraph-key)))
        (let ((shift (+ indent (if (zerop line-number) first-indent 0))))
          (when (and shift (plusp shift))
            (%shift-line-x cloned shift)))
        (when number
          (setf (line-box-boxes cloned)
                (append (line-box-boxes cloned)
                        (list (%make-equation-number-box
                               number metrics
                               (max 0 (- (or (getf style :align-width)
                                             width)
                                         indent
                                         (if (zerop line-number) first-indent 0)
                                         +equation-number-gap+))
                               style-context)))))
        (incf line-number)
        (push cloned clones)))
    (nreverse clones)))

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

(defun %equation-number-box-p (box)
  "BOX 是公式编号那条「贴在右边距上」的盒吗？"
  (eq (box-source box) :equation-number))

(defun %shift-line-x (line dx)
  "把一行的所有盒右移 DX（右对齐/居中用；y 不变）。

公式编号盒不跟着走：它的 x 是相对**可用宽度**算好的（右边距），居中的位移是给
公式本身的；跟着走会把号从边距推到正文里（见 %MAKE-EQUATION-NUMBER-BOX）。"
  (when (and dx (plusp dx))
    (dolist (box (line-box-boxes line))
      (unless (%equation-number-box-p box)
        (incf (box-x box) dx)))
    (incf (box-x line) dx))
  line)

(defvar *typeset-hidden-node-p* nil
  "排版时跳过哪些顶层节点（折叠用）。NIL = 不隐藏；编辑器在调用类型排版前绑定。")

(defvar *typeset-hidden-key* nil
  "隐藏集合的版面缓存指纹；与 *TYPESET-HIDDEN-NODE-P* 一起由编辑器绑定。")

(defun %hidden-paragraph-p (paragraph nodes hidden-node-p)
  "PARAGRAPH 是否整体落在折叠隐藏区。

空段落拿它开头的 line-break 节点问；普通段落问第一个节点。调用方已经保证
HIDDEN-NODE-P 非空。"
  (if (typep paragraph 'empty-paragraph)
      (let ((index (empty-paragraph-index paragraph)))
        (and (< index (length nodes))
             (funcall hidden-node-p (aref nodes index))))
      (funcall hidden-node-p (first paragraph))))

(defun %make-equation-number-box (value metrics width style-context)
  "A tag box for VALUE, set at the right edge of WIDTH.

The box belongs to no document node (node index -1, empty path) and its SOURCE is
:equation-number, which keeps %SHIFT-LINE-X from moving it when the formula line
is centered or justified: the number sits in the margin, the formula keeps the
text width.  When the formula is wide enough to reach the tag, the tag steps left
instead of shrinking the formula.
"
  (%equation-label-boxes value metrics width style-context))

(defparameter *lazy-boxes-threshold* (* 3 512 1024)
  "文档纯文本超过这么多字符时用惰性盒：行只留几何，盒按查询/视口重建。

1.5Mi 字符让 4MiB 档与 6MB 中文页也进入惰性路径（实测 4MB/2 万段 lazy 比 eager
略快、RSS 更低）；40MB 中文多段页同理。单段超大文本仍是同一个段，收益有限，另由
`*DOCUMENT-MAX-TEXT-RUN-CHARACTERS*` / `*DOCUMENT-MAX-CJK-TEXT-RUN-CHARACTERS*`
挡住。")

(defparameter *lazy-boxes-cache-capacity* 128
  "惰性盒同时保留的「已恢复段落」数；超过按最久未用逐段丢掉盒。")

(defun %document-text-length (nodes)
  "粗算纯文本字符数；不拼字符串。"
  (loop for node across (if (vectorp nodes) nodes (coerce nodes 'vector))
        sum (case (doc:node-kind node)
              (:text (length (or (doc:node-text node) "")))
              (:line-break 1)
              (:inline-object
               (length (or (doc:node-plain-text node) "")))
              (:block (%document-text-length (doc:node-children node)))
              (t 0))))

(defun %typeset-paragraph-flow (document metrics width style-context line-break
                                 justify cjk-spacing annotations boundaries
                                 old-cache lazy-p paragraphs node-indices numbering
                                 paragraph-style new-cache lazy-sources
                                 old-lazy-sources view-style-key annotation-key
                                 lines y max-width)
  "Lay out PARAGRAPHS into LINES; the body of %TYPESET-DOCUMENT before layout.

Extracted verbatim in S2: the outer function now only prepares the paragraph
list/numbering/lazy state and, after this returns, wraps the resulting lines in
a LAYOUT.  Keeping the flow here makes the main function a read: prepare ->
typeset paragraphs -> assemble layout."
    (let ((pending '())
          (pending-group :none)
          (pending-align :left)
          (pending-align-width width)
          ;; 当前组的段后留白（同组最后一段的 :AFTER 说了算）。要等组真正落下去
          ;; （下一组开始 / 篇末）才加进 Y：它属于**整组**，不是组里每一行。
          (pending-after 0)
          ;; 上一组真正落下去时用掉的段后留白。下一段的段前留白要和它**合并**
          ;; （取大者），不是相加 —— LaTeX/TeX 的 \\addvspace 与 CSS 的 margin
          ;; 塌缩都是这个规矩：公式下面既算 \\belowdisplayskip 又算段间距，加在
          ;; 一起就空出两倍；塌缩之后 display 公式的上下留白正好等于 LaTeX 的
          ;; 10pt（见 DOCUMENT-SURFACE-DEFAULT-PARAGRAPH-STYLE）。
          (last-after 0))
      (labels ((flush ()
                 ;; 同一 GROUP 的段落（聊天里是一条消息的所有行）一起右对齐：
                 ;; 每行左边缘对齐到「可用宽 - 这段最宽行」，不是逐行右对齐。
                 (when pending
                   (let ((group-lines (nreverse pending)))
                     (when (member pending-align '(:right :center))
                       (let* ((natural (loop for line in group-lines
                                             maximize (line-box-width line)))
                              (dx (- pending-align-width natural))
                              (dx (if (eq pending-align :center)
                                      (/ dx 2)
                                      dx)))
                         (dolist (line group-lines)
                           (%shift-line-x line dx))))
                     (dolist (line group-lines)
                       (push line lines)))
                   ;; 组后留白：文字外面还有一圈 padding 的组（聊天的用户气泡）得把
                   ;; padding 交出来，下一组才不会从「文字下沿」起排、压在气泡下沿上
                   ;; （用户 2026-11-04 报「已完成…用时…和气泡有重合部分」）。放在
                   ;; FLUSH 里而不是每段之后：气泡只有一条消息的**最后一行**下面有
                   ;; padding，逐段加会把一条多行消息的行距撑开。
                   (incf y pending-after)
                   (setf last-after pending-after)
                   (setf pending '()
                         pending-group :none
                         pending-after 0
                         ;; The next paragraph starts left-aligned unless it
                         ;; asks otherwise.  Keeping the previous display
                         ;; formula's :CENTER here shifted a following blank
                         ;; line (and its caret) to the middle of the page
                         ;; (user 2026-11-24).
                         pending-align :left
                         pending-align-width width))))
        (loop for paragraph across paragraphs
          for paragraph-index from 0
          do (let* ((empty (typep paragraph 'empty-paragraph))
                 ;; 段内 display 公式后面的文字不是新段落（用户 2026-12-17 报
                 ;; 「段内公式后面的行不是新段落，不应该缩进」）：%PARAGRAPHS 把
                 ;; 公式切成独立一段，紧跟着的文字段只是同一段的后半截。
                 (continuation-p (and (not empty)
                                      (%continuation-paragraph-p paragraphs paragraph-index)))
                 ;; BASE 在算样式之前就要拿到：段落样式是 `(lambda (nodes width base) ...)`，
                 ;; 版头（题名/作者/单位/摘要）不缩进的判定靠它。
                 (base (if empty
                           (empty-paragraph-index paragraph)
                           (gethash (first paragraph) node-indices 0)))
                 (style (and (not empty) paragraph-style
                             (funcall paragraph-style paragraph width base)))
                 ;; 空行没有节点属性，别把它当成「另一个组」：它会打断聊天用户气泡
                 ;; 的右对齐（组一变就 flush）。留在当前组里，只贡献一行高度。
                 (group (if empty pending-group (getf style :group)))
                 ;; 段首缩进：宽度让出 INDENT，行再整体右移。聊天用它把展开的过程串
                 ;; 成员行缩进一档（它们在总账那一行里面）。
                 (indent (if empty 0 (or (getf style :indent) 0)))
                 (wrap-width (max 1 (- (or (and (not empty) (getf style :width)) width)
                                       indent)))
                 ;; 首行缩进（\parindent）：只缩第一行，续行不缩。段落样式键
                 ;; :FIRST-INDENT（像素），比整行还宽就没有意义，夹到 1px 以内。
                 (first-indent (if (or empty continuation-p)
                                   0
                                   (let ((value (or (getf style :first-indent) 0)))
                                     (if (and (numberp value) (plusp value))
                                         (min value (max 0 (- wrap-width 1)))
                                         0))))
                 (before (if empty 0 (or (getf style :before) 0))))
            ;; 组变了（或本来就不分组）先把上一组落下去。
            (when (or (null group)
                      (not (equal group pending-group)))
              (flush))
            ;; 段前留白与上一组的段后留白合并取大者（塌缩），不叠加。
            ;;
            ;; **版面顶端不吃段前留白**：`Y` 还是 0 就是第一段，上面没有内容需要
            ;; 隔开；照加只会让整篇正文从版面顶部往下沉一段（编辑面板顶上那一截
            ;; 白 —— 面包屑已经删掉了，白却还在，用户 2026-12-06 报）。
            (when (and (plusp before) (plusp y))
              (incf y (if (plusp last-after)
                          (max 0.0 (- before last-after))
                          before))
              (setf last-after 0))
            (let* ((key (and (not empty)
                             (%paragraph-key document wrap-width style-context
                                             paragraph base line-break justify
                                             cjk-spacing view-style-key
                                             annotation-key annotations
                                             first-indent)))
                   (cached (and key old-cache (gethash key old-cache))))
              (labels ((build-paragraph-lines ()
                       (if cached
                           cached
                           (if empty
                               (list (make-empty-line-box
                                      metrics (empty-paragraph-index paragraph)
                                      (vector (empty-paragraph-index paragraph))))
                               (if (and (= (length paragraph) 1)
                                        (eq (doc:node-kind (first paragraph)) :block))
                                   (let* ((context (make-typeset-context
                                                    :metrics metrics :width wrap-width
                                                    :style-context style-context
                                                    :annotations annotations
                                                    :boundaries boundaries
                                                    :line-break line-break
                                                    :justify justify
                                                    :cjk-spacing cjk-spacing
                                                    :document document
                                                    :numbering numbering))
                                          (*typeset-path* (vector base))
                                          (box (typeset-node (first paragraph) context)))
                                     (list (make-line-box
                                            :boxes (list box)
                                            :node-first base
                                            :node-last base
                                            :width (box-width box)
                                            :height (+ (box-height box) (box-depth box))
                                            :ascent (box-height box)
                                            :descent (box-depth box))))
                                   (typeset-paragraph paragraph metrics wrap-width
                                                :document document
                                                :numbering numbering
                                                      :style-context style-context
                                                      :annotations annotations
                                                      :boundaries boundaries
                                                      :line-break line-break
                                                      :justify justify
                                                       :cjk-spacing cjk-spacing
                                                       :first-indent first-indent
                                                       :base-index base))))))
              (let* ((paragraph-lines (build-paragraph-lines))
                     ;; 这一段的行距：整段一个值，行内对象把某行撑高也不改行距。
                     ;; 空段落是一整行空白，它本身就是间距，不再叠行距。
                     (leading (if empty 0 (%paragraph-leading style paragraph-lines)))
                     ;; 这一段就是一条 display 公式吗？是的话这一行右边距上要挂编号。
                     (number (and (not empty)
                                  (null (rest paragraph))
                                  (gethash (first paragraph) *equation-numbers*))))
                (unless (and lazy-p key)
                  (setf (gethash key new-cache) paragraph-lines))
                (unless empty
                  (setf pending-group group
                        pending-align (getf style :align :left)
                        pending-align-width (or (getf style :align-width) width)
                        pending-after (or (getf style :after) 0)))
                (let ((clones (%paragraph-line-clones
                               paragraph-lines metrics style wrap-width indent
                               justify number key first-indent style-context)))
                  ;; 段内续行只吃 INTRA 那一档行距，段与段之间仍是整档 LEADING：
                  ;; 折行的长文才看得出「同一段」，换段才明显（见
                  ;; *INTRA-PARAGRAPH-LEADING-SCALE*）。
                  (let ((intra (round (* leading *intra-paragraph-leading-scale*)))
                        (last-index (1- (length clones))))
                    (loop for cloned in clones
                          for index from 0
                          do (setf (line-box-y cloned) y)
                             (push cloned pending)
                             (incf y (+ (line-box-height cloned)
                                        (if (< index last-index) intra leading)))
                             (setf max-width
                                   (max max-width
                                        (+ indent
                                           (if (zerop index) first-indent 0)
                                           (line-box-width cloned))))))
                  (when (and lazy-p key)
                    (let* ((old-source (gethash key old-lazy-sources))
                           (reuse-build (and old-source
                                             (eq (getf old-source :metrics) metrics)
                                             (eql (getf old-source :number) number))))
                      (setf (gethash key lazy-sources)
                            (list :targets clones
                                  :metrics metrics
                                  :number number
                                  :build (if reuse-build
                                             (getf old-source :build)
                                             (lambda ()
                                               (%paragraph-line-clones
                                                (funcall #'build-paragraph-lines)
                                                metrics style wrap-width indent
                                                justify number key
                                                first-indent style-context)))))
                      ;; 只留几何；盒等 ensure-line-boxes 再建。几何克隆同时进
                      ;; paragraph-cache：下一次 layout 直接克隆几何，不再排版整段。
                      (dolist (cloned clones)
                        (setf (line-box-boxes cloned) nil
                              (line-box-trailing cloned) nil))
                      (setf (gethash key new-cache) clones))))))
              ;; 不分组（普通 document）每段自己结束，避免把全篇当一组。
              (unless group
                (flush)))))
      (flush))
  (values lines y max-width)))

(defgeneric typeset-document-equation-label-map (document &key numbering)
  (:documentation
   "Optional map (equation node -> displayed label string) for layout equation numbers.
NIL uses the core \"(n)\" labels.  NUMBERING, when supplied, is the caller's
already-computed DOCUMENT-NUMBERING; implementations must not walk the document
again.")
  (:method (document &key numbering)
    (declare (ignore document numbering))
    nil))

(defgeneric typeset-document-list-marker (document node context)
  (:documentation
   "Optional generated marker string for a list-item node; NIL uses the core default.
DOCUMENT is the typeset context's document; NODE is the :list-item block.")
  (:method (document node context)
    (declare (ignore document node context))
    nil))

(defgeneric typeset-document-heading-label-map (document &key numbering)
  (:documentation
   "Optional documentation-mode heading prefix map (node -> prefix value).

The value may be a string or inline document nodes (text-run/string lists).  The
default is NIL: the engine builds prefixes from DOCUMENT-NUMBERING.  Modes such
as eikonal specialize this to supply their display-slot labels.  NUMBERING, when
supplied, is the caller's already-computed DOCUMENT-NUMBERING; implementations
must not walk the document again.")
  (:method ((document t) &key numbering)
    (declare (ignore document numbering))
    nil))

(defun %typeset-document (document metrics width style-context line-break justify
                                  cjk-spacing annotations boundaries old
                                  paragraph-style equation-numbers view-style-key
                                  annotation-key)
  (let* ((nodes (doc:document-nodes document))
         ;; 聊天摊平投影的节点带 :MESSAGE；它的空行是消息间距，不是源码空行。
         (*preserve-blank-lines*
           (and *preserve-blank-lines*
                (not (some (lambda (node)
                             (getf (doc:node-attributes node) :message))
                           nodes))))
         (paragraphs (%paragraphs nodes))
         (hidden-node-vector
           (and *typeset-hidden-node-p* (coerce nodes 'vector)))
         (paragraphs (if hidden-node-vector
                        (remove-if (lambda (paragraph)
                                     (%hidden-paragraph-p
                                      paragraph hidden-node-vector
                                      *typeset-hidden-node-p*))
                                   paragraphs)
                        paragraphs))
         (node-indices (make-hash-table :test #'eq))
         (numbering (document-numbering document))
         (*section-numbers* (if *typeset-section-numbers-p*
                                (or (typeset-document-heading-label-map
                                     document :numbering numbering)
                                    (let ((table (make-hash-table :test #'eq)))
                                      (dolist (entry (document-numbering-heading-order
                                                      numbering))
                                        (setf (gethash (car entry) table)
                                              (concatenate 'string (cdr entry) " ")))
                                      table))
                                (make-hash-table :test #'eq)))
         (*equation-numbers* (if equation-numbers
                                 (or (typeset-document-equation-label-map
                                      document :numbering numbering)
                                     (let ((table (make-hash-table :test #'eq)))
                                       (dolist (entry (document-numbering-equation-order
                                                       numbering))
                                         (setf (gethash (car entry) table)
                                               (format nil "(~a)" (cdr entry))))
                                       table))
                                 (make-hash-table :test #'eq)))
         (lazy-p (and *lazy-boxes-threshold*
                      (> (%document-text-length nodes) *lazy-boxes-threshold*)))
         (lazy-sources (make-hash-table :test #'equal))
         (old-lazy-sources (or (and old
                                    (layout-%lazy-boxes-p old)
                                    (layout-%lazy-sources old))
                               (make-hash-table :test #'equal)))
         (old-cache (and old (layout-paragraph-cache old)))
         (new-cache (make-hash-table :test #'equal))
         (lines '())
         (y 0.0)
         (max-width 0.0))
    (loop for node in nodes
          for i from 0
          do (setf (gethash node node-indices) i))
    (multiple-value-bind (flow-lines flow-y flow-width)
        (%typeset-paragraph-flow document metrics width style-context line-break
                                 justify cjk-spacing annotations boundaries
                                 old-cache lazy-p paragraphs node-indices numbering
                                 paragraph-style new-cache lazy-sources
                                 old-lazy-sources view-style-key annotation-key
                                 lines y max-width)
      (setf lines flow-lines y flow-y max-width flow-width))
    (let* ((line-vector (coerce (nreverse lines) 'vector))
           (index (make-array (length line-vector))))
      (loop for line across line-vector
            for i from 0
            do (setf (aref index i) (line-box-y line)))
      (let ((layout (make-layout :document document
                                 :lines line-vector
                                 :flows (vector line-vector)
                                 :index index
                                 :width max-width
                                 :height y
                                 :numbering numbering
                                 :paragraph-cache new-cache)))
        (setf (layout-%lazy-boxes-p layout) lazy-p
              (layout-%lazy-sources layout) lazy-sources
              (layout-%lazy-capacity layout) *lazy-boxes-cache-capacity*)
        layout))))

(defparameter *soft-wrap-p* t
  "NIL 时排版**不软换行**：每个源码行只出一个视觉行（超宽就裁切）。

这是**排版层**的开关，不是 document 的：document 仍是一行一个节点，位置/事务/注解
都不受影响（见 documentation/typesetting.md §17）。回退顺序：surface 的
`layout-line-break :none` → 本开关 NIL → `C-x C-v` 回 line view。

实现上就是把有效宽度放大到无穷：断行逻辑本身不用分支，`layout-cache-key` 带的是
有效宽度，所以切换开关必然重建 layout，不会拿到旧缓存。")

(defun typeset-document (document metrics &key (width 800) style-context
                                                (line-break :greedy) justify
                                                cjk-spacing paragraph-style
                                                equation-numbers
                                                view-style-key)
  "排 DOCUMENT；同 document/revision/宽度/度量/样式函数/注解位置/断行策略
返回同一个 layout。LINE-BREAK 是 :GREEDY（默认）或 :OPTIMAL。

PARAGRAPH-STYLE 是 `(lambda (nodes width base) ...)`（BASE 是这段首节点在文档里的
下标），返回这一段的
`(:width :align :align-width :group :before :after :indent :first-indent)` 或
NIL；聊天用它把用户消息按主题的最大宽度右对齐、给消息之间留间距；文档页用
`:FIRST-INDENT` 做段首缩进（\parindent：只缩第一行，见 %PARAGRAPH-LINE-CLONES）。
不给就是原来的全局宽度/左对齐。

EQUATION-NUMBERS 为真时，每条顶层 display 公式按文档顺序得到 `(1)`、`(2)`……，号排在
正文右边缘、和公式同基线。号是排版产物（和节号一样），不写进 document：插入一条公式，
后面的号自动重排。页面视图打开它；聊天的摊平投影不开，消息里的公式不带号。

`:BEFORE` 是段前留白（像素）：在这段第一行之前。`:AFTER` 是**组**后留白：同一
`:GROUP` 的最后一段说了算，等这一组整个落下去之后才加进 Y（没有 `:GROUP` 时就是段后）。
它给「文字外面还有一圈 padding」的东西用 —— 聊天的用户气泡是典型：气泡下沿在文字下沿
之外，下一段必须从气泡外沿起排，见 CHAT-PARAGRAPH-STYLE。"
  (typeset-document-prepare document)
  ;; Derived display caches (e.g. footnote numbers) are refreshed before the
  ;; layout key is computed; providers must keep this a pure cache refresh.
  (doc:document-prepare-display document)
  (let* ((width (if *soft-wrap-p* width most-positive-fixnum))
         (annotation-key (%annotation-key document))
         (key (list (doc:document-revision document)
                    (doc:document-edit-epoch document) width metrics
                    style-context annotation-key line-break justify cjk-spacing
                    paragraph-style *typeset-hidden-key*
                    *typeset-section-numbers-p* equation-numbers
                    view-style-key))
         (old (gethash document *layouts*)))
    (if (and old (equal key (layout-cache-key old)))
        old
        ;; 只有缓存不命中才把每条注解展开到覆盖的节点；命中时只付 O(注解数) 的指纹。
        (multiple-value-bind (annotations boundaries)
            (%annotation-tables document)
          ;; 字体/字号/视图样式变了，旧 layout 的段落缓存不能复用（它的 key 里
          ;; 只有 style-context 函数符号，不含解析后的 base style）。
          (let ((old (and old
                          (equal view-style-key
                                 (car (last (layout-cache-key old))))
                          old)))
            (let ((layout (%typeset-document document metrics width style-context
                                             line-break justify cjk-spacing
                                             annotations boundaries old
                                             paragraph-style equation-numbers
                                             view-style-key annotation-key)))
            (setf (layout-cache-key layout) key
                  (layout-version layout) (if old (1+ (layout-version old)) 1)
                  (gethash document *layouts*) layout)
            layout))))))

(defun layout-invalidate (layout)
  "丢掉 LAYOUT 的段落缓存。

没有按节点的失效参数：段落缓存键已经包含「段内容 + 段首下标 + 宽度/样式」，
一次编辑只会让受影响的段 miss，其余段仍然命中；再提供一个收下 FROM-NODE 却
不实现的参数只会让调用方以为局部失效已经发生（D8）。
"
  (clrhash (layout-paragraph-cache layout))
  (setf (layout-version layout) (1+ (layout-version layout)))
  layout)

(defun layout-invalidate-all ()
  (clrhash *layouts*)
  nil)
