;;;; chat-icons.lisp --- 过程行/工具行的行首图标：照 dsh web 的线稿逐笔画
;;;;
;;;; dsh web 每一行的行首是 ui-primitives 里 14–16 px 的**线稿**图标
;;;; （`IconSearchOutline16`、`IconBrowseOutline16`、`IconApiOutline14`、
;;;; `IconEditOutline16`、`IconCodeOutline16`、`IconGlobeOutline14`、
;;;; `IconChecklistOutline14`、`IconQuestionOutline14`、`IconThinkOutline14`、
;;;; `IconSparkle16`），行是「[图标] 标题 · 摘要 [chevron]」（见 `ui-tool` 的
;;;; `GenericToolCard` 的 `VARIANT_ICONS` 与 `tool.models/tool-call-model.ts` 的
;;;; `TOOL_VARIANTS`）。面板原来用一个**字符**近似它们（⚛ ⌕ ⊕ ▤ ❯ ✎ λ ✦），而字符
;;;; 做不出子午线地球、方框里的 `>_`、文档框、清单 —— 两边因此一直对不上
;;;; （用户 2026-10-17：「图标和 dsh web 仍然没有对齐」）。
;;;;
;;;; 所以这里照那些 SVG 自己的几何，在 **16×16 网格**上重画一遍：每个分支上方写明它
;;;; 描的是哪个图标、关键控制点取自哪条 path。方框落在什么位置由调用处（过程行的
;;;; 折叠行）给，墨也跟着调用处的 `WITH-DRAWING-OPTIONS` 走 —— 过程行是折叠灰、
;;;; 报错行是红、正文行是前景色。
;;;;
;;;; 为什么一笔都不能直接画在窗格上：那样画出来的墨不进输出历史，面板一滚动或重绘就
;;;; 没了（2026-10-16 在用户消息框上实测过，见 `code/gui/clim-esa/chat/chat.lisp` 里
;;;; `CHAT-DRAW-USER-MESSAGE-BORDER` 的注释）。所以图标**先收进一条输出记录**再由
;;;; `CHAT-DRAW-CATEGORY-ICON-RECORD` 挂上去。

