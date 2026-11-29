;;; 光标矩形与重画：pane 坐标、裁剪与增量重绘。
(cl:in-package #:eikonal.editor.base)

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
         (caret (and layout (document-surface-caret pane)))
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
                   ;; 宽度和 DRAW-CARET 用同一份：字符格宽优先（汉字两格），取不到才退回
                   ;; 一个空格宽；算小了会留下半块旧光标。
                   (width (or (multiple-value-bind (cell-width character style)
                                  (document-surface-caret-cell
                                   layout index offset (eq affinity :next) caret)
                                (declare (ignore character style))
                                (and cell-width (plusp cell-width) cell-width))
                              (with-noted-errors ()
                                (eikonal.clim:stream-character-width pane #\Space))
                              8))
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
  "只重画 RECTS 覆盖的那几块（PANE 坐标）；NIL 跳过。见 REPAINT-PANE-RECTS。"
  (apply #'repaint-pane-rects pane #'document-surface-display rects))

(defun document-surface-goal-x (pane caret)
  "CARET 处有效的目标列（像素），没有就是 NIL。

只在光标**还停在**上一次上下移动留下的位置时有效：左/右、打字、点击把光标挪走之后
自然失效，不需要每一处都记得清它。"
  (let ((goal (document-surface-caret-goal pane)))
    (and (consp goal)
         (equalp (car goal) caret)
         (cdr goal))))

(defun document-surface-move-caret (pane direction)
  "按 DIRECTION（:LEFT / :RIGHT / :UP / :DOWN）移动光标；有 mark 时同步选区。

上下走**显示行**（见 %DOCUMENT-SURFACE-MOVE-DISPLAY-ROW），左右走字符；没有版面的
时候上下退回按节点移动。

软换行边界上左右各多一站：同一个 offset 先换到下一行行首（:NEXT 一侧），再按一次才
跨过那个字 —— 否则从行尾按右会直接落到下一行末尾，中间的句号看不见（用户 2026-11-04
报）。"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (caret (document-surface-caret pane))
         (layout (document-surface-layout pane))
         (affinity (document-surface-caret-affinity pane)))
    (when (and document caret)
      (let ((index (doc:document-position-index caret))
            (offset (doc:document-position-offset caret)))
        (when (and (> (length (doc:document-position-path caret)) 1)
                   (member direction '(:left :right)))
          (let ((new-position (%document-surface-move-path-position
                               document caret direction)))
            (unless (equalp new-position caret)
              (let ((old-rect (document-surface-caret-rect pane))
                    (old-scroll (base:view-state-scroll
                                 (base:session-view-state session))))
                (document-surface-set-caret pane new-position)
                (setf (document-surface-caret-affinity pane) nil)
                ;; 有按键排队时只改模型；最后一个键会看到空队列并做最终 ensure + 重画。
                (let ((pending (document-surface-input-pending-p pane)))
                  (if pending
                      ;; 中间帧没画，OLD-RECT 不再是屏幕上那一格：记一笔，下一次整块重画。
                      (setf (document-surface-caret-repaint-deferred-p pane) t)
                      (progn
                        (document-surface-ensure-caret-visible pane)
                        (if (and old-rect
                                 (not (document-surface-caret-repaint-deferred-p pane))
                                 (null (document-surface-mark pane))
                                 (= old-scroll
                                    (base:view-state-scroll
                                     (base:session-view-state session))))
                            (document-surface-repaint-rect
                             pane old-rect (document-surface-caret-rect pane))
                            (document-surface-refresh pane)))))))
            (document-surface-caret-moved pane direction))
          (return-from document-surface-move-caret
            (values (doc:document-position-index
                     (document-surface-caret pane))
                    (doc:document-position-offset
                     (document-surface-caret pane)))))
        (let ((goal-x nil)
              (goal-p nil))
        (multiple-value-bind (new-index new-offset new-affinity new-position)
            ;; **不能写成 (or (…多值…) (ecase …))**：OR 只保留第一个值（其余变 NIL），
            ;; 于是 make-document-position 收到 NIL 偏移，整条命令直接报错、光标不动。
            (cond
              ((member direction '(:up :down))
               (let ((stored (document-surface-goal-x pane caret)))
                 (multiple-value-bind (row-index row-offset row-affinity
                                       row-position row-x)
                     (%document-surface-move-display-row
                      pane direction affinity :goal-x stored)
                   (if row-index
                       (progn
                         (setf goal-x (or stored row-x)
                               goal-p (not (null goal-x)))
                         (values row-index row-offset row-affinity row-position))
                       (ecase direction
                         (:up (multiple-value-bind (ni no)
                                  (%document-surface-move-up document index offset)
                                (values ni no nil nil)))
                         (:down (multiple-value-bind (ni no)
                                    (%document-surface-move-down document index offset)
                                  (values ni no nil nil))))))))
              ;; 边界上：右移先换到下一行行首（offset 不变），左移先换回上一行行尾。
              ((and (document-surface-caret-boundary-p pane)
                    (eq direction :right)
                    (null affinity))
               (values index offset :next))
              ((and (document-surface-caret-boundary-p pane)
                    (eq direction :left)
                    (eq affinity :next))
               (values index offset nil))
              ((eq direction :left)
               (multiple-value-bind (ni no)
                   (%document-surface-move-left document index offset)
                 ;; 左移落到边界上时画在下一行行首：从「。」后面按左，应该先回到
                 ;; 「。」前面，而不是直接跳到上一行行尾（同一处的另一半）。
                 (values ni no
                         (and layout
                              (nth-value 4
                                         (eikonal.typesetting:layout-caret
                                          layout
                                          (doc:make-document-position
                                           ni no)))
                              :next))))
              (t
               (multiple-value-bind (ni no)
                   (%document-surface-move-right document index offset)
                 (values ni no nil))))
          (let* ((session-state (base:session-view-state session))
                 (old-rect (document-surface-caret-rect pane))
                 (old-scroll (base:view-state-scroll session-state)))
            (document-surface-set-caret
             pane (or new-position
                      (doc:make-document-position
                       new-index new-offset)))
            (setf (document-surface-caret-affinity pane) new-affinity
                  ;; 目标列只在上下移动时存；位置对不上自然失效（见
                  ;; DOCUMENT-SURFACE-GOAL-X）。
                  (document-surface-caret-goal pane)
                  (and goal-p
                       (cons (document-surface-caret pane) goal-x)))
            (document-surface-ensure-caret-visible pane)
            ;; 滚动没变时只重画新旧两块光标（整块重画一次 5~16ms，按键就卡）；
            ;; 滚动变了（翻页跟着走）才整块重画。
            ;;
            ;; **有选区锚点时也整块重画**：那时光标一动，变的是 MARK..光标之间**整段**选区，
            ;; 只重画两块光标矩形的话旧选区留在屏幕上（选区是从光标位置推出来的，见
            ;; DOCUMENT-SURFACE-SET-CARET）。
            (if (and old-rect
                     (not (document-surface-caret-repaint-deferred-p pane))
                     (null (document-surface-mark pane))
                     (= old-scroll (base:view-state-scroll session-state)))
                (document-surface-repaint-rect
                 pane old-rect (document-surface-caret-rect pane))
                ;; 上一次移动跳了帧 / 滚动或选区变了：整块重画，残影一并清掉。
                (document-surface-refresh pane))
            (document-surface-caret-moved pane direction))
          (values new-index new-offset)))))))
