;;; 光标矩形与重画：pane 坐标、裁剪与增量重绘。
(cl:in-package #:eikonal.editor.surface)

(defun document-surface-caret-rect (pane)
  "光标块在窗格坐标里的矩形（四周留 2 像素余量）；算不出来给 NIL。

**坐标必须和 DOCUMENT-SURFACE-DRAW-CARET 同源**，所以这里走
DOCUMENT-SURFACE-CARET-PIXELS，而不是直接拿 LAYOUT-CARET 的 X：后者是版面坐标，少加了
左边那 `+DOCUMENT-SURFACE-INSET+` 像素的留白。差了这 12 像素，矩形就比真正画出来的方块
左移一格：重画时**新**方块被裁掉右边一截（裁剪区只到新矩形右缘），**旧**方块右边留下一条
10 像素的残影。往右移时下一个矩形恰好盖住那条残影，往左移时它留在屏幕上 —— 用户
2026-11-02 报的「从左往右没有残影，从右往左有」就是它（在此之前，不擦底让整块都留着，
方向看不出来）。"
  (let* ((layout (document-surface-layout pane))
         (caret (and layout (eikonal.editor.surface:document-surface-caret pane)))
         (session (and caret (document-surface-session pane)))
         (state (and session (base:session-view-state session))))
    (when (and layout caret state)
      (let ((index (doc:document-position-index caret))
            (offset (doc:document-position-offset caret))
            (affinity (document-surface-caret-affinity pane)))
        (multiple-value-bind (x y ascent descent)
            (document-surface-caret-pixels pane layout index offset
                                          (eq affinity :next))
          (when (and x y)
            (let* ((scroll (base:view-state-scroll state))
                   (draw-y (document-surface-content-origin-y scroll))
                   (top (+ y draw-y))
                   ;; 宽度和 DRAW-CARET 用同一份：字符格宽优先（汉字两格），空处用
                   ;; DOCUMENT-SURFACE-BLANK-CARET-WIDTH 给的字符格方块；算小了会留下
                   ;; 半块旧光标。
                   (width (or (multiple-value-bind (cell-width character style)
                                  (document-surface-caret-cell
                                   layout index offset (eq affinity :next) caret
                                   (eikonal.editor.surface:document-surface-caret-prefix
                                    pane))
                                (declare (ignore character style))
                                (and cell-width (plusp cell-width) cell-width))
                              (document-surface-blank-caret-width
                               pane ascent descent)))
                   (height (+ ascent descent)))
              (eikonal.clim:make-bounding-rectangle (- x 2) (- top 2)
                                                   (+ x width 2) (+ top height 2)))))))))

(defun %repaint-erase-region (pane medium region)
  "把 REGION 的包围矩形先填成窗格底色，再让调用方在上面重画。

**局域重绘必须自己擦底**：这棵树上擦底的是 HANDLE-REPAINT（`ALWAYS-REPAINT-BACKGROUND-MIXIN`
的 `:before` 方法按重绘区域铺底色），而 REPAINT-PANE-RECTS 故意绕开它（见下面）。少了这一步，
上一帧画在这个矩形里的像素就原样留在屏幕上 —— 光标每挪一格留下一个方块，正文又画在自己的
残影上，看着就是「光标滑过的地方不消失、字有重影」（用户 2026-11-02 报）。动画行内对象
缩小 / 换帧时同样会留下脏像素。

底色取介质的 `MEDIUM-BACKGROUND`，与 HANDLE-REPAINT 同源（`COMPOSE-OVER ... +BLACK+`
是那边把半透明底色变不透明的老办法）。"
  (let ((ink (or (with-noted-errors ()
                  (eikonal.clim:compose-over
                   (eikonal.clim:medium-background medium)
                   eikonal.clim:+black+))
                 eikonal.clim:+white+)))
    (multiple-value-bind (x1 y1 x2 y2)
        (eikonal.clim:bounding-rectangle* region)
      ;; 右 / 下各多要一像素：填充矩形在这个后端上是半开的（画到 X2、Y2 之前为止），
      ;; 少这一格，裁剪区右下那一列就会「没擦掉却又重画一遍」—— 正是重影。多要的那一格
      ;; 落在裁剪区外面，会被裁掉，不会涂到别处。
      (eikonal.clim:draw-rectangle* pane x1 y1 (1+ x2) (1+ y2)
                                    :filled t :ink ink))))

(defun %rect-with-margin (region margin)
  "REGION 的包围矩形四周各外扩 MARGIN 像素。

裁剪区比擦底矩形大一圈是**有意的**：擦底那一步会把边界像素（含右 / 下相邻那一列）涂成
底色，只要这些像素落在裁剪区里，显示函数就会照着版面把它们画回来；落在外面就是「擦掉
却不再画」，重画完少几个抗锯齿像素，或者反过来变成一条没擦掉的残影。实测两种各差 4 个
与 12 个像素，逐像素比对才看得出来。"
  (multiple-value-bind (x1 y1 x2 y2)
      (eikonal.clim:bounding-rectangle* region)
    (eikonal.clim:make-bounding-rectangle (- x1 margin) (- y1 margin)
                                          (+ x2 margin) (+ y2 margin))))

(defun %call-with-pane-clip (pane region thunk)
  "把 PANE 真正用来画的**那个**介质的裁剪区临时换成 REGION，再调 THUNK。

**介质要在关掉输出记录之后取**：`SHEET-MEDIUM` 对 `STANDARD-OUTPUT-RECORDING-STREAM`
有两种答案 —— 正在记录时给的是 record-context 的介质，不记录时才回落到窗格自己的介质
（见 RECORD-STREAM.LISP 里的方法）。REPAINT-PANE-RECTS 在 `:record nil` 下画，用的因此
是**后者**；以前在 `:record` 还开着的时候取介质、设裁剪区，设的却是前者 —— 裁剪区落在
一个没人画的介质上，整块重绘就把整个窗格重画了一遍：正文叠在自己的残影上，越动越粗
（用户 2026-11-02 报「文字有重影」，之前被光标残影盖住了）。"
  (let ((medium (with-noted-errors () (eikonal.clim:sheet-medium pane))))
    (if (null medium)
        (funcall thunk)
        (eikonal.clim:with-sheet-medium (medium pane)
          (let ((old-clip (eikonal.clim:medium-clipping-region medium)))
            (unwind-protect
                 (progn
                   (setf (eikonal.clim:medium-clipping-region medium) region)
                   (funcall thunk))
              (setf (eikonal.clim:medium-clipping-region medium) old-clip)))))))

(defun repaint-pane-rects (pane display-function &rest rects)
  "只重画 RECTS 覆盖的那几块（PANE 坐标）；NIL 跳过。

不走 REPAINT-SHEET / DISPATCH-REPAINT：那条路对**普通 pane** 在这棵树上不通
（`repaint-sheet` 的 :around 要求 sheet 自己带镜像，pane 只有顶层有；实测重画 0 次）。
这里自己做：把介质裁剪到这个小区域，按窗格底色擦掉这一块，再跑一遍显示函数，端口就只上传
这一块。光标移动因此从「整块 5~16ms」降到「两块小矩形 ~1ms」。

显示函数在 `:record nil` 下跑：重画是**画**，不是重新记录输出历史；否则每移动一次
光标、每播一帧动画都会往输出历史里再塞一份 presentation，越积越多。

裁剪也必须在 `:record nil` 之下设（见 %CALL-WITH-PANE-CLIP）：那之前 SHEET-MEDIUM 给的
是另一个介质，裁剪区设了等于没设。"
  ;; 裁剪区取所有矩形的**包围矩形**（而不是各块自己）：擦底与重画必须覆盖同一块区域。
  ;; 两块相距较远时光擦那两块、却把中间也重画一遍，中间就叠成重影（审计实测 84 个像素）。
  (let ((rects (remove nil rects))
        (region nil))
    (when rects
      (setf region (%rect-with-margin
                    (reduce #'eikonal.clim:region-union rects) 1)))
    (when region
      (flet ((draw ()
               (let ((*document-surface-clip-band*
                       (multiple-value-bind (x1 y1 x2 y2)
                           (eikonal.clim:bounding-rectangle* region)
                         (declare (ignore x1 x2))
                         (cons y1 y2))))
               (eikonal.clim:with-output-buffered (pane)
                 (%repaint-erase-region
                  pane (eikonal.clim:sheet-medium pane) region)
                 (funcall display-function (eikonal.clim:pane-frame pane) pane)))))
        (if (eikonal.clim:output-recording-stream-p pane)
            (eikonal.clim:with-output-recording-options
                (pane :record nil :draw t)
              (%call-with-pane-clip pane region #'draw))
            (%call-with-pane-clip pane region #'draw))))))

(defun document-surface-repaint-rect (pane &rest rects)
  "只重画 RECTS 覆盖的那几块（PANE 坐标）；NIL 跳过。见 REPAINT-PANE-RECTS。

不在 frame 线程的调用不画：排一个 SURFACE-REFRESH-EVENT 交给 frame 线程（绘制只归
frame 线程；paint lock 只保证不交错，不改变所有权）。"
  (let ((frame (and pane (with-noted-errors () (eikonal.clim:pane-frame pane)))))
    (when (and frame (eikonal.clim:sheet-grafted-p pane)
               (not (surface-refresh-on-frame-thread-p)))
      (when (%defer-surface-refresh frame pane :repaint-rect)
        (return-from document-surface-repaint-rect :deferred))))
  (document-surface-with-paint-lock (pane)
    (let ((frame (with-noted-errors () (eikonal.clim:pane-frame pane))))
      (when frame
        (record-paint-event frame pane :partial :repaint-rect
                            (and rects (reduce #'eikonal.clim:region-union rects)))))
    (apply #'repaint-pane-rects pane #'document-surface-display rects)))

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
                            (base:view-state-scroll state)))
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
                     (base:view-state-scroll state))))
        (loop for (x y width height)
                in (eikonal.typesetting:layout-selection-rects layout range)
              when (and (plusp width) (plusp height))
                collect (eikonal.clim:make-bounding-rectangle
                         (document-surface-layout-x->pane-x x pane)
                         (+ y draw-y)
                         (document-surface-layout-x->pane-x (+ x width) pane)
                         (+ y draw-y height)))))))

(defun document-surface-repaint-caret-move (pane old-position old-rect old-scroll)
  "光标从 OLD-POSITION（屏幕上 OLD-RECT）移动之后重画。

滚动没变时只重画旧/新光标矩形；有选区锚点时**再加上旧、新光标之间的选区矩形** ——
选区变的是这一段，整块重画是 70ms/键，按住 Shift+方向键就明显卡（用户 2026-11-30）。
滚动、跳帧、版面缺失等情况仍退回 `DOCUMENT-SURFACE-REFRESH`，保证残影清干净。
"
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session)))
         (new-scroll (and state (base:view-state-scroll state)))
         (new-position (eikonal.editor.surface:document-surface-caret pane))
         (new-rect (and old-rect (document-surface-caret-rect pane))))
    (if (or (null old-rect)
            (null new-rect)
            ;; 编辑欠下的整块帧还没落：只画光标会让新字不上屏（RD1.0）。
            (document-surface-refresh-pending-p pane)
            (document-surface-caret-repaint-deferred-p pane)
            ;; **整行窗格（对话转录/输入框）先退回整块重画**。局域重画只擦
            ;; OLD-RECT/NEW-RECT 和光标带；聊天转录的跟底、流式刷新、长会话滚动
            ;; 会在两次按键之间挪动视口，带外的旧文字/旧像素不会被擦掉，屏上就是
            ;; 「上面几行 + 下面碎片」的重叠（用户 2026-12-11 截图）。整块重画会先
            ;; 擦满整块再记录，宁可慢一帧。编辑区（whole-lines NIL）仍走局域重画。
            ;; 这是等显式 viewport/generation 模型落地前的安全网，不是根因修复。
            (document-surface-whole-lines-p pane)
            ;; 屏上那一帧是用 `CONTENT-RECORD-SCROLL' 画的。视图从那以后被跟底/流式
            ;; 刷新挪过（用户 2026-12-11 实测光标屏幕 y 一路掉到 -1300），`OLD-RECT'
            ;; 就是另一套坐标 —— 擦掉的是别处，真正的旧方块留在屏上，一按一块（截图量化：
            ;; 10 块光标停在同一列 x≈292、y 各不相同，16 秒后整块重画才清掉）。坐标对不上
            ;; 时退回整块重画，宁可慢一帧。
            (not (eql old-scroll (document-surface-content-record-scroll pane)))
            (not (eql old-scroll new-scroll)))
        (document-surface-refresh pane)
        (handler-case
            (let ((rects (list old-rect new-rect)))
              (when (and (document-surface-mark pane)
                         old-position new-position
                         (not (equalp old-position new-position)))
                (setf rects
                      (append rects
                              (%document-surface-selection-change-rects
                               pane old-position new-position))))
              (apply #'document-surface-repaint-rect pane rects)
              ;; 屏上是新光标了，history 里还是旧记录；下一次 replay 会把旧光标
              ;; 画回来（expose / 开合编辑面板）。局域重画之后把 chrome 记录对齐。
              (document-surface-sync-chrome-records pane))
          (error ()
            ;; 选区矩形算不出来就退回整块重画；不能只画两个光标块，否则旧选区
            ;; 会留在屏幕上。
            (document-surface-refresh pane))))))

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
                (apply #'document-surface-repaint-rect pane rects)
                ;; 屏上是新光标了，history 里还是旧记录；下一次 replay 会把旧光标
                ;; 画回来（expose / 开合编辑面板）。局域重画之后把 chrome 记录对齐。
                (document-surface-sync-chrome-records pane))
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
         (old-rect (document-surface-caret-rect pane))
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
  "Character-level left/right over the gap algebra (CM3 T3).

Soft-wrap boundaries still need a side flip before the character moves: the
same gap is drawn at the previous line's end and the next line's start, so
right at the boundary first switches to `:next`, and left from `:next` comes
back before moving.  Inside one container the move is exactly
`DOCUMENT-GAP-PREV` / `DOCUMENT-GAP-NEXT`, which already covers blocks,
inline objects, line breaks and container tails.
"
  (declare (ignore goal-x))
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (caret (eikonal.editor.surface:document-surface-caret pane))
         (layout (document-surface-layout pane))
         (affinity (document-surface-caret-affinity pane)))
    (when (and document caret)
      (let ((boundary (document-surface-caret-boundary-p pane)))
        (cond
          ((and boundary (eq direction :right) (null affinity))
           (values caret :next nil))
          ((and boundary (eq direction :left) (eq affinity :next))
           (values caret nil nil))
          (t
           (let ((target (if (eq direction :left)
                             (eikonal.document:document-gap-prev document caret)
                             (eikonal.document:document-gap-next document caret))))
             (when target
               (values target
                       (and layout
                            (eq direction :left)
                            (nth-value 4 (eikonal.typesetting:layout-stop-geometry
                                          layout target))
                            :next)
                       nil)))))))))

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

(defun document-surface-prefix-target (pane direction)
  "光标在行首**生成前缀**（节号、列表圆点）里的左右移动目标。

Returns (values MODE STOP): :STOP changes only the prefix cell, :ENTER walks left
from the first text cell into the last prefix cell, NIL means ordinary character
movement.  CM3 T2/T3: the prefix box comes from the content-line index.
"
  (let ((stop (eikonal.editor.surface:document-surface-caret-prefix pane))
        (layout (document-surface-layout pane))
        (caret (eikonal.editor.surface:document-surface-caret pane)))
    (when (and layout caret (member direction '(:left :right)))
      (let* ((line (eikonal.typesetting:layout-line-index layout caret))
             (prefix (and line
                          (eikonal.typesetting:content-line-prefix line))))
        (when prefix
          (let ((count (length (eikonal.typesetting:text-box-string prefix))))
            (cond
              (stop
               (ecase direction
                 (:left (if (plusp stop) (values :stop (1- stop)) nil))
                 (:right (values :stop (and (< (1+ stop) count) (1+ stop))))))
              ((and (eq direction :left)
                    (eikonal.document:position=
                     caret
                     (eikonal.typesetting:line-box-start-position
                      (eikonal.typesetting:content-line-line line))))
               (values :enter (max 0 (1- count)))))))))))

(defun document-surface-move-caret (pane direction)
  "按 DIRECTION（:LEFT / :RIGHT / :UP / :DOWN）移动光标。

上下走**显示行**（`:DISPLAY-LINE` 单位），左右走字符（`:CHARACTER`）；
软换行边界上的两侧切换仍由 character 单位处理。真正的写入在
`DOCUMENT-SURFACE-APPLY-CARET`。

行首生成前缀（节号、圆点）里的字符位没有对应的文档位置，左右在那里只挪
`DOCUMENT-SURFACE-CARET-PREFIX`；离开前缀才回到普通字符移动。
"
  (multiple-value-bind (mode stop)
      (document-surface-prefix-target pane direction)
    (cond
      (mode
       (eikonal.editor.surface:document-surface-apply-caret
        pane (eikonal.editor.surface:document-surface-caret pane)
        :direction direction
        :prefix stop))
      (t
       (document-surface-move pane
                              (if (member direction '(:up :down))
                                  :display-line
                                  :character)
                              direction)))))