(cl:in-package #:eikonal.editor.chat)

;;; ---------------------------------------------------------------------------
;;; 方框与网格
;;; ---------------------------------------------------------------------------

(defparameter +chat-icon-box+ (max 1 (round *font-size*))
  "行首图标的方框边长（像素，与正文同一套坐标）。

**按正文字号取**，不是照搬 dsh web 的 16 px：那边一行的正文约 13 px、行首图标 14 px（大方
约 1.4 倍），面板的正文是 26（见 *FONT-SIZE*），等比就该是 26 上下。2026-10-17 先照搬 16，
画出来明显比正文小一号，于是改为与字号同值：图标墨迹约 22 px，比大写字高（约 19）略大一点，
与 web 的观感一致。参考几何与最终对照见 `documentation/assets/chat-icons/`。

**取 *FONT-SIZE*，不取 *UI-SCALE***：*UI-SCALE* 会在运行中被桌面缩放轮询改掉（默认 0.7
被改成桌面的 1.125），而主题把正文钉在 18；源码重载后若还按 *UI-SCALE* 重算，方框就
从 18 变成 29，正文却还是 18 —— 用户 2026-12-15 报「聊天面板的图标突然变大，鲸鱼尾巴
也变大了」。*FONT-SIZE* 才是正文真正画出来的字号。

方框同时是「留给图标的那一截宽度」—— CHAT-DRAW-FOLD-LINE 照它算摘要的预算、也照它推进
光标，所以图标大小与这一行的排版是同一个数。")

(defparameter +chat-icon-line+ 1.35
  "图标线宽（16 网格里的单位）。那套 SVG 的描边是 1.19–1.5，取中。")

(defun chat-icon-line-thickness ()
  "当前方框下的线宽。"
  (* +chat-icon-box+ (/ +chat-icon-line+ 16)))

(defun chat-icon-baseline-drop ()
  "图标墨迹从方框顶端再往下挪多少像素。

图标整个坐在基线上方（`INLINE-OBJECT-METRICS` 给 ASCENT = 方框、DESCENT = 0），方框顶
就贴着行顶；同样字号下汉字的墨迹却更靠下 —— 实测 18px 时墨心低约 2px、26px 时约 3px，
约方框高的 11%。不挪这一下，折叠行的图标看起来比标题高半个字（用户 2026-11-04 报
「折叠行图标都略微靠上，包括鲸鱼尾巴」）。"
  (round (* +chat-icon-box+ 0.11)))

(defun chat-draw-sparkle (pane cx cy radius &key filled)
  "以 (CX, CY) 为中心、外径 RADIUS 画一颗四角星（凹边）—— dsh web 的 Sparkle。

八个顶点：上下左右四个在外径上，四条对角线上那四个收在内腰。**内腰取 0.34**：SVG 的 Q
控制点量出来只有外径的 0.13，那是给矢量光栅化带抗锯齿的细腰；16 px 上照它填，星臂不到
一个像素、点阵里只剩七个墨点（2026-10-17 实测）—— 这里按实际像不像调，取 0.34。"
  (let ((waist (* radius 0.34))
        (points '()))
    (loop for (ox oy wx wy) in (list (list 0 -1 1 1) (list 1 0 1 -1)
                                     (list 0 1 -1 -1) (list -1 0 -1 1))
          do (progn
               (setf points (list* (+ cx (* ox radius)) (+ cy (* oy radius)) points))
               (setf points (list* (+ cx (* wx waist)) (+ cy (* wy waist)) points))))
    ;; 这里**不能 NREVERSE**：POINTS 是扁平的 (x y x y ...)，反转会把每一对坐标
    ;; 变成 (y x)，整颗星被画到 (y, x) 去（900 多像素的纵坐标当横坐标用），于是
    ;; 「工具调用」那档 Sparkle 图标一直画在屏幕外、看起来就是没有图标（2026-10-22）。
    (eikonal.clim:draw-polygon* pane points :filled filled)))

(defparameter +chat-think-icon+
  (list
   ;; 外轮廓（交织环结的外缘）
   #(8.68 0.96 9.76 0.67 10.29 0.60 10.81 0.59 11.30 0.65 11.76 0.79 12.19 1.01 12.56 1.31
     12.87 1.69 13.09 2.11 13.22 2.57 13.28 3.07 13.28 3.58 13.21 4.11 13.08 4.65 12.83 5.40
     12.45 6.25 12.10 6.90 12.51 7.62 12.85 8.34 13.21 9.35 13.33 9.89 13.40 10.42 13.41 10.93
     13.35 11.43 13.21 11.89 12.99 12.31 12.69 12.69 12.31 12.99 11.89 13.21 11.43 13.35
     10.93 13.41 10.42 13.40 9.89 13.33 8.81 13.04 7.86 12.63 6.90 12.10 6.25 12.45 5.40 12.83
     4.65 13.08 4.11 13.21 3.58 13.27 3.07 13.28 2.57 13.22 2.11 13.09 1.69 12.87 1.31 12.56
     1.01 12.19 0.79 11.76 0.65 11.30 0.59 10.81 0.60 10.29 0.79 9.22 1.23 8.02 1.83 6.89
     1.16 5.51 0.92 4.78 0.79 4.24 0.72 3.71 0.72 3.19 0.78 2.70 0.91 2.24 1.13 1.81 1.44 1.44
     1.81 1.13 2.24 0.91 2.70 0.78 3.19 0.72 3.71 0.72 4.78 0.92 5.90 1.32 6.89 1.83 7.80 1.34
     8.68 0.96)
   ;; 五个挖空
   #(11.36 8.01 10.63 8.92 9.81 9.81 8.92 10.63 8.01 11.36 9.07 11.85 10.13 12.16 10.52 12.21
     11.18 12.17 11.44 12.09 11.84 11.84 12.09 11.44 12.17 11.18 12.21 10.52 12.16 10.13
     11.85 9.07 11.36 8.01)
   #(2.57 8.03 2.09 9.09 1.94 9.57 1.79 10.40 1.83 11.05 1.91 11.32 2.16 11.71 2.56 11.97
     2.82 12.04 3.48 12.08 4.31 11.93 4.79 11.78 5.79 11.34 4.78 10.50 3.96 9.70 3.32 8.99
     2.57 8.03)
   #(6.91 3.25 5.90 4.01 4.91 4.91 4.01 5.90 3.25 6.91 4.06 8.00 4.78 8.82 5.73 9.74 6.91 10.67
     7.94 9.89 8.96 8.96 9.89 7.94 10.67 6.91 9.74 5.73 8.82 4.78 8.00 4.06 6.91 3.25)
   #(11.71 2.16 11.32 1.91 11.05 1.83 10.40 1.79 9.57 1.94 9.09 2.09 8.03 2.56 8.99 3.32
     9.70 3.96 10.50 4.78 11.34 5.79 11.78 4.79 11.93 4.31 12.08 3.48 12.04 2.82 11.97 2.56
     11.71 2.16)
   #(4.91 2.22 4.00 1.97 3.25 1.92 2.68 2.03 2.46 2.14 2.14 2.46 1.95 2.95 1.92 3.25 1.97 4.00
     2.22 4.91 2.59 5.77 3.28 4.91 4.07 4.07 4.91 3.28 5.77 2.59 4.91 2.22))
  "`IconThinkOutline14` 拍平之后的顶点（SVG 原来的 14 网格）：外轮廓 + 五个挖空。

