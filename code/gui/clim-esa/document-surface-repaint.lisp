;;; 光标矩形与重画：pane 坐标、裁剪与增量重绘。
(cl:in-package #:eikonal.editor.surface)

;; 定义在 DOCUMENT-FOCUS-VIEW.LISP（本文件之后加载）：几何只有一个实现者。
(declaim (ftype (function (t) t) document-surface-focus-view))

(defun document-surface-caret-rect (pane)
  "光标块在窗格坐标里的矩形（四周留 2 像素余量）；算不出来给 NIL。

UC1.6：几何来自唯一实现者 `DOCUMENT-FOCUS-VIEW` 的
`VIEW-LOCATION-GEOMETRY`（它内部仍用 `DOCUMENT-SURFACE-CARET-METRICS` 同源
的坐标/宽度）；这里只把 focus rect 换成 CLIM 矩形并加擦除余量。
"
  (let* ((session (document-surface-session pane))
         (cursor (and session (base:session-focus-cursor session)))
         (location (and cursor (eikonal.focus:cursor-location cursor)))
         (geometry (and location
                        ;; swallow-ok: caret geometry probe may fail; NIL means no caret rect
                        (ignore-errors
                          (eikonal.focus:view-location-geometry
                           (document-surface-focus-view pane) location))))
         (rect (and geometry (eikonal.focus:geometry-rect-rect geometry))))
    (when rect
      (let ((x (eikonal.focus:rect-x rect))
            (top (eikonal.focus:rect-y rect))
            (width (eikonal.focus:rect-width rect))
            (height (eikonal.focus:rect-height rect)))
        (eikonal.clim:make-bounding-rectangle (- x 2) (- top 2)
                                              (+ x width 2) (+ top height 2))))))

;;; ---------------------------------------------------------------------------
;;; 局域重画：CG6.1 起 clip/擦底/:record nil 统一收进 eikonal.clim 的 damage 队列
;;; （DAMAGE-SHEET / REPAINT-SHEET-REGION）。这里只负责：
;;;   - 把 pane 坐标的矩形入队（DAMAGE-SHEET）；
;;;   - 在 frame 线程消费队列（FLUSH-DAMAGE）；
;;;   - 给 CLIM 的 REPAINT-REGION 提供显示函数与 clip 带。
;;; ---------------------------------------------------------------------------

(defvar *pane-repaint-function* nil
  "REPAINT-REGION 这次要用的显示函数；NIL = 窗格自己的 DOCUMENT-SURFACE-DISPLAY。

兼容旧的 REPAINT-PANE-RECTS 调用点（document-window 传自己的 display function）。")

(defmethod eikonal.clim:repaint-region ((pane document-surface-pane) region)
  "CLIM damage 队列的画法：介质裁剪已由 REPAINT-SHEET-REGION 设好。

CLIP 带仍按旧语义收窄到区的纵向范围，让 DISPLAY 只走那几行盒（裁剪只丢像素，
不收窄的话每次光标移动仍会遍历整个可见视口）。"
  (if (member :refresh (eikonal.clim:current-damage-role))
      ;; CG6.6：worker 请求的是整块刷新（保留内容缓存/清页语义），不是一条带的
      ;; 局域重画；frame 线程 flush 时调回原来的全量路径。
      ;;
      ;; **必须先换掉 damage 队列设的那条裁剪带**：REPAINT-SHEET-REGION 把介质裁到
      ;; 待重画的 REGION，而整块刷新会平移内容、擦整块、重放整篇。裁在 REGION 里就
      ;; 等于「只把这条带画到新滚动位置上，其余像素留在旧滚动位置」，每来一帧多叠一
      ;; 层，屏幕上就是同一段字在多个 y 偏移上叠印；等一次大块 damage（expose/整块
      ;; 刷新）才一次性清掉 —— 所以残影「很快消失」（用户 2026-12-14 两张截图）。
      (eikonal.clim:with-drawing-clip (pane (eikonal.clim:sheet-region pane)
                                            :intersect nil)
        (document-surface-refresh pane))
      ;; CG6.6：普通局域 damage 与 projection expose 共用唯一绘制实现
      ;; PROJECTION-DRAW（它负责 clip band 和 display）。
      (eikonal.clim:projection-draw pane region)))

(defun repaint-pane-rects (pane display-function &rest rects)
  "兼容 wrapper：把 RECTS（PANE 坐标）交给 CLIM 的 damage 队列并立即消费。

新代码直接用 DAMAGE-SHEET；保留这个入口是为了 document-window 的 display function
参数（CG6.6 清理时删）。"
  (let ((rects (remove nil rects))
        (*pane-repaint-function* display-function))
    (when rects
      (dolist (rect rects)
        (eikonal.clim:damage-sheet pane rect :source :repaint-pane-rects))
      (eikonal.clim:flush-damage pane)
      t)))

(defun document-surface-repaint-rect (pane &rest rects)
  "只重画 RECTS 覆盖的那几块（PANE 坐标）；NIL 跳过。

绘制只归 frame 线程：worker 只把矩形交给 DAMAGE-SHEET（它会把一个 DAMAGE-EVENT
排到 frame 线程），frame 线程自己则立即 FLUSH-DAMAGE，保持方向键的落帧延迟。"
  (let* ((rects (remove nil rects))
         (frame (and pane (with-noted-errors () (eikonal.clim:pane-frame pane)))))
    (when rects
      (dolist (rect rects)
        (eikonal.clim:damage-sheet pane rect :source :repaint-rect))
      (when frame
        (record-paint-event frame pane :partial :repaint-rect
                            (reduce #'eikonal.clim:region-union rects)))
      (if (surface-refresh-on-frame-thread-p)
          (progn
            (eikonal.clim:flush-damage (or frame pane))
            :painted)
          :queued))))

(defun document-surface-inline-object-rect (pane object)
  "OBJECT 在 PANE 里的矩形（窗格坐标）；版面里没有它/完全在视口外给 NIL。

行内对象（公式、图片）自己画内部光标/结构选区，所以对象编辑器移动焦点时只需要重画
这一块。以前每个方向键都 `DOCUMENT-SURFACE-REFRESH` 整块窗格（475 个节点的书页实测
70ms/键），数学模式里的光标因此一按一顿（用户 2026-11-30 报）。

对象盒可能嵌在块里，按 `MAP-BOX-TREE` 的绝对坐标取；同一对象出现多次时取并集。
"
  (let* ((layout (document-surface-layout pane))
         (session (document-surface-session pane))
         (state (and session (base:session-view-state session))))
    (when (and layout state object)
      (let ((region nil))
        (eikonal.typesetting:map-box-tree
         layout
         (lambda (box bx by line)
           (declare (ignore line))
           (when (and (typep box 'typeset-object-box)
                      (eq (typeset-object-box-object box)
                          object))
             (let* ((x (+ bx (eikonal.typesetting:box-x box)))
                    (y by)
                    (width (eikonal.typesetting:box-width box))
                    (height (+ (eikonal.typesetting:box-height box)
                               (eikonal.typesetting:box-depth box)))
                    (rect (eikonal.clim:make-bounding-rectangle
                           x y (+ x width) (+ y height))))
               (setf region (if region
                                (eikonal.clim:region-union region rect)
                                rect))))))
        (when region
          (multiple-value-bind (x1 y1 x2 y2)
              (eikonal.clim:bounding-rectangle* region)
            (let* ((pane-x (document-surface-content-origin-x pane))
                   (draw-y (document-surface-content-origin-y
                            (base:view-state-scroll state) pane))
                   (left (+ pane-x x1))
                   (top (+ draw-y y1))
                   (right (+ pane-x x2))
                   (bottom (+ draw-y y2)))
              ;; 只为**看得见的那一截**排重画：公式可能有半截在视口外，整块交给
              ;; 裁剪区也只是白擦；完全看不见就没有像素要改。
              (multiple-value-bind (pane-left pane-top pane-right pane-bottom)
                  (eikonal.clim:bounding-rectangle* pane)
                (let ((left (max left pane-left))
                      (top (max top pane-top))
                      (right (min right pane-right))
                      (bottom (min bottom pane-bottom)))
                  (when (and (< left right) (< top bottom))
                    (eikonal.clim:make-bounding-rectangle
                     left top right bottom)))))))))))

(defun document-surface-repaint-inline-object (pane object)
  "只重画 Pane 上 OBJECT 那一块；看不见时什么都不做。

对象编辑器只改自己的焦点/结构选区，不改文档也不改版面；整块重画是白花 70ms。

**连光标矩形一起重画**：进入公式前 surface 画的是普通方块光标，焦点交给对象后那块
方块不再画；它比对象盒可能高出一截（行 ascent/descent 大于公式自身高度），只擦对象盒
会在上下留下两小条旧光标。
"
  (let ((rect (document-surface-inline-object-rect pane object)))
    (when rect
      (document-surface-repaint-rect
       pane rect (document-surface-caret-rect pane)))))

(defun %document-surface-selection-change-rects (pane start end)
  "START..END 之间（两个光标位置之间）的选区矩形，换成窗格坐标。

光标移动时选区变化**只发生在旧光标与新光标之间**：MARK 在另一端没动。横向一格时
这一段就是中间那几个字；纵向一行时是旧行行尾到新行行首那一块。只重画这些矩形，
不必重放整块 surface（用户 2026-11-30 报「复制选区的时候尤其卡顿」）。
"
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session)))
         (layout (and state (document-surface-layout pane)))
         (range (and start end (eikonal.editor.surface:%document-surface-ordered-range start end))))
    (when (and layout range (not (doc:range-empty-p range)))
      (let ((draw-y (document-surface-content-origin-y
                     (base:view-state-scroll state) pane)))
        (loop for (x y width height)
                in (eikonal.typesetting:layout-selection-rects layout range)
              when (and (plusp width) (plusp height))
                collect (eikonal.clim:make-bounding-rectangle
                         (document-surface-layout-x->pane-x x pane)
                         (+ y draw-y)
                         (document-surface-layout-x->pane-x (+ x width) pane)
                         (+ y draw-y height)))))))

(defun document-surface-retained-page-p (pane)
  "当前页的 retained content 还能复用吗（内容/页窗口都没变，历史也还在）。"
  (multiple-value-bind (window-start window-height)
      (document-surface-content-window pane)
    (and (document-surface-content-record-p pane)
         (eql window-start (document-surface-content-window-start pane))
         (eql window-height (document-surface-content-window-height pane))
         (equal (document-surface-content-cache-key pane window-start)
                (document-surface-content-record-key pane)))))

(defun document-surface-content-same-p (pane)
  "正文/布局是否仍与 retained history 匹配（忽略记录的页窗口位置）。

**滚轮不再在页边界重建历史**。页窗口只决定最初录了哪一截；跨过页尾时屏幕仍然
由“像素搬运 + 露出带直接 display”维护，不需要历史覆盖新视口。所以判断能不能
继续 blit 只看内容键（revision/edit epoch/宽度/折叠/字体/行数/只读/标题），
不再要求当前页窗口等于录制时的窗口。内容一变（编辑、重排、隐藏、换字体）立刻
失配，照旧走整块重录；历史没覆盖视口的情况由 EXPOSE/点击路径兜底（见
`HANDLE-REPAINT` 与 `DOCUMENT-SURFACE-NOTE-PRESS`）。"
  (let ((recorded (document-surface-content-record-key pane)))
    (and (document-surface-content-record-p pane)
         (consp recorded)
         (equal (document-surface-content-cache-key pane (second recorded))
                recorded))))

(defun document-surface-history-covers-viewport-p (pane)
  "Retained history 是否仍完整覆盖当前视口（内容坐标）。

视口的上沿是 pane y=0，对应的内容 y 比 SCROLL 小一个上留白/标题带；只比较
`[SCROLL, SCROLL+PANE-HEIGHT]` 会漏掉顶留白里的那一两行。"
  (let ((start (document-surface-content-window-start pane))
        (height (document-surface-content-window-height pane))
        (scroll (document-surface-scroll-value pane))
        (pane-height (or (with-noted-errors ()
                           (round (eikonal.clim:bounding-rectangle-height pane)))
                         0)))
    (and (document-surface-content-record-p pane)
         (realp start) (realp height) (plusp pane-height)
         (<= start (document-surface-pane-y->content-y 0 scroll pane))
         (<= (document-surface-pane-y->content-y pane-height scroll pane)
             (+ start height)))))

(defun document-surface-blit-scroll (pane old-rect new-rect old-scroll new-scroll)
  "滚动的快路：小步先搬像素，只重画露出来的边和旧光标留下的那块。

按住方向键滚过整屏时，整块重画/整页 replay 实测 ~90ms/步；代码盒/长对话里
这一步几乎全在把可见区的字重画一遍。页没换、内容没变时，先把窗格像素按滚动
差平移（`COPY-AREA`），把露出的窄条重画，再把 retained history 平移到新位置；
后续 expose/整块重画复用这页。光标旧像素会跟着搬走，所以把它搬到的位置也重画掉。

OLD-RECT/NEW-RECT 是光标重画要一并覆盖的旧/新光标矩形：光标移动带动滚动时传它；
普通滚轮滚动没有光标矩形要补，传 NIL —— 此时只重画露出的窄条，光标位置随正文
一起平移。

只接受这些情形：无浮层、没有别的 decoration（选区/光标允许）、正文/布局没变；
否则返回 NIL 让调用方整块刷新。小步走像素搬运 + 露出带；**跨页、大跳或带太宽
时改为整窗直接从 layout 重画**，不重建 retained page。露出带本来就不依赖
retained history，历史只是随着滚动平移；等出现 expose/点击等需要历史或
presentation 的事件时再重建（见 HANDLE-REPAINT / DOCUMENT-SURFACE-NOTE-PRESS）。
指针在窗格内也可以走（走完会同步滚动条 thumb，见末尾）。
不依赖 BACKGROUND-PAINTER：主编辑区没有背景层时，擦底后的露出带由 DISPLAY 自己
画正文；聊天转录只是多了一层气泡/卡片背景。"
  (let* ((width (round (eikonal.clim:bounding-rectangle-width pane)))
         (height (round (eikonal.clim:bounding-rectangle-height pane)))
         (delta (- new-scroll old-scroll)))
    (when (and (integerp old-scroll) (integerp new-scroll)
               (not (zerop delta))
               (plusp width) (plusp height)
               (eql old-scroll (document-surface-content-effective-scroll pane))
               (document-surface-content-same-p pane)
               (null (document-surface-overlay-painter pane))
               (every (lambda (decoration)
                        (member (eikonal.clim:decoration-role decoration)
                                '(:selection :caret :caret-inactive)))
                      (eikonal.clim:pane-decorations pane)))
      (multiple-value-bind (old-x1 old-y1 old-x2 old-y2)
          (if old-rect
              (eikonal.clim:bounding-rectangle* old-rect)
              (values 0 0 0 0))
        (declare (ignore old-x1 old-x2))
        (let* ((distance (abs delta))
               (exposed-y1 (if (plusp delta) (- height delta) 0))
               (exposed-y2 (if (plusp delta) height (- delta)))
               (dest-y1 (- old-y1 delta))
               (dest-y2 (- old-y2 delta))
               (dest-visible (and old-rect
                                  (< dest-y1 height) (> dest-y2 0)))
               (band-y1 (max 0 (floor (- (if dest-visible
                                            (min exposed-y1 dest-y1)
                                            exposed-y1)
                                        2))))
               (band-y2 (min height (ceiling (+ (if dest-visible
                                                    (max exposed-y2 dest-y2)
                                                    exposed-y2)
                                               2))))
               (band-height (- band-y2 band-y1))
               (narrow-band-p (and (< distance height)
                                   (plusp band-height)
                                   (<= band-height (max 80 (* 4 distance))))))
          (handler-case
              (progn
                (document-surface-with-paint-lock (pane)
                  (let ((*document-surface-clip-band* nil))
                    (eikonal.clim:with-output-buffered (pane)
                      (if narrow-band-p
                          (progn
                            ;; 先按滚动差搬像素：内容向上（DELTA>0）从上面搬下来，反之从下面搬上去。
                            (if (plusp delta)
                                (eikonal.clim:copy-area pane 0 delta width (- height delta) 0 0)
                                (eikonal.clim:copy-area pane 0 0 width (- height distance) 0 distance))
                            (document-surface-translate-content pane new-scroll)
                            (document-surface-sync-chrome-records pane)
                            (let ((region (eikonal.clim:make-bounding-rectangle
                                           0 band-y1 width band-y2)))
                              (document-surface-erase-region pane region)
                              (let ((*document-surface-clip-band* (cons band-y1 band-y2)))
                                ;; **先关录制，再设裁剪**：WITH-DRAWING-CLIP 把裁剪设在
                                ;; 当前 sheet-medium 上；录制开着时那是 record context
                                ;; 的 medium，随后 :record nil 切到 sheet 自己的 medium
                                ;; 就没有裁剪了 —— 大图/块记录每步仍画整幅，滚轮卡顿。
                                ;; （用户 2026-12-17 报延迟还在；实测 image fill 的
                                ;; clip 是整窗而不是 45px 露出带。）
                                (eikonal.clim:with-output-recording-options
                                    (pane :record nil :draw t)
                                  (eikonal.clim:with-drawing-clip (pane region)
                                    (document-surface-display
                                     (eikonal.clim:pane-frame pane) pane))))))
                          ;; 大跳（滚轮连发时中间步被跳过，最后一步的 delta 可能 ≥ 窗格高）
                          ;; 或带太宽：搬不了像素，但**不需要整页重录**。整窗直接从 layout
                          ;; 画一遍（不碰 history），历史只跟着平移；跨页时这就避开了整页
                          ;; 重建/整页 replay 的那几百毫秒。内容没变（上面的 CONTENT-SAME-P
                          ;; 已检查），所以 pixels 等价于 replay。
                          (progn
                            (document-surface-translate-content pane new-scroll)
                            (document-surface-sync-chrome-records pane)
                            (eikonal.clim:with-output-recording-options
                                (pane :record nil :draw t)
                              (eikonal.clim:with-drawing-clip
                                  (pane (eikonal.clim:sheet-region pane) :intersect nil)
                                (document-surface-erase-region pane)
                                (document-surface-display
                                 (eikonal.clim:pane-frame pane) pane)))))
                      (%document-surface-paint-decoration-layers
                       pane :under nil :over t)
                      (document-surface-paint-overlay-live pane)
                      ;; 不再在末尾补报整 pane：这里的 COPY-AREA、擦底/露出带绘制、
                      ;; decoration 绘制都会自己上报自己的脏区（check-scroll-dirty-region
                      ;; 逐像素验证过）。注意搬运的目的区本身就覆盖几乎整个 pane，所以
                      ;; present 面积不会因此明显缩小；真正要缩小它得让窗口表面跟着滚动
                      ;; 或改走硬件呈现。
                      (document-surface-note-displayed-layout pane)
                      (setf (document-surface-content-chrome-key pane)
                            (document-surface-chrome-cache-key pane)
                            (document-surface-refresh-pending-p pane) nil
                            (document-surface-caret-repaint-deferred-p pane) nil))))
                ;; 指针在窗格里时滚动条可见；快路只搬了正文像素，滚条 thumb 的
                ;; 位置要跟着滚动量走（它不在正文输出记录里，不能靠 translate）。
                (when (eikonal.editor.surface:document-surface-pointer-inside-p pane)
                  (when (fboundp 'document-surface-update-scrollbar-value)
                    (document-surface-update-scrollbar-value pane)))
                t)
            (error ()
              ;; 半途失败：退回整块刷新，别让窗格停在半新半旧的像素上。
              (document-surface-refresh pane)
              t)))))))

(defun document-surface-repaint-caret-move (pane old-position old-rect old-scroll)
  "光标从 OLD-POSITION（屏幕上 OLD-RECT）移动之后重画。

滚动没变时只重画旧/新光标矩形；有选区锚点时**再加上旧、新光标之间的选区矩形** ——
选区变的是这一段，整块重画是 70ms/键，按住 Shift+方向键就明显卡（用户 2026-11-30）。
滚动量或屏上记录的滚动量对不上、跳帧、版面缺失时退回
`DOCUMENT-SURFACE-REFRESH`。整行窗格在滚动量对得上时也走局域重画
（用户 2026-12-14 卡顿）。
"
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session)))
         (new-scroll (and state (base:view-state-scroll state)))
         (new-position (eikonal.editor.surface:document-surface-caret pane))
         (new-rect (and old-rect (document-surface-caret-rect pane))))
    (when (and (not (eql old-scroll new-scroll))
               (not (document-surface-refresh-pending-p pane))
               old-rect new-rect
               (document-surface-blit-scroll pane old-rect new-rect old-scroll new-scroll))
      (return-from document-surface-repaint-caret-move :painted))
    (if (or (null old-rect)
            (null new-rect)
            ;; 编辑欠下的整块帧还没落：只画光标会让新字不上屏（RD1.0）。
            (document-surface-refresh-pending-p pane)
            (document-surface-caret-repaint-deferred-p pane)
            ;; **整行窗格不再一律整块重画**。局域重画只擦 OLD-RECT/NEW-RECT 和
            ;; 选区；下面两条坐标检查保证「屏上那一帧」还是按当前滚动量画的：
            ;; 视口在两次按键之间被跟底/流式刷新挪过时它们会命中，仍然退回整块
            ;; 重画（2026-12-11「上面几行 + 下面碎片」的安全网）。滚动量没变的
            ;; 那一类按键此前也走整块重录，是「光标移动卡顿」的主因（用户
            ;; 2026-12-14）；现在整行窗格与编辑区一样走局域重画。
            ;; 屏上那一帧是用 `CONTENT-RECORD-SCROLL' 画的。视图从那以后被跟底/流式
            ;; 刷新挪过（用户 2026-12-11 实测光标屏幕 y 一路掉到 -1300），`OLD-RECT'
            ;; 就是另一套坐标 —— 擦掉的是别处，真正的旧方块留在屏上，一按一块（截图量化：
            ;; 10 块光标停在同一列 x≈292、y 各不相同，16 秒后整块重画才清掉）。坐标对不上
            ;; 时退回整块重画，宁可慢一帧。
            (not (eql old-scroll (document-surface-content-effective-scroll pane)))
            (not (eql old-scroll new-scroll)))
        ;; 滚动安全网仍然整块重画。2026-12-14 曾在这里短线启用「复用已录页面」
        ;; 的便宜路径，但用户随后报「光标上移时把残影带上去、往下才更新」；
        ;; 该路径与 2026-12-14 17:05 的叠印票同源嫌疑，先退回整块刷新，不再用
        ;; 平移重放来换这几个毫秒。
        (document-surface-refresh pane)
        (handler-case
            (let* ((view (document-surface-focus-view pane))
                   (document (base:session-document session))
                   (revision (doc:document-revision document))
                   (old-location
                     (and old-position
                          (eikonal.focus:make-location
                           :navigable document :position old-position
                           :revision revision)))
                   (new-location
                     (and new-position
                          (eikonal.focus:make-location
                           :navigable document :position new-position
                           :revision revision)))
                   ;; UC1.7：旧/新光标的 dirty 由 focus 的 damage 代数产，
                   ;; 不再在这里手写两份矩形；选区变化仍按旧/新位置之间算。
                   (delta (and old-location new-location
                               (eikonal.focus:make-cursor-delta-between
                                view old-location new-location)))
                   (rects
                     ;; 前缀停靠位（节号、圆点）只改 `DOCUMENT-SURFACE-CARET-PREFIX`，
                     ;; 文档位置不变：进入/离开前缀时 focus 的 damage 代数（按位置算）
                     ;; 给出空 damage 或旧位置的普通文字格。旧/新**真正画出来的**光标
                     ;; 矩形必须单独入 damage，否则屏上不动（从右往左盖不住编号）或
                     ;; 离开后旧块留在编号上（用户 2026-12-15 截图）。OLD-RECT 是移动
                     ;; 前按旧前缀算的，NEW-RECT 是移动后按新前缀算的。
                     (append
                      (remove nil (list old-rect new-rect))
                      (mapcar (lambda (entry)
                                (%document-focus-view-geometry->pane-region
                                 (eikonal.focus:damage-rect-geometry entry)
                                 :margin 2))
                              (and delta
                                   (eikonal.focus:cursor-delta-damage delta))))))
              (when (and (document-surface-mark pane)
                         old-position new-position
                         (not (equalp old-position new-position)))
                (setf rects
                      (append rects
                              (%document-surface-selection-change-rects
                               pane old-position new-position))))
              ;; CG6.3：先把 decoration 层对齐到新光标/新选区，再排局域重画。
              ;; damage 的 under 层画新选区、content 重画、over 层画新光标。
              (document-surface-sync-chrome-records pane)
              (apply #'document-surface-repaint-rect pane rects))
          (error ()
            ;; 选区矩形算不出来就退回整块重画；不能只画两个光标块，否则旧选区
            ;; 会留在屏幕上。
            (document-surface-refresh pane))))))

(defun document-surface-repaint-focus-pane (pane)
  "焦点进/出 PANE 之后的重画：能只看光标就只看光标。

返回值就是它做了什么（探针按这三个答案验）：

  `:CARET' 只排了光标那一块的 damage；
  `:PANE'  退回整块重画（窗格已离开布局时不画，接回布局时再整块重画）；
  NIL      不归本函数管（不是 document surface），调用方自己整块重画。

以前焦点切换（`REFRESH-FOCUS-PANES`）对每块窗格都 `REDISPLAY-FRAME-PANE :FORCE-P T`：
实际变的只有「旧窗格的光标灭掉、新窗格的光标亮起」，却把整块窗格重画一遍。实测
编辑区 106ms、对话转录 40ms（2026-12-13：ESC 开聊天面板之后按 M-方向键，光标要
卡一下才开始动）。有光标矩形、版面没欠账时只排那一块的 damage。

下列情况仍退回整块重画，理由和 `DOCUMENT-SURFACE-REPAINT-CARET-MOVE` 一致：整行
窗格（对话转录/输入框，局域重画会留残影）、光标没有矩形（块起点这种没有格子的
位置）、有欠下的整块刷新。

**已经离开布局（未 graft）的窗格一概不画**：`REFRESH-FOCUS-PANES` 传进来的 OLD/NEW
可能刚被聊天列收起/视图切换摘掉，这时调 `DOCUMENT-SURFACE-REFRESH` 会直接报
「Sheet ... is not grafted」，命令在重画里崩掉（2026-12-13 用户报：发完消息等很久，
聊天面板被关，minibuffer 留下这个错）。接回布局时 REDISPLAY 会整块重画，这里跳过
不丢内容。"
  (when (typep pane 'eikonal.editor.base:document-surface-pane)
    (if (not (eikonal.clim:sheet-grafted-p pane))
        :pane
        (let* ((session (document-surface-session pane))
               (rect (and session (document-surface-caret-rect pane))))
          (if (or (null rect)
                  (document-surface-whole-lines-p pane)
                  (document-surface-refresh-pending-p pane)
                  (document-surface-caret-repaint-deferred-p pane))
              (progn
                (document-surface-refresh pane)
                :pane)
              ;; 光标亮/灭是 decoration 层的事：先把它对齐到当前焦点，再排那一块。
              (progn
                (document-surface-sync-chrome-records pane)
                (document-surface-repaint-rect pane rect)
                :caret))))))

(defun %document-range-difference (a b)
  "区间 A 不在 B 里的部分；A/B 是 document range 或 NIL，返回 range 列表。"
  (if (or (null a) (doc:range-empty-p a))
      nil
      (let ((a-start (doc:document-range-start a))
            (a-end (doc:document-range-end a)))
        (if (or (null b) (doc:range-empty-p b))
            (list a)
            (let ((b-start (doc:document-range-start b))
                  (b-end (doc:document-range-end b)))
              (cond
                ;; A 整体在 B 前 / 后：没有交集。
                ((not (doc:position< a-start b-end)) (list a))
                ((not (doc:position< b-start a-end)) (list a))
                (t
                 (append
                  (when (doc:position< a-start b-start)
                    (list (doc:make-document-range a-start b-start)))
                  (when (doc:position< b-end a-end)
                    (list (doc:make-document-range b-end a-end)))))))))))

(defun %document-surface-range-rects (pane range)
  "RANGE 的选区矩形（窗格坐标）；空 range 给 NIL。"
  (when (and range (not (doc:range-empty-p range)))
    (%document-surface-selection-change-rects
     pane (doc:document-range-start range) (doc:document-range-end range))))

(defun document-surface-repaint-drag-move
    (pane old-position old-rect old-scroll old-mark old-selection)
  "拖选的一次 pointer motion 之后重画。

拖选和键盘移动的差别：对象边界上会把 mark 从嵌套路径**提升**到顶层节点，mark 会变。
mark 没变时走 `DOCUMENT-SURFACE-REPAINT-CARET-MOVE` 的局部重画；mark 变了就把
**旧选区减新选区**与**新选区减旧选区**这两段变化画出来，不再整块刷新。两段都算
不出来/出错时才退回整块刷新（每次拖动最多退回一次）。
"
  (if (equalp old-mark (document-surface-mark pane))
      (document-surface-repaint-caret-move pane old-position old-rect old-scroll)
      (if (null old-rect)
          (document-surface-refresh pane)
          (handler-case
              (let* ((new-selection (eikonal.editor.surface:document-surface-selection pane))
                     (rects (list old-rect (document-surface-caret-rect pane))))
                (dolist (range (append (%document-range-difference
                                        old-selection new-selection)
                                       (%document-range-difference
                                        new-selection old-selection)))
                  (setf rects (append rects (%document-surface-range-rects
                                             pane range))))
                ;; CG6.3：先对齐 decoration（新选区 under、新光标 over），
                ;; 再排旧/新矩形；damage 负责 content → decoration 的合成顺序。
                (document-surface-sync-chrome-records pane)
                (apply #'document-surface-repaint-rect pane rects))
            (error ()
              (document-surface-refresh pane))))))

(defun document-surface-goal-x (pane caret)
  "CARET 处有效的目标列（像素），没有就是 NIL。

只在光标**还停在**上一次上下移动留下的位置时有效：左/右、打字、点击把光标挪走之后
自然失效，不需要每一处都记得清它。"
  (let ((goal (document-surface-caret-goal pane)))
    (and (consp goal)
         (equalp (car goal) caret)
         (cdr goal))))

;;; ---------------------------------------------------------------------------
;;; 移动内核：unit + direction -> 目标位置；唯一的 caret 写入
;;; ---------------------------------------------------------------------------
;;;
;;; 以前左/右、上下、行首/行尾、词/段各写一套「读 caret + 算目标 + set-caret +
;;; ensure + repaint」。这里收成一个入口：unit handler 只回答目标位置，写入、
;;; goal column、soft-wrap 侧、选区、滚动、重画都由 `DOCUMENT-SURFACE-APPLY-CARET`
;;; 负责。dired / chats 只注册 `:entry` / `:heading` 单位，不再自己写 caret。

(defvar *document-surface-motion-units* (make-hash-table :test #'eq)
  "UNIT -> (function (pane direction &key goal-x) -> (values position side goal-x))。")

(defun register-document-surface-motion-unit (unit function)
  "登记一个移动单位；dired/chats 这类面板只提供单位 handler。"
  (setf (gethash unit *document-surface-motion-units*) function)
  unit)

(defun document-surface-motion-unit (unit)
  (or (gethash unit *document-surface-motion-units*)
      (error "没有注册的 document surface 移动单位：~s" unit)))

(defun document-surface-caret-leave-prefix (pane)
  "把光标从行首生成前缀（节号、圆点）里的停止位退回到文字开头那一侧。

文档位置本来就没变（前缀不是文档位置），所以只是清掉
`DOCUMENT-SURFACE-CARET-PREFIX` 并重画一格；编辑命令被挡掉时用它让步。"
  (when (eikonal.editor.surface:document-surface-caret-prefix pane)
    (eikonal.editor.surface:document-surface-apply-caret
     pane (eikonal.editor.surface:document-surface-caret pane)
     :prefix nil)))

(defun document-surface-apply-caret (pane position
                                    &key direction side
                                         goal-x (goal-p nil goal-supplied-p)
                                         extend
                                         (prefix nil prefix-supplied-p)
                                         (refresh :incremental)
                                         (ensure t)
                                         scrolled)
  "所有导航唯一的 caret 写入点：位置、侧、目标列、选区、滚动、重画。

- POSITION 是 path+offset 位置；`DOCUMENT-SURFACE-SET-CARET` 负责规范化、
  展开折叠、选区与 buffer point。
- SIDE 是软换行边界那一侧（:next / NIL）；SET-CARET 会先清成 NIL，这里再写。
- PREFIX 是停在行首生成前缀（节号、圆点）里的字符位；SET-CARET 清掉后这里再写，
  不传就是「不在前缀里」。
- GOAL-X / GOAL-P：上下移动的目标列；没给就清掉旧目标。
- EXTEND：没有 mark 时先把锚点放在旧光标再移动。
- REFRESH：`:INCREMENTAL`（方向键，只重画旧/新光标与选区）、`:FULL`（翻页/跳转/
  点击，整块重画）或 `:NONE`（调用方自己重画，例如拖选）。`:FULL` 不看输入队列，
  跳转必须立刻落帧。
- ENSURE：是否把光标滚进视口；拖选/点击已有自己的滚动语义时传 NIL。
- SCROLLED：写完是否通知 `DOCUMENT-SURFACE-VIEW-SCROLLED`（翻页/跳转要让聊天
  对话区停跟底）。
"
  (let* ((old-position (eikonal.editor.surface:document-surface-caret pane))
         ;; 旧光标的屏幕矩形只有 `:INCREMENTAL' 重画用。每次导航都算一遍它，等于
         ;; 为 `:FULL'/`:NONE'（投影贴末尾、拖选、点击）白算一次命中测试；LP1.0 里
         ;; 一次追加后的投影有 ~18ms 花在这条与重画无关的路径上。
         (old-rect (and (eq refresh :incremental)
                        (document-surface-caret-rect pane)))
         (session (document-surface-session pane))
         (state (and session (base:session-view-state session)))
         (old-scroll (and state (base:view-state-scroll state)))
         (pending (and (eq refresh :incremental)
                       (document-surface-input-pending-p pane))))
    (when (and extend (not (document-surface-mark pane)))
      (eikonal.editor.surface:document-surface-set-mark pane))
    (eikonal.editor.surface:document-surface-set-caret pane position)
    (when prefix-supplied-p
      (setf (eikonal.editor.surface:document-surface-caret-prefix pane) prefix))
    (setf (document-surface-caret-affinity pane) side
          (document-surface-caret-goal pane)
          (and goal-supplied-p goal-x
               (cons (eikonal.editor.surface:document-surface-caret pane) goal-x)))
    ;; 有按键排队时只改模型；最后一个键看到空队列再做 ensure + 重画。跳转用
    ;; :FULL，必须无视队列立刻落帧。
    (if pending
        (setf (document-surface-caret-repaint-deferred-p pane) t)
        (progn
          (when ensure
            (document-surface-ensure-caret-visible pane))
          (case refresh
            (:incremental
             (document-surface-repaint-caret-move
              pane old-position old-rect old-scroll))
            (:full
             (document-surface-refresh pane))
            (:none nil))
          (when scrolled
            (document-surface-view-scrolled pane))))
    (when direction
      (eikonal.editor.surface:document-surface-caret-moved pane direction))
    (eikonal.editor.surface:document-surface-caret pane)))

(defun document-surface-move (pane unit direction &key (count 1) extend)
  "按 UNIT/DIRECTION 移动 COUNT 步；返回最终位置（走不动给 NIL）。

UNIT handler 只算目标位置，不写 caret；写入统一走
`DOCUMENT-SURFACE-APPLY-CARET`。COUNT > 1 只给 dired 的整行移动用。
"
  (let ((position nil) (side nil) (goal-x nil) (goal-p nil) (carried-goal nil))
    (dotimes (index count position)
      (multiple-value-setq (position side goal-x)
        (funcall (document-surface-motion-unit unit)
                 pane direction
                 :goal-x (or goal-x carried-goal)))
      (unless position
        (return position))
      (when goal-x
        (setf carried-goal goal-x
              goal-p t))
      (document-surface-apply-caret
       pane position
       :direction direction
       :side side
       :goal-x goal-x
       :goal-p goal-p
       :extend (and extend (zerop index))))))

(defun %document-surface-character-target (pane direction &key goal-x)
  "左右走一个**光标细胞**（`CARET-CELL-PREV` / `CARET-CELL-NEXT`）。

2026-12-11 S3：软换行边界的「先翻侧再走」收进细胞函数；这里只交换细胞，不再自己
判断 boundary/affinity。没有版面时退回纯缝隙代数（side 恒 NIL）。
"
  (declare (ignore goal-x))
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (caret (eikonal.editor.surface:document-surface-caret pane))
         (layout (document-surface-layout pane))
         (affinity (document-surface-caret-affinity pane)))
    (when (and document caret)
      (if layout
          (let* ((cell (eikonal.typesetting:caret-cell layout caret affinity))
                 (target (ecase direction
                           (:left (eikonal.typesetting:caret-cell-prev layout cell))
                           (:right (eikonal.typesetting:caret-cell-next layout cell)))))
            (when target
              (values (eikonal.typesetting:caret-cell-position target)
                      (eikonal.typesetting:caret-cell-side target)
                      nil)))
          (let ((target (if (eq direction :left)
                            (eikonal.document:document-gap-prev document caret)
                            (eikonal.document:document-gap-next document caret))))
            (when target
              (values target nil nil)))))))

(defun %document-surface-display-line-target (pane direction &key goal-x)
  "上下走显示行；没有版面时退回按节点走。"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (caret (eikonal.editor.surface:document-surface-caret pane))
         (affinity (document-surface-caret-affinity pane))
         (stored (or goal-x (document-surface-goal-x pane caret))))
    (when (and document caret)
      (let ((index (doc:document-position-index caret))
            (offset (doc:document-position-offset caret)))
        (multiple-value-bind (row-index row-offset row-affinity
                              row-position row-x)
            (eikonal.editor.surface:%document-surface-move-display-row
             pane direction affinity :goal-x stored)
          (if row-index
              (let ((position (or row-position
                                  (doc:make-document-position row-index row-offset))))
                ;; 「这一按到底有没有往下走」由 `%DOCUMENT-SURFACE-MOVE-DISPLAY-ROW`
                ;; 自己判；这里不再补第二次。
                (values position row-affinity (or stored row-x)))
              ;; CM3 T3：有版面就只按内容行走；没有相邻行就是走不动，
              ;; 不再退回「按节点」把光标挪到别的参数行上。
              (when (null (document-surface-layout pane))
                (ecase direction
                  (:up
                   (multiple-value-bind (new-index new-offset)
                       (eikonal.editor.surface:%document-surface-move-up document index offset)
                     (values (doc:make-document-position new-index new-offset)
                             nil nil)))
                  (:down
                   (multiple-value-bind (new-index new-offset)
                       (eikonal.editor.surface:%document-surface-move-down document index offset)
                     (values (doc:make-document-position new-index new-offset)
                             nil nil)))))))))))

(register-document-surface-motion-unit
 :character #'%document-surface-character-target)
(register-document-surface-motion-unit
 :display-line #'%document-surface-display-line-target)

(defun document-surface-prefix-stops (prefix)
  "生成前缀 PREFIX（节号、列表圆点）里的可见字符停靠位（字符下标列表）。

前缀是排版画出来的只读对象，不是文档文字；空白格不单独停一格——盖住它只有几像素
宽，看着像没动（用户 2026-12-15）。"
  (and prefix
       (let ((string (eikonal.typesetting:text-box-string prefix)))
         (loop for index below (length string)
               unless (member (char string index)
                              '(#\Space #\Tab #\Newline #\Return))
                 collect index))))

(defun document-surface-line-prefix-stop (pane position &optional affinity)
  "POSITION 所在行的生成前缀（节号、列表圆点）最左那个可见字符的停靠位；没有前缀给 NIL。

用户 2026-12-25：「在章节名那一行按 C-A，光标应该移动到章节编号前面；所有只读不可写
对象在光标移动上应该和其他对象没有分别」。所以行首不是文字开头，而是编号最左的字符。"
  (let* ((layout (document-surface-layout pane))
         (line (and layout position
                    (eikonal.typesetting:layout-line-index layout position affinity))))
    (and line
         (first (document-surface-prefix-stops
                 (eikonal.typesetting:content-line-prefix line))))))

(defun document-surface-prefix-stop-x (prefix index)
  "生成前缀 PREFIX 第 INDEX 个字符的版面 x（前缀盒左缘 + 字符偏移）。"
  (let* ((offsets (eikonal.typesetting:text-box-offsets prefix))
         (relative (min (max index 0) (max 0 (1- (length offsets))))))
    (+ (eikonal.typesetting:box-x prefix) (aref offsets relative))))

(defun document-surface-prefix-edge-x (prefix)
  "生成前缀 PREFIX 的右缘版面 x：前缀之后正文开始的列。"
  (let ((offsets (eikonal.typesetting:text-box-offsets prefix)))
    (+ (eikonal.typesetting:box-x prefix)
       (if (plusp (length offsets))
           (aref offsets (1- (length offsets)))
           0))))

(defun document-surface-caret-layout-x (pane)
  "光标当前格的版面 x；停在前缀停靠位时是那个前缀字符的 x。"
  (let* ((layout (document-surface-layout pane))
         (caret (eikonal.editor.surface:document-surface-caret pane))
         (prefix-index (eikonal.editor.surface:document-surface-caret-prefix pane)))
    (when (and layout caret)
      (let* ((affinity (document-surface-caret-affinity pane))
             (cell (eikonal.typesetting:caret-cell layout caret affinity)))
        (if prefix-index
            (let* ((position (eikonal.typesetting:caret-cell-position cell))
                   (line (eikonal.typesetting:layout-line-index
                          layout position
                          (eikonal.typesetting:caret-cell-side cell)))
                   (prefix (and line (eikonal.typesetting:content-line-prefix line))))
              (and prefix (document-surface-prefix-stop-x prefix prefix-index)))
            (nth-value 0 (eikonal.typesetting:caret-cell-geometry layout cell)))))))

(defun document-surface-move-vertically (pane direction)
  "上下走显示行；目标列落在目标行生成前缀（节号、图表题注编号、列表圆点）区间时，
   停在该前缀的字符停靠位上（和左右/C-a 一样，前缀里的字符都能停）。

   返回新位置；走不动（到头）给 NIL，由调用方决定是否还有别的路径。"
  (let* ((layout (document-surface-layout pane))
         (caret (eikonal.editor.surface:document-surface-caret pane))
         (goal (and layout caret
                    (or (document-surface-goal-x pane caret)
                        (document-surface-caret-layout-x pane)))))
    (when goal
      (multiple-value-bind (position side goal-x)
          (funcall (document-surface-motion-unit :display-line)
                   pane direction :goal-x goal)
        (when position
          (let* ((line (eikonal.typesetting:layout-line-index layout position side))
                 (prefix (and line (eikonal.typesetting:content-line-prefix line)))
                 (stops (document-surface-prefix-stops prefix))
                 (line-start (and line
                                  (eikonal.typesetting:line-box-start-position
                                   (eikonal.typesetting:content-line-line line))))
                 (in-prefix-p (and stops line-start
                                   (eikonal.document:position= position line-start)
                                   (< goal (document-surface-prefix-edge-x prefix))))
                 (stop (and in-prefix-p
                            (or (car (last (remove-if
                                            (lambda (index)
                                              (> (document-surface-prefix-stop-x
                                                  prefix index)
                                                 goal))
                                            stops)))
                                (first stops)))))
            (eikonal.editor.surface:document-surface-apply-caret
             pane position
             :direction direction
             :side (and (not in-prefix-p) side)
             :prefix stop
             :goal-x (or goal-x goal)
             :goal-p t)
            position))))))

(defun document-surface-prefix-target (pane direction)
  "光标在行首**生成前缀**（节号、列表圆点）里的左右移动目标。

Returns (values MODE STOP POSITION): :STOP changes only the prefix cell, :ENTER
moves into the prefix (from the rightmost text cell going :left, or from the
previous line's end going :right), NIL means ordinary character movement.
POSITION is the document position to write when it differs from the caret
(entering from the left), otherwise NIL.

前缀字符和普通字符一样逐个停：光标块盖住那个字符，只是不能编辑。\"2.1 \" 的停靠位
是 2、.、1 三格；空白格（编号后的空格）不单独停一格——盖住它只有几像素宽，看着
像没动（用户 2026-12-15）。从文字开头按左先盖最后一个编号字符，再按左逐个走过前
面的编号字符，走完才回到上一行末尾（上一节末尾）；从上一行末尾按右先盖最左的编号
字符（经过），再按右逐个走过，走完回到文字开头。"
  (flet ((stops-of (prefix) (document-surface-prefix-stops prefix)))
    (let ((stop (eikonal.editor.surface:document-surface-caret-prefix pane))
          (layout (document-surface-layout pane))
          (caret (eikonal.editor.surface:document-surface-caret pane)))
      (when (and layout caret (member direction '(:left :right)))
        (let* ((affinity (document-surface-caret-affinity pane))
               ;; 落在块路径上的缝隙先折成块内第一叶（和 CARET-CELL 同一条规则），
               ;; 否则「就在标题行首」的判断会因为块/叶两种路径对不上而漏掉前缀。
               (cell (eikonal.typesetting:caret-cell layout caret affinity))
               (caret-position (eikonal.typesetting:caret-cell-position cell))
               (line (eikonal.typesetting:layout-line-index
                      layout caret-position
                      (eikonal.typesetting:caret-cell-side cell)))
               (prefix (and line
                            (eikonal.typesetting:content-line-prefix line)))
               (stops (stops-of prefix))
               (line-start (and line
                                (eikonal.typesetting:line-box-start-position
                                 (eikonal.typesetting:content-line-line line)))))
          (cond
            (stop
             (let ((previous (find-if (lambda (index) (< index stop))
                                      (reverse stops)))
                   (next (find-if (lambda (index) (> index stop)) stops)))
               (ecase direction
                 ;; 往左：上一个编号字符；已在最左一个（编号左缘）就交给普通字符移动
                 ;; （上一行末尾 = 上一节末尾）。
                 (:left (and previous (values :stop previous nil)))
                 ;; 往右：下一个编号字符；已在最右一个就离开前缀回到文字开头。
                 (:right (if next
                             (values :stop next nil)
                             (values :stop nil nil))))))
            ((and stops (eq direction :left) line-start
                  (eikonal.document:position= caret-position line-start))
             (values :enter (car (last stops)) nil))
            ((eq direction :right)
             ;; 从上一行末尾进入带编号的行：先盖住最左的编号字符，再往右逐个经过；
             ;; 否则右键直接落到文字开头，整段编号被跳过（用户 2026-12-15）。
             (let* ((next-cell (eikonal.typesetting:caret-cell-next layout cell)))
               (when next-cell
                 (let* ((next-position
                          (eikonal.typesetting:caret-cell-position next-cell))
                        (next-side (eikonal.typesetting:caret-cell-side next-cell))
                        (next-line (eikonal.typesetting:layout-line-index
                                    layout next-position next-side))
                        (next-prefix (and next-line
                                          (eikonal.typesetting:content-line-prefix
                                           next-line)))
                        (next-stops (stops-of next-prefix))
                        (next-start (and next-line
                                         (eikonal.typesetting:line-box-start-position
                                          (eikonal.typesetting:content-line-line
                                           next-line)))))
                   (when (and next-stops next-start
                              (eikonal.document:position= next-position next-start))
                     (values :enter (first next-stops) next-position))))))))))))

(defun document-surface-enter-starting-prefix (pane)
  "把光标放到文档起点那一行生成前缀的最左可见字符上（如「1 The Model」的 1）。

文档起点在模型里是标题文字开头（路径 #(0 0) 偏移 0）；章节编号是生成前缀，不是文档
位置。用户 2026-12-15：「新打开 mnd.eikon 的时候，光标默认在最前面位置，也就是章节
1 的 1。」PANE 的光标恰在文档起点、且该行有可见前缀字符时，把
`DOCUMENT-SURFACE-CARET-PREFIX` 设到最左的可见前缀字符格；返回停靠位或 NIL。"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (caret (eikonal.editor.surface:document-surface-caret pane))
         (start (and document
                     ;; swallow-ok: start-of-caret probe is optional; NIL skips the local repaint path
                     (ignore-errors
                       (eikonal.buffer:document-position-caret-start document))))
         (layout (and caret start (document-surface-layout pane))))
    (when (and layout (eikonal.document:position= caret start))
      (let* ((cell (eikonal.typesetting:caret-cell layout caret
                                                   (document-surface-caret-affinity pane)))
             (position (eikonal.typesetting:caret-cell-position cell))
             (line (eikonal.typesetting:layout-line-index
                    layout position
                    (eikonal.typesetting:caret-cell-side cell)))
             (prefix (and line (eikonal.typesetting:content-line-prefix line)))
             (line-start (and line
                              (eikonal.typesetting:line-box-start-position
                               (eikonal.typesetting:content-line-line line)))))
        (when (and prefix line-start
                   (eikonal.document:position= position line-start))
          (let ((leftmost (first (document-surface-prefix-stops prefix))))
            (when leftmost
              (setf (eikonal.editor.surface:document-surface-caret-prefix pane) leftmost)
              leftmost)))))))

(defun document-surface-request-starting-prefix (pane)
  "安排把光标停到第一行生成编号的最左可见字符（打开页面时调用）。

版面已经排好（运行中 open-path）就直接兑现；否则记在窗格上，等第一次 DISPLAY
有版面再兑现。返回停靠位或 NIL。"
  (or (document-surface-enter-starting-prefix pane)
      (setf (eikonal.editor.surface::document-surface-caret-prefix-pending-p pane) t)
      nil))

(defun document-surface-defer-starting-prefix (pane)
  "只记下「打开后光标停到第一行生成编号」的待办（窗格还没 graft 的启动期用）。

启动就带文件（`eikonal mnd.eikon`）时装 session 的窗格还没 graft，不能在这里量版面；
等第一次 DISPLAY 有版面时由 DOCUMENT-SURFACE-FULFIL-STARTING-PREFIX 兑现。"
  (setf (eikonal.editor.surface::document-surface-caret-prefix-pending-p pane) t)
  pane)

(defun document-surface-fulfil-starting-prefix (pane)
  "第一次 DISPLAY 有版面时兑现待办的起始前缀；一次性，用完即清。"
  (when (eikonal.editor.surface::document-surface-caret-prefix-pending-p pane)
    (setf (eikonal.editor.surface::document-surface-caret-prefix-pending-p pane) nil)
    (document-surface-enter-starting-prefix pane)))

(defun document-surface-move-caret (pane direction)
  "按 DIRECTION（:LEFT / :RIGHT / :UP / :DOWN）移动光标。

上下走**显示行**（`:DISPLAY-LINE` 单位），左右走字符（`:CHARACTER`）；
软换行边界上的两侧切换仍由 character 单位处理。真正的写入在
`DOCUMENT-SURFACE-APPLY-CARET`。

行首生成前缀（节号、圆点）里的字符位没有对应的文档位置，左右在那里只挪
`DOCUMENT-SURFACE-CARET-PREFIX`；离开前缀才回到普通字符移动。
"
  (multiple-value-bind (mode stop position)
      (document-surface-prefix-target pane direction)
    (cond
      (mode
       (eikonal.editor.surface:document-surface-apply-caret
        pane (or position
                 (eikonal.editor.surface:document-surface-caret pane))
        :direction direction
        :prefix stop))
      ((member direction '(:up :down))
       ;; 上下：目标列落在生成前缀里就停在前缀停靠位（`DOCUMENT-SURFACE-MOVE-
       ;; VERTICALLY` 一次写入）；走不动（到头）才什么都不做。
       (document-surface-move-vertically pane direction))
      (t
       (document-surface-move pane :character direction)))))

;;; ---------------------------------------------------------------------------
;;; 编辑后的局域重画（2026-12-24）
;;; ---------------------------------------------------------------------------
;;;
;;; 2026-12-24 用户报「按 backspace 删除卡顿」。一次 Backspace 走的是整块刷新：重录当前
;;; 页 78ms + 重放可见带 88ms + ESCAPE 45ms（derivations.eikon 这类公式密集页实测一个
;;; 键 ~400ms；方向键只重画一小块，~60ms）。可一次文本编辑只改一段文字：版面重排
;;; 1ms（TYPESET-DOCUMENT 的段落缓存），慢的全在「整屏重新录一遍、再画一遍」。
;;;
;;; 这里加一条局域路：拿 `DOCUMENT-SURFACE-INVALIDATE-LAYOUT' 留下的旧版面和当前版面
;;; 逐行比对（行签名 = 段落键 + 行顶 + 行宽），只把真正变了的那条带从版面直接画
;;; （和方向键局域重画同一条 DISPLAY + clip band），不碰 retained history。history 于是
;;; 过期：内容键不再等于 `DOCUMENT-SURFACE-CONTENT-RECORD-KEY'，下一次整块刷新/滚动照旧
;;; 重录（`DOCUMENT-SURFACE-RETAINED-PAGE-P' 自动失配，expose/命中测试本来就只走版面）。

(defun %document-surface-line-same-p (a b)
  "两行是否是同一行：段落键（内容 + 段首下标 + 宽度/样式）、行顶、行宽。

RD8.3：原来是每行各建一个三元素 LIST 再 EQUAL。整篇论文几千行，每键比较
两万多个小列表，扫描本身就把 GC 推起来。这里直接读三项比较，返回同义的布尔值。"
  (and (equal (eikonal.typesetting::line-box-paragraph-key a)
              (eikonal.typesetting::line-box-paragraph-key b))
       (eql (round (* 100 (eikonal.typesetting::line-box-y a)))
            (round (* 100 (eikonal.typesetting::line-box-y b))))
       (eql (round (* 100 (eikonal.typesetting::box-width a)))
            (round (* 100 (eikonal.typesetting::box-width b))))))

(defun %document-surface-line-top (line)
  (eikonal.typesetting::line-box-y line))

(defun %document-surface-line-bottom (line)
  (+ (eikonal.typesetting::line-box-y line)
     (eikonal.typesetting::box-height line)
     (eikonal.typesetting::box-depth line)))

(defun document-surface-edit-band (pane)
  "编辑前后两份版面比出来的「真正变了的行带」(values Y1 Y2)，版面内容坐标。

逐行比 `LAYOUT-LINES'（几百行，微秒级）：段落缓存没动的段落行签名完全一样；被改的那
一段、以及因为它变高/变矮而整体移动的后面每一行，签名都不同，带就是它们的最小外沿。
两份版面行数不同（增删行）时把带延伸到**两份版面**的末尾，交给视口裁剪。

旧版面必须一起算：删除一整行后，新版的下一行（常是带大段前距的显示公式）可能从
更高的位置开始，只按新版算会漏掉旧版行顶部；行数变少时旧版尾部低于新版末尾，只按
新版算则旧版尾部会留在屏上（2026-12-25 用户截图：M-backspace 跨过章节/公式后，旧
公式与旧段落残在新公式下方）。比不了给 NIL。"
  ;; 先确保版面是新的（惰性重建时由 DOCUMENT-SURFACE-LAYOUT 把旧版面存进表），
  ;; 再读旧版面。
  (let* ((new (document-surface-layout pane))
         ;; RD8：优先和**屏幕上那一帧**的版面比。连打时中间键会重排并覆盖
         ;; PREVIOUS-LAYOUT，但屏幕仍停在更早的落帧上；只有屏幕版面才是行带基准。
         ;; 没有屏幕版面记录时退回上一版（首次/未知路径，REPAINT-EDIT 会整块可见区重画）。
         (old (or (gethash pane *document-surface-displayed-layout*)
                  (gethash pane *document-surface-previous-layout*))))
    (remhash pane *document-surface-previous-layout*)
    (when (and old new (not (eq old new)))
      (let* ((old-lines (eikonal.typesetting::layout-lines old))
             (new-lines (eikonal.typesetting::layout-lines new))
             (old-n (length old-lines))
             (new-n (length new-lines))
             (n (min old-n new-n))
             (first nil)
             (last nil))
        (dotimes (i n)
          (unless (%document-surface-line-same-p (aref old-lines i)
                                                 (aref new-lines i))
            (unless first (setf first i))
            (setf last i)))
        (when (or first (/= old-n new-n))
          ;; 共同部分里有不同 → 从首个不同开始；只在尾部增删时 → 从较短版末尾开始。
          ;; 首个不同行再往前带一行，覆盖光标在上一行/下一行的情况。
          (let* ((first (or first n))
                 (count-changed-p (/= old-n new-n))
                 (top-index (max 0 (1- first)))
                 (old-top-index (and (plusp old-n)
                                     (min top-index (1- old-n))))
                 (new-top-index (and (plusp new-n)
                                     (min top-index (1- new-n))))
                 ;; 行数变了：两版都要画到各自末尾（旧版尾部可能在新版末尾之下）。
                 ;; 行数没变：到最后一个不同行再带一行，光标常停在这一行。
                 (old-bottom-index (cond
                                     ((not (plusp old-n)) nil)
                                     (count-changed-p (1- old-n))
                                     (t (min (1- old-n) (1+ last)))))
                 (new-bottom-index (cond
                                     ((not (plusp new-n)) nil)
                                     (count-changed-p (1- new-n))
                                     (t (min (1- new-n) (1+ last)))))
                 (tops nil)
                 (bottoms nil))
            (when old-top-index
              (push (%document-surface-line-top (aref old-lines old-top-index)) tops))
            (when new-top-index
              (push (%document-surface-line-top (aref new-lines new-top-index)) tops))
            (when old-bottom-index
              (push (%document-surface-line-bottom (aref old-lines old-bottom-index)) bottoms))
            (when new-bottom-index
              (push (%document-surface-line-bottom (aref new-lines new-bottom-index)) bottoms))
            (when (and tops bottoms)
              (values (- (reduce #'min tops) 4)
                      (+ (reduce #'max bottoms) 4)))))))))

(defun document-surface-repaint-edit (pane)
  "文本编辑后只重画变了的行带（从版面画、不重录）；返回 T=已画，NIL=该走整块刷新。"
  (when (and pane
             (document-surface-content-record-p pane))
    ;; RD8：折叠标记读的是整帧录下的 PANE-PRESENTATION-SEGMENTS；行带重画不重录，
    ;; 一旦有折叠块，编辑改变行高后这些段的 y 就过期，`…` 会画在旧位置。最保守的
    ;; 正确做法是这种视图仍走整窗重录（视图有折叠时公式编辑慢一点，但没有 stale
    ;; presentation）。没有折叠时整帧段缓存不会被任何消费者读，行带照常走。
    (let* ((session (document-surface-session pane))
           (fold-state (and session (block-fold-state session))))
      (when (and fold-state
                 (eikonal.fold:fold-expanded-keys fold-state))
        (return-from document-surface-repaint-edit nil)))
    (let* ((start (and *document-surface-refresh-instrumentation*
                       (get-internal-real-time)))
           (layout (document-surface-layout pane))
           (scroll (document-surface-scroll-value pane))
           (draw-y (and layout
                        (with-noted-errors ()
                          (document-surface-content-origin-y scroll pane))))
           (band (and draw-y (multiple-value-list (document-surface-edit-band pane))))
           (painted (gethash pane *document-surface-painted-scroll*))
           (displayed (gethash pane *document-surface-displayed-layout*))
           ;; 滚动值变了（光标顶到视口边、或删掉一行后滚动值被夹紧）：整页在窗格里都挪了
           ;; 位置，只画行带会把其余行留在旧滚动位置 —— 这时从版面重画整块可见区。
           (whole-p (or (null painted) (/= painted scroll) (null displayed)))
           (caret (document-surface-caret-rect pane)))
      (multiple-value-bind (px1 py1 px2 py2)
          (eikonal.clim:bounding-rectangle* pane)
        (declare (ignore px1 px2))
        (let ((y1 (and (first band) (+ (first band) draw-y)))
              (y2 (and (second band) (+ (second band) draw-y))))
          (when whole-p
            (setf y1 py1 y2 py2))
          ;; 光标所在行也并进来：行内对象（公式/图片）编辑时行签名未必变，像素却必须更新。
          (when caret
            (multiple-value-bind (cx1 cy1 cx2 cy2)
                (eikonal.clim:bounding-rectangle* caret)
              (declare (ignore cx1 cx2))
              (setf y1 (if y1 (min y1 (- cy1 6)) (- cy1 6))
                    y2 (if y2 (max y2 (+ cy2 6)) (+ cy2 6)))))
          (when (and draw-y y1 y2 (< y1 y2))
            (let ((top (max py1 (floor y1)))
                  (bottom (min py2 (ceiling y2))))
              (when (< top bottom)
                (document-surface-redraw-band pane px1 top px2 bottom)
                (when start
                  (incf *document-surface-band-repaint-count*)
                  (setf *document-surface-last-band-ms*
                        (%document-surface-milliseconds-since start)
                        *document-surface-last-band-height*
                        (- bottom top)))
                t))))))))

(defun document-surface-redraw-band (pane x1 y1 x2 y2)
  "把 PANE 的 (X1 Y1 X2 Y2) 这一块从当前版面重画；不重录、不重放 retained history。"
  (document-surface-with-paint-lock (pane)
    (let ((*document-surface-clip-band* (cons y1 y2))
          (region (eikonal.clim:make-bounding-rectangle x1 y1 x2 y2)))
      (eikonal.clim:with-output-buffered (pane)
        (document-surface-erase-region pane region)
        (%document-surface-paint-decoration-layers pane :under t :over nil)
        (eikonal.clim:with-output-recording-options (pane :record nil :draw t)
          (eikonal.clim:with-drawing-clip (pane region)
            (document-surface-display (eikonal.clim:pane-frame pane) pane)))
        (%document-surface-paint-decoration-layers pane :under nil :over t)
        (document-surface-paint-overlay-live pane)
        (schedule-inline-animation-tick pane)
        (document-surface-note-displayed-layout pane)
        (setf (document-surface-refresh-pending-p pane) nil
              (document-surface-caret-repaint-deferred-p pane) nil)))))
