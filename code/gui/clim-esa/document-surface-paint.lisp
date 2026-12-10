;;; 绘制：选区/光标/文本/对象，以及动画图片的局部重绘时钟。
;;; 布局/光标/滚动见 DOCUMENT-SURFACE-{LAYOUT,CARET,SCROLL}.LISP。
(cl:in-package #:eikonal.editor.surface)

;;; ---------------------------------------------------------------------------
;;; 绘制
;;; ---------------------------------------------------------------------------

(defun document-surface-selection-ink ()
  (or (with-noted-errors () (eikonal.theme:face-ink :region :background nil))
      +document-surface-selection-ink+))

(defun document-selection-text-range (document range)
  "RANGE clipped to its ordinary text portion, or NIL when none is left.

Inline-object endpoints are drawn by the object itself; the document surface
must not paint the whole node under it.  This drops the object endpoints and
keeps the text before/after (and between) them."
  (declare (ignore document))
  (let* ((start (doc:document-range-start range))
         (end (doc:document-range-end range)))
    (when (and start end)
      (let* ((start-internal (doc:document-position-internal start))
             (end-internal (doc:document-position-internal end))
             (start-index (doc:document-position-index start))
             (end-index (doc:document-position-index end))
             (text-start (if start-internal
                             (doc:make-document-position
                              (1+ start-index) 0)
                             start))
             (text-end (if end-internal
                           (doc:make-document-position end-index 0)
                           end)))
        (when (or (< (doc:document-position-index text-start)
                     (doc:document-position-index text-end))
                  (and (= (doc:document-position-index text-start)
                          (doc:document-position-index text-end))
                       (< (doc:document-position-offset text-start)
                          (doc:document-position-offset text-end))))
          (doc:make-document-range text-start text-end))))))

(defun document-surface-draw-selection (pane layout draw-y &key y-min y-max)
  "在 (X, Y) 之前把选区的底色画在文字下面。

Y-MIN/Y-MAX 是版面坐标的纵向范围：给了就只算这个带里的选区矩形。大选区每次重画
都把几千个矩形重新构造一遍会拖慢按键（用户 2026-11-30 报选区操作尤其卡）。"
  (let* ((session (document-surface-session pane))
         (range (and session
                     (base:view-state-selection
                      (base:session-view-state session)))))
    (when (and range (not (doc:range-empty-p range)))
      (let* ((document (and session (base:session-document session)))
             (text-range (and document
                              (document-selection-text-range document range))))
        ;; 对象内部端点由对象自己画；这里只铺普通文本那几段，避免整条公式
        ;; 被一层节点底色盖住。
        (when text-range
          (let ((ink (document-surface-selection-ink)))
            (dolist (rect (eikonal.typesetting:layout-selection-rects
                           layout text-range :y-min y-min :y-max y-max))
              (destructuring-bind (x y width height) rect
                (let ((x1 (eikonal.editor.surface:document-surface-layout-x->pane-x
                           x pane))
                      (y1 (+ y draw-y))
                      (x2 (eikonal.editor.surface:document-surface-layout-x->pane-x
                           (+ x width) pane))
                      (y2 (+ y draw-y height)))
                  ;; CG1.3：选区底色也走高亮记录。
                  (eikonal.clim:replay-output-record
                   (eikonal.typesetting.clim:add-typeset-highlight-record
                    pane x1 y1 (- x2 x1) (- y2 y1)
                    :ink ink :role :selection)
                   pane))))))))))

(defun %document-surface-text-editing (pane)
  "输入法正在组合的 (values TEXT CARET)；没有就 NIL。"
  (with-noted-errors ()
    (let ((port (eikonal.clim:port pane)))
      (when port
        (eikonal.clim:text-editing-state port pane)))))

(defun document-surface-caret-ink ()
  "光标块的颜色：主题 `cursor' face 的**背景**（白底上那个蓝），取不到才用旧常量。

不要用 `:foreground'：那是反白文字的白，画在白底上等于没有光标。"
  (or (with-noted-errors () (eikonal.theme:face-ink :cursor :background nil))
      (eikonal.clim:make-rgb-color 0.28 0.47 1.00)))

(defun document-surface-caret-text-ink ()
  "光标块里那个反白字的颜色（主题 `cursor' face 的前景）。"
  (or (with-noted-errors () (eikonal.theme:face-ink :cursor :foreground nil))
      eikonal.clim:+white+))

(defun document-surface-caret-block-insets (ascent descent)
  "光标块从行盒上下各让进多少像素：上 10%、下 5%。

与其线宽和字高匹配，字号/UI 缩放一变也不会显得顶着行边（与旧编辑区光标的取法一致）。"
  (let ((height (+ ascent descent)))
    (values (round (* height 0.10))
            (round (* height 0.05)))))

(defparameter *document-surface-blank-caret-width-ratio* 0.5
  "光标落点没有字符时，光标块宽度的**封顶**（占行高 ascent+descent 的比例）。

字符格宽本身量一个半角英文字母（见 `DOCUMENT-SURFACE-BLANK-CARET-WIDTH`）；这个比例只
用来封顶，免得某个字体把参考字报成整行宽。")

(defun document-surface-blank-caret-width (pane ascent descent)
  "光标落点**没有字符**可踩（行尾、空行、块边界）时的光标块宽度：**英文半角字符宽**。

两次修的是同一处，方向相反：起先是 `STREAM-CHARACTER-WIDTH #\\Space`，等比正文字体里
空格只有 4px，光标细成一根竖条（用户 2026-12-09「在空白处，光标应该是宽光标」）；后来
改成「行高的一半」，可大字号行（标题行高 50）那就有 25px —— 正好是一个汉字宽，光标突然
变成全角方块（用户 2026-12-09「默认光标宽度过宽，是全角字符宽度，改成英文半角字符宽度」）。

现在量的是半角英文参考字（`#\\0`，任何字体里都是半角）的宽度，行高比例只当封顶，
2px 兜底。"
  (let* ((height (+ (or ascent 0) (or descent 0)))
         (cap (round (* height *document-surface-blank-caret-width-ratio*)))
         (half (with-noted-errors ()
                 (eikonal.clim:stream-character-width pane #\0))))
    (max 2 (or (and half (plusp half) (min half cap)) cap))))

(defun %caret-cell-by-path (layout path offset)
  "块内位置：按路径找文字盒，回答 (values WIDTH CHARACTER STYLE)；没有给 NIL。

走 `LAYOUT-PATH-TEXT-BOX-AT` 的路径索引（以前每个方向键都 `MAP-BOX-TREE` 扫
全篇盒树，目录内移动 13–22ms/键）。
"
  (multiple-value-bind (box line)
      (eikonal.typesetting:layout-path-text-box-at
       layout path offset :strict-end t)
    (declare (ignore line))
    (when box
      (let* ((start (eikonal.typesetting:text-box-start box))
             (string (eikonal.typesetting:text-box-string box))
             (relative (- offset start))
             (offsets (eikonal.typesetting:text-box-offsets box)))
        (when (< relative (length string))
          (values (- (aref offsets (1+ relative))
                     (aref offsets relative))
                  (char string relative)
                  (eikonal.typesetting:text-box-style box)))))))

(defun %line-first-text-boxes (line)
  "LINE 里（必要时下钻进「装块」的行盒）最靠前的**文字盒**列表。

块文档的顶层行盒里只有一个 BLOCK-BOX（标题、目录、代码卡都这样），文字在它自己的
行盒里：方块要反白那个字，就得下钻一层拿到真正带字符的盒。"
  (labels ((descend (line)
             (let ((boxes (eikonal.typesetting:line-box-boxes line)))
               (or (let ((texts (remove-if #'eikonal.typesetting:text-box-line-prefix-p
                                           (remove-if-not #'eikonal.typesetting:text-box-p
                                                          boxes))))
                     (and texts texts))
                   (let ((block (find-if (lambda (box)
                                           (typep box 'eikonal.typesetting:block-box))
                                         boxes)))
                     (when block
                       (let ((child (find-if (lambda (child)
                                               (typep child 'eikonal.typesetting:line-box))
                                             (eikonal.typesetting:vbox-children block))))
                         (and child (descend child)))))))))
    (descend line)))

(defun document-surface-caret-cell (layout node-index offset
                                    &optional prefer-next-line position prefix)
  "光标所在格的 (values WIDTH CHARACTER STYLE)；行尾/对象上没有字符时给 NIL。

块内位置（路径多于一层）走 `%CARET-CELL-BY-PATH`。其余位置先按 `LAYOUT-CARET` 选行，
候选盒由 `%LINE-FIRST-TEXT-BOXES` 给（它会下钻进「装块」的行盒，块文档的顶层行盒里
只有块盒）；先取 `TEXT-BOX-NODE-INDEX` 对得上的盒，没有就取第一个覆盖 OFFSET 的盒。

第二条兜底是**块节点上的位置**（路径长 1、顶层就是整块）：块里文字盒的
`TEXT-BOX-NODE-INDEX` 是块内局部下标，和块下标只是碰巧相等，所以不能只按它挑。少了
这条，方块只有底色，把那个字整个盖住而不反白（用户 2026-12-10 报「从聊天区切到编辑区，
光标在第一个 T 上，位置有偏差，而且盖住了 T，没有反色显示」）。

PREFIX 非 NIL 时光标停在**生成的行首前缀**（节号、圆点）里：格宽与反白字都取那个
前缀盒的第 PREFIX 个字符，所以方块里显示的是节号本身（看起来就是一段普通只读文字）。
"
  (let ((path (and position
                   (doc:document-position-path position))))
    (when prefix
      (multiple-value-bind (box line x y ascent descent first-text)
          (eikonal.typesetting:layout-path-line-prefix layout path offset)
        (declare (ignore line x y ascent descent first-text))
        (when box
          (let* ((string (eikonal.typesetting:text-box-string box))
                 (offsets (eikonal.typesetting:text-box-offsets box))
                 (relative (min (max prefix 0) (max 0 (1- (length offsets))))))
            (return-from document-surface-caret-cell
              (when (< relative (length string))
                (values (- (aref offsets (1+ relative))
                           (aref offsets relative))
                        (char string relative)
                        (eikonal.typesetting:text-box-style box))))))))
    (when (and path (> (length path) 1))
      (return-from document-surface-caret-cell
        (%caret-cell-by-path layout path offset))))
  (let ((range (with-noted-errors ()
                 (eikonal.typesetting:layout-line-range-for-node
                  layout node-index))))
    (when range
      (let* ((lines (eikonal.typesetting:layout-lines layout))
             (caret-y (nth-value
                       1 (eikonal.typesetting:layout-caret
                          layout (doc:make-document-position node-index offset)
                          :prefer-next-line prefer-next-line)))
             (candidates
               (loop for line-index from (car range) below (cdr range)
                     for line = (progn
                                  (eikonal.typesetting:ensure-line-boxes
                                   layout (aref lines line-index))
                                  (aref lines line-index))
                     when (or (null caret-y)
                              (= (eikonal.typesetting:line-box-y line) caret-y))
                       append (%line-first-text-boxes line))))
        (flet ((take-from (boxes)
                 (dolist (box boxes)
                   (let* ((start (eikonal.typesetting:text-box-start box))
                          (string (eikonal.typesetting:text-box-string box))
                          (relative (- offset start))
                          (offsets (eikonal.typesetting:text-box-offsets box)))
                     (when (and (not (minusp relative)) (< relative (length string)))
                       (return-from document-surface-caret-cell
                         (values (- (aref offsets (1+ relative))
                                    (aref offsets relative))
                                 (char string relative)
                                 (eikonal.typesetting:text-box-style box))))))))
          (or (take-from (remove-if-not
                          (lambda (box)
                            (= (eikonal.typesetting:text-box-node-index box)
                               node-index))
                          candidates))
              (take-from candidates)))))))

(defun %document-surface-draw-composition
    (pane x baseline ascent descent text caret)
  "在光标处画 preedit：先擦掉底下的字，再整串加下划线，IME 光标画成 2px 竖条。"
  (let* ((caret (min (max 0 (or caret 0)) (length text)))
         (text-width (with-noted-errors ()
                       (eikonal.clim:stream-string-width pane text)))
         (background (or (with-noted-errors ()
                           (eikonal.theme:face-ink :default :background nil))
                         eikonal.clim:+white+)))
    ;; 组合串是临时层：不擦底就会和已排正文叠在一起（V5）。
    (eikonal.clim:with-sheet-medium (medium pane)
      (let ((old-clip (eikonal.clim:medium-clipping-region medium)))
        (unwind-protect
             (progn
               ;; 组合串是临时层：填背景 + 右缘裁剪，不越过自己的宽度压到后文。
               (when text-width
                 (setf (eikonal.clim:medium-clipping-region medium)
                       (eikonal.clim:region-intersection
                        old-clip
                        (eikonal.clim:make-rectangle* x (- baseline ascent)
                                                      (+ x text-width)
                                                      (+ baseline descent))))
                 (eikonal.clim:draw-rectangle* pane x (- baseline ascent)
                                               (+ x text-width) (+ baseline descent)
                                               :filled t :ink background))
               (eikonal.clim:draw-text* pane text x baseline)
               (when text-width
                 (eikonal.clim:draw-line* pane x (- (+ baseline descent) 1)
                                          (+ x text-width) (- (+ baseline descent) 1)
                                          :ink (or (with-noted-errors ()
                                                     (eikonal.theme:face-ink :link :foreground nil))
                                                   eikonal.clim:+blue+)))
               (let ((caret-x (+ x (if (plusp caret)
                                       (or (with-noted-errors ()
                                             (eikonal.clim:stream-string-width
                                              pane (subseq text 0 caret)))
                                           0)
                                       0))))
                 ;; CG1.3：IME 组合串里的 caret 也走高亮记录。
                 (eikonal.clim:replay-output-record
                  (eikonal.typesetting.clim:add-typeset-highlight-record
                   pane caret-x (- baseline ascent) 2 (+ ascent descent)
                   :ink (document-surface-caret-ink) :role :caret)
                  pane)))
          (setf (eikonal.clim:medium-clipping-region medium) old-clip))))))

(defun %document-surface-note-caret-position (pane x y width height)
  "告诉 port 光标位置，给输入法放候选窗；失败不影响重画。"
  (with-noted-errors ()
    (let ((port (eikonal.clim:port pane)))
      (when port
        (eikonal.clim:note-text-input-position port pane x y width height)))))

(defun document-surface-caret-shown-p (pane)
  "PANE 上该不该画光标：只剩 FOCUS-TARGET 一个答案（见 FOCUS-TARGET.LISP）。

**surface 必须自己问**：显示函数以前无条件画光标，于是聊天对话区/输入框/编辑区会同时
亮好几根（实测聊天面板左上角有一块孤零零的蓝方块）。聊天对话区激活时，光标属于
**对话区那块 surface**；焦点在输入框/编辑区时，CARET-PANE 自然换成它们。"
  (let ((frame (with-noted-errors () (eikonal.clim:pane-frame pane))))
    (or (not (typep frame 'eikonal))
        (eq pane (focus-target-caret-pane (eikonal.editor.surface:focus-target frame))))))

(declaim (ftype (function (t) t) eikonal.editor.surface:document-surface-inline-object-at-caret))

(defun document-surface-draw-caret (pane layout draw-y)
  "画光标；输入法正在输入时画 preedit，并告诉 port 候选框该贴在哪。

可用状态下的光标是**实心方块 + 反白字**（主题 `cursor' face 的背景/前景），不是
2px 竖条：这块 surface 现在同时是主编区、聊天输入框和对话区，用户一直用的是方块
光标；主题 face 也是按「背景=光标块」定义的。"
  ;; 行内对象自己在画光标时（聚焦的公式画一条窄的结构光标），surface 这块实心方块会
  ;; 正好压在它和对象第一个字上 —— 用户看到的是「光标不跟着移动、盖住下面的字符」
  ;; （2026-11-22）。对象没有自己的光标（图片/链接/没在编辑的公式）时照旧画方块。
  (multiple-value-bind (object node)
      (eikonal.editor.surface:document-surface-inline-object-at-caret pane)
    (declare (ignore node))
    (when (and object (inline-object-caret-p object pane))
      (return-from document-surface-draw-caret nil)))
  (let ((caret (eikonal.editor.surface:document-surface-caret pane)))
    (when caret
      (let ((index (doc:document-position-index caret))
            (offset (doc:document-position-offset caret))
            (affinity (document-surface-caret-affinity pane)))
        (multiple-value-bind (x y ascent descent)
            (eikonal.editor.surface:document-surface-caret-pixels pane layout index offset
                                          (eq affinity :next))
          (when (and x y)
            (let* ((top (+ y draw-y))
                   (height (+ ascent descent))
                   (space-width (with-noted-errors ()
                                  (eikonal.clim:stream-character-width pane #\Space))))
              (multiple-value-bind (composition composition-caret)
                  (%document-surface-text-editing pane)
                (if (and composition (plusp (length composition)))
                    (%document-surface-draw-composition
                     pane x (+ top ascent) ascent descent
                     composition composition-caret)
                    (multiple-value-bind (cell-width character style)
                        (document-surface-caret-cell layout index offset
                                                     (eq affinity :next)
                                                     caret
                                                     (eikonal.editor.surface:document-surface-caret-prefix
                                                      pane))
                      (let ((width (if (and (eikonal.editor.surface:document-surface-inline-object-adjacent-p
                                            pane)
                                           ;; 对象必须在**同一视觉行**上：独占一行的
                                           ;; display 公式后面那个字，光标仍是宽方块
                                           ;; （用户 2026-12-09 报「段首的 T，光标落
                                           ;; 上去的时候有偏差」）。
                                           (document-surface-object-on-caret-line-p
                                            pane))
                                       ;; 光标在行内对象前/后（或紧挨着前一个文本节点
                                       ;; 末尾）时，宽方块会盖住对象的第一个字形
                                       ;; （用户 2026-11-24：f 被光标遮住）。
                                       ;; 对象自己不画 caret 时用一条细竖线。
                                       2
                                       (or (and cell-width
                                                (plusp cell-width)
                                                cell-width)
                                           ;; 行尾/空行/块边界上没有字符格可踩：给一个
                                           ;; 字符格宽的方块（见
                                           ;; DOCUMENT-SURFACE-BLANK-CARET-WIDTH），不能
                                           ;; 退回一个空格宽 —— 等比字体里空格只有 4px，
                                           ;; 光标看上去就是一根竖条（用户 2026-12-09）。
                                           (document-surface-blank-caret-width
                                            pane ascent descent)))))
                        (multiple-value-bind (top-inset bottom-inset)
                            (document-surface-caret-block-insets
                             ascent descent)
                          ;; CG1.3：光标矩形由高亮记录 replay，不再直接
                          ;; draw-rectangle*；记录让光标进入 output record 世界。
                          (let ((record
                                  (eikonal.typesetting.clim:add-typeset-highlight-record
                                   pane
                                   x (+ top top-inset)
                                   width
                                   (- height bottom-inset top-inset)
                                   :ink (document-surface-caret-ink)
                                   :role :caret)))
                            (eikonal.clim:replay-output-record record pane))
                          (when character
                            (eikonal.clim:with-drawing-options
                                (pane :ink (document-surface-caret-text-ink)
                                      :text-style (or style
                                                      (with-noted-errors ()
                                                        (eikonal.clim:medium-text-style
                                                         pane))))
                              (eikonal.clim:draw-text*
                               pane (string character)
                               x (+ top ascent))))))))
                ;; **每次画光标都上报 IME 位置，不能只在组合中上报**：SDL2 的
                ;; :TEXTEDITING 事件只带文本、不带 sheet，NOTE-TEXT-EDITING 要靠
                ;; NOTE-TEXT-INPUT-POSITION 事先记下的 text-input-sheet 认领这块
                ;; 窗格。只在组合中上报是鸡生蛋：第一次组合时 sheet 还是 NIL，
                ;; 事件没有归属，preedit 不画、候选窗也没位置，只能落在窗口左上角
                ;; （用户 2026-11-01 报的）。光标一画就把位置交给 port，组合事件
                ;; 到达时 sheet 已经认好，候选窗也跟着光标走。
                (%document-surface-note-caret-position
                 pane x top (or space-width 2) height)))))))))

(defun document-surface-line-number-map (pane layout)
  "LAYOUT 每一行（下标）对应文档里的逻辑行号；按 layout 缓存。

文档节点里每个 `:line-break` 结束一行：先给每个节点记下它所在的行号，再按 layout 行的
`node-first` 查。软换行出来的续行和上一行共用同一个 `node-first`，于是显示时会被
跳过（只在逻辑行的第一视觉行写号）。"
  (unless (eq layout (document-surface-line-number-cache-layout pane))
    (let* ((session (document-surface-session pane))
           (document (and session (base:session-document session)))
           (lines (eikonal.typesetting:layout-lines layout))
           (count (length lines)))
      (setf (document-surface-line-number-cache-layout pane) layout
            (document-surface-line-number-cache pane)
            (when (and document (plusp count))
              ;; DOCUMENT-NODES 对缓冲区返回的是**列表**（树文档才是向量），
              ;; 下面按下标查，先 COERCE 一次（每 layout 只做一次）。
              (let* ((nodes (coerce (doc:document-nodes document) 'vector))
                     (node-count (length nodes))
                     (result (make-array count :initial-element 1)))
                (if (zerop node-count)
                    result
                    (let ((map (make-array node-count :initial-element 1))
                          (line 1))
                      (loop for i below node-count
                            do (setf (aref map i) line)
                               (when (eq (doc:node-kind (aref nodes i))
                                         :line-break)
                                 (incf line)))
                      (loop for i below count
                            for node = (max 0
                                            (min (1- node-count)
                                                 (eikonal.typesetting:line-box-node-first
                                                  (aref lines i))))
                            do (setf (aref result i) (aref map node)))
                      result)))))))
  (document-surface-line-number-cache pane))

(defun paint-document-surface-line-numbers (pane layout draw-y clip-y0 clip-y1)
  "在左侧行号列里画可见行的逻辑行号（只在软换行的第一视觉行写号）。"
  (when (plusp (document-surface-gutter-width pane))
    (let* ((numbers (document-surface-line-number-map pane layout))
           (lines (eikonal.typesetting:layout-lines layout))
           (index (eikonal.typesetting:layout-page-line-index layout))
           (right (- (eikonal.editor.surface:document-surface-content-origin-x pane)
                     (round (* 6 *ui-scale*))))
           (ink (or (with-noted-errors ()
                      (eikonal.theme:face-ink :shadow :foreground nil))
                    (eikonal.clim:make-gray-color 0.5))))
      (when (and numbers index (plusp (length numbers)))
        (multiple-value-bind (start end)
            (eikonal.typesetting:line-index-range-in-y index clip-y0 clip-y1)
          (let ((last-node -1))
            (loop for i from start below end
                  for line = (aref lines i)
                  for node = (eikonal.typesetting:line-box-node-first line)
                  for number = (and (< i (length numbers)) (aref numbers i))
                  when (and number (/= node last-node))
                    do (eikonal.clim:with-drawing-options
                           (pane :ink ink
                                 :text-style
                                 +document-surface-line-number-text-style+)
                         ;; 行号按**行盒中心**竖直居中：比基线对齐更好看，也不受
                         ;; 小字号字体 ascent 与正文不一致的影响。
                         (eikonal.clim:draw-text*
                          pane (princ-to-string number) right
                          (+ (eikonal.typesetting:line-box-y line) draw-y
                             (/ (eikonal.typesetting:box-height line) 2))
                          :align-x :right :align-y :center))
                       (setf last-node node))))))))


;;; ---------------------------------------------------------------------------
;;; RD1.1 retained scene 原型
;;; ---------------------------------------------------------------------------
;;;
;;; 目标不是「再缓存一层版面」：版面已经有了。这里把**可见行的绘制单元**固定下来
;;; （painter + box），落帧时按顺序重放，不再从 layout 行索引重新遍历。这样滚动/
;;; 局部重画/未来的 blit 都读同一份「这一屏有什么」；scene 的键是
;;; (layout, x, draw-y, clip, whole-lines)，版面或视口一变就整份重建。
;;;
;;; 默认关闭；旧 `PAINT-TYPESET-LAYOUT` 一字不改，作为对照。像素一致性由
;;; `dev/probes/check-rd1-scene.lisp` 的整窗截图比对验证。

(defvar *document-surface-redrawing-scene* nil
  "整帧 scene 重画期间为真：WINDOW-CLEAR 触发的 HANDLE-REPAINT 不要再画一遍。")

(defstruct (surface-scene (:constructor %make-surface-scene))
  layout x draw-y clip-y0 clip-y1 whole-lines items)

(defun %scene-line-holds-block-p (line)
  (some (lambda (box) (typep box 'eikonal.typesetting:block-box))
        (eikonal.typesetting:line-box-boxes line)))

(defun %scene-line-visible-p (line clip-y0 clip-y1 whole-lines)
  "与 PAINT-TYPESET-LAYOUT 的 %PAINT-LINE-P 同一判据（那份在 typesetting 内部）。"
  (let* ((y (eikonal.typesetting:line-box-y line))
         (bottom (+ y
                    (eikonal.typesetting:line-box-ascent line)
                    (eikonal.typesetting:line-box-descent line))))
    (and (or (null clip-y0) (>= bottom clip-y0))
         (or (null clip-y1)
             (if (and whole-lines (not (%scene-line-holds-block-p line)))
                 (<= bottom clip-y1)
                 (<= y clip-y1))))))

(defun build-document-surface-scene (pane layout &key (x 0) (draw-y 0)
                                                 clip-y0 clip-y1 whole-lines)
  "把 LAYOUT 可见行里的盒按绘制顺序收成 scene；只遍历，不画、不记 presentation。"
  (let ((line-index (eikonal.typesetting:layout-page-line-index layout))
        (items '()))
    (multiple-value-bind (start end)
        (if (and clip-y0 clip-y1 (< clip-y0 clip-y1))
            (eikonal.typesetting:line-index-range-in-y line-index clip-y0 clip-y1)
            (values 0 (eikonal.typesetting:line-index-count line-index)))
      (loop for line-number from start below end
            for line = (eikonal.typesetting:line-index-line line-index line-number)
            when (%scene-line-visible-p line clip-y0 clip-y1 whole-lines)
              do (let* ((line-y (eikonal.typesetting:line-box-y line))
                        (baseline (+ draw-y line-y
                                     (eikonal.typesetting:line-box-ascent line)))
                        (painter
                          (eikonal.typesetting.clim:make-typeset-painter
                           :stream pane
                           :x x
                           :y (+ draw-y line-y)
                           :baseline baseline)))
                   (dolist (box (eikonal.typesetting:line-box-boxes line))
                     ;; 每个盒单独进 scene：文本/对象/块都由 PAINT-BOX 自己分派，
                     ;; 顺序与旧遍历一致，像素才可能 0 差异。
                     (push (cons painter box) items)))))
    (%make-surface-scene :layout layout :x x :draw-y draw-y
                         :clip-y0 clip-y0 :clip-y1 clip-y1
                         :whole-lines whole-lines
                         :items (nreverse items))))

(defun %surface-scene-matches-p (scene layout x draw-y clip-y0 clip-y1 whole-lines)
  (and scene
       (eq (surface-scene-layout scene) layout)
       (eql (surface-scene-x scene) x)
       (eql (surface-scene-draw-y scene) draw-y)
       (eql (surface-scene-clip-y0 scene) clip-y0)
       (eql (surface-scene-clip-y1 scene) clip-y1)
       (eql (surface-scene-whole-lines scene) whole-lines)))

(defun document-surface-scene-for (pane layout &key (x 0) (draw-y 0)
                                                    clip-y0 clip-y1 whole-lines)
  "取 PANE 的 scene；键不匹配就重建并记一次重建。"
  (let ((old (document-surface-scene-cache pane)))
    (if (%surface-scene-matches-p old layout x draw-y clip-y0 clip-y1 whole-lines)
        old
        (let ((scene (build-document-surface-scene
                      pane layout :x x :draw-y draw-y
                      :clip-y0 clip-y0 :clip-y1 clip-y1
                      :whole-lines whole-lines)))
          (when *document-surface-refresh-instrumentation*
            (incf *document-surface-scene-rebuild-count*))
          (setf (document-surface-scene-cache pane) scene)
          scene))))

(defparameter *document-surface-record-path-max-text-length* 6144
  "Documents at or below this many characters default to the record path (CG1.3).

Big documents stay on the scene path.  CG2.3 measured a 735KB document on
2026-12-09: record refresh p50/p95 15/17ms but a 40px scroll 32/122ms; scene was
5/6 and 11/14.  Scrolling re-records the visible content and replays it, so the
cutoff stays until the record path gets a real scroll path.
")

(defvar *document-surface-text-length-cache* (make-hash-table :test #'eq
                                                            :weakness :key))

(defun document-surface-text-length (document)
  "Cached approximate character count of DOCUMENT by concatenating top nodes."
  (when document
    (let* ((revision (doc:document-revision document))
           (cached (gethash document *document-surface-text-length-cache*)))
      (if (and cached (= revision (car cached)))
          (cdr cached)
          (let ((total 0))
            (loop for i below (doc:document-node-count document)
                  for node = (doc:document-node-at document i)
                  for text = (ignore-errors (doc:node-plain-text node))
                  while (<= total *document-surface-record-path-max-text-length*)
                  do (incf total (length (or text ""))))
            (setf (gethash document *document-surface-text-length-cache*)
                  (cons revision total))
            total)))))

(defun document-surface-small-document-p (pane)
  "True when PANE's document is small enough to default to the record path."
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session))))
    (and document
         (<= (or (document-surface-text-length document) 0)
             *document-surface-record-path-max-text-length*))))

(defun document-surface-record-path-active-p (pane)
  "True when PANE redraws through the output-record path."
  (or *document-surface-record-path*
      (eikonal.editor.surface:document-surface-record-path-p pane)
      (document-surface-small-document-p pane)))

(defun document-surface-block-cache-key (pane)
  "Cache key shared by the block records of the current display.

CG1.3 block-key: document revision, edit epoch, layout width, hidden (fold)
key and layout epoch.  Records carry it as CACHE-VALUE; UPDATING-OUTPUT
compares it to decide :select vs :update.
"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session))))
    (list (and document (doc:document-revision document))
          (and document (doc:document-edit-epoch document))
          (slot-value pane 'layout-width)
          (slot-value pane 'layout-hidden-key)
          (slot-value pane 'layout-epoch))))

(defun paint-scene-item (pane painter box)
  "Draw one scene item; block boxes may be recorded (CG1.3 opt-in).

With `*RECORD-BLOCK-BOXES*` true a block box becomes a
TYPESET-BLOCK-RECORD in PANE's output history and is replayed through the
existing painter.  The default nil keeps the old direct painting.
"
  (if (and eikonal.typesetting.clim:*record-block-boxes*
           (typep box 'eikonal.typesetting:block-box))
      (let* ((path (eikonal.typesetting:block-box-path box))
             (session (document-surface-session pane))
             (document (and session (base:session-document session)))
             (handle (and document
                          (eikonal.presentation:presentation-handle-at-path
                           document path :kind :block)))
             (cache (document-surface-block-cache-key pane))
             (record (eikonal.typesetting.clim:add-typeset-block-record
                      pane box
                      :x (eikonal.typesetting.clim:typeset-painter-x painter)
                      :y (eikonal.typesetting.clim:typeset-painter-y painter)
                      :unique-id path
                      :cache-value cache
                      :painter (lambda (stream layout x y)
                                 (declare (ignore stream x y))
                                 (eikonal.typesetting:paint-box painter layout)))))
        (if (document-surface-record-path-active-p pane)
            ;; CG1.5：记录路径下块也建 CLIM presentation，供 translator 后续接管。
            ;; CG1.4：块记录再包一层 UPDATING-OUTPUT，消息/块的 cache-value 在这里。
            (progn
              (eikonal.clim:updating-output
                  (pane :unique-id (list :block path) :cache-value cache
                        :cache-test #'equal)
                (eikonal.clim:replay-output-record record pane))
              ;; Presentation record separately: nesting it inside
              ;; UPDATING-OUTPUT leaves no presentation in the history.
              (multiple-value-bind (x1 y1 x2 y2)
                  (eikonal.clim:bounding-rectangle* record)
                (eikonal.editor.base:present-node-segment
                 pane path :block x1 y1 x2 y2)))
            (eikonal.clim:replay-output-record record pane)))
      (eikonal.typesetting:paint-box painter box)))

(defun paint-document-surface-scene (pane scene &key object-sink)
  "按 scene 的顺序重放绘制；presentation 作用域与旧路径同一份。"
  (let ((eikonal.typesetting.clim:*inline-object-paint-sink* object-sink))
    (eikonal.typesetting.clim:call-with-typeset-presentation-scope
     (lambda ()
       (dolist (item (surface-scene-items scene))
         (paint-scene-item pane (car item) (cdr item)))))))

(defun document-surface-display (frame pane)
  "display function：量版面、画选区与内容、画光标。"
  (declare (ignore frame))
  ;; 窗格的 session 可能在 frame 已经 run 起来之后才由 frame 填进来（pane 在
  ;; make-application-frame 之后、adopt 之前还不存在）；这里兜一次底。
  (unless (document-surface-session pane)
    (let ((session (document-surface-frame-session
                    (with-noted-errors () (eikonal.clim:pane-frame pane)))))
      (when session
        (setf (document-surface-session pane) session))))
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (layout-start (and *document-surface-refresh-instrumentation*
                            (get-internal-real-time)))
         (layout (and session (eikonal.editor.surface:document-surface-layout pane))))
    (when layout-start
      (setf *document-surface-last-layout-ms*
            (%document-surface-milliseconds-since layout-start)))
    (when (and document layout)
      (let* ((session-state (base:session-view-state session))
             (content-height (eikonal.editor.surface:document-surface-content-height-for layout))
             (pane-height (or (with-noted-errors ()
                                (round (eikonal.clim:bounding-rectangle-height
                                        pane)))
                              0))
             (limit (max 0 (- content-height pane-height)))
             (scroll (max 0 (min (base:view-state-scroll session-state) limit))))
        (setf (base:view-state-scroll session-state) scroll
              (document-surface-content-height pane) content-height)
        (let ((draw-y (eikonal.editor.surface:document-surface-content-origin-y scroll)))
          ;; 背景层：聊天气泡/代码卡/表格框画在正文下面。
          (let ((painter (document-surface-background-painter pane)))
            (when painter
              (with-noted-errors ()
               (funcall painter pane layout draw-y scroll pane-height))))
          (let ((animated '())
                ;; **局域重绘只画坏掉的那几行**：REPAINT-PANE-RECTS 已经把介质裁到那几块，
                ;; 但裁剪只丢像素、不省 CPU —— 不在这里再收一道，一次方向键就会把整个可见
                ;; 视口的所有盒重画一遍（实测 9~13ms/步，按着方向键就是一顿一顿的）。
                (band *document-surface-clip-band*)
                (clip-y0 scroll)
                (clip-y1 (+ scroll pane-height)))
            (when band
              ;; 窗格 Y → 版面 Y：`pane-y = line-y + draw-y`，draw-y = INSET - SCROLL，
              ;; 所以 `line-y = pane-y - INSET + SCROLL`。**符号别写反**：写成
              ;; `(- band INSET SCROLL)` 会整整差 2×SCROLL，画的是别处的行 —— 擦掉的行
              ;; 没人画回来，看上去就是「一按方向键文字被擦掉」。
              (setf clip-y0 (max clip-y0
                                 (eikonal.editor.surface:document-surface-pane-y->content-y
                                  (car band) scroll))
                    clip-y1 (min clip-y1
                                 (eikonal.editor.surface:document-surface-pane-y->content-y
                                  (cdr band) scroll))))
            ;; 选区画在正文下面；只取可见带里的矩形（见 DRAW-SELECTION）。
            (document-surface-draw-selection
             pane layout draw-y :y-min clip-y0 :y-max clip-y1)
            ;; 有背景绘制器的 surface（聊天转录）自己画代码卡/表格框，
            ;; 通用块框要关掉，否则同一块被画两层。
            (let ((eikonal.typesetting:*paint-block-frames*
                    (if (document-surface-background-painter pane)
                        (document-surface-block-frame-kinds pane)
                        t))
                  (*presentation-segments* nil)
                  (*collect-presentation-segments-p* t)
                  ;; 只有记录的整帧才给绘制层文档（才能记 presentation）；局部重绘
                  ;; （:record nil）不记，段缓存也不该被它覆盖。聊天转录有自己的
                  ;; 背景绘制器，不参与节点 presentation（它已有自己的对象记录）。
                  (*presentation-document*
                    ;; 最后一项必须是 DOCUMENT：AND 返回最后一个真值，写成
                    ;; `(and ... document (null painter))` 会把 T 当文档，handle 的
                    ;; document 就成了 T。
                    (and (null band)
                         (null (document-surface-background-painter pane))
                         document))
                  (sink
                    (lambda (object x1 y1 x2 y2)
                      (when (animated-inline-object-p object)
                        (push (list object x1 y1 x2 y2
                                    (animated-inline-object-frame-token object))
                              animated)))))
              (paint-document-surface-scene
               pane
               (document-surface-scene-for
                pane layout
                :x (eikonal.editor.surface:document-surface-content-origin-x pane)
                :draw-y draw-y
                :clip-y0 clip-y0
                :clip-y1 clip-y1
                :whole-lines (document-surface-whole-lines-p pane))
               :object-sink sink)
              ;; 行号画在正文之后、presentation 记录之前：它在 gutter 里，不会压到字。
              (paint-document-surface-line-numbers
               pane layout draw-y clip-y0 clip-y1)
              (when (and (null band) document)
                (note-pane-presentation-segments
                 pane (nreverse *presentation-segments*)))
              (setf (document-surface-animation-objects pane) (nreverse animated)))
            ;; 折叠提示 `…`：只读上一帧的段缓存，不重排、不记录。
            (paint-block-fold-indicators pane))
          ;; 前景层：右侧时间、过程行图标这类不参与排版的装饰。
          (let ((painter (document-surface-foreground-painter pane)))
            (when painter
              (with-noted-errors ()
               (funcall painter pane layout draw-y scroll pane-height))))
          (when (document-surface-caret-shown-p pane)
            (document-surface-draw-caret pane layout draw-y))
          ;; 视口级浮层画在最后（光标之上）：提问的选择框走这条，和整页同一次绘制。
          (let ((overlay (document-surface-overlay-painter pane)))
            (when overlay
              (with-noted-errors ()
                (funcall overlay pane layout draw-y scroll pane-height))))
          ;; 浮层滚动条画在最上面：它贴着窗格右沿，不该被正文或光标盖住。
          (schedule-inline-animation-tick pane))))))

(defmethod eikonal.clim:handle-repaint ((pane document-surface-pane) region)
  "surface 没有输出历史可回放，expose/窗口重绘要自己按 scene 画。

先按背景色擦掉 REGION：repaint 协议里的 `:before` 背景填充在这棵树上会被
`WINDOW-CLEAR`/直接调用绕过，不擦就会把文字叠在旧文字上（探针实测 5.3 万像素
变深）。擦底后 scene 从干净底上重画，与整帧刷新逐像素一致。"
  (unless *document-surface-redrawing-scene*
    (let ((frame (with-noted-errors () (eikonal.clim:pane-frame pane))))
      (when (and frame (eikonal.clim:sheet-grafted-p pane))
        (eikonal.clim:with-output-buffered (pane)
          (eikonal.clim:with-output-recording-options (pane :record nil :draw t)
            (let ((ink (or (with-noted-errors ()
                             (eikonal.clim:compose-over
                              (eikonal.clim:medium-background pane)
                              eikonal.clim:+black+))
                           eikonal.clim:+white+)))
              (multiple-value-bind (x1 y1 x2 y2)
                  (if (eql region eikonal.clim:+everywhere+)
                      (eikonal.clim:bounding-rectangle* pane)
                      (eikonal.clim:bounding-rectangle* region))
                ;; 不要像 REPAINT-PANE-RECTS 那样 +1：这里的矩形就是介质坐标，
                ;; 多要一行会把窗格底沿那条状态行（在 pane 坐标 y2 之外）擦掉。
                (eikonal.clim:draw-rectangle* pane x1 y1 x2 y2
                                              :filled t :ink ink)))
            (document-surface-display frame pane)))))))

;;; ---------------------------------------------------------------------------
;;; 动画时钟
;;; ---------------------------------------------------------------------------
;;;
;;; 只重放「动画图片那块矩形」，不重排版面、不重画整页。显示函数结束时登记这一屏
;;; 画到的动画对象，然后按最近的下一帧时间在 top-level sheet 上排一拍；tick 里比较
;;; 帧 token，变了才重画那块。和聊天状态栏鲸鱼的 20fps 做法同源。

(defparameter +inline-animation-tick-interval+ 0.05
  "动画定时器再密也不超过 20fps；长延时帧也按最多 50ms 重新检查一次。")

(defclass inline-animation-tick-event (eikonal.clim:timer-event)
  ((pane :initarg :pane :reader inline-animation-tick-pane)
   (generation :initarg :generation :reader inline-animation-tick-generation)))

(defun %inline-animation-next-delays (entries)
  (remove nil
          (mapcar (lambda (entry)
                    (with-noted-errors ()
                      (animated-inline-object-next-delay (first entry))))
                  entries)))

(defun schedule-inline-animation-tick (pane)
  "给 PANE 上还活着的动画排下一拍；没有动画/已有事件就不排。"
  (when (and pane
             (not (document-surface-animation-pending-p pane))
             (eikonal.clim:sheet-grafted-p pane))
    (let* ((entries (document-surface-animation-objects pane))
           (delays (%inline-animation-next-delays entries))
           (delay (and delays
                       (max 0.01
                            (min +inline-animation-tick-interval+
                                 (reduce #'min delays))))))
      (when delay
        (let ((frame (with-noted-errors () (eikonal.clim:pane-frame pane))))
          (when frame
            (let ((top-level (with-noted-errors ()
                               (eikonal.clim:frame-top-level-sheet frame))))
              (when top-level
                (setf (document-surface-animation-pending-p pane) t)
                (handler-case
                    (eikonal.clim.extensions:schedule-event
                     top-level
                     (make-instance 'inline-animation-tick-event
                                    :sheet top-level
                                    :pane pane
                                    :generation
                                    (document-surface-animation-generation pane))
                     delay)
                  (error ()
                    (setf (document-surface-animation-pending-p pane) nil)))))))))))

(defmethod eikonal.clim:handle-event
    ((sheet eikonal.clim:sheet) (event inline-animation-tick-event))
  (declare (ignore sheet))
  (let* ((pane (inline-animation-tick-pane event))
         (frame (and pane (with-noted-errors () (eikonal.clim:pane-frame pane)))))
    (when (and pane frame
               (eikonal.clim:sheet-grafted-p pane)
               (eql (inline-animation-tick-generation event)
                    (document-surface-animation-generation pane))
               (member (eikonal.clim:frame-state frame) '(:enabled :shrunk)))
      (setf (document-surface-animation-pending-p pane) nil)
      (let ((changed '()))
        (dolist (entry (document-surface-animation-objects pane))
          (destructuring-bind (object x1 y1 x2 y2 token) entry
            ;; 先让对象推进一帧（sketch 的 update/帧号/时间），再比较 token。
            ;; 推进不能放在 FRAME-TOKEN 里：token 在绘制/登记/调度时都会读。
            (with-noted-errors () (animated-inline-object-tick object))
            (let ((current (with-noted-errors ()
                             (animated-inline-object-frame-token object))))
              (unless (eql current token)
                (push (eikonal.clim:make-rectangle* x1 y1 x2 y2) changed)))))
        (when changed
          (apply #'eikonal.editor.surface:document-surface-repaint-rect pane changed)))
      (schedule-inline-animation-tick pane))))

(defun document-surface-set-session (pane session &key caret scroll)
  "把 PANE 换成显示 SESSION，返回 SESSION。

行视图（line view）、主编辑区、聊天面板可以**共用同一块 surface 窗格**：Esc / C-x C-v
换的只是 session，不用换窗格、不碰 scroller。换完丢版面缓存（宽度/文档都变了），
按需恢复光标与滚动，再重画。"
  (let ((state (and session (base:session-view-state session))))
    (setf (document-surface-session pane) session
          (document-surface-caret-affinity pane) nil
          (document-surface-caret-goal pane) nil)
    (eikonal.editor.surface:document-surface-invalidate-layout pane)
    (when state
      (when caret
        (base::%session-note-caret
         session
         (eikonal.editor.surface:canonical-document-position (base:session-document session) caret)))
      (when scroll (setf (base:view-state-scroll state) scroll)))
    (let ((frame (with-noted-errors () (eikonal.clim:pane-frame pane))))
      (eikonal.editor.surface:document-surface-sync-command-table frame)
      (document-surface-refresh pane))
    session))

(defvar *document-surface-record-path* nil
  "When true, redraw through a recorded output tree and replay it.

DISPLAY runs with :record t/:draw nil, then the stream output history
(block/text/highlight records) is replayed.  NIL keeps the scene path.  Small
documents default to the record path (6144-character cutoff); large documents
keep the scene path because record-path scrolling is much slower (CG2.3:
735KB record scroll p95 122ms vs scene 14ms).
")

(defun document-surface-redraw-scene (frame pane)
  "整帧重画：record 路径记录再回放，scene 路径直接画到介质。

旧路径把显示函数的输出记进 output history 再回放；scene 模式下 scene 就是可见真相，
输出历史没有读者。这里只擦 viewport 再画一遍，避免 `WINDOW-CLEAR` 触发
`HANDLE-REPAINT` 造成同帧画两次。"
  ;; 先按旧语义把窗格清干净（清 output history + 擦 viewport）。清的时候挂上
  ;; “正在重画”的守卫，避免 WINDOW-CLEAR 触发的 HANDLE-REPAINT 在清完前又画一遍。
  (let ((clear-start (and *document-surface-refresh-instrumentation*
                          (get-internal-real-time))))
    (let ((*document-surface-redrawing-scene* t))
      (eikonal.clim:window-clear pane))
    (when clear-start
      (setf *document-surface-last-clear-ms*
            (%document-surface-milliseconds-since clear-start))))
  (eikonal.clim:with-output-buffered (pane)
    (if (document-surface-record-path-active-p pane)
        (progn
          ;; 记录路径下 WINDOW-CLEAR 只清 output history，不保证擦介质；先显式擦底，
          ;; 否则滚动/expose 会留下旧像素（rd1 probe 实测滚动画面不变）。
          (eikonal.clim:with-output-recording-options (pane :record nil :draw t)
            (multiple-value-bind (x1 y1 x2 y2)
                (eikonal.clim:bounding-rectangle* pane)
              (eikonal.clim:draw-rectangle*
               pane x1 y1 x2 y2 :filled t
               :ink (or (with-noted-errors () (eikonal.clim:pane-background pane))
                        eikonal.clim:+white+))))
          (let ((record-start (and *document-surface-refresh-instrumentation*
                                   (get-internal-real-time))))
            (eikonal.clim:with-output-recording-options (pane :record t :draw nil)
              (document-surface-display frame pane))
            (when record-start
              (setf *document-surface-last-record-ms*
                    (%document-surface-milliseconds-since record-start))))
          (let ((history (eikonal.clim:stream-output-history pane))
                (replay-start (and *document-surface-refresh-instrumentation*
                                   (get-internal-real-time))))
            (eikonal.clim:with-output-recording-options (pane :record nil :draw t)
              (eikonal.clim:replay-output-record history pane))
            (when replay-start
              (setf *document-surface-last-replay-ms*
                    (%document-surface-milliseconds-since replay-start)))))
        (eikonal.clim:with-output-recording-options (pane :record nil :draw t)
          ;; 全帧 scene 也记 presentation（只记盒子、不重放）；band 局部重绘不记，
          ;; 否则每按一次键就往 history 里叠一份。
          (let ((eikonal.editor.base:*record-scene-presentations*
                  (null *document-surface-clip-band*)))
            (document-surface-display frame pane))))))

(defun document-surface-refresh (target)
  "重画 TARGET：一块 surface 就画它自己，一个 frame 就画那个 frame 的主 surface。

以前只认 frame，于是「在对话区里移动光标」这类命令重画的是**主 surface**：模型里光标
走了，屏幕上那块光标还在原处，看上去就是「光标不动」（用户 2026-11-02 报「光标在聊天框
（输入框上面）时无法移动」）。谁被改了，就重画谁。"
  (let* ((pane (if (typep target 'document-surface-pane)
                   target
                   (and target (document-surface-pane-of-frame target))))
         (frame (if (typep target 'document-surface-pane)
                    (with-noted-errors () (eikonal.clim:pane-frame target))
                    target)))
    (when (and pane frame)
      (when *document-surface-refresh-instrumentation*
        (incf *document-surface-refresh-count*))
      ;; 整块重画落过帧，跳帧欠下的残影/编辑一起清掉（见
      ;; CARET-REPAINT-DEFERRED-P、DOCUMENT-SURFACE-REFRESH-PENDING-P）。
      (setf (document-surface-refresh-pending-p pane) nil)
      (when (typep target 'document-surface-pane)
        (setf (document-surface-caret-repaint-deferred-p target) nil))
      (let ((start (and *document-surface-refresh-instrumentation*
                        (get-internal-real-time))))
        (prog1 (document-surface-redraw-scene frame pane)
          (when start
            (setf *document-surface-last-refresh-ms*
                  (%document-surface-milliseconds-since start))))))))

