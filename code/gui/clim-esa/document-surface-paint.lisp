;;; 绘制：选区/光标/文本/对象，以及动画图片的局部重绘时钟。
;;; 布局/光标/滚动见 DOCUMENT-SURFACE-{LAYOUT,CARET,SCROLL}.LISP。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 绘制
;;; ---------------------------------------------------------------------------

(defun document-surface-selection-ink ()
  (or (with-noted-errors ("document-surface-selection-ink:10") (theme:face-ink :region :background nil))
      +document-surface-selection-ink+))

(defun document-selection-text-range (document range)
  "RANGE clipped to its ordinary text portion, or NIL when none is left.

Inline-object endpoints are drawn by the object itself; the document surface
must not paint the whole node under it.  This drops the object endpoints and
keeps the text before/after (and between) them."
  (let* ((start (eikonal.document:document-range-start range))
         (end (eikonal.document:document-range-end range)))
    (when (and start end)
      (let* ((start-internal (eikonal.document:document-position-internal start))
             (end-internal (eikonal.document:document-position-internal end))
             (start-index (eikonal.document:document-position-index start))
             (end-index (eikonal.document:document-position-index end))
             (text-start (if start-internal
                             (eikonal.document:make-document-position
                              (1+ start-index) 0)
                             start))
             (text-end (if end-internal
                           (eikonal.document:make-document-position end-index 0)
                           end)))
        (when (or (< (eikonal.document:document-position-index text-start)
                     (eikonal.document:document-position-index text-end))
                  (and (= (eikonal.document:document-position-index text-start)
                          (eikonal.document:document-position-index text-end))
                       (< (eikonal.document:document-position-offset text-start)
                          (eikonal.document:document-position-offset text-end))))
          (eikonal.document:make-document-range text-start text-end))))))

(defun document-surface-draw-selection (pane layout draw-y)
  "在 (X, Y) 之前把选区的底色画在文字下面。"
  (let* ((session (document-surface-session pane))
         (range (and session
                     (base:view-state-selection
                      (base:session-view-state session)))))
    (when (and range (not (eikonal.document:range-empty-p range)))
      (let* ((document (and session (base:session-document session)))
             (text-range (and document
                              (document-selection-text-range document range))))
        ;; 对象内部端点由对象自己画；这里只铺普通文本那几段，避免整条公式
        ;; 被一层节点底色盖住。
        (when text-range
          (let ((ink (document-surface-selection-ink)))
            (dolist (rect (eikonal.typesetting:layout-selection-rects
                           layout text-range))
              (destructuring-bind (x y width height) rect
                (eikonal.clim:draw-rectangle* pane
                                              (+ x +document-surface-inset+)
                                              (+ y draw-y)
                                              (+ x +document-surface-inset+ width)
                                              (+ y draw-y height)
                                              :filled t :ink ink)))))))))

(defun %document-surface-text-editing (pane)
  "输入法正在组合的 (values TEXT CARET)；没有就 NIL。"
  (with-noted-errors ("%document-surface-text-editing:32")
    (let ((port (eikonal.clim:port pane)))
      (when port
        (eikonal.clim:text-editing-state port pane)))))

(defun document-surface-caret-ink ()
  "光标块的颜色：主题 `cursor' face 的**背景**（白底上那个蓝），取不到才用旧常量。

不要用 `:foreground'：那是反白文字的白，画在白底上等于没有光标。"
  (or (with-noted-errors ("document-surface-caret-ink:41") (theme:face-ink :cursor :background nil))
      (eikonal.clim:make-rgb-color 0.28 0.47 1.00)))

(defun document-surface-caret-text-ink ()
  "光标块里那个反白字的颜色（主题 `cursor' face 的前景）。"
  (or (with-noted-errors ("document-surface-caret-text-ink:46") (theme:face-ink :cursor :foreground nil))
      eikonal.clim:+white+))

(defun document-surface-caret-block-insets (ascent descent)
  "光标块从行盒上下各让进多少像素：上 10%、下 5%。

与其线宽和字高匹配，字号/UI 缩放一变也不会显得顶着行边（与旧编辑区光标的取法一致）。"
  (let ((height (+ ascent descent)))
    (values (round (* height 0.10))
            (round (* height 0.05)))))

