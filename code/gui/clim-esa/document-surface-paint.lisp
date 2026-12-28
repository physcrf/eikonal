;;; 绘制：选区/光标/文本/对象，以及动画图片的局部重绘时钟。
;;; 布局/光标/滚动见 DOCUMENT-SURFACE-{LAYOUT,CARET,SCROLL}.LISP。
(cl:in-package #:eikonal.editor.surface)

;; Defined below with the paint trace; HANDLE-REPAINT (earlier in this file) records too.
(declaim (ftype (function (t t t t &optional t t) t) record-paint-event))
(declaim (ftype (function (t) t) eikonal.editor.base::redisplay-frame-overlays))

;;; ---------------------------------------------------------------------------
;;; 绘制
;;; ---------------------------------------------------------------------------

(defun document-surface-window-inactive-p (pane)
  "PANE 所属的 OS 窗口是否已经失焦。"
  (let ((frame (and pane (eikonal.clim:pane-frame pane))))
    (and (typep frame 'eikonal)
         (eq (eikonal.focus:frame-focus-state frame) :inactive))))

(defun document-surface-selection-ink (&optional pane)
  "选区底色；PANE 所属窗口失焦、或焦点不在该窗格（例如回到聊天输入框）时用灰色。"
  (let ((inactive-p (and pane
                         (or (document-surface-window-inactive-p pane)
                             ;; 用户 2026-12-27：焦点回到输入框时选区底色该变灰。
                             (document-surface-caret-inactive-p pane)))))
    (or (with-noted-errors ()
          (eikonal.theme:face-ink
           (if inactive-p :selection-inactive :region) :background nil))
        (if inactive-p
            (eikonal.clim:make-gray-color 0.91)
            +document-surface-selection-ink+))))

(defun %document-position-after-inline-object (position)
  "POSITION 带行内对象内部坐标：该对象之后的那个位置（路径最后一段 +1，偏移 0）。"
  (let* ((next (copy-seq (doc:document-position-path position)))
         (last (1- (length next))))
    (setf (aref next last) (1+ (aref next last)))
    (doc:make-document-position-path next 0)))

(defun %document-position-before-inline-object (position)
  "POSITION 带行内对象内部坐标：该对象之前（丢掉内部坐标）那个位置。"
  (doc:make-document-position-path (doc:document-position-path position) 0))

(defun document-selection-text-range (document range)
  "RANGE clipped to its ordinary text portion, or NIL when none is left.

Inline-object endpoints are drawn by the object itself; the document surface
must not paint the whole node under it.  This drops the object endpoints and
keeps the text before/after (and between) them.

端点比较必须用文档自己的顺序（`POSITION<`）：选区跨节点或块内子节点时，
`document-position-index` 只给根层下标，按「下标 + 偏移」手算会把非空选区
误判成空（2026-12 报：shift+right 后 C-e/下移到下一行，选区没有蓝底）。"
  (declare (ignore document))
  (let* ((start (doc:document-range-start range))
         (end (doc:document-range-end range)))
    (when (and start end)
      (let* ((text-start (if (doc:document-position-internal start)
                             (%document-position-after-inline-object start)
                             start))
             (text-end (if (doc:document-position-internal end)
                           (%document-position-before-inline-object end)
                           end)))
        (when (doc:position< text-start text-end)
          (doc:make-document-range text-start text-end))))))

(defun document-surface-selection-decorations
    (pane layout draw-y &key y-min y-max)
  "选区底色 → CLIM decoration 列表（role :selection，画在正文下面）。

Y-MIN/Y-MAX 是版面坐标的纵向范围：给了就只算这个带里的选区矩形。大选区每次重画
都把几千个矩形重新构造一遍会拖慢按键（用户 2026-11-30 报选区操作尤其卡）。
"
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
          (let ((ink (document-surface-selection-ink pane))
                (decorations '()))
            (dolist (rect (eikonal.typesetting:layout-selection-rects
                           layout text-range :y-min y-min :y-max y-max))
              (destructuring-bind (x y width height) rect
                (let* ((x1 (eikonal.editor.surface:document-surface-layout-x->pane-x
                            x pane))
                       (y1 (+ y draw-y))
                       (x2 (eikonal.editor.surface:document-surface-layout-x->pane-x
                            (+ x width) pane))
                       (y2 (+ y draw-y height))
                       (region (eikonal.clim:make-bounding-rectangle
                                x1 y1 x2 y2)))
                  (push (make-instance 'eikonal.clim:decoration-record
                         :role :selection
                         :object (list :selection x1 y1 x2 y2)
                         :region region
                         :drawer (lambda (stream)
                                   (eikonal.clim:draw-rectangle*
                                    stream x1 y1 x2 y2
                                    :filled t :ink ink)))
                        decorations))))
            (nreverse decorations)))))))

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

现在量的是半角英文参考字（`#\\0`，任何字体里都是半角）的宽度——2026-12-26 起改量小写字母平均步进（贴近正文平均字宽），行高比例只当封顶，
2px 兜底。"
  (let* ((height (+ (or ascent 0) (or descent 0)))
         (cap (round (* height *document-surface-blank-caret-width-ratio*)))
         ;; 半角字符宽 = 字符的**步进宽**（STREAM-STRING-WIDTH 一个 ASCII 字），不是
         ;; STREAM-CHARACTER-WIDTH（后者把字形盒/边距算进去：:CHAT 18 的 "0" 报 12，
         ;; 实际步进只有 10；聊天输入框空处的光标因此一直偏宽 —— 用户 2026-12-15
         ;;「输入框空白处宽度还是全角字符的」）。
         ;; 未 graft 的 sheet 量不出字宽：`STREAM-STRING-WIDTH` 抛「Sheet ... is not
         ;; grafted」，被 `WITH-NOTED-ERRORS` 记进错误收件箱。启动时信息栏（状态栏）
         ;; 在文档面板 graft 之前就问了一次光标行，收件箱因此多出一条，信息栏显示
         ;; 「错误 1」（用户 2026-12-24）。未 graft 就直接退回 CAP 兜底。
         ;; 2026-12-26：空处光标改用「正文平均字宽」。原先量数字 "0" 的步进宽：18px 衬线正文里
         ;; "0" 是 10px，小写字母平均只有 9px，行尾方块比周围字母宽一截，看着像全角块
         ;; （用户 2026-12-26「句尾光标宽度似乎是个全角宽度」）。这里量小写字母的平均步进。
         (sample "abcdefghijklmnopqrstuvwxyz")
         (total (and pane (eikonal.clim:sheet-grafted-p pane)
                     (with-noted-errors ()
                       (eikonal.clim:stream-string-width pane sample)))))
    (max 2 (or (and total (plusp total)
                    (let ((mean (round (/ total (length sample)))))
                      (and (plusp mean) (min mean cap))))
               cap))))

(defun %document-surface-caret-cell-box (boxes position offset)
  "光标格的候选盒：覆盖 POSITION 的盒里，优先**正好从这一格开始**的那个。

成行会把一段文字切成「词 + 空格」多个盒（见 `.lines6` 那类行：`In` / ` ` /
`absorption,`），相邻盒共享边界偏移。覆盖判定两端都算（几何层也这么判，边界上给的是
前一个盒的右缘），于是边界上先找到的是**前一个盒**，而它的 `END` 后面已经没有字 ——
返回 NIL，光标就变成一块没有反白、宽度还按 `BLANK-CARET-WIDTH` 撑开的方块，正好盖住
后面那一格的字。用户 2026-12-10 报「`In absorption` 里的空格要按两次才到 a，并且 a
也没有反白」就是这条：空格那一格的方块宽 10px 伸到 a 上，再按一次又只盖住不反白。
优先取「从这一格开始」的盒，边界上就还给右边那个字。"
  (or (find-if (lambda (box)
                 (and (eikonal.typesetting:text-box-covers-position-p box position)
                      (= (eikonal.typesetting:text-box-start box) offset)))
               boxes)
      (find-if (lambda (box)
                 (eikonal.typesetting:text-box-covers-position-p box position))
               boxes)))

(defun document-surface-caret-cell (layout node-index offset
                                    &optional prefer-next-line position prefix)
  "光标所在格的 (values WIDTH CHARACTER STYLE RISE)；行尾/对象上没有字符时给 NIL。

CM3 T2/T3：行由内容行索引给，候选盒就是那一行的盒；不再有「块内路径」和
`LAYOUT-CARET` 两套选行。PREFIX 非 NIL 时取行首生成前缀的第 PREFIX 个字符。

行首踩住第一个字、行尾给方块（那里没有字可踩）、盒边界上还给右边那个字：见
`%DOCUMENT-SURFACE-CARET-CELL-BOX`。

候选盒按**文档位置**挑（`TEXT-BOX-COVERS-POSITION-P`），不是只比偏移：行尾之后那一格
的路径已经换到下一个节点（换行节点）上，只比偏移会命中本行第一个字，把行首的字反白画
到行尾方块里（用户 2026-12-10 报「光标移动到行末按右，光标会再往右一个，然后反白显示
行首的字符」）。"
  (declare (ignore node-index))
  (let* ((position (or position (doc:make-document-position 0 offset)))
         (line (eikonal.typesetting:layout-line-index
                layout position (and prefer-next-line :next)))
         (boxes (and line (eikonal.typesetting:content-line-boxes line))))
    (when line
      (if prefix
          (let ((box (eikonal.typesetting:content-line-prefix line)))
            (when box
              (let* ((string (eikonal.typesetting:text-box-string box))
                     (offsets (eikonal.typesetting:text-box-offsets box))
                     (relative (min (max prefix 0)
                                    (max 0 (1- (length offsets))))))
                (when (< relative (length string))
                  (values (- (aref offsets (1+ relative))
                             (aref offsets relative))
                          (char string relative)
                          (eikonal.typesetting:text-box-style box)
                          (eikonal.typesetting:text-box-rise box))))))
           (let ((box (%document-surface-caret-cell-box boxes position offset)))
             (when box
               (let* ((start (eikonal.typesetting:text-box-start box))
                      (string (eikonal.typesetting:text-box-string box))
                      (relative (- offset start))
                      (offsets (eikonal.typesetting:text-box-offsets box)))
                 (when (and (not (minusp relative)) (< relative (length string)))
                   (values (- (aref offsets (1+ relative))
                              (aref offsets relative))
                           (char string relative)
                           (eikonal.typesetting:text-box-style box)
                           (eikonal.typesetting:text-box-rise box))))))))))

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
    ;; CG6.6：临时裁剪走 CLIM 的 WITH-DRAWING-CLIP，不再自己碰 medium/clip。
    (eikonal.clim:with-drawing-clip
        (pane (if text-width
                  (eikonal.clim:make-rectangle* x (- baseline ascent)
                                                (+ x text-width)
                                                (+ baseline descent))
                  eikonal.clim:+everywhere+))
      ;; 组合串是临时层：填背景 + 右缘裁剪，不越过自己的宽度压到后文。
      (when text-width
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
        ;; CG6.3：组合串里的 caret 是 decoration 的一部分，直接画，不进 history。
        (eikonal.clim:draw-rectangle*
         pane caret-x (- baseline ascent)
         (+ caret-x 2) (+ baseline descent)
         :filled t :ink (document-surface-caret-ink))))))

(defun %document-surface-note-caret-position (pane x y width height)
  "记录 frame 的 IME 锚点（platform UI / 诊断用）。

port 的 text-input position 由 CLIM 的 decoration 层上报（见
`%NOTE-DECORATION-IME`），这里不再重复调用 `NOTE-TEXT-INPUT-POSITION`：两边都报会
在同一帧里交替送出两个不同的矩形（decoration region 会被组合串撑宽，
PROJECTION-CARET-REGION 是光标格加 2px 余量），输入法候选窗因此颤抖。
"
  (with-noted-errors ()
    (eikonal.editor.base::note-frame-ime-anchor pane x y width height)))