生成方式（2026-10-17）：把 SVG 里那条 path 的 C 段按 8 段折线采样，再用 Douglas-Peucker
以 0.03 个网格单位化简 —— 14 网格上的 0.03 落到 26 px 的方框里约 0.06 px，看不出来。
这里存的是**数据**（一条字体轮廓那样的东西），别按普通代码读它。")

(defun chat-draw-think-icon (pane x y s)
  "IconThinkOutline14：交织的环结 + 中心一点，画进以 (X, Y) 为左上角、边长 S 的方框。

坐标来自 +CHAT-THINK-ICON+ 的 14 网格。CLIM 的多边形填充没有 even-odd，所以画法是：先把
外轮廓填墨，再用 +BACKGROUND-INK+ 把五个挖空填掉 —— 那正是 SVG 里那条 path 的填充规则在做
的事（面板底色是白的，挖空填的也是白）。中心那一点在 SVG 里是单独一条 path（圆，中心
7.064,7.062、半径 1.129）。"
  (flet ((px (value) (+ x (* value (/ s 14))))
         (py (value) (+ y (* value (/ s 14)))))
    (flet ((polygon (points &optional ink)
             (eikonal.clim:draw-polygon*
              pane
              (loop for (cx cy) on (coerce points 'list) by #'cddr
                    collect (px cx)
                    collect (py cy))
              :filled t
              :ink ink)))
      (polygon (first +chat-think-icon+))
      (dolist (hole (rest +chat-think-icon+))
        (polygon hole eikonal.clim:+background-ink+))))
  (eikonal.clim:draw-circle* pane
                             (+ x (* s (/ 7.064 14)))
                             (+ y (* s (/ 7.062 14)))
                             (* s (/ 1.129 14))
                             :filled t))

(defun chat-draw-taiji-icon (pane x y s)
  "太极（黑白）—— `lisp-*` 那一族工具的那一档，画进以 (X, Y) 为左上角、边长 S 的方框。

这一颗**不是** dsh web 那套线稿里的（那套没有它）：它是本机 Lisp 工具自己的标记 —— Lisp
的笔。16×16 网格、中心 (8,8)、外圆半径 7.1、半圆半径 R/2、鱼眼半径 R/5。

方向是**定死的**：**左白右黑、黑鱼头在下**（用户 2026-12-08：「太极图应该是左白右黑，黑色
鱼头朝下」）。落到几何上就是「黑 = 右半边 ∪ 下半个小圆 − 上半个小圆」：下面那半个小圆是
黑鱼头（向左鼓进白的那半），上面那半个小圆归白鱼（它朝上鼓的那块是白鱼的头），于是那条 S
从顶点起沿上半个小圆的**右**弧收到圆心、再沿下半个小圆的**左**弧拐到低点。

四笔画成（一支笔没有第二层色，阴阳靠「填 / 挖」区分，与 CHAT-DRAW-THINK-ICON 的挖空同法）：

  1. 右半边填墨（外圆右半段 + 竖直直径）；
  2. 下半个小圆填墨（向左鼓出一块 = 黑鱼头）；上半个小圆再挖成底色（从右半边里咬掉一块，
     那块留给上头的白鱼）—— 这一步之后那条 S 就出来了；
  3. 外圆描一圈轮廓（左半边那道弧靠它）；
  4. 两只眼：黑鱼头里那只挖底色、白鱼头里那只填墨（阴中有阳、阳中有阴）。

鱼眼是 R/5，不是半个内圆（R/4）：26 px 的方框里 R/4 的鱼眼直径约 5.8 px、占了鱼头宽的一半，
看着比太极本身还抢眼（用户 2026-12-08：「里面的黑白两点可以更小一点」）。"
  (flet ((px (value) (+ x (* s (/ value 16))))
         (py (value) (+ y (* s (/ value 16)))))
    (let* ((cx (px 8))
           (cy (py 8))
           (outer (* s (/ 7.1 16)))
           (inner (/ outer 2))
           (eye (/ outer 5))
           (steps 16)
           (half '()))
      ;; 屏幕坐标系 y 向下：角度 -π/2 = 上，+π/2 = 下。外圆右半段采样完直接连回起点 ——
      ;; 那一笔回边就是竖直直径，半个圆面就闭合成形了。每点**先 push 横坐标再 push 纵
      ;; 坐标**，最后整体 NREVERSE（与 SPARKLE 那段同一个坑：别在中途反转）。
      (loop for i from 0 to steps
            for angle = (+ (- (/ pi 2)) (* pi (/ i steps)))
            do (push (+ cx (* outer (cos angle))) half)
               (push (+ cy (* outer (sin angle))) half))
      (eikonal.clim:draw-polygon* pane (nreverse half) :filled t)
      ;; 下半个小圆填墨：往下面那半个（本来是空的那边）鼓出去 —— 黑鱼头朝下。
      (eikonal.clim:draw-circle* pane cx (+ cy inner) inner :filled t)
      ;; 上半个小圆挖底色：从填墨的右半边里咬掉一块，那块归白鱼的头。
      (eikonal.clim:draw-circle* pane cx (- cy inner) inner
                                 :filled t
                                 :ink eikonal.clim:+background-ink+)
      ;; 外圆轮廓：空心的左半边就靠这道弧立住。
      (eikonal.clim:draw-circle* pane cx cy outer
                                 :filled nil
                                 :line-thickness (chat-icon-line-thickness))
      ;; 阴中有阳：黑鱼头（下半个）里的眼挖成底色。
      (eikonal.clim:draw-circle* pane cx (+ cy inner) eye
                                 :filled t
                                 :ink eikonal.clim:+background-ink+)
      ;; 阳中有阴：白鱼头（上半个）里的点是实心。
      (eikonal.clim:draw-circle* pane cx (- cy inner) eye :filled t))))


(defparameter +chat-whale-curves+
  ;; dsh web `RunningWhaleTail` 的静态 SVG path（viewBox 0 0 16 16）：
  ;; `M8.844 13.742` 后面 15 段 C。每段是 (起点 x y、两个控制点、终点)。
  '((8.844 13.742 8.967 12.328 8.450 10.400 8.450 9.650)
    (8.450 9.650 8.450 8.940 8.880 8.430 9.600 8.430)
    (9.600 8.430 11.285 8.430 12.106 8.281 12.685 8.104)
    (12.685 8.104 13.710 7.791 14.585 6.768 15.055 5.945)
    (15.055 5.945 15.137 5.803 14.990 5.641 14.829 5.671)
    (14.829 5.671 13.829 5.860 12.828 5.376 11.827 4.978)
    (11.827 4.978 10.659 4.514 9.491 4.707 8.935 4.876)
    (8.935 4.876 8.805 4.915 8.658 4.819 8.636 4.686)
    (8.636 4.686 8.468 3.643 7.405 2.615 5.498 2.238)
    (5.498 2.238 4.540 2.048 3.748 1.574 3.347 1.202)
    (3.347 1.202 3.252 1.113 3.088 1.125 3.030 1.242)
    (3.030 1.242 2.628 2.059 2.168 3.820 5.248 6.115)
    (5.248 6.115 5.820 6.494 6.310 6.785 6.574 7.637)
    (6.574 7.637 6.720 8.104 6.157 9.168 6.061 9.368)
    (6.061 9.368 5.157 11.270 5.089 12.190 4.926 13.742))
  "运行状态那只鲸鱼的 SVG 曲线（dsh web 的 RunningWhaleTail 静态回退）。")

(defun chat-whale-points (&optional (steps 6))
  "把 +CHAT-WHALE-CURVES+ 的 C 段按 STEPS 段采样成折线点表 ((X . Y) …)。"
  (let ((points '()))
    (dolist (curve +chat-whale-curves+)
      (destructuring-bind (x0 y0 c1x c1y c2x c2y x1 y1) curve
        (unless points (push (cons x0 y0) points))
        (loop for index from 1 to steps
              for time = (/ index (float steps))
              for complement = (- 1 time)
              do (push (cons (+ (* complement complement complement x0)
                                (* 3 complement complement time c1x)
                                (* 3 complement time time c2x)
                                (* time time time x1))
                             (+ (* complement complement complement y0)
                                (* 3 complement complement time c1y)
                                (* 3 complement time time c2y)
                                (* time time time y1)))
                       points))))
    (nreverse points)))

(defparameter +chat-whale-points+ (chat-whale-points))

(defun chat-draw-whale-icon (pane x y s)
  "dsh web 的运行鲸鱼：16 网格上的线稿，画进 (X,Y) 左上、边长 S 的方框。"
  (flet ((px (u) (+ x (* s (/ u 16))))
         (py (u) (+ y (* s (/ u 16)))))
    (loop for (a . rest) on +chat-whale-points+
          while rest
          for b = (first rest)
          do (eikonal.clim:draw-line* pane
                                      (px (car a)) (py (cdr a))
                                      (px (car b)) (py (cdr b))
                                      :line-thickness (chat-icon-line-thickness)))))

(defun chat-draw-whale-frame (pane x y s frame-index)
  "画运行鲸鱼的第 FRAME-INDEX 帧（0–59，超出就按一轮取模），画进 (X,Y) 左上、边长 S 的方框。

数据是 `CHAT-WHALE-FRAMES.LISP` 里那 46 个形状，经 `+CHAT-WHALE-TIMELINE+` 映射成 60 帧：
静止帧与 `CHAT-DRAW-WHALE-ICON` 那条静态路径逐点重合，别的帧是同一组 24 个弧长点上的形变。
帧号按 20 fps 走（见 `CHAT-STATUS.LISP` 的 `CHAT-WHALE-FRAME-INDEX`）。"
  (let* ((index (aref eikonal.editor.chat:+chat-whale-timeline+
                      (mod frame-index eikonal.editor.chat:+chat-whale-loop-frames+)))
         (points (aref eikonal.editor.chat:+chat-whale-frames+ index))
         (scale (/ s 16))
         (thickness (chat-icon-line-thickness)))
    (loop for i from 0 below (- (length points) 2) by 2
          do (eikonal.clim:draw-line* pane
                                      (+ x (* scale (aref points i)))
                                      (+ y (* scale (aref points (+ i 1))))
                                      (+ x (* scale (aref points (+ i 2))))
                                      (+ y (* scale (aref points (+ i 3))))
                                      :line-thickness thickness))))

(defun chat-draw-icon-object (object pane x y ascent)
  "画一个过程行图标对象；折叠行整行是淡色，图标也跟着淡（INK 见 CHAT-ICON-OBJECT）。"
  (let ((ink (eikonal.chat:chat-icon-ink object))
        (draw (lambda (stream)
                (chat-draw-category-icon stream
                                         (eikonal.chat:chat-icon-category object)
                                         x (+ (- y ascent)
                                              (chat-icon-baseline-drop))))))
    (if ink
        (eikonal.clim:with-drawing-options (pane :ink ink) (funcall draw pane))
        (funcall draw pane))))

(defun chat-draw-category-icon (pane category x y)
  "把 CATEGORY 那一档的图标画进 PANE 上以 (X, Y) 为左上角、+CHAT-ICON-BOX+ 见方的方框。

坐标按 16×16 网格给（每个分支上方注明来源 SVG）。认不出的档画 Sparkle —— 与 dsh web
的 `others` 一致。"
  (let ((s +chat-icon-box+)
        (thickness (chat-icon-line-thickness)))
    (flet ((gx (u) (+ x (* s (/ u 16))))       ; 网格横坐标
           (gy (u) (+ y (* s (/ u 16)))))      ; 网格纵坐标
      (case category
        ;; IconSearchOutline16：放大镜 —— 圆（中心 6.62,6.65 半径 5.27）+ 柄。
        (:search
         (eikonal.clim:draw-circle* pane (gx 6.62) (gy 6.65) (* s (/ 5.27 16))
                                    :filled nil :line-thickness thickness)
         (eikonal.clim:draw-line* pane (gx 11.7) (gy 12.4) (gx 15.3) (gy 15.85)
                                  :line-thickness thickness))

        ;; IconGlobeOutline14：子午线地球 —— 外圆（中心 7,7 半径 6.65，14 网格 → 16）
        ;; + 子午线（竖椭圆）+ 赤道那条横线。
        (:globe
         (eikonal.clim:draw-circle* pane (gx 8) (gy 8) (* s (/ 7.6 16))
                                    :filled nil :line-thickness thickness)
         (eikonal.clim:draw-ellipse* pane (gx 8) (gy 8)
                                     (* s (/ 1.9 16)) 0 0 (* s (/ 7.6 16))
                                     :filled nil :line-thickness thickness)
         (eikonal.clim:draw-line* pane (gx 0.4) (gy 8) (gx 15.6) (gy 8)
                                  :line-thickness thickness))

        ;; IconBrowseOutline16：文档框 —— 圆角矩形（1.41,0.55)–(14.59,15.45)）+ 两条横线
        ;; （正文的第一、二行）。
        (:browse
         (eikonal.clim.extensions:draw-rounded-rectangle*
          pane (gx 1.41) (gy 0.55) (gx 14.59) (gy 15.45)
          :radius 1.3 :filled nil :line-thickness thickness)
         (eikonal.clim:draw-line* pane (gx 4.76) (gy 5.45) (gx 11.24) (gy 5.45)
                                  :line-thickness thickness)
         (eikonal.clim:draw-line* pane (gx 4.76) (gy 8.5) (gx 9.41) (gy 8.5)
                                  :line-thickness thickness))

        ;; IconApiOutline14：终端 —— 圆角框（0.67,1.07)–(13.33,12.93)，14 网格 → 16）
        ;; + 框里的 `>`（两条线）+ `_`（一条线）。
        (:terminal
         (eikonal.clim.extensions:draw-rounded-rectangle*
          pane (gx 0.77) (gy 1.22) (gx 15.23) (gy 14.78)
          :radius 1.3 :filled nil :line-thickness thickness)
         (eikonal.clim:draw-line* pane (gx 3.92) (gy 5.03) (gx 5.94) (gy 7.09)
                                  :line-thickness thickness)
         (eikonal.clim:draw-line* pane (gx 5.94) (gy 7.09) (gx 3.92) (gy 9.09)
                                  :line-thickness thickness)
         (eikonal.clim:draw-line* pane (gx 7.96) (gy 9.07) (gx 10.56) (gy 9.07)
                                  :line-thickness thickness))

        ;; IconEditOutline16：铅笔 —— 笔杆（斜的四边形，轴向 (4.3,10.2)→(12.6,1.9)、
        ;; 半宽 1.6）+ 笔尖（两条线收到 (1.5,13)）+ 底下那条横线（7.55,14.1)→(15.54,14.1)。
        (:edit
         (eikonal.clim:draw-polygon* pane (list (gx 3.17) (gy 9.07)
                                                (gx 5.43) (gy 11.33)
                                                (gx 13.73) (gy 3.03)
                                                (gx 11.47) (gy 0.77))
                                     :filled nil :line-thickness thickness)
         (eikonal.clim:draw-line* pane (gx 3.17) (gy 9.07) (gx 1.5) (gy 13.0)
                                  :line-thickness thickness)
         (eikonal.clim:draw-line* pane (gx 5.43) (gy 11.33) (gx 1.5) (gy 13.0)
                                  :line-thickness thickness)
         (eikonal.clim:draw-line* pane (gx 7.55) (gy 14.1) (gx 15.54) (gy 14.1)
                                  :line-thickness thickness))

        ;; IconCodeOutline16：井号 —— 两条斜线 + 两条横线（控制点照 path 的极值）。
        (:code
         (eikonal.clim:draw-line* pane (gx 2.2) (gy 5.12) (gx 14.8) (gy 5.12)
                                  :line-thickness thickness)
         (eikonal.clim:draw-line* pane (gx 2.2) (gy 10.36) (gx 14.8) (gy 10.36)
                                  :line-thickness thickness)
         (eikonal.clim:draw-line* pane (gx 7.09) (gy 1.54) (gx 3.90) (gy 14.65)
                                  :line-thickness thickness)
         (eikonal.clim:draw-line* pane (gx 12.34) (gy 1.54) (gx 9.15) (gy 14.65)
                                  :line-thickness thickness))

        ;; IconChecklistOutline14：清单 —— 两个圆环（中心 3.36,3.61 / 3.36,10.34，
        ;; 外半径 2.56，14 网格 → 16）+ 右边两条短横。
        (:checklist
         (eikonal.clim:draw-circle* pane (gx 3.84) (gy 4.13) (* s (/ 2.93 16))
                                    :filled nil :line-thickness thickness)
         (eikonal.clim:draw-circle* pane (gx 3.84) (gy 11.81) (* s (/ 2.93 16))
                                    :filled nil :line-thickness thickness)
         (eikonal.clim:draw-line* pane (gx 8.32) (gy 4.13) (gx 15.23) (gy 4.13)
                                  :line-thickness thickness)
         (eikonal.clim:draw-line* pane (gx 8.32) (gy 11.81) (gx 15.23) (gy 11.81)
                                  :line-thickness thickness))

        ;; IconQuestionOutline14：问号 —— 外圆 + 圈里那个 `?`。
        ;; `?` 原来是 `DRAW-TEXT* "?"` 的字形：字号从 0.95 压到 0.55，墨迹仍占内圆直径
        ;; 八成（18 px 方框实测 12–13px / 内圆 15.6px，上下只剩 1.8px），看着就是「问号
        ;; 大了点，抵着圆圈上面」（用户 2026-12-17 报）。所以照别的图标一样画成线稿。
        ;; 2026-12-17 用户再报「问号几乎看不见了」：钩弧半径只有 1.75×1.6 网格（18px
        ;; 方框上约 4×3px），整枚 `?` 只有 38 个墨点；现在放大到占内圆一半宽：钩弧
        ;; 中心 8,6.55、半径 3.0×2.25（180°→-45°），收向圆心的弯柄竖直落到 y=9.2，
        ;; 底下一颗半径 1.05 的实心点（圆心 12.0）。含线宽墨迹落在 3.63..13.05 网格，
        ;; 18px 方框上离内圆上下各留约 2.8px，点顶上与柄底之间空开 1.1px 不粘连。
        (:question
         (eikonal.clim:draw-circle* pane (gx 8) (gy 8) (* s (/ 7.6 16))
                                    :filled nil :line-thickness thickness)
         (let ((hook (append
                      (loop for degrees from 180 downto -45 by 15
                            for radians = (* pi (/ degrees 180))
                            append (list (gx (+ 8 (* 3.0 (cos radians))))
                                         (gy (- 6.55 (* 2.25 (sin radians))))))
                      (list (gx 9.2) (gy 8.7)
                            (gx 8.5) (gy 8.95)
                            (gx 8.0) (gy 9.1)
                            (gx 8.0) (gy 9.2)))))
           (loop for (x1 y1 x2 y2) on hook by #'cddr
                 while x2
                 do (eikonal.clim:draw-line* pane x1 y1 x2 y2
                                              :line-thickness thickness)))
         (eikonal.clim:draw-circle* pane (gx 8) (gy 12.0) (* s (/ 1.05 16))
                                    :filled t))

        ;; 太极：`lisp-*` 那一族工具（本机 Lisp 工具的标记，见 CHAT-DRAW-TAIJI-ICON）。
        (:taiji (chat-draw-taiji-icon pane x y s))

        ;; IconThinkOutline14：思考 —— 一枚**交织的环结** + 中心一点。这个不是拿椭圆拼的近似：
        ;; 照 SVG 那条 path 拍平成多边形画（数据见 +CHAT-THINK-ICON+，画法见 CHAT-DRAW-THINK-ICON）。
        (:think (chat-draw-think-icon pane x y s))

        ;; RunningWhaleTail：运行状态的鲸鱼（dsh web 的静态 SVG 回退），路径数据见上。
        (:whale (chat-draw-whale-icon pane x y s))

        ;; IconSparkle16（以及 others）：两颗四角星 + 一颗小的 —— 控制点取自 path 的
        ;; Q 曲线（外径 5.2 / 3.0 / 1.7，内腰约外径的 0.13）。
        (t
         (chat-draw-sparkle pane (gx 6.1) (gy 8.3) (* s (/ 5.2 16)) :filled t)
         (chat-draw-sparkle pane (gx 11.9) (gy 4.0) (* s (/ 3.0 16)) :filled t)
         (chat-draw-sparkle pane (gx 12.5) (gy 11.6) (* s (/ 1.7 16)) :filled t))))))