(defun %caret-cell-by-path (layout path offset)
  "块内位置：按路径找文字盒，回答 (values WIDTH CHARACTER STYLE)；没有给 NIL。"
  (let ((found nil))
    (eikonal.typesetting:map-box-tree
     layout
     (lambda (box bx by line)
       (declare (ignore bx by line))
       (when (and (null found)
                  (eikonal.typesetting:text-box-p box)
                  (equalp path (eikonal.typesetting:text-box-path box))
                  (<= (eikonal.typesetting:text-box-start box) offset)
                  (< offset (eikonal.typesetting:text-box-end box)))
         (let* ((start (eikonal.typesetting:text-box-start box))
                (string (eikonal.typesetting:text-box-string box))
                (relative (- offset start))
                (offsets (eikonal.typesetting:text-box-offsets box)))
           (when (< relative (length string))
             (setf found (list (- (aref offsets (1+ relative))
                                  (aref offsets relative))
                               (char string relative)
                               (eikonal.typesetting:text-box-style box))))))))
    (when found
      (values (first found) (second found) (third found)))))

(defun document-surface-caret-cell (layout node-index offset
                                    &optional prefer-next-line position)
  "光标所在格的 (values WIDTH CHARACTER STYLE)；行尾/对象上没有字符时给 NIL。

块内位置（路径多于一层）走 `%CARET-CELL-BY-PATH`；扁平位置按 `LAYOUT-CARET`
选行、只收同一显示行里的文字盒（软换行边界取上一行行尾，跨行的盒不取）。
"
  (let ((path (and position
                   (eikonal.document:document-position-path position))))
    (when (and path (> (length path) 1))
      (return-from document-surface-caret-cell
        (%caret-cell-by-path layout path offset))))
  (let ((range (with-noted-errors ("document-surface-caret-cell:93")
                 (eikonal.typesetting:layout-line-range-for-node
                  layout node-index))))
    (unless range
      (return-from document-surface-caret-cell nil))
    (let ((caret-y (nth-value
                    1 (eikonal.typesetting:layout-caret
                       layout (eikonal.document:make-document-position
                               node-index offset)
                       :prefer-next-line prefer-next-line))))
      (loop for line-index from (car range) below (cdr range)
            for line = (aref (eikonal.typesetting:layout-lines layout)
                             line-index)
            when (or (null caret-y)
                     (= (eikonal.typesetting:line-box-y line) caret-y))
              do (dolist (box (eikonal.typesetting:line-box-boxes line))
                   (when (and (eikonal.typesetting:text-box-p box)
                              (= (eikonal.typesetting:text-box-node-index box)
                                 node-index)
                              (<= (eikonal.typesetting:text-box-start box) offset)
                              (< offset (eikonal.typesetting:text-box-end box)))
                     (let* ((start (eikonal.typesetting:text-box-start box))
                            (string (eikonal.typesetting:text-box-string box))
                            (relative (- offset start))
                            (offsets (eikonal.typesetting:text-box-offsets box))
                            (length (length string)))
                       (when (< relative length)
                         (return-from document-surface-caret-cell
                           (values (- (aref offsets (1+ relative))
                                      (aref offsets relative))
                                   (char string relative)
                                   (eikonal.typesetting:text-box-style
                                    box)))))))))))

(defun %document-surface-draw-composition
    (pane x baseline ascent descent text caret)
  "在光标处画 preedit：整串加下划线，IME 光标画成 2px 竖条。"
  (let* ((caret (min (max 0 (or caret 0)) (length text)))
         (text-width (with-noted-errors ("%document-surface-draw-composition:131")
                       (eikonal.clim:stream-string-width pane text))))
    (eikonal.clim:draw-text* pane text x baseline)
    (when text-width
      (eikonal.clim:draw-line* pane x (- (+ baseline descent) 1)
                               (+ x text-width) (- (+ baseline descent) 1)
                               :ink (or (with-noted-errors ("%document-surface-draw-composition:137")
                                          (theme:face-ink :link :foreground nil))
                                        eikonal.clim:+blue+)))
    (let ((caret-x (+ x (if (plusp caret)
                            (or (with-noted-errors ("%document-surface-draw-composition:141")
                                  (eikonal.clim:stream-string-width
                                   pane (subseq text 0 caret)))
                                0)
                            0))))
      (eikonal.clim:draw-rectangle* pane caret-x (- baseline ascent)
                                    (+ caret-x 2) (+ baseline descent)
                                    :filled t
                                    :ink (document-surface-caret-ink)))))