(defun document-surface-caret-shown-p (pane)
  "PANE 上该不该画光标：只剩 FOCUS-TARGET 一个答案（见 FOCUS-TARGET.LISP）。

**surface 必须自己问**：显示函数以前无条件画光标，于是聊天对话区/输入框/编辑区会同时
亮好几根（实测聊天面板左上角有一块孤零零的蓝方块）。聊天对话区激活时，光标属于
**对话区那块 surface**；焦点在输入框/编辑区时，CARET-PANE 自然换成它们。"
  ;; FM1.2：base 的 CARET-SHOWN-P 已经覆盖“焦点窗格 + 模态隐藏底层 caret”，
  ;; surface 不再自己复制一遍焦点判断。
  (eikonal.editor.base:caret-shown-p pane))

(defun document-surface-caret-preview-p (pane)
  "PANE 的光标是不是预览（isearch/补全的 preview 事务还没 commit）。

FM1.5 起 preview 就是 session text-cursor 上的事务；这里只读事务状态，不另存位置。
"
  (let* ((session (document-surface-session pane))
         (cursor (and session (base:session-focus-cursor session))))
    (and cursor
         (eikonal.focus:cursor-transaction-active-p cursor)
         t)))

(defun document-surface-caret-inactive-p (pane)
  "PANE 不是焦点窗格、但仍有光标时给它画失焦的灰色实心光标。

不限编辑区分窗：编辑区（含分窗）、对话区、输入框之间跳焦点时，焦点不在的那块保留
一根灰色实心光标，而不是直接消失（用户 2026-12-23）。有模态浮层时底层仍不画
（contract §3.4）。
"
  (let* ((frame (eikonal.clim:pane-frame pane))
         (focus (and (typep frame 'eikonal)
                     (eikonal.editor.surface:document-surface-focus-pane frame))))
    (and (typep frame 'eikonal)
         ; swallow-ok: 文档 surface 绘制/线程诊断回落；正文数据不受影响
         (ignore-errors
          (let ((modal (find-if (lambda (entry) (getf entry :modal))
                                (eikonal.editor.base:frame-chat-overlays frame))))
            (and (null modal)
                 (not (eq pane focus))
                 (document-surface-caret pane)
                 t))))))

(defun document-surface-caret-role (pane)
  "PANE 现在该画哪种光标：:caret / :preview-caret / :caret-inactive / NIL。"
  (let ((window-inactive-p (document-surface-window-inactive-p pane)))
    (cond
      ;; 预览优先：isearch/补全在活动窗格里改的是同一个 session caret，但视觉上
      ;; 它还不是提交后的 active caret（contract §3.4）。
      ((document-surface-caret-preview-p pane)
       (if window-inactive-p :caret-inactive :preview-caret))
      ((document-surface-caret-shown-p pane)
       (if window-inactive-p :caret-inactive :caret))
      ((document-surface-caret-inactive-p pane) :caret-inactive)
      (t nil))))

(defun document-surface-caret-ink-for-role (role)
  (case role
    (:caret-inactive
     (or (with-noted-errors ()
           (eikonal.theme:face-ink :cursor-inactive :background nil))
         (eikonal.clim:make-rgb-color 0.62 0.66 0.72)))
    (:preview-caret
     (or (with-noted-errors ()
           (eikonal.theme:face-ink :isearch :background nil))
         (document-surface-caret-ink)))
    (t (document-surface-caret-ink))))

(defun document-surface-caret-text-ink-for-role (role)
  "光标块里字符的颜色；失焦时用 `cursor-inactive` 的前景。"
  (case role
    (:caret-inactive
     (or (with-noted-errors ()
           (eikonal.theme:face-ink :cursor-inactive :foreground nil))
         (eikonal.clim:make-rgb-color 0.54 0.58 0.66)))
    (t (document-surface-caret-text-ink))))

(declaim (ftype (function (t) t) eikonal.editor.surface:document-surface-inline-object-at-caret))

(defun document-surface-adjacent-object-path (pane caret)
  "光标紧挨着的行内对象及其文档路径；对象在光标处（对象节点），或紧挨在光标左侧。"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session))))
    (when (and document caret)
      (multiple-value-bind (node path)
          (%caret-object-node-and-path document caret)
        (when node
          (values (doc:node-object node) path))))))

(defun document-surface-adjacent-cover-object (pane)
  "光标旁「文字型」行内对象本体（INLINE-OBJECT-CARET-COVER-P 为真），否则 NIL。

引用角标本身就是文字：光标格用对象自己的盒（宽 + 抬升/字号高度），盖住整个 1,2
（用户 2026-12-16）。公式/图片这类对象返回 NIL，旁边仍是 2px 细竖条。"
  (when (and pane (document-surface-object-on-caret-line-p pane))
    (let* ((session (document-surface-session pane))
           (layout (document-surface-layout pane))
           (caret (and session
                       (base:view-state-caret (base:session-view-state session)))))
      (when (and session layout caret
                 ;; 对象右缘停靠位（:AFTER）上的光标在对象之后，不属于对象本身。
                 (not (eq :after (document-surface-caret-affinity pane))))
        (multiple-value-bind (object path)
            (document-surface-adjacent-object-path pane caret)
          (declare (ignore path))
          (and object
               (eikonal.typesetting.clim:inline-object-caret-cover-p object)
               object))))))

(defun document-surface-adjacent-object-cover-width (pane)
  "光标旁「文字型」行内对象的盒宽；公式/图片这类对象返回 NIL。"
  (let ((object (document-surface-adjacent-cover-object pane)))
    (when object
      (multiple-value-bind (x y width height)
          (document-surface-object-layout-rect pane object)
        (declare (ignore x y height))
        (and width (max 2 width))))))

(defun document-surface-resolve-caret (pane &key layout)
  "光标当前状态的唯一解析入口。

返回 `(values POSITION SIDE X Y ASCENT DESCENT WIDTH CHARACTER STYLE PREFIX RISE)`：
位置/侧来自 view state + pane 的 CARET-PRESENTATION，几何来自
`DOCUMENT-SURFACE-CARET-PIXELS`（唯一的 stop geometry 入口），字符格来自
`DOCUMENT-SURFACE-CARET-CELL`，宽度规则（行内对象旁 2px / 字符格 / 空处 blank）
也只在这里决定。

绘制、重画矩形、IME 位置、滚动/翻页/行号都从这里取；不要再自己组合
CARET-PIXELS + CARET-CELL（2026-12-11 的 S4 已把画/擦收成一份，这次把
「光标状态」也收成一份）。

X 或 Y 算不出来时返回 NIL（空版面、没有 caret）。"
  (let* ((layout (or layout (document-surface-layout pane)))
         (caret (and layout (eikonal.editor.surface:document-surface-caret pane))))
    (when caret
      (let* ((index (doc:document-position-index caret))
             (offset (doc:document-position-offset caret))
             ;; 侧值：:NEXT（软换行边界）/ :AFTER（行内对象右缘停靠位）/ NIL。
             (affinity (document-surface-caret-affinity pane))
             (side (eq affinity :next))
             (prefix (eikonal.editor.surface:document-surface-caret-prefix pane)))
        (multiple-value-bind (x y ascent descent)
            (eikonal.editor.surface:document-surface-caret-pixels
             pane layout index offset affinity)
          (when (and x y)
            (multiple-value-bind (cell-width character style cell-rise)
                (document-surface-caret-cell layout index offset side caret prefix)
              ;; 用户 2026-12-15：光标默认就是英文半角字符宽度 —— 行内对象旁边也不再用
              ;; 2px 细竖条，统一落到 BLANK-CARET-WIDTH（半角字符宽，行高一半封顶）。
              (let* ((adjacent
                       (eikonal.editor.surface:document-surface-inline-object-adjacent-p
                        pane))
                     ;; 引用角标这类「文字型」行内对象：光标格就是对象盒，盖住 1,2
                     ;; （用户 2026-12-16：作者单位角标的光标盖不住）。公式/图片
                     ;; 还是 2px 细竖条，不挡住公式本身。
                     (cover-object (and adjacent
                                        (eq (document-surface-caret-affinity pane) :cover)
                                        (document-surface-adjacent-cover-object pane)))
                     (width
                       (cond
                         ;; FF360402 把这条删了，于是行内对象两侧的边界位落回
                         ;; BLANK-CARET-WIDTH（半角字符宽），一个宽方块正好压在公式第一个字上
                         ;; （用户 2026-12-15：t1>t2 左边粗光标遮住 t_1 的 t）。对象旁边
                         ;; 回到细竖条；空处仍是半角字符宽。
                         ((and adjacent (document-surface-object-on-caret-line-p pane))
                          (if cover-object
                              (or (nth-value 2 (document-surface-object-layout-rect
                                                pane cover-object))
                                  2)
                              2))
                         ((and cell-width (plusp cell-width)) cell-width)
                         (t (document-surface-blank-caret-width
                             pane ascent descent)))))
                ;; 抬高的文字型对象（作者单位角标）：光标块贴住角标本身（抬升 + 缩小
                ;; 后的字号高度），不是整行高（用户 2026-12-16：盖住了但贴不住上标）。
                (when cover-object
                  (multiple-value-bind (rise up down)
                      (eikonal.typesetting.clim:inline-object-caret-extent
                       cover-object ascent descent :style style)
                    (setf y (+ y (- ascent rise up))
                          ascent up
                          descent down)))
                (values caret (and side :next) x y ascent descent width
                        (and (not cover-object) character) style prefix
                        cell-rise)))))))))

(defun document-surface-caret-metrics (pane &key layout)
  "光标这一格的统一度量：`(values X Y ASCENT DESCENT WIDTH CHARACTER STYLE RISE)`。

S4 起绘制与 CARET-RECT 共用它；2026-12-11 再收一层：
`DOCUMENT-SURFACE-RESOLVE-CARET` 是唯一的光标状态解析入口，这里只做投影。"
  (multiple-value-bind (position side x y ascent descent width character style prefix rise)
      (document-surface-resolve-caret pane :layout layout)
    (declare (ignore position side prefix))
    (when (and x y)
      (values x y ascent descent width character style rise))))