(defun %document-surface-note-caret-position (pane x y width height)
  "告诉 port 光标位置，给输入法放候选窗；失败不影响重画。"
  (with-noted-errors ("%document-surface-note-caret-position:153")
    (let ((port (eikonal.clim:port pane)))
      (when port
        (eikonal.clim:note-text-input-position port pane x y width height)))))

(defun document-surface-caret-shown-p (pane)
  "PANE 上该不该画光标：只剩 FOCUS-TARGET 一个答案（见 FOCUS-TARGET.LISP）。

**surface 必须自己问**：显示函数以前无条件画光标，于是聊天对话区/输入框/编辑区会同时
亮好几根（实测聊天面板左上角有一块孤零零的蓝方块）。聊天对话区激活时，光标属于
**对话区那块 surface**；焦点在输入框/编辑区时，CARET-PANE 自然换成它们。"
  (let ((frame (with-noted-errors ("document-surface-caret-shown-p:164") (eikonal.clim:pane-frame pane))))
    (or (not (typep frame 'eikonal))
        (eq pane (focus-target-caret-pane (focus-target frame))))))

(declaim (ftype (function (t) t) document-surface-inline-object-at-caret))

(defun document-surface-draw-caret (pane layout draw-y)
  "画光标；输入法正在输入时画 preedit，并告诉 port 候选框该贴在哪。

可用状态下的光标是**实心方块 + 反白字**（主题 `cursor' face 的背景/前景），不是
2px 竖条：这块 surface 现在同时是主编区、聊天输入框和对话区，用户一直用的是方块
光标；主题 face 也是按「背景=光标块」定义的。"
  ;; 行内对象自己在画光标时（聚焦的公式画一条窄的结构光标），surface 这块实心方块会
  ;; 正好压在它和对象第一个字上 —— 用户看到的是「光标不跟着移动、盖住下面的字符」
  ;; （2026-11-22）。对象没有自己的光标（图片/链接/没在编辑的公式）时照旧画方块。
  (multiple-value-bind (object node)
      (document-surface-inline-object-at-caret pane)
    (declare (ignore node))
    (when (and object (inline-object-caret-p object pane))
      (return-from document-surface-draw-caret nil)))
  (let ((caret (document-surface-caret pane)))
    (when caret
      (let ((index (eikonal.document:document-position-index caret))
            (offset (eikonal.document:document-position-offset caret))
            (affinity (document-surface-caret-affinity pane)))
        (multiple-value-bind (x y ascent descent)
            (document-surface-caret-pixels pane layout index offset
                                          (eq affinity :next))
          (when (and x y)
            (let* ((top (+ y draw-y))
                   (height (+ ascent descent))
                   (space-width (with-noted-errors ("document-surface-draw-caret:185")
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
                                                     caret)
                      (let ((width (if (nth-value
                                        0
                                        (document-surface-inline-object-at-caret
                                         pane))
                                       ;; 光标在行内对象前/后时，宽方块会盖住对象的
                                       ;; 第一个字形（用户 2026-11-24：f 被光标遮住）。
                                       ;; 对象自己不画 caret 时用一条细竖线。
                                       2
                                       (or (and cell-width
                                                (plusp cell-width)
                                                cell-width)
                                           (and space-width
                                                (plusp space-width)
                                                space-width)
                                           2))))
                        (multiple-value-bind (top-inset bottom-inset)
                            (document-surface-caret-block-insets
                             ascent descent)
                          (eikonal.clim:draw-rectangle*
                           pane x (+ top top-inset)
                           (+ x width) (- (+ top height) bottom-inset)
                           :filled t
                           :ink (document-surface-caret-ink))
                          (when character
                            (eikonal.clim:with-drawing-options
                                (pane :ink (document-surface-caret-text-ink)
                                      :text-style (or style
                                                      (with-noted-errors ("document-surface-draw-caret:215")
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

(defun document-surface-display (frame pane)
  "display function：量版面、画选区与内容、画光标。"
  (declare (ignore frame))
  ;; 窗格的 session 可能在 frame 已经 run 起来之后才由 frame 填进来（pane 在
  ;; make-application-frame 之后、adopt 之前还不存在）；这里兜一次底。
  (unless (document-surface-session pane)
    (let ((session (document-surface-frame-session
                    (with-noted-errors ("document-surface-display:238") (eikonal.clim:pane-frame pane)))))
      (when session
        (setf (document-surface-session pane) session))))
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (layout (and session (document-surface-layout pane))))
    (when (and document layout)
      (let* ((session-state (base:session-view-state session))
             (content-height (document-surface-content-height-for layout))
             (pane-height (or (with-noted-errors ("document-surface-display:247")
                                (round (eikonal.clim:bounding-rectangle-height
                                        pane)))
                              0))
             (limit (max 0 (- content-height pane-height)))
             (scroll (max 0 (min (base:view-state-scroll session-state) limit))))
        (setf (base:view-state-scroll session-state) scroll
              (document-surface-content-height pane) content-height)
        (let ((draw-y (- +document-surface-inset+ scroll)))
          ;; 背景层：聊天气泡/代码卡/表格框画在正文下面。
          (let ((painter (document-surface-background-painter pane)))
            (when painter
              (with-noted-errors ("document-surface-display:259")
               (funcall painter pane layout draw-y scroll pane-height))))
          (document-surface-draw-selection pane layout draw-y)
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
              (setf clip-y0 (max clip-y0 (- (+ (car band) scroll)
                                            +document-surface-inset+))
                    clip-y1 (min clip-y1 (- (+ (cdr band) scroll)
                                            +document-surface-inset+))))
            ;; 有背景绘制器的 surface（聊天转录）自己画代码卡/表格框，
            ;; 通用块框要关掉，否则同一块被画两层。
            (let ((eikonal.typesetting:*paint-block-frames*
                    (if (document-surface-background-painter pane)
                        (document-surface-block-frame-kinds pane)
                        t))
                  (*presentation-segments* nil)
                  (*collect-presentation-segments-p* t)
                  ;; 只有记录的整帧才给绘制层文档（才能记 presentation）；局部重绘
                  ;; （:record nil）不记，accept 缓存也不该被它覆盖。聊天转录有自己的
                  ;; 背景绘制器，不参与节点 presentation（它已有自己的对象记录）。
                  (*presentation-document*
                    ;; 最后一项必须是 DOCUMENT：AND 返回最后一个真值，写成
                    ;; `(and ... document (null painter))` 会把 T 当文档，handle 的
                    ;; document 就成了 T。
                    (and (null band)
                         (null (document-surface-background-painter pane))
                         document)))
              (paint-typeset-layout
               layout pane
               :x +document-surface-inset+
               :y draw-y
               :clip-y0 clip-y0
               :clip-y1 clip-y1
               ;; 聊天转录的底边紧贴状态行：跨过下沿的半行只画被裁剩的顶上几像素，看着
               ;; 就是一条残线（见 PAINT-TYPESET-LAYOUT 的 WHOLE-LINES）。
               :whole-lines (document-surface-whole-lines-p pane)
               :object-sink
               (lambda (object x1 y1 x2 y2)
                 (when (animated-inline-object-p object)
                   (push (list object x1 y1 x2 y2
                               (animated-inline-object-frame-token object))
                         animated))))
              (when (and (null band) document
                         (eikonal.clim:output-recording-stream-p pane)
                         (eikonal.clim:stream-recording-p pane))
                (note-pane-presentation-segments
                 pane (nreverse *presentation-segments*)))
              (setf (document-surface-animation-objects pane) (nreverse animated)))
            ;; accept 的候选高亮：画在正文之上、光标之下。局部重绘时也画一遍（介质
            ;; 已裁到坏掉的那几块，只有重叠部分会落笔），否则动画/光标引起的局部
            ;; 重绘会把那一小块的候选框擦掉。
            (when (presentation-accept-active-p pane)
              (paint-presentation-candidates pane layout draw-y))
            ;; 折叠提示 `…`：只读上一帧的段缓存，不重排、不记录。
            (ignore-errors (paint-block-fold-indicators pane)))
          ;; 前景层：右侧时间、过程行图标这类不参与排版的装饰。
          (let ((painter (document-surface-foreground-painter pane)))
            (when painter
              (with-noted-errors ("document-surface-display:303")
               (funcall painter pane layout draw-y scroll pane-height))))
          (when (document-surface-caret-shown-p pane)
            (document-surface-draw-caret pane layout draw-y))
          (schedule-inline-animation-tick pane))))))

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
                    (with-noted-errors ("%inline-animation-next-delays:327")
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
        (let ((frame (with-noted-errors ("schedule-inline-animation-tick:343") (eikonal.clim:pane-frame pane))))
          (when frame
            (let ((top-level (with-noted-errors ("schedule-inline-animation-tick:345")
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
         (frame (and pane (with-noted-errors ("eikonal.clim:handle-event:365") (eikonal.clim:pane-frame pane)))))
    (when (and pane frame
               (eikonal.clim:sheet-grafted-p pane)
               (eql (inline-animation-tick-generation event)
                    (document-surface-animation-generation pane))
               (member (eikonal.clim:frame-state frame) '(:enabled :shrunk)))
      (setf (document-surface-animation-pending-p pane) nil)
      (let ((changed '()))
        (dolist (entry (document-surface-animation-objects pane))
          (destructuring-bind (object x1 y1 x2 y2 token) entry
            (let ((current (with-noted-errors ("eikonal.clim:handle-event:375")
                             (animated-inline-object-frame-token object))))
              (unless (eql current token)
                (push (eikonal.clim:make-rectangle* x1 y1 x2 y2) changed)))))
        (when changed
          (apply #'document-surface-repaint-rect pane changed)))
      (schedule-inline-animation-tick pane))))

(defun document-surface-set-session (pane session &key caret scroll)
  "把 PANE 换成显示 SESSION，返回 SESSION。

行视图（line view）、主编辑区、聊天面板可以**共用同一块 surface 窗格**：Esc / C-x C-v
换的只是 session，不用换窗格、不碰 scroller。换完丢版面缓存（宽度/文档都变了），
按需恢复光标与滚动，再重画。"
  (let ((state (and session (base:session-view-state session))))
    (setf (document-surface-session pane) session
          (document-surface-caret-affinity pane) nil)
    (document-surface-invalidate-layout pane)
    (when state
      (when caret
        (eikonal.base::%session-note-caret
         session
         (canonical-document-position (base:session-document session) caret)))
      (when scroll (setf (base:view-state-scroll state) scroll)))
    (let ((frame (with-noted-errors ("document-surface-set-session:396") (eikonal.clim:pane-frame pane))))
      (with-noted-errors ("document-surface-set-session:397") (document-surface-sync-command-table frame))
      (document-surface-refresh pane))
    session))

(defun document-surface-refresh (target)
  "重画 TARGET：一块 surface 就画它自己，一个 frame 就画那个 frame 的主 surface。

以前只认 frame，于是「在对话区里移动光标」这类命令重画的是**主 surface**：模型里光标
走了，屏幕上那块光标还在原处，看上去就是「光标不动」（用户 2026-11-02 报「光标在聊天框
（输入框上面）时无法移动」）。谁被改了，就重画谁。"
  (let* ((pane (if (typep target 'document-surface-pane)
                   target
                   (and target (document-surface-pane-of-frame target))))
         (frame (if (typep target 'document-surface-pane)
                    (with-noted-errors ("document-surface-refresh:411") (eikonal.clim:pane-frame target))
                    target)))
    (when (and pane frame)
      ;; 整块重画落过帧，跳帧欠下的残影一起清掉（见 CARET-REPAINT-DEFERRED-P）。
      (when (typep target 'document-surface-pane)
        (setf (document-surface-caret-repaint-deferred-p target) nil))
      (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))