(defun document-surface-paint-caret
    (pane x top ascent descent width character style rise role
     composition composition-caret
     &optional cover-object)
  "Draw the caret block/text or the IME preedit at (X, TOP).

COVER-OBJECT 是光标压住的「文字型」行内对象（引用上标角标）：块画完后用反白墨色
把对象文字重画一遍（用户 2026-12-16：光标是完全盖住上标而不是反白）。

所有 role 都画实心块；:caret-inactive 只是把块/字换成 cursor-inactive 的灰，
不再用空心框（用户 2026-12-23：失焦后仍要实心，只是颜色变灰）。

This is a decoration drawer: it draws only, never records output history and
never reports the IME anchor (CLIM's decoration layer owns that)."
  (if (and composition (plusp (length composition)))
      (%document-surface-draw-composition
       pane x (+ top ascent) ascent descent composition composition-caret)
      (let* ((active (eq role :caret))
             (show-text-p (or active (eq role :caret-inactive)))
             (text-ink (document-surface-caret-text-ink-for-role role))
             (height (+ ascent descent)))
        (multiple-value-bind (top-inset bottom-inset)
            (document-surface-caret-block-insets ascent descent)
          (eikonal.clim:draw-rectangle*
           pane
           x (+ top top-inset)
           (+ x width) (+ top (- height bottom-inset))
           :filled t
           :ink (document-surface-caret-ink-for-role role))
          (cond
            ((and show-text-p cover-object)
             (let ((ink text-ink)
                   (eikonal.typesetting.clim:*inline-object-ink*
                     text-ink))
               (eikonal.clim:with-drawing-options
                   (pane :ink ink
                         :text-style (or style
                                         (with-noted-errors ()
                                           (eikonal.clim:medium-text-style pane))))
                 (eikonal.typesetting.clim:draw-inline-object
                  cover-object pane x (+ top ascent) ascent))))
            ((and show-text-p character)
             (eikonal.clim:with-drawing-options
                 (pane :ink text-ink
                       :text-style (or style
                                       (with-noted-errors ()
                                         (eikonal.clim:medium-text-style pane))))
               (eikonal.clim:draw-text* pane (string character) x
                                        (- (+ top ascent) (or rise 0))))))))))

(defun document-surface-caret-decoration (pane layout draw-y)
  "The caret/preedit decoration for PANE, or NIL when it should not be drawn.

Geometry comes from DOCUMENT-SURFACE-CARET-METRICS (the same source as
DOCUMENT-SURFACE-CARET-RECT); the :selection decoration is the under layer,
the caret is the over layer.  One :CARET object means the layer always keeps
exactly one caret."
  ;; 行内对象自己在画光标时（聚焦的公式画一条窄的结构光标），surface 这块实心方块
  ;; 会正好压在它和对象第一个字上；对象没有自己的光标时照旧画方块。
  (multiple-value-bind (object node)
      (eikonal.editor.surface:document-surface-inline-object-at-caret pane)
    (declare (ignore node))
    (when (and object (inline-object-caret-p object pane))
      (return-from document-surface-caret-decoration nil)))
  (let ((caret (eikonal.editor.surface:document-surface-caret pane))
        (role (document-surface-caret-role pane)))
    (when (and caret role)
      (let ((active (eq role :caret)))
        (multiple-value-bind (x y ascent descent width character style rise)
            (document-surface-caret-metrics pane :layout layout)
          (when (and x y)
            (multiple-value-bind (composition composition-caret)
                (if active
                    (%document-surface-text-editing pane)
                    (values nil nil))
              (let* ((top (+ y draw-y))
                     (composition-width
                       (and composition
                            (with-noted-errors ()
                              (eikonal.clim:stream-string-width pane composition))))
                     (width (if (and composition-width
                                     (> composition-width width))
                                composition-width
                                width))
                     (height (+ ascent descent))
                     (region (eikonal.clim:make-bounding-rectangle
                              x top (+ x width) (+ top height))))
                (make-instance 'eikonal.clim:decoration-record
                 :role role
                 :object (list :caret role)
                 :region region
                 :drawer (lambda (stream)
                           (document-surface-paint-caret
                            stream x top ascent descent width character style rise role
                            composition composition-caret)))))))))))

(defvar *document-surface-painted-selection* (make-hash-table :test #'eq)
  "每块 PANE 上次装装饰时是否画过选区底色（PANE -> T/NIL）。

编辑后只重画变了的行带；编辑把选区清掉时，选区其余行的底色只有整块刷新才擦得掉
（用户 2026-12-27：删掉一个字符后选区底色留在屏上擦不掉）。")

(defun document-surface-install-decorations
    (pane &key layout draw-y y-min y-max (damage nil))
  "Replace PANE's transient decoration layer from the current model.

Selection is the under layer, the caret is the over layer; DAMAGE defaults to
NIL because callers either are already inside a repaint or explicitly queue
the old/new rectangles themselves."
  (let* ((layout (or layout (document-surface-layout pane)))
         (draw-y (or draw-y
                     (document-surface-content-origin-y
                      (document-surface-scroll-value pane) pane))))
    (when layout
      ;; 选区 decoration 只为当前视口服务。没有显式纵向范围时按窗格高度裁掉
      ;; 屏外矩形：大选区（整篇选中）每键都全量构造/绘制几千个矩形。
      (let* ((pane-height (or (with-noted-errors ()
                               (round (eikonal.clim:bounding-rectangle-height pane)))
                             0))
             (visible-min (and (plusp pane-height) (- draw-y)))
             (visible-max (and (plusp pane-height) (- pane-height draw-y))))
        (setf y-min (or y-min visible-min)
              y-max (or y-max visible-max)))
      (let* ((caret (document-surface-caret-decoration pane layout draw-y))
             (selection-decorations
               (document-surface-selection-decorations
                pane layout draw-y :y-min y-min :y-max y-max))
             (decorations (append selection-decorations (and caret (list caret)))))
        (setf (gethash pane *document-surface-painted-selection*)
              (and selection-decorations t))
        (eikonal.clim:set-pane-decorations pane decorations :damage damage)
        ;; eikonal 的 frame-ime-anchor 记录（CLIM 只负责 port 的 text-input
        ;; position）；两边必须用同一个矩形，否则输入法候选窗会在两个位置间抖。
        ;; 活动光标才上报，和旧 DOCUMENT-SURFACE-DRAW-CARET 一致。
        (when (and caret (eq (eikonal.clim:decoration-role caret) :caret))
          ; swallow-ok: caret region is display metadata; fall back to the caret decoration's own region
          (let ((region (or (ignore-errors
                              (eikonal.clim:projection-caret-region pane))
                            (eikonal.clim:decoration-region caret))))
            (multiple-value-bind (x1 y1 x2 y2)
                (eikonal.clim:bounding-rectangle* region)
              (%document-surface-note-caret-position
               pane x1 y1 (- x2 x1) (- y2 y1)))))
        decorations))))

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
;;; 记录路径的可见行判定
;;; ---------------------------------------------------------------------------

(defvar *document-surface-redrawing-p* nil
  "整帧重画期间为真：WINDOW-CLEAR 触发的 HANDLE-REPAINT 不要再画一遍。")

(defun %document-line-holds-block-p (line)
  (some (lambda (box) (typep box 'eikonal.typesetting:block-box))
        (eikonal.typesetting:line-box-boxes line)))

(defun %document-line-visible-p (line clip-y0 clip-y1 whole-lines)
  "与 PAINT-TYPESET-LAYOUT 的 %PAINT-LINE-P 同一判据（那份在 typesetting 内部）。"
  (let* ((y (eikonal.typesetting:line-box-y line))
         (bottom (+ y
                    (eikonal.typesetting:line-box-ascent line)
                    (eikonal.typesetting:line-box-descent line))))
    (and (or (null clip-y0) (>= bottom clip-y0))
         (or (null clip-y1)
             (if (and whole-lines (not (%document-line-holds-block-p line)))
                 (<= bottom clip-y1)
                 (<= y clip-y1))))))

(defun document-surface-block-cache-key (pane)
  "Cache key shared by the block records of the current display.

CG1.3 block-key: document revision, edit epoch, layout width, hidden (fold)
key and layout epoch.  Records carry it as CACHE-VALUE; UPDATING-OUTPUT
compares it to decide :select vs :update.
"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session))))
    (list (and document (doc:document-revision document))
          (and document
               (getf (doc:document-change-fingerprint document) :edit))
          (slot-value pane 'layout-width)
          (slot-value pane 'layout-hidden-key)
          (slot-value pane 'layout-epoch)
          ;; CG4.1：字体/主题换过也要换 retained content 的键；否则新字体下
          ;; replay 的是旧字形记录。
          (slot-value pane 'layout-font-key)
          (slot-value pane 'layout-node-count))))

(defun %code-cell-run-status-label (document cell)
  (let* ((status (and (fboundp 'code-cell-run-status)
                      (funcall 'code-cell-run-status document
                               (eikonal.code-cell:code-cell-id cell))))
         (outputs (eikonal.code-cell:code-cell-output-nodes cell)))
    (cond
      ((eq status :running) (list :label "运行中" :face :warning))
      ((eq status :queued) (list :label "排队中" :face :shadow))
      ((eq status :done) (list :label "完成" :face :success))
      ((eq status :error) (list :label "错误" :face :error))
      ((eq status :cancelled) (list :label "已取消" :face :shadow))
      (outputs (list :label "已有结果" :face :success))
      (t (list :label "就绪" :face :shadow)))))

(defun %document-surface-code-cell-status-function (pane)
  "Return the frame filter that maps a block path to its code-cell status."
  (lambda (kind path)
    (when (eq kind :code-cell)
      (let* ((session (document-surface-session pane))
             (document (and session (base:session-document session)))
             (cell (and document path
                        (doc:document-node-at-path document path))))
        (when (and cell (eikonal.code-cell:code-cell-node-p cell))
          (%code-cell-run-status-label document cell))))))

(defun paint-document-item (pane painter box)
  "Draw one box on the record path; block boxes become TYPESET-BLOCK-RECORDs.

The block record is replayed on every display: the surface records a fresh
history each refresh, so UPDATING-OUTPUT's cache cannot skip the replay —
doing so left every block (headings included) unpainted once the cache
reported \"unchanged\" (2026-12-10: chapter titles disappeared while paragraph
text stayed).
"
  (let ((painter (eikonal.typesetting.clim:line-box-child-painter painter box)))
  (if (and eikonal.typesetting.clim:*record-block-boxes*
           (typep box 'eikonal.typesetting:block-box))
      (let* ((path (eikonal.typesetting:block-box-path box))
             (cache (document-surface-block-cache-key pane))
             ;; 记录以后会被 retained history 平移（滚动/暴露）。块记录的 replay
             ;; 把新位置传进来，painter 必须用它重算 painter 原点，不能继续用录制时
             ;; 捕获的旧坐标 —— 否则正文（段落记录）滚到新位置，块（标题/表格/代码）
             ;; 还画在旧 y，块内文字「反白在另一个字上」直到整块重录才回来。
             (line-ascent
               (- (eikonal.typesetting.clim:typeset-painter-baseline painter)
                  (eikonal.typesetting.clim:typeset-painter-y painter)))
             (record (eikonal.typesetting.clim:make-typeset-block-record
                      box
                      :x (eikonal.typesetting.clim:typeset-painter-x painter)
                      :y (eikonal.typesetting.clim:typeset-painter-y painter)
                      ;; Capture the surface's current ink: CLIM's GS-INK-MIXIN
                      ;; replays the record under the record's ink, and the old
                      ;; +black+ default made block text darker than prose on
                      ;; themes whose text foreground is not pure black.
                      :ink (eikonal.clim:medium-ink pane)
                      :unique-id path
                      :cache-value cache
                      :painter
                      (lambda (stream layout x y)
                        (declare (ignore stream))
                        (let ((eikonal.typesetting.clim:*code-cell-status-function*
                                (or eikonal.typesetting.clim:*code-cell-status-function*
                                    (%document-surface-code-cell-status-function pane))))
                          (eikonal.typesetting:paint-box
                           (eikonal.typesetting.clim:typeset-painter-subpainter
                            painter
                            :x x :y y :baseline (+ y line-ascent))
                           layout))))))
        ;; **非录制显示（滚动时的露出带、局部 damage）不能把块记录塞进
        ;; retained history**：那会在每个滚动步里重复添加同一条块记录，历史
        ;; 越滚越大，页边界重录/平移越来越贵（2026-12-17 探针在 main_v2 上
        ;; 看到每步历史计数 +1，一次扫描累计 582 条）。只有记录整帧时才加入
        ;; 历史；直接显示时创建临时 record 立即 replay 即可。
        (when (and (eikonal.clim:output-recording-stream-p pane)
                   (eikonal.clim:stream-recording-p pane))
          (eikonal.clim:add-output-record record
                                          (eikonal.clim:stream-output-history pane)))
        ;; CG1.3/CG1.4：块记录直接重放，不包 UPDATING-OUTPUT。这个 pane 每次显示
        ;; 都重建输出历史；UPDATING-OUTPUT 的 cache-test 认为块没变就会跳过显示体，
        ;; 于是整块（标题、卡片、表格）在新一帧里没有像素（2026-12-10 用户报「章节
        ;; 名不可见」）。CACHE 仍随记录保存，将来有真正的保留式 pane 再用。
        ;; 块 presentation 由 PAINT-BOX 的 NOTE-TYPESET-BLOCK-PRESENTATION 记；
        ;; 这里再记一条会让每个块多出一个透明 outline record。
        (eikonal.clim:replay-output-record record pane))
      (let ((eikonal.typesetting.clim:*code-cell-status-function*
              (or eikonal.typesetting.clim:*code-cell-status-function*
                  (%document-surface-code-cell-status-function pane))))
        (eikonal.typesetting:paint-box painter box)))))

(defun document-surface-paint-overlay (pane layout draw-y scroll pane-height)
  "视口级浮层（提问选择框）：按当前视口坐标直接画，不进入 retained content。

CG4.1：浮层不随滚动走，悬停/选中状态也不该让正文重建；每次 replay 后单独画一层。
"
  (let ((overlay (document-surface-overlay-painter pane)))
    (when (and overlay layout)
      (with-noted-errors ()
        ;; 浮层是**像素**，不能录：pane 是输出记录介质，这里画下去的矩形/文字会变成
        ;; pane 的新输出记录，下一次 display 又把它们当成正文重放一遍 —— 而重放又会
        ;; 再调到这里。卡片一开就是无限重放，frame 线程永远回不到事件循环：
        ;; 键全部无响应、界面只能靠 C-c 停（2026-12-14 实测采样栈顶全是
        ;; REPLAY-OUTPUT-RECORD → NET.TUXEE.PATHS::REFINE-BEZIER，位置正好是卡片的
        ;; y≈587；同一份代码在没开卡片时 frame 线程 ping 11ms，开卡片后 10s 不返回）。
        (eikonal.clim:with-output-recording-options (pane :record nil :draw t)
          (funcall overlay pane layout draw-y scroll pane-height))))))

(defun %document-surface-line-at (line-index number)
  (eikonal.typesetting:line-index-line line-index number))

(defun %document-surface-paragraph-groupable-p (line)
  "This line can join a paragraph record: it has a paragraph key and no block box."
  (and (eikonal.typesetting:line-box-paragraph-key line)
       (not (%document-line-holds-block-p line))))

(defun %document-surface-line-holds-object-p (line)
  "LINE 里有没有行内对象盒（公式/图片/占位符）。

段落记录在 `WITH-OUTPUT-TO-OUTPUT-RECORD` 的 pristine viewport 里录；对象绘制依赖
当时的 medium transformation，录进段落记录会丢公式居中/字号（CG3.1 的同一个坑）。
带对象的段落继续逐行直录。
"
  (some (lambda (box)
          (or (typep box 'eikonal.typesetting.clim:typeset-object-box)
              (typep box 'eikonal.typesetting.clim:typeset-object-piece-box)))
        (eikonal.typesetting:line-box-boxes line)))

(defun %document-surface-paragraph-recordable-p (line-index start end)
  (loop for number from start below end
        for line = (eikonal.typesetting:line-index-line line-index number)
        never (%document-surface-line-holds-object-p line)))

(defun %document-surface-same-paragraph-p (line key)
  (and (eq (eikonal.typesetting:line-box-paragraph-key line) key)
       (not (%document-line-holds-block-p line))))

(defun %document-surface-record-paragraph-presentations
    (pane line-index start end x draw-y)
  "Record CLIM presentations for the paragraph's text/object boxes.

They are recorded **outside** the paragraph record, at absolute page
coordinates, so reuse never has to move a presentation record and click
hit-testing still sees the screen position.
"
  (loop for number from start below end
        for line = (eikonal.typesetting:line-index-line line-index number)
        for line-y = (+ draw-y (eikonal.typesetting:line-box-y line))
        for baseline = (+ line-y (eikonal.typesetting:line-box-ascent line))
        for painter = (eikonal.typesetting.clim:make-typeset-painter
                       :stream pane :x x :y line-y :baseline baseline)
        do (dolist (box (eikonal.typesetting:line-box-boxes line))
             (cond
               ((eikonal.typesetting:text-box-p box)
                (eikonal.typesetting.clim:note-typeset-text-presentation
                 painter box 0 0 0 0))
               ((typep box 'eikonal.typesetting.clim:typeset-object-box)
                (let ((box-x (+ x (eikonal.typesetting:box-x box))))
                  (eikonal.typesetting.clim:note-typeset-object-presentation
                   painter box
                   box-x
                   (- baseline (eikonal.typesetting:box-height box))
                   (+ box-x (eikonal.typesetting:box-width box))
                   (+ baseline (eikonal.typesetting:box-depth box)))))))))

(defun %document-surface-paragraph-placement-key (line-index start end)
  "Snapshot the x of every box in the paragraph's lines START..END.

This is the placement half of the record cache key (RK1): it is taken from the
typeset layout itself, so group alignment, indent and equation-number boxes are
all represented without a proxy."
  (loop for number from start below end
        collect (eikonal.typesetting:line-box-paragraph-placement-key
                 (eikonal.typesetting:line-index-line line-index number))))

(defvar *document-surface-record-trace-count* 0
  "本次运行已经写了多少行段落记录诊断（上限 4000，防日志把磁盘写满）。")

(defun %document-surface-trace-paragraph (record branch first placement-key)
  "记录「这条段落记录的子记录坐标还对不对得上当前版面」。

用户 2026-12-11 报「用户气泡里的字跑到最左边」：版面 x、气泡矩形都对，只有录制/重放的
像素在左边。事后 dump 只能看到结果，看不出是**复用旧记录**还是**新建就画错**；这条把
同一帧里的 记录 x / 子记录 x / 行 x / 首盒 x 落盘到
`~/.eikonal.d/paragraph-record-trace.log`，只在**对不上**时写一行。

子记录坐标是相对段落记录的（painter x=0），所以用 `(- child-x record-x)` 跟盒的 x 比。"
  (when (and record (< *document-surface-record-trace-count* 4000))
    (let* ((boxes (eikonal.typesetting:line-box-boxes first))
           (box (first boxes))
           (child (first (coerce (eikonal.clim:output-record-children record) 'list)))
           (record-x (and (eikonal.clim:output-record-position record)))
           (child-x (and child (eikonal.clim:output-record-position child)))
           (box-x (and box (eikonal.typesetting:box-x box))))
      (when (and (numberp child-x) (numberp box-x) (numberp record-x)
                 (not (some (lambda (b)
                              (< (abs (- (- child-x record-x)
                                         (eikonal.typesetting:box-x b)))
                                 0.5))
                            boxes)))
        (incf *document-surface-record-trace-count*)
        (with-noted-errors ()
          (with-open-file (out (merge-pathnames "paragraph-record-trace.log"
                                                (eikonal.chat:chat-state-directory))
                               :direction :output
                               :if-exists :append
                               :if-does-not-exist :create
                               :external-format :utf-8)
            (format out "~a line-x=~a box0=~a record-x=~a child0=~a boxes=~a key=~a node=~a~%"
                    branch
                    (round (eikonal.typesetting:box-x first))
                    (round box-x)
                    (round record-x)
                    (round child-x)
                    (length boxes)
                    (if (consp placement-key) (first placement-key) placement-key)
                    (eikonal.typesetting:line-box-node-first first))))))))

(defun %document-surface-paragraph-record-origin-x (placement-key)
  "The leftmost box x in a paragraph's placement snapshot.

`(setf output-record-position)` on a compound output record moves all of its
children together.  The record's children were recorded at their box x, so the
record has to move by exactly the content origin X, not by the first line's
box x.  A first-line-indent paragraph has first-line boxes at x=22 while its
continuation lines are at x=0; adding 22 would shift the whole paragraph (the
first line to 44, continuations to 22) and leave the painted text two
characters to the right of the caret geometry.  Using the leftmost box x keeps
every line at X + its own box x: right-aligned chat lines (which all share the
alignment dx) keep that dx, and indented paragraphs keep continuation lines at
the margin.  User reports: bubble text at the left margin (2026-12-17) and the
paragraph between sections 2 and 2.1 shifted out from under the caret."
  (let ((leftmost nil))
    (dolist (line-key placement-key (or leftmost 0))
      (dolist (box-x (cdr line-key))
        (when (numberp box-x)
          (setf leftmost (if leftmost (min leftmost box-x) box-x)))))))

(defun %document-surface-place-paragraph-record (record bbox-x origin-y)
  "把段落记录放到 BBOX-X、内容原点 Y=ORIGIN-Y。

`WITH-OUTPUT-TO-OUTPUT-RECORD` 录的时候 painter 的 y=0 是行顶，但记录的
`OUTPUT-RECORD-POSITION` 指的是**包围盒左上角**。CLIM 会把文字包围盒的高度/下伸
取整，包围盒顶会比行顶高出一小段；只把包围盒顶设到目标行顶，实际字形就整体低下去。

HarmonyOS Sans SC 18pt 时这段是 0.758px：光标反白字按行顶基线画，普通字却低
0.758px，看起来就是光标压上去时那个字向上跳 1px（用户 2026-12-23）。这里用记录的
origin 与包围盒顶的差补偿，保证 painter 的 y=0 正好落在 ORIGIN-Y。"
  (multiple-value-bind (bbox-x0 bbox-y0)
      (eikonal.clim:output-record-position record)
    (declare (ignore bbox-x0))
    (multiple-value-bind (origin-x origin-y0)
        (eikonal.clim.internals::output-record-origin record)
      (declare (ignore origin-x))
      ;; 只补偿 Y；X 维持调用方原来的写法，避免改变水平像素位置。
      (setf (eikonal.clim:output-record-position record)
            (values bbox-x (- origin-y (- origin-y0 bbox-y0)))))))

(defun %document-surface-record-paragraph (pane line-index start end x draw-y)
  "Record (or reuse) the paragraph covering LINE-INDEX lines START..END.

The visual record is built at paragraph-relative coordinates, then positioned
at (X, DRAW-Y + first line Y), so a reused record is moved by setting its
position.  Presentations are recorded separately at absolute coordinates.

The cache key is (CONTENT-KEY PLACEMENT-KEY): content is the typesetting
paragraph key, placement is the per-line box-x snapshot.  A right-aligned group
whose width changed keeps its content key while every box tilts, so using
content alone would reuse stale pixels."
  (let* ((first (eikonal.typesetting:line-index-line line-index start))
         (base-y (eikonal.typesetting:line-box-y first))
         (content-key (eikonal.typesetting:line-box-paragraph-key first))
         (placement-key (%document-surface-paragraph-placement-key
                         line-index start end))
         ;; 记录要平移的量是内容原点 X，不是首行盒子的 x：段首缩进段落的第一行
         ;; 在 x=22、续行在 x=0，只加首行会把整段再右移两格（见上方函数说明）。
         (record-x (+ x (%document-surface-paragraph-record-origin-x placement-key)))
         ;; 段落记录以最左盒的 x 为原点；整行底色要从记录原点到版面右沿，所以
         ;; 可用宽是「版面宽 - 记录原点相对版面原点的偏移」，不是版面宽本身。
         (row-width (let ((width (slot-value pane 'layout-width)))
                      (and (realp width)
                           (- width (- record-x x)))))
         (key (list content-key placement-key))
         (reused (and *document-surface-reused-paragraphs*
                      (gethash key *document-surface-reused-paragraphs*)))
         (record-y (+ draw-y base-y)))
    (cond
      (reused
       ;; 缓存要跨页留住记录，不能 REMHASH；若同页重复 key，第一次已经挂进新
       ;; history，第二次 parent 非空就跳过。
       (let ((parent (eikonal.clim:output-record-parent reused)))
         (when parent (eikonal.clim:delete-output-record reused parent)))
       (unless (eikonal.clim:output-record-parent reused)
         (%document-surface-place-paragraph-record reused record-x record-y)
         (incf *document-surface-reused-paragraph-count*)
         (eikonal.clim:add-output-record
          reused (eikonal.clim:stream-output-history pane))))
      (t
       (let ((record nil)
             (*presentation-document* nil)
             (*presentation-segments* nil))
         (setf record
               (eikonal.clim:with-output-to-output-record
                   (pane 'document-paragraph-record record
                         :paragraph-content-key content-key
                         :paragraph-placement-key placement-key)
                 (loop for number from start below end
                       for line = (eikonal.typesetting:line-index-line line-index number)
                       for y = (- (eikonal.typesetting:line-box-y line) base-y)
                       for baseline = (+ y (eikonal.typesetting:line-box-ascent line))
                       for painter = (eikonal.typesetting.clim:make-typeset-painter
                                      :stream pane :x 0 :y y :baseline baseline)
                       do (let ((eikonal.typesetting.clim:*paint-row-width*
                                   row-width)
                                (eikonal.typesetting.clim:*text-background-runs*
                                  (eikonal.typesetting.clim:text-background-runs-for-line
                                   line)))
                            (eikonal.typesetting.clim:paint-typeset-row-background
                             painter line
                             :line-index line-index :line-number number)
                            (dolist (box (eikonal.typesetting:line-box-boxes line))
                              (paint-document-item pane painter box))))))
         (when record
           (%document-surface-place-paragraph-record record record-x record-y)
           (incf *document-surface-recorded-paragraph-count*)
           (eikonal.clim:add-output-record
            record (eikonal.clim:stream-output-history pane))))))
    (%document-surface-record-paragraph-presentations
     pane line-index start end x draw-y)))

(defun document-surface-paint-endnotes (pane layout draw-y clip-y0 clip-y1)
  "Paint the read-only endnote area below the document projection.

  The block is a derived display document, not part of LAYOUT; therefore it has
  no document positions and cannot be edited.  It shares the pane's x origin and
  is clipped with the same content viewport as the main layout."
  (let ((endnotes (eikonal.editor.surface::document-surface-endnotes-layout pane)))
    (when endnotes
      (let* ((gap (ui-body-padding))
             (origin-y (+ (eikonal.typesetting:layout-height layout) gap))
             (x (eikonal.editor.surface:document-surface-content-origin-x pane)))
        ;; Read-only projection: do not register presentation segments, so the
        ;; note text/objects cannot be addressed through the main document.
        (let ((*presentation-document* nil)
              (*collect-presentation-segments-p* nil))
          (eikonal.typesetting.clim:paint-typeset-layout
           endnotes pane
           :x x
           :y (+ draw-y origin-y)
           :clip-y0 (and clip-y0 (- clip-y0 origin-y))
           :clip-y1 (and clip-y1 (- clip-y1 origin-y))))))))

(defun document-surface-paint-title-band (pane draw-y)
  "画只读文档标题带（投影层，不是文档节点）。

  DRAW-Y 是正文 layout y=0 的 pane y；标题带在它上面，所以顶边是
  `(- draw-y height)`。标题在正文版心内水平居中（用户 2026-12-15「标题居中」）；
  它随内容一起滚动：scroll 增大时自然移出视口。"
  (multiple-value-bind (title style ascent descent height lines step)
      (document-surface-title-band pane)
    (declare (ignore descent))
    (when (and title height)
      (let* ((origin-x (document-surface-content-origin-x pane))
             (wrap (eikonal.editor.surface:document-surface-wrap-width pane))
             (top (- draw-y height))
             (step (max 1 (or step 0)))
             (ink (or (with-noted-errors () (eikonal.clim:pane-foreground pane))
                      eikonal.clim:+black+)))
        (eikonal.clim:with-drawing-options (pane :text-style style :ink ink)
          (loop for (line . width) in (or lines (list (cons title nil)))
                for i from 0
                for x = (if (and wrap width (< width wrap))
                            (+ origin-x (round (/ (- wrap width) 2)))
                            origin-x)
                for baseline = (+ top ascent (* i step))
                do (eikonal.clim:draw-text* pane line x baseline)))))))

(defun document-surface-display (frame pane)
  "display function：量版面、画内容、安装 caret/selection decoration。"
  (declare (ignore frame))
  ;; 窗格的 session 可能在 frame 已经 run 起来之后才由 frame 填进来（pane 在
  ;; make-application-frame 之后、adopt 之前还不存在）；这里兜一次底。
  ;; 只给 frame 自己的主 surface 兜底：聊天转录区等派生 surface 在没有会话时是
  ;; 空占位，不能继承主 session —— 否则聊天投影的 set-caret 会改到主文档上，
  ;; 主光标被拽到末尾（用户 2026-12-14：`eikonal mnd.eikon` 打开后不见光标）。
  (unless (document-surface-session pane)
    (let* ((frame (with-noted-errors () (eikonal.clim:pane-frame pane)))
           (session (and frame
                         (eq pane (document-surface-pane-of-frame frame))
                         (document-surface-frame-session frame))))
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
    ;; 启动就带文件（`eikonal mnd.eikon`）：打开的 session 不经过 OPEN-PATH，待办前缀
    ;; 要等到这里有版面才兑现（第一次 display，一次性）。光标若已被移走则不设置。
    (when layout
      (eikonal.editor.surface::document-surface-fulfil-starting-prefix pane))
    (when (and document layout)
      (let* ((session-state (base:session-view-state session))
             (content-height (eikonal.editor.surface:document-surface-content-height-for layout pane))
             (pane-height (or (with-noted-errors ()
                                (round (eikonal.clim:bounding-rectangle-height
                                        pane)))
                              0))
             ;; **取整**：CONTENT-HEIGHT 是浮点，限位不取整的话「跟随到底」写回的滚动量
             ;; 就是 11366.65 这种半像素值，每行字画在非整数像素上，滚起来成片残影
             ;; （2026-12-14 用户实测）。这里不套 DOCUMENT-SURFACE-SCROLL-LIMIT：
             ;; 那个会重新取一次版面，而 display 每帧都在跑，只用同一条取整规矩。
             (limit (round (max 0 (- content-height pane-height))))
             (scroll (max 0 (min (base:view-state-scroll session-state) limit))))
        (setf (base:view-state-scroll session-state) scroll
              (document-surface-content-height pane) content-height)
        ;; **滚动量变过就先擦底再画**：这个 display 按 draw-y（= 原点 - SCROLL）一行行
        ;; 直接画，介质里留着的还是上一次位置的像素；只画不擦 = 新位置的字压在旧位置
        ;; 的字上，两层错开几像素叠成残影（用户 2026-12-14「滚轮滚动后对话区残影严重」：
        ;; 实测流式跟底把滚动量从 10000 推到 12000 的全过程里对话区一次填充都没有）。
        ;; 代价只是一次窗格大小的矩形填充，比整页重录便宜；记录位置归
        ;; TRANSLATE-CONTENT 管，所以这里**不动** CONTENT-RECORD-SCROLL。
        (when (and (not *document-surface-record-at-content-origin*)
                   (/= (round scroll)
                       (round (document-surface-content-effective-scroll pane))))
          ;; GE1.1：display 把整块内容挪到新滚动位置时，语义上整块窗格都变了。
          ;; 记一条 :display（paint-report 的 PAINTED 认它），残影类排查才看得见
          ;; 「follow/滚轮只走 display、没有整块 refresh」这一路。
          (record-paint-event frame pane :display :inline eikonal.clim:+everywhere+)
          (with-noted-errors () (document-surface-erase-region pane)))
        ;; CG4.1：录制 retained content 时用内容原点（scroll=0）记，replay 时再按
        ;; 滚动量平移；可见带仍按实际 SCROLL 裁剪，不会把整篇文档都录进 history。
        (let* ((draw-y (eikonal.editor.surface:document-surface-content-origin-y scroll pane))
               (band *document-surface-clip-band*)
               (clip-y0 (if *document-surface-record-at-content-origin*
                            *document-surface-record-window-start*
                            ;; 直接 display 的可见内容区间要按**窗格可视区**算：
                            ;; pane y=0 对应 content y = scroll - 上留白/标题带。
                            ;; 直接用 SCROLL 会漏掉顶留白里那一两行（约 70px）——
                            ;; 滚轮快路整窗重画时屏幕上就是顶部一条空白（2026-12-17）。
                            (eikonal.editor.surface:document-surface-pane-y->content-y
                             0 scroll pane)))
               (clip-y1 (if *document-surface-record-at-content-origin*
                            (+ *document-surface-record-window-start*
                               *document-surface-record-window-height*)
                            (eikonal.editor.surface:document-surface-pane-y->content-y
                             pane-height scroll pane))))
          (when band
            ;; 窗格 Y → 版面 Y：`pane-y = line-y + draw-y`，draw-y = INSET - SCROLL，
            ;; 所以 `line-y = pane-y - INSET + SCROLL`。**符号别写反**：写成
            ;; `(- band INSET SCROLL)` 会整整差 2×SCROLL，画的是别处的行 —— 擦掉的行
            ;; 没人画回来，看上去就是「一按方向键文字被擦掉」。
            (setf clip-y0 (max clip-y0
                               (eikonal.editor.surface:document-surface-pane-y->content-y
                                (car band) scroll pane))
                  clip-y1 (min clip-y1
                               (eikonal.editor.surface:document-surface-pane-y->content-y
                                (cdr band) scroll pane))))
          ;; 背景层：聊天气泡/代码卡/表格框画在正文下面。
          (let ((painter (document-surface-background-painter pane)))
            (when painter
              (with-noted-errors ()
               (funcall painter pane layout draw-y scroll pane-height))))
          ;; 只读文档标题带（eikonal 页头 :title）：在正文之前画，随内容滚动。
          (document-surface-paint-title-band pane draw-y)
          ;; 直接 display（redisplay/局域重画）没有外层 replay/redraw 帮忙分层：
          ;; 选区 under 必须在正文之前落笔。录制整页时跳过，由 REDRAW 在
          ;; replay 之前调用 decoration 层。
          (unless *document-surface-record-at-content-origin*
            (document-surface-install-decorations
             pane :layout layout :draw-y draw-y :y-min clip-y0 :y-max clip-y1)
            (%document-surface-paint-decoration-layers
             pane :under t :over nil
             :region (if band
                         (eikonal.clim:make-bounding-rectangle
                          0 (car band)
                          (round (eikonal.clim:bounding-rectangle-width pane))
                          (cdr band))
                         (eikonal.clim:sheet-region pane))))
          (let ((animated '()))
            ;; **局域重绘只画坏掉的那几行**：REPAINT-PANE-RECTS 已经把介质裁到那几块，
            ;; 但裁剪只丢像素、不省 CPU —— 不在这里再收一道，一次方向键就会把整个可见
            ;; 视口的所有盒重画一遍（实测 9~13ms/步，按着方向键就是一顿一顿的）。
            ;; CG6.3：选区/光标不再是内容 history 的一部分。正文画完后把当前
            ;; 模型的 decoration 层重装一次（选区 under、光标 over）；真正落笔由
            ;; CLIM 的 repaint-decoration-layer 在正文之后/之前分层完成。
            ;; 有背景绘制器的 surface（聊天转录）自己画代码卡/表格框，
            ;; 通用块框要关掉，否则同一块被画两层。
            (let ((eikonal.typesetting:*paint-block-frames*
                    (if (document-surface-background-painter pane)
                        (document-surface-block-frame-kinds pane)
                        t))
                  (*presentation-segments* nil)
                  ;; 局域重画把可见带交给块遍历：长代码块在 layout 里是一个
                  ;; block-box，只裁介质仍会遍历/度量整块每一行（见
                  ;; `*PAINT-CLIP-BAND*` 的说明）。整页显示也按窗格可见带剪：
                  ;; 无选区/指针条件下滚动会走整块刷新，不能让它退回整块代码。
                  ;;
                  ;; **整页录制也绑**，否则长块（例如参考文献/表格）在 layout 里
                  ;; 只占一行，外层行裁剪整行放行，块遍历会把 110+ 行全画一遍：
                  ;; main_v2.eikon 底部参考文献块有 3–4 千像素高，整块刷新时这一项
                  ;; 就让一步慢 ~100ms。
                  ;; 录制时要保留整页窗口（不是只保留视口），replay/expose 才有
                  ;; 内容；流坐标下画布原点 = 内容原点 - 当前滚动量，所以用
                  ;; DRAW-Y 把布局页窗口平移回窗格坐标。
                  (eikonal.typesetting.clim:*paint-clip-band*
                    (cond
                      ((not *document-surface-record-at-content-origin*)
                       (or band
                           (and (plusp pane-height)
                                (cons 0 pane-height))))
                      ((and clip-y0 clip-y1)
                       (cons (+ draw-y clip-y0)
                             (+ draw-y clip-y1)))
                      (t nil)))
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
              (eikonal.typesetting.clim:call-with-typeset-presentation-scope
               (lambda ()
                 (let* ((line-index (eikonal.typesetting:layout-page-line-index layout))
                        (x (eikonal.editor.surface:document-surface-content-origin-x pane))
                        (whole-lines (document-surface-whole-lines-p pane))
                        (eikonal.typesetting.clim:*inline-object-paint-sink* sink))
                   (multiple-value-bind (start end)
                       (if (and clip-y0 clip-y1 (< clip-y0 clip-y1))
                           (eikonal.typesetting:line-index-range-in-y
                            line-index clip-y0 clip-y1)
                           (values 0 (eikonal.typesetting:line-index-count line-index)))
                     (if *document-surface-record-at-content-origin*
                         ;; CG5.1：录制 retained 页时按段落建记录，键没变的段落
                         ;; 复用旧记录；块行仍逐行/逐块走原路径。
                         (let ((count (eikonal.typesetting:line-index-count line-index))
                               (number start))
                           (loop while (< number end)
                                 do (let* ((line (eikonal.typesetting:line-index-line
                                                  line-index number))
                                           (key (and (%document-surface-paragraph-groupable-p line)
                                                     (eikonal.typesetting:line-box-paragraph-key line))))
                                      (if (null key)
                                          (progn
                                            (when (%document-line-visible-p
                                                   line clip-y0 clip-y1 whole-lines)
                                              (let* ((line-y (eikonal.typesetting:line-box-y line))
                                                     (baseline
                                                       (+ draw-y line-y
                                                          (eikonal.typesetting:line-box-ascent line)))
                                                     (painter
                                                       (eikonal.typesetting.clim:make-typeset-painter
                                                        :stream pane :x x
                                                        :y (+ draw-y line-y)
                                                        :baseline baseline)))
                                                (dolist (box (eikonal.typesetting:line-box-boxes line))
                                                  (paint-document-item pane painter box))))
                                            (incf number))
                                          (let ((paragraph-start number)
                                                (paragraph-end (1+ number)))
                                            (loop while (and (plusp paragraph-start)
                                                             (%document-surface-same-paragraph-p
                                                              (eikonal.typesetting:line-index-line
                                                               line-index (1- paragraph-start))
                                                              key))
                                                  do (decf paragraph-start))
                                            (loop while (and (< paragraph-end count)
                                                             (%document-surface-same-paragraph-p
                                                              (eikonal.typesetting:line-index-line
                                                               line-index paragraph-end)
                                                              key))
                                                  do (incf paragraph-end))
                                            (if (%document-surface-paragraph-recordable-p
                                                 line-index paragraph-start paragraph-end)
                                                (%document-surface-record-paragraph
                                                 pane line-index paragraph-start paragraph-end
                                                 x draw-y)
                                                ;; 带行内对象的段落：逐行直录，保住对象的
                                                ;; medium transformation（公式居中）。
                                                (loop for n from paragraph-start below paragraph-end
                                                      for para-line =
                                                        (eikonal.typesetting:line-index-line
                                                         line-index n)
                                                      when (%document-line-visible-p
                                                            para-line clip-y0 clip-y1 whole-lines)
                                                        do (let* ((line-y
                                                                    (eikonal.typesetting:line-box-y
                                                                     para-line))
                                                                  (baseline
                                                                    (+ draw-y line-y
                                                                       (eikonal.typesetting:line-box-ascent
                                                                        para-line)))
                                                                  (painter
                                                                    (eikonal.typesetting.clim:make-typeset-painter
                                                                     :stream pane :x x
                                                                     :y (+ draw-y line-y)
                                                                     :baseline baseline)))
                                                             (dolist (box (eikonal.typesetting:line-box-boxes
                                                                           para-line))
                                                               (paint-document-item
                                                                pane painter box)))))
                                            (setf number paragraph-end))))))
                         (loop for line-number from start below end
                               for line = (eikonal.typesetting:line-index-line
                                           line-index line-number)
                               when (%document-line-visible-p line clip-y0 clip-y1 whole-lines)
                                 do (let* ((line-y (eikonal.typesetting:line-box-y line))
                                           (baseline (+ draw-y line-y
                                                        (eikonal.typesetting:line-box-ascent line)))
                                           (painter
                                             (eikonal.typesetting.clim:make-typeset-painter
                                              :stream pane :x x
                                              :y (+ draw-y line-y)
                                              :baseline baseline)))
                                      (dolist (box (eikonal.typesetting:line-box-boxes line))
                                        (paint-document-item pane painter box)))))))))
              ;; DE1.3：文末只读注文区画在正文之后、行号/presentation 记录之前。
              (document-surface-paint-endnotes
               pane layout draw-y clip-y0 clip-y1)
              ;; 行号画在正文之后、presentation 记录之前：它在 gutter 里，不会压到字。
              (paint-document-surface-line-numbers
               pane layout draw-y clip-y0 clip-y1)
              (when (and (null band) document)
                (note-pane-presentation-segments
                 pane (nreverse *presentation-segments*)))
              (setf (document-surface-animation-objects pane) (nreverse animated))
              ;; CG6.3：选区/光标不再是内容 history 的一部分。正文画完后把当前
              ;; 模型的 decoration 层重装一次（选区 under、光标 over）；真正落笔
              ;; 由 CLIM 的 repaint-decoration-layer 分层完成。
              (document-surface-install-decorations
               pane :layout layout :draw-y draw-y
                    :y-min clip-y0 :y-max clip-y1)
              (unless *document-surface-record-at-content-origin*
                (%document-surface-paint-decoration-layers pane :under nil :over t)))
            ;; 折叠提示 `…`：只读上一帧的段缓存，不重排、不记录。
            (paint-block-fold-indicators pane))
          ;; 前景层：右侧时间、过程行图标这类不参与排版的装饰。
          (let ((painter (document-surface-foreground-painter pane)))
            (when painter
              (with-noted-errors ()
               (funcall painter pane layout draw-y scroll pane-height))))
          ;; 浮层（提问选择框/滚动条）不在这里画：它必须在 decoration 之上。
          ;; 由 CLIM damage 的 REPAINT-OVERLAY-LAYER 或整块重画路径在最后画。
          (unless *document-surface-record-at-content-origin*
            ;; 这一次确实按 SCROLL 把像素画上屏了（直接 display / 像素搬运的露出带）；
            ;; 之前滚轮跳过落帧的事实不再成立，下一次滚动以模型滚动量为准。
            (setf (document-surface-scroll-paint-skipped-p pane) nil)
            ;; RD6.2：屏幕已按 SCROLL 落帧，但 history 的递归平移可以继续延后；
            ;; 记下目标滚动量，供下一次 replay/命中前一次性同步。
            (document-surface-translate-content pane scroll))
          (schedule-inline-animation-tick pane))))))

(defmethod eikonal.clim:handle-repaint ((pane document-surface-pane) region)
  "expose/窗口重绘：擦 REGION，再从 retained content replay 一次。

CG4.1：history 是显示真相。已经有 retained content 时只 replay（带滚动偏移和
REGION 裁剪），不重录；还没录过时才走旧的 `:record nil` display 兜底。
"
  (let ((frame (with-noted-errors () (eikonal.clim:pane-frame pane))))
    (when (and frame (eikonal.clim:sheet-grafted-p pane))
      (record-paint-event frame pane :expose :handle-repaint region)
      (eikonal.clim:with-output-buffered (pane)
        (let* ((clip (unless (eql region eikonal.clim:+everywhere+) region))
               (band (and clip
                          (multiple-value-bind (x1 y1 x2 y2)
                              (eikonal.clim:bounding-rectangle* clip)
                            (declare (ignore x1 x2))
                            (let* ((pane-height
                                     (or (with-noted-errors ()
                                           (round (eikonal.clim:bounding-rectangle-height
                                                   pane)))
                                         0))
                                   (y0 (max 0 (floor y1)))
                                   (y1 (min pane-height (ceiling y2))))
                              (and (< y0 y1) (cons y0 y1)))))))
          (document-surface-erase-region pane clip)
          ;; 滚轮跨页后历史可能不再覆盖当前视口（滚动快路只平移历史、露出带直接画）。
          ;; 这时不能用残缺的 history replay，退回直接 display：只画 expose 的这块，
          ;; 内容/布局没变所以像素仍正确；presentation 由下一次点击前的重建补齐。
          (if (and (document-surface-content-record-p pane)
                   (document-surface-content-same-p pane)
                   (document-surface-history-covers-viewport-p pane))
              (progn
                (document-surface-install-decorations pane :damage nil)
                (%document-surface-paint-decoration-layers pane :under t :over nil)
                (document-surface-replay-content pane clip)
                (%document-surface-paint-decoration-layers pane :under nil :over t)
                (document-surface-paint-overlay-live pane))
              (progn
                ;; 还没录过整页：先按当前模型装 decoration，再直接画正文。
                (document-surface-install-decorations pane :damage nil)
                (%document-surface-paint-decoration-layers pane :under t :over nil)
                (let ((eikonal.typesetting.clim:*record-block-boxes* nil)
                      (*document-surface-clip-band* band))
                  (document-surface-display frame pane))
                (%document-surface-paint-decoration-layers pane :under nil :over t)
                (document-surface-paint-overlay-live pane))))))))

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
  (let ((old-session (document-surface-session pane)))
    (when (and old-session session (not (eq old-session session))
               (fboundp 'eikonal.editor.surface::%cancel-code-cell-document))
      ;; NB1: a document detached from every surface must not keep a code cell
      ;; writing its result later.  The cancellation is best-effort and only
      ;; affects this old document's own queue.
      ; swallow-ok: best-effort cancellation of a detached document's code-cell queue
      (ignore-errors
        (funcall (symbol-function
                  'eikonal.editor.surface::%cancel-code-cell-document)
                 (base:session-document old-session)))))
  (let ((state (and session (base:session-view-state session))))
    (document-surface-clear-caret-presentation pane)
    (setf (document-surface-session pane) session
          ;; CG4.1：换 session 必须丢 retained content，否则 revision 恰好相同
          ;; 时会 replay 上一个文档的历史。
          (document-surface-content-record-p pane) nil
          (document-surface-content-record-key pane) :none
          (document-surface-scroll-paint-skipped-p pane) nil)
    (clrhash (eikonal.editor.surface::document-surface-paragraph-record-cache pane))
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

(defun document-surface-content-window (pane)
  "Retained content 覆盖的 (VALUES START HEIGHT)（版面 y，px）。

一页 = 视口高 + 上下各 256px 余量（至少 900px），**再向页尾多录一个视口高**。
最后这一截不是余量，是覆盖保证：页起点按页高对齐，视口却可以跨过页尾。只录一页高
时，`scroll` 落在页尾附近就会有 `scroll + pane-height > start + height`，视口下半截
根本没有记录 —— replay 出来就是空白。

活窗口实测（2026-12-11，对话区）：`content-height 45384.79`、`scroll 44683.258`、
`pane-height 700`，旧的窗口是 `[43632, 44844]`，而视口到 `45383.26`：底部 539px
永远画不出来。现在窗口是 `[43632, 45544]`，把整段视口包住。

起点仍按页高对齐，所以滚动在页内时只 replay；跨页才重建。735KB 文档也不会为滚动
一次重录整篇（只多录一个视口高）。
"
  (let* ((pane-height (or (with-noted-errors ()
                            (round (eikonal.clim:bounding-rectangle-height pane)))
                          0))
         (page-height (max 900 (+ pane-height 512)))
         (scroll (document-surface-scroll-value pane))
         ;; The visible top is not SCROLL: the content origin also subtracts the
         ;; top padding and the document title band.  Aligning pages on SCROLL
         ;; leaves the top padding/title band outside the retained window, so
         ;; HISTORY-COVERS-VIEWPORT-P is false after every rebuild (and every
         ;; click then pays a full refresh).  Align on the actual visible top.
         (visible-top (eikonal.editor.surface:document-surface-pane-y->content-y
                       0 scroll pane)))
    ;; START is page-aligned; HEIGHT adds one viewport past the page end so the
    ;; viewport is covered even when the visible top sits near a page boundary.
    (values (* page-height (floor visible-top page-height))
            (+ page-height pane-height))))

(defun document-surface-content-cache-key (pane window-start)
  "Retained content 的刷新键：只含正文/布局/折叠/窗口。

光标、选区、焦点在 `DOCUMENT-SURFACE-CHROME-CACHE-KEY` 里；它们变化只重录自己的
高亮记录，不再拖正文一起重录（CG4.2）。
"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session))))
    (list (document-surface-block-cache-key pane)
          window-start
          (and (typep document 'base:buffer)
               (base:buffer-read-only-p document))
          (and document
               (eikonal.document:document-display-title document))
          (document-surface-whole-lines-p pane))))

(defun document-surface-chrome-cache-key (pane)
  "光标/选区/焦点这一档的刷新键。"
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session)))
         (caret (document-surface-caret pane))
         (range (and state (base:view-state-selection state))))
    (list (and caret (list (doc:document-position-index caret)
                           (doc:document-position-offset caret)))
          (document-surface-caret-affinity pane)
          (document-surface-caret-prefix pane)
          (document-surface-caret-role pane)
          (and range
               (list (doc:document-position-index (doc:document-range-start range))
                     (doc:document-position-offset (doc:document-range-start range))
                     (doc:document-position-index (doc:document-range-end range))
                     (doc:document-position-offset (doc:document-range-end range)))))))

(defun document-surface-paint-overlay-live (pane)
  "Replay 之后画视口浮层（不进入 retained content）。"
  (let* ((layout (document-surface-layout pane))
         (scroll (document-surface-scroll-value pane))
         (pane-height (or (with-noted-errors ()
                            (round (eikonal.clim:bounding-rectangle-height pane)))
                          0)))
    (when layout
      ;; **浮层不记录**：adapter 在 replay 之后直接画；不关 record 的话
      ;; DRAW-RECTANGLE* 会被记进 history，每次刷新多一条（CG4.3 探针抓到过）。
      (eikonal.clim:with-output-recording-options (pane :record nil :draw t)
        (document-surface-paint-overlay
         pane layout (eikonal.editor.surface:document-surface-content-origin-y scroll pane)
         scroll pane-height)))))

(defmethod eikonal.clim:repaint-overlay-layer ((pane document-surface-pane) region)
  "Damage queue: overlay (question box/scrollbar) paints after decorations."
  (declare (ignore region))
  (document-surface-paint-overlay-live pane))

;;; CG6.3：光标/选区从内容 history 搬到 CLIM decoration 层。
;;; history 只留正文/块/presentation；chrome 只是 transient layer。

(defun document-surface-remove-chrome-records (pane)
  "Clear PANE's transient decoration layer (content history is untouched)."
  (eikonal.clim:clear-pane-decorations pane :damage nil))

(defun document-surface-record-chrome (pane)
  "Reinstall PANE's decoration layer from the current model; no damage."
  (document-surface-install-decorations pane :damage nil))

(defun document-surface-sync-chrome-records (pane)
  "Align the decoration layer to the current caret/selection; do not replay.

A partial repaint only puts the new pixels on the medium; the layer must also
know the new geometry so a later expose/replay does not draw the old caret.
"
  (when (document-surface-layout pane)
    (document-surface-install-decorations pane :damage nil)
    (setf (document-surface-content-chrome-key pane)
          (document-surface-chrome-cache-key pane))))

(defun %document-surface-paint-decoration-layers (pane &key (under t) (over t) region)
  (let ((region (or region (eikonal.clim:sheet-region pane))))
    (when under
      (eikonal.clim:repaint-decoration-layer pane region :layer :under))
    (when over
      (eikonal.clim:repaint-decoration-layer pane region :layer :over))))

(defun document-surface-refresh-chrome (pane)
  "只重画光标/选区 decoration，不重建正文。

history 只平移/重放正文；decoration 层按角色重画：selection 在正文下，
caret 在正文上，视口浮层最后。
"
  (document-surface-translate-content pane (document-surface-scroll-value pane))
  (document-surface-erase-region pane)
  (document-surface-install-decorations pane :damage nil)
  (%document-surface-paint-decoration-layers pane :under t :over nil)
  (document-surface-replay-content pane)
  (%document-surface-paint-decoration-layers pane :under nil :over t)
  (document-surface-paint-overlay-live pane)
  (schedule-inline-animation-tick pane))

;;; CG6.1: 每块 surface 的重画锁改由 CLIM 的 damage 层提供（PANE-PAINT-LOCK），
;;; 这样 FLUSH-DAMAGE 与聊天流式的直接绘制共享同一把递归锁。这里只保留名字与
;;; 宏，旧调用点不用动。
(defun document-surface-paint-lock (pane)
  "PANE 的重画锁；由 CLIM 的 damage 层按 sheet 提供（同一块 surface 一把）。"
  (eikonal.clim:pane-paint-lock pane))

(defmacro document-surface-with-paint-lock ((pane) &body body)
  "在 PANE 的重画锁里跑 BODY（递归锁：同一线程嵌套调用安全，不同线程互斥）。

**必须串行化**（用户 2026-12-11 报「连续按上依然残影，中间还有内容不显示」）。一块
surface 的重画是「擦介质 → 清/重录输出历史 → replay → 画浮层光标」几步，不是原子的，
而 `DOCUMENT-SURFACE-REDRAW' 中间有一小段窗口是 `WINDOW-CLEAR' 之后、重新录之前 ——
那段时间 `STREAM-OUTPUT-HISTORY' 里什么都没有（实测报
`NOTE-OUTPUT-RECORD-LOST-SHEET (NIL <transcript-pane>)' 与 `OUTPUT-RECORD-POSITION (NIL)'）。
流式刷新（聊天线程）和方向键重画（frame 线程）撞进这个窗口时，一边擦完还没画、另一边
把它那一帧的旧内容/光标补上去，屏幕上就是「整片空白 + 一行一块的残影」。

确定性复现（活窗口）：后台线程连调 400 次 `REFRESH-CHAT-TRANSCRIPT'（3 ms 一次），
同时注入 40 次上键 —— 对话区墨量掉到 0.0~0.4%（整片空白）；加锁后同一实验墨量
15%~25%、屏上只有 1 块光标。"
  (let ((pane-var (gensym "PANE")))
    `(let ((,pane-var ,pane))
       (if (typep ,pane-var 'document-surface-pane)
           (eikonal.clim.sys:with-recursive-lock-held
               ((document-surface-paint-lock ,pane-var))
             ,@body)
           (progn ,@body)))))

;;; ---------------------------------------------------------------------------
;;; Paint trace and frame-thread ownership（2026-12-11）
;;;
;;; 2026-12-11 的 GUI bug 需要两样当时没有的事实：
;;;
;;;   1. **谁最后画了这块矩形**。圆角被擦时，屏幕只留下结果；探针读的是实现自己的
;;;      几何。PAINT-TRACE 把每次「整块刷新 / 局域重画 / expose」连同线程、窗格、
;;;      脏区记下来，`editor {op:"paint-trace"}` 直接回答最后落笔者。
;;;   2. **重画归 frame 线程**。此前流式刷新在聊天线程里直接画，只靠
;;;      DOCUMENT-SURFACE-WITH-PAINT-LOCK 互斥：锁把绘制变原子，没把所有权变正确
;;;      （见 72e0fc97）。这里改成：不在 frame 线程的重画只登记 + 排一个事件，
;;;      由 frame 线程消费 CLIM damage 队列（`:ROLE :REFRESH`）后真正重画。
;;; ---------------------------------------------------------------------------

(defparameter +paint-trace-limit+ 256)

(defvar *paint-trace* nil
  "Newest-first paint events. See RECORD-PAINT-EVENT. Bounded by +PAINT-TRACE-LIMIT+.")

(defvar *paint-trace-enabled-p* t
  "Recording is a push into a 256-entry list; leave it on in the live window.")

(defvar *paint-trace-lock* (eikonal.clim.sys:make-lock "eikonal surface paint trace"))

(defun %paint-region (region)
  (cond ((null region) nil)
        ((eql region eikonal.clim:+everywhere+) :everywhere)
        (t (multiple-value-bind (x1 y1 x2 y2)
               (eikonal.clim:bounding-rectangle* region)
             (list (round x1) (round y1) (round x2) (round y2))))))

(defun %paint-thread-name ()
  ; swallow-ok: 文档 surface 绘制/线程诊断回落；正文数据不受影响
  (or (ignore-errors (sb-thread:thread-name sb-thread:*current-thread*))
      "?"))

(defun record-paint-event (frame pane kind source &optional region deferred-p)
  "Record one paint decision for the live target.

KIND is :refresh / :partial / :expose; SOURCE names the entry point, so the
trace answers \"which path painted last\" rather than \"some code drew\"."
  (when *paint-trace-enabled-p*
    (let ((entry (list :time (get-internal-real-time)
                       :thread (%paint-thread-name)
                       :frame frame
                       :pane (and pane (type-of pane))
                       ;; GE1.1: the report needs the pane itself to map its
                       ;; regions into window coordinates; `:PANE' stays a type
                       ;; so the textual paint-trace keeps printing the same.
                       :pane-object pane
                       :kind kind
                       :source source
                       :region (%paint-region region)
                       :deferred (and deferred-p t))))
      (eikonal.clim.sys:with-lock-held (*paint-trace-lock*)
        (push entry *paint-trace*)
        (when (> (length *paint-trace*) +paint-trace-limit+)
          (setf *paint-trace*
                (nbutlast *paint-trace*
                          (- (length *paint-trace*) +paint-trace-limit+))))))))

(defun paint-trace-entries (frame &key (limit 50))
  "Newest-first entries for FRAME (NIL: every frame), at most LIMIT."
  (eikonal.clim.sys:with-lock-held (*paint-trace-lock*)
    (let ((out '()))
      (dolist (entry *paint-trace* (nreverse out))
        (when (and (or (null frame) (eq (getf entry :frame) frame))
                   (< (length out) limit))
          (push entry out))))))

(defun paint-trace-clear ()
  "Drop recorded paint events (probes use it to isolate one scenario)."
  (eikonal.clim.sys:with-lock-held (*paint-trace-lock*)
    (setf *paint-trace* nil))
  nil)

(defun paint-trace-last-writers (frame &key (limit 50))
  "The newest entry per (pane region source): the last writer of each rect."
  (let ((seen (make-hash-table :test #'equal))
        (out '()))
    (dolist (entry (paint-trace-entries frame :limit limit) (nreverse out))
      (let ((key (list (getf entry :pane) (getf entry :region) (getf entry :source))))
        (unless (gethash key seen)
          (setf (gethash key seen) t)
          (push entry out))))))

;;; Deferred refresh: requested off the frame thread, drawn on the frame thread.
;;;
;;; CG6.6: the application-side SURFACE-REFRESH-EVENT / pending table is gone.
;;; A worker calls DAMAGE-SHEET with :ROLE :REFRESH (CG6.1's one queue); the
;;; frame thread flushes it and REPAINT-REGION dispatches to the full redraw.

(defun surface-refresh-on-frame-thread-p ()
  "True when the caller may draw. NIL only when another thread owns the frame.

`EIKONAL.BASE:*EDITOR-THREAD*` is recorded when the frame is created; probes and
headless tests that never create a frame leave it NIL and keep drawing inline."
  (let ((owner eikonal.base:*editor-thread*))
    (or (null owner)
        (eq owner sb-thread:*current-thread*))))

;;; ---------------------------------------------------------------------------
;;; 绘制
;;; ---------------------------------------------------------------------------

(defvar *document-surface-reuse-recorded-page* t
  "整块重画时能不能复用上一帧录好的那一页（缓存命中就不重录，滚动时省 CPU）。

**2026-12-19 恢复开启。** 2026-12-11 临时置 NIL 的残影/错位根因已在 CG4.1/CG4.2
（record at content origin、chrome 单独一档、paint lock、erase before replay）修完；
以 enabled 状态运行 `check-page-reuse`、`check-caret-scroll-stream-ghost`、
`check-caret-editor-scroll`、`check-scroll-display-erases` 均像素一致/无残影。
跨页仍会按 window-start 重建；页边界单次测量见 `check-page-reuse` 输出。")

(defun document-surface-redraw (frame pane)
  "重画 PANE：retained content 命中时只擦介质 + 按滚动偏移 replay；否则重录当前页。

CG4.1：滚动不再清 output history、也不重录整帧。录制时 draw 原点是本页起点
（`*DOCUMENT-SURFACE-RECORD-AT-CONTENT-ORIGIN*`），replay 时偏移 `页起点 - 滚动`，
所以一页内容可以跨多次滚动复用。浮层不录，replay 后单独画。

**整段跑在窗格重画锁里**（`DOCUMENT-SURFACE-WITH-PAINT-LOCK`）：这里中间有一段
`WINDOW-CLEAR' 之后、重新录之前的窗口，输出历史是空的；流式刷新（聊天线程）和方向键
重画（frame 线程）撞进这个窗口，就会留下「整片空白 + 一行一块的残影」（用户 2026-12-11）。

**整块重画必须画满它擦掉的那块，所以这里把 `*DOCUMENT-SURFACE-CLIP-BAND*' 绑成 NIL**：
那个变量只该给 `REPAINT-PANE-RECTS' 的局域重画用（只画坏掉的那几行）。一旦整块重画是在
它还有绑定的时候跑起来（局域重画里再触发一次刷新、或别的窗格的刷新插进来），结果就是
「擦掉整块、只画回那一条带」—— 屏上剩下的就是一片空白（用户 2026-12-11 的截图：
`y=141..731`、`y=449..731` 整片空）。"
  (document-surface-with-paint-lock (pane)
   (let ((*document-surface-clip-band* nil))
    ;; 这次重画会按当前滚动量把屏上那一帧画完整；滚轮跳过落帧的窗口到此结束。
    (setf (document-surface-scroll-paint-skipped-p pane) nil)
    (multiple-value-bind (window-start window-height)
      (document-surface-content-window pane)
    (let* ((key (document-surface-content-cache-key pane window-start))
           (chrome-key (document-surface-chrome-cache-key pane))
           (retained (and *document-surface-reuse-recorded-page*
                          (document-surface-content-record-p pane)
                          (equal key (document-surface-content-record-key pane))
                          (eql window-start
                               (document-surface-content-window-start pane))
                          (eql window-height
                               (document-surface-content-window-height pane))))
           (chrome-changed (not (equal chrome-key
                                       (document-surface-content-chrome-key pane)))))
      (eikonal.clim:with-output-buffered (pane)
        (cond
          ((and retained (not chrome-changed))
            (let ((start (and *document-surface-refresh-instrumentation*
                              (get-internal-real-time))))
              (document-surface-erase-region pane)
              (when start
                (setf *document-surface-last-clear-ms*
                      (%document-surface-milliseconds-since start))
                    *document-surface-last-record-ms* 0)
              (document-surface-install-decorations pane :damage nil)
              (%document-surface-paint-decoration-layers pane :under t :over nil)
              (let ((replay-start (and *document-surface-refresh-instrumentation*
                                       (get-internal-real-time))))
                (document-surface-replay-content pane)
                (when replay-start
                  (setf *document-surface-last-replay-ms*
                        (%document-surface-milliseconds-since replay-start))))
              (%document-surface-paint-decoration-layers pane :under nil :over t)
              (document-surface-paint-overlay-live pane)
              (schedule-inline-animation-tick pane)))
          ((and retained chrome-changed)
            (let ((start (and *document-surface-refresh-instrumentation*
                              (get-internal-real-time))))
              (document-surface-refresh-chrome pane)
              (setf (document-surface-content-chrome-key pane) chrome-key)
              (when start
                (setf *document-surface-last-refresh-ms*
                      (%document-surface-milliseconds-since start)))))
          (t
            (let* ((clear-start (and *document-surface-refresh-instrumentation*
                                     (get-internal-real-time)))
                   ;; CG5.1：WINDOW-CLEAR 之前把旧段落记录收起来；键没变的段落
                   ;; 在新一页里直接复用，不重录。
                   (*document-surface-reused-paragraphs*
                     (document-surface-merge-paragraph-cache
                      pane (with-noted-errors ()
                             (eikonal.clim:stream-output-history pane))))
                   (*document-surface-recorded-paragraph-count* 0)
                   (*document-surface-reused-paragraph-count* 0))
              ;; 清的时候挂上“正在重画”的守卫，避免 WINDOW-CLEAR 触发的
              ;; HANDLE-REPAINT 在清完前又画一遍。
              ;; `CONTENT-RECORD-P' 也要一起清：这条路径中间有一小段历史是空的，
              ;; 万一被别处的重画撞进来打断了（见 `DOCUMENT-SURFACE-WITH-PAINT-LOCK'
              ;; 的说明），下一次重画必须走「重录」而不是「replay 一个空记录」，
              ;; 否则窗格会永久停在空白上（实测报 `NOTE-OUTPUT-RECORD-LOST-SHEET
              ;; (NIL <pane>)' 之后再也画不出东西）。
              (setf (eikonal.editor.surface::document-surface-content-wrapper pane) nil
                    (document-surface-content-record-p pane) nil
                    (document-surface-content-pending-scroll pane) nil)
              ;; **只清输出历史，不走 WINDOW-CLEAR**（用户 2026-12-14「光标上下移动卡顿」）：
              ;; `WINDOW-CLEAR' 在 stream-pane 上还做 `WINDOW-ERASE-VIEWPORT'、
              ;; `SCROLL-EXTENT 0 0'、`CHANGE-SPACE-REQUIREMENTS' 和 `WINDOW-REFRESH'
              ;; —— 活窗口实测 44ms，整块刷新总共才 107ms。这里紧接着就自己擦底、
              ;; 自己按视图滚动量重录、自己 replay；`SCROLL-EXTENT 0 0' 还会把窗格
              ;; 滚动量摆回 0。
              (let ((*document-surface-redrawing-p* t))
                (eikonal.clim:clear-output-history pane))
              ;; 上一次滚动可能把 history 根平移过；重录前回到 (0,0)，否则新记录
              ;; 会叠在旧偏移上。
              (let ((history (with-noted-errors ()
                               (eikonal.clim:stream-output-history pane))))
                (when history
                  (setf (eikonal.clim:output-record-position history)
                        (values 0 0))))
              (when clear-start
                (setf *document-surface-last-clear-ms*
                      (%document-surface-milliseconds-since clear-start)))
              ;; **不要在这里擦底**：接下来要录整页（`:draw nil`），main_v2 的
              ;; 某些页要 100~300ms。先擦再录的话，这整段时间镜像是空白的；SDL
              ;; 线程只要在录制中途上屏一次，用户就看到「内容先消失、等一会才
              ;; 出来」（用户 2026-12-17 报滚轮滚动时经常这样）。录制只改输出
              ;; 历史，不碰镜像，先录完再擦底 + replay，旧那帧一直在屏上。
              (let ((*document-surface-record-at-content-origin* t)
                    (*document-surface-record-window-start* window-start)
                    (*document-surface-record-window-height* window-height)
                    (record-start (and *document-surface-refresh-instrumentation*
                                       (get-internal-real-time))))
                (eikonal.clim:with-output-recording-options (pane :record t :draw nil)
                  (document-surface-display frame pane))
                (when record-start
                  (setf *document-surface-last-record-ms*
                        (%document-surface-milliseconds-since record-start))))
              (document-surface-wrap-content pane)
              (document-surface-merge-paragraph-cache
               pane (with-noted-errors () (eikonal.clim:stream-output-history pane)))
              (setf (document-surface-content-window-start pane) window-start
                    (document-surface-content-window-height pane) window-height
                    (document-surface-content-record-key pane) key
                    (document-surface-content-chrome-key pane) chrome-key
                    (document-surface-content-record-scroll pane)
                    (document-surface-scroll-value pane)
                    (document-surface-content-pending-scroll pane) nil
                    (document-surface-last-recorded-paragraph-count pane)
                    *document-surface-recorded-paragraph-count*
                    (document-surface-last-reused-paragraph-count pane)
                    *document-surface-reused-paragraph-count*
                    (document-surface-content-record-p pane) t)
              ;; 新页已经录好，现在才擦介质（随后立即 replay 盖回去）。
              (document-surface-erase-region pane)
              (document-surface-install-decorations pane :damage nil)
              (%document-surface-paint-decoration-layers pane :under t :over nil)
              (let ((replay-start (and *document-surface-refresh-instrumentation*
                                       (get-internal-real-time))))
                (document-surface-replay-content pane)
                (when replay-start
                  (setf *document-surface-last-replay-ms*
                        (%document-surface-milliseconds-since replay-start))))
              (%document-surface-paint-decoration-layers pane :under nil :over t)
              (document-surface-paint-overlay-live pane)
              (schedule-inline-animation-tick pane))))))))))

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
    ;; 未 graft 的文档窗格一概不画（2026-12-13）：`REDISPLAY-FRAME-OVERLAYS` 的
    ;; `:FORCE-P T` 与焦点切换都会把已经离开布局的窗格送进来，`WINDOW-CLEAR` 在未
    ;; graft 的 sheet 上直接报「Sheet ... is not grafted」，回合线程死掉、表现为
    ;; 「发消息后卡住」（现场：crash-4006159942.log，22:12:22，聊天转录区）。
    ;; 所有重画路径最终都走这里，所以只在这一个入口挡；接回布局时 REDISPLAY 会整块
    ;; 重画，跳过不丢内容。
    (when (and pane (not (eikonal.clim:sheet-grafted-p pane)))
      (return-from document-surface-refresh :pane))
    (when (and pane frame)
      ;; 绘制只归 frame 线程（CLIM 绘制默认只在 frame 线程）。流式刷新
      ;; 以前在聊天线程里画，靠 paint lock 串行化；锁没让所有权正确，只让交错变慢。
      ;; CG6.6：worker 只把整块 region 交给 CG6.1 的唯一 damage 队列；frame 线程
      ;; flush 时按 :ROLE :REFRESH 调回这里做整块重画。
      (when (and (not (surface-refresh-on-frame-thread-p))
                 (eikonal.clim:sheet-grafted-p pane))
        (record-paint-event frame pane :refresh :damage-queue nil t)
        (eikonal.clim:damage-sheet pane (eikonal.clim:sheet-region pane)
                                   :role :refresh :source :refresh)
        (return-from document-surface-refresh :deferred))
      (record-paint-event frame pane :refresh :inline eikonal.clim:+everywhere+)
      (when *document-surface-refresh-instrumentation*
        (incf *document-surface-refresh-count*))
      ;; 整块重画落过帧，跳帧欠下的残影/编辑一起清掉（见
      ;; CARET-REPAINT-DEFERRED-P、DOCUMENT-SURFACE-REFRESH-PENDING-P）。
      (setf (document-surface-refresh-pending-p pane) nil)
      (when (typep target 'document-surface-pane)
        (setf (document-surface-caret-repaint-deferred-p target) nil))
      (let ((start (and *document-surface-refresh-instrumentation*
                        (get-internal-real-time))))
        (prog1 (progn
                 (document-surface-redraw frame pane)
                 ;; RD8：整块可见区已经按当前版面画完，记作下一帧行带比较的屏幕基准。
                 (document-surface-note-displayed-layout pane))
          (when start
            (setf *document-surface-last-refresh-ms*
                  (%document-surface-milliseconds-since start)))
          ;; 整块刷新 = 整块像素都变了，就宣布整块：SDL3 后端只把「渲染器报告的脏区」
          ;; 推上屏（backends/sdl3/staging.lisp 的 CAPTURE-MIRROR-FRAME 只 stage 一个
          ;; 包围矩形），而文档窗格重画时把介质裁成一条带，脏区里就只剩光标那一小块。
          ;; 屏幕上的对话区于是只在整帧 stage 时才更新，还可能正好撞上重画的中间状态
          ;; —— 同一段字在多个滚动偏移上叠印（用户 2026-12-14「残影严重」）。
          (eikonal.clim.render:note-sheet-region-painted
           pane (eikonal.clim:sheet-region pane))
          ;; 整块 inline 重画不经过 damage FLUSH，也不经过 REDISPLAY-FRAME-PANE
          ;; 的 :after 钩子；不在这里补画逻辑浮层（身份选择卡等），鼠标移到重叠的
          ;; 编辑区时重画就会把卡片盖掉（用户 2026-12-16 报）。
          (eikonal.editor.base::redisplay-frame-overlays frame))))))
