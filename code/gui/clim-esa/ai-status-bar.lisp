;;;; ai-status-bar.lisp --- 窗口顶上那条 AI 状态栏
;;;;
;;;; 原来这里是 CLIM 的菜单栏（Buffers / New buffer / …，见 BUFFER-SWITCH.LISP）。用户
;;;; 2026-10-22 要把它换成 AI 状态栏：身份（prompt 里给 AI 的人设）、模式（标准 / 极简；
;;;; 自开发回路里 2026-12-13 起显示「自开发模式」，不再画 `rdev` / `live`；2026-12-16
;;;; 起模式段可点击切换 标准模式 / 自开发模式）、
;;;; 权限模式（仅可查看 / 工作区内修改 / 完全权限；前面画 dsh web 的权限线稿）、
;;;; 正在跑的子代理、后台任务。模型名与思考强度不在这里画，留在窗口底部那条 info 行
;;;; （用户 2026-10-25）；回合状态也不在这里画，聊天面板底下那行已经写着「深度求索中，
;;;; 用时 N 秒」（用户 2026-10-26：顶上再写「运行中」是同一件事说两遍）。格局照 dsh web
;;;; 顶上那条：左边身份与模式，右边计数，中间留白。
;;;;
;;;; 编辑区展开时右边计数收起（用户 2026-10-23 / 2026-10-25）；**模式段仍然留着**，
;;;; 因为 2026-12-16 起它既是档位指示也是点击切换模式的入口，收起就点不到了。权限在
;;;; 两种布局里都画。
;;;;
;;;; 数据全部来自后端的 `CHAT-BACKEND-STATUS'（见 EIKONAL.CHAT.HARNESS）；后端给不出的
;;;; 项就不画，不猜。状态栏每秒重画一次（只在子代理 / 后台任务数变化时内容才会变）。

(cl:in-package #:eikonal.editor.base)

;; 后端状态与任务条都在 CHAT 那几个文件里（本文件之后加载）：这里只声明签名。
;; 顶栏与输入卡片上的任务条共用**同一份**状态缓存，一秒最多问后端一次
;; （见 CHAT-TASK-BAR 的 CHAT-BACKEND-STATUS-CACHED）。


(defparameter +ai-status-margin+ (design-px base:+space-4+)
  "状态栏左右两边的留白。")

(defparameter +ai-status-separator+ "  ·  "
  "状态栏里两项之间的分隔。")

(defparameter +ai-status-piece-gap+ (design-px base:+space-3+)
  "左右两组之间至少留多少像素。

编辑区展开时顶栏只有聊天列那么宽（560）；左边身份 + 权限占去大半之后，右边再画
「子代理 / 后台」就会压到左边的字上。留一道缝，装不下就让右边那组少画几项
（见 AI-STATUS-FIT-RIGHT-PIECES）。")

(defparameter +ai-status-icon-size+ +status-bar-icon-size+
  "权限图标方框的边长（像素）。

照 dsh web 的比例：那边权限选择器是 16 px 图标配 13 px 正文（约 1.23 倍），这里正文
22 pt，图标取 22。图标画在 16×16 网格上（与 CHAT-ICONS.LISP 那些线稿同一套坐标）。

2026-10-25 用户报「盾牌稍微小了点」：18 的时候墨迹只有 16 px，比汉字的身量小一号；
22 的墨迹约 20 px，与 dsh web 那个「14 px 图标 / 13 px 正文」的比例相当（图标略小于汉字，
但不再小一号）。

2026-12-05：值和定义搬到 GUI.LISP 的 +STATUS-BAR-ICON-SIZE+（那边也画 chrome 图标），
这里只留名字和来路。两份各写一个数会漂——底下那条 info 栏就一直停在 12，和顶上这条
对不上。")

(defparameter +ai-status-icon-gap+ (design-px base:+space-1+)
  "图标与后面文字之间的缝。")

(defparameter +ai-status-icon-drop+ (design-px 2)
  "图标相对行框中线往下挪多少像素。

`DRAW-TEXT* :ALIGN-Y :CENTER' 对的是**字面框**，汉字的墨迹中心比它低约 2 px（实测 22 pt
那一档：文字墨迹 y 14–35，中心 24.5；行框中心 23）。图标按行框中线摆就会显得偏高
（用户 2026-10-25 报「位置稍微高了一点」），所以往下补这一档。")

(defparameter +ai-status-hover-pad-x+ (design-px base:+space-1+)
  "悬停灰底比文字左右各宽多少像素。")
(defparameter +ai-status-hover-pad-y+ (design-px 2)
  "悬停灰底比文字上下各高多少像素。")
(defparameter +ai-status-hover-radius+ (design-px base:+radius-card+)
  "悬停灰底的圆角半径。")

(defstruct (ai-status-piece (:constructor make-ai-status-piece
                                 (text ink &key icon icon-presentation presentation)))
  "顶栏里的一项：文字、墨色，以及可选的行首图标。

ICON 给 `:READ-ONLY' / `:WORKSPACE-WRITE' / `:DANGER-FULL-ACCESS' 时画 dsh web 对应的
权限线稿（盾牌 + 里面那一笔）；NIL 就只画文字。"
  (text "" :read-only t)
  (ink eikonal.clim:+gray40+ :read-only t)
  (icon nil :read-only t)
  ;; When non-NIL, the ICON is recorded as this CLIM presentation type (the
  ;; permission shield opens its explanation on click).
  (icon-presentation nil :read-only t)
  ;; When non-NIL, the text is recorded as this CLIM presentation type; the
  ;; status bar uses it for the clickable persona label.
  (presentation nil :read-only t))

(defparameter +ai-status-text-style+
  *ui-text-style*
  "状态栏字体：界面文字那档比例无衬线（与底栏同一档，见 UI-SCALE.LISP）。")

(defclass ai-status-pane (eikonal.clim.esa.info-pane:info-pane)
  ((redisplaying-p :initform nil
                   :accessor ai-status-pane-redisplaying-p
                   :documentation "True while this pane is inside REDISPLAY-FRAME-PANE.

CLIM's incremental redisplay expects an updating output record to have at most
one child.  It adds that child *after* the displayer returns, so a nested
redisplay of the same pane during the displayer adds an inner child first and
the outer add then trips `(assert (zerop (output-record-count record)))` with
count = 1 (the 2026-12-11 AI-STATUS-PANE diagnostic).  Skipping the nested
redisplay is the only safe place to break the recursion: skipping the drawing
inside the displayer is too late, the inner updating-output record is already
being built."))
  (:default-initargs
   :height +ai-status-bar-height+
   :max-height +ai-status-bar-height+
   :min-height +ai-status-bar-height+
   :text-style +ai-status-text-style+
   :display-function 'display-ai-status
   :incremental-redisplay t
   ;; 和聊天面板底下那行 token 统计一样：常态不要灰底、不要边框，就是白底上的一行字
   ;; （用户 2026-10-22）；只有鼠标悬停的可点项才有中性灰圆角底（2026-12-21）。
   :background eikonal.clim:+white+))

(defvar *ai-status-draw-hover-p* nil
  "Direct-paint pass 是否要把悬停灰底画出来。

正常 REDISPLAY-FRAME-PANE 会录一份输出历史给 presentation 命中用；那一遍不能把
瞬时的悬停底色录进历史，否则下次 replay 会在鼠标移开后还留着灰块。只有
HANDLE-REPAINT / REPAINT-REGION 的直接像素路径把它绑成 T。")

(defmethod eikonal.clim:redisplay-frame-pane :around
    ((frame eikonal) (pane ai-status-pane) &key force-p)
  "Skip a re-entrant redisplay of the status bar (see REDISPLAYING-P).

The status bar is refreshed imperatively by the 1 s tick, by
REFRESH-CHAT-TRANSCRIPT and by persona changes.  If one of those lands while the
pane is already inside REDISPLAY-FRAME-PANE, CLIM's updating-output bookkeeping
breaks (`(ZEROP (OUTPUT-RECORD-COUNT RECORD))` = 1).  The outer pass will paint
the current state anyway, so dropping the nested pass loses nothing."
  (declare (ignore force-p))
  (if (ai-status-pane-redisplaying-p pane)
      nil
      (unwind-protect
           (progn
             (setf (ai-status-pane-redisplaying-p pane) t)
             (call-next-method))
        (setf (ai-status-pane-redisplaying-p pane) nil))))

(defmethod eikonal.clim:handle-repaint ((pane ai-status-pane) region)
  "顶栏直接画：悬停时不再回退到整条 output history 的 replay。"
  (declare (ignore region))
  (let ((*ai-status-draw-hover-p* t))
    (%info-pane-paint-directly pane)))

(defmethod eikonal.clim:repaint-region ((pane ai-status-pane) region)
  "Damage 队列的局域重画：顶栏只有一行，整条直接画最省。"
  (declare (ignore region))
  (let ((*ai-status-draw-hover-p* t))
    (%info-pane-paint-directly pane)))

;;; 顶栏的悬停灰底比 presentation 本体多一圈内边距。CLIM 的
;;; HIGHLIGHT-OUTPUT-RECORD 只把 presentation 自身的区域报成 damage，直接按那个
;;; 小区域重画会把灰底的圆角和内边距裁掉；移走时也可能留下边角残影。顶栏本来就要
;;; 整条直画，所以高亮状态一变就整条重画，既不用把瞬时灰底写进输出历史，也不会
;;; 让灰底只画一半。顺序依赖：SET-HIGHLIGHTED-PRESENTATION 必须先发布新的
;;; FRAME-HIGHLITED-PRESENTATION，再由这里重画。
(defun ai-status-hover-type-p (type)
  "TYPE 是不是顶栏要自绘灰底的 presentation 类型。"
  (member (eikonal.clim:presentation-type-name type)
          '(ai-status-identity ai-status-mode ai-status-permission)))

(defmethod eikonal.clim:highlight-output-record
    ((record eikonal.clim:standard-presentation) (stream ai-status-pane) state)
  "顶栏悬停项的高亮变化只重画整条，不往输出历史里写 CLIM 描边。"
  (declare (ignore state))
  (if (ai-status-hover-type-p (eikonal.clim:presentation-type record))
      (progn
        (eikonal.clim:repaint-sheet-region stream
                                           (eikonal.clim:sheet-region stream))
        nil)
      (call-next-method)))

;;; ---------------------------------------------------------------------------
;;; 数据
;;; ---------------------------------------------------------------------------

(defun ai-status-mode-label (mode self-dev action-space-mode)
  "顶栏那一段模式名；:STANDARD 档显示「标准模式」，SELF-DEV 时显示「自开发模式」。

2026-12-13 用户要求：自开发回路（`runtime-dev` / `runtime-dev-lite`）里顶栏写
「自开发模式」，不再画动作空间短标签 `rdev` / `rdev-l`，也不再画 `live`。"
  (cond
    ((eq action-space-mode :standard) "标准模式")
    (self-dev "自开发模式")
    ((eq mode :minimal) "极简模式")
    (t "标准模式")))

(defun ai-status-permission-label (mode)
  "权限模式的中文标签；没有这一项（极简档 / 后端不报）或不认识的值给 NIL。

三个名字照 dsh web 权限选择器里的中文：仅可查看 / 工作区内修改 / 完全权限。后端不报就
不画 —— 不猜一个当前并不成立的权限。"
  (case mode
    (:read-only "仅可查看")
    (:workspace-write "工作区内修改")
    (:danger-full-access "完全权限")
    (t nil)))

;;; 2026-12-13：`AI-STATUS-ACTION-SPACE-PIECE` 与 `AI-STATUS-LIVE-WRITE-PIECE`
;;; 已删（它们原本就没被调用；顶栏改走 AI-STATUS-SEGMENT-VALUE）。动作空间短标签
;;; 只在非自开发档保留，`live` 标签不再画。

(defun ai-status-permission-piece (data)
  "顶栏里那一项：dsh web 的权限线稿 + 中文标签；没有权限模式时给 NIL。

用户 2026-10-25 说文字前面不用写「权限」两个字，图标本身就说明这一项是什么。图标跟着
模式走：仅可查看是盾牌里一个勾，工作区内修改是盾牌里两行字加一支铅笔，完全权限是盾牌
里一个感叹号（与 dsh web 的 PermissionIcon* 三张图一一对应）。"
  (let* ((mode (getf data :permission))
         (label (ai-status-permission-label mode)))
    (and label
         (make-ai-status-piece label eikonal.clim:+gray40+
                               :icon mode
                               :icon-presentation 'ai-status-permission))))

(defun ai-status-data (frame)
  "状态栏要显示的那份数据；没有会话时给一份默认身份，别让顶栏空着。

只收顶栏真会画的那几项：身份、模式（自开发时显示「自开发模式」）、动作空间（仅非自
开发档）、权限、目标 / 计划 / 待办、子代理、后台。`live` 自 2026-12-13 起不再画，后
端字段仍留在状态里给别的消费者。
回合状态不收 —— 顶上不画
「运行中」（用户 2026-10-26），那件事归聊天面板底下那行「深度求索中」；模型名同理，
归窗口底下那条 info 行。"
  (let ((session (frame-chat-session frame)))
    (if session
        ;; PEEK: this runs inside the pane's display function, so it must not
        ;; query the backend (tens of ms, and a re-entrant callback can land in
        ;; CLIM's updating-output bookkeeping).  REFRESH-AI-STATUS-BAR fills the
        ;; cache before redisplay; a missing cache just paints the default.
        (let ((status (%chat-call "CHAT-BACKEND-STATUS-CACHED" frame :peek t)))
          (list :identity (or (getf status :identity) "助手")
                :mode (getf status :mode)
                :self-dev (getf status :self-dev)
                :action-space (getf status :action-space)
                :action-space-mode (getf status :action-space-mode)
                :permission (getf status :permission)
                :subagents (getf status :subagents)
                :jobs (getf status :jobs)
                :goal (getf status :goal)
                :plan (getf status :plan)
                :todos (getf status :todos)))
        ;; 新 frame / 布局早期还没有会话：先给默认身份，别让顶栏空着。
        (list :identity "助手" :mode :standard :self-dev nil
              :action-space-mode nil))))

;;; ---------------------------------------------------------------------------
;;; 画
;;; ---------------------------------------------------------------------------

(defun ai-status-text-width (pane text)
  (or (with-noted-errors () (eikonal.clim:stream-string-width pane text))
      (* (length text) (round (* 0.5 *font-size*)))))

(defun ai-status-draw-shield (pane x y size ink)
  "画 dsh web 权限图标共用的盾牌外轮廓，画进 (X, Y) 左上、边长 SIZE 的方框。

坐标是 SVG 的 16×16 网格（`PermissionIcon*` 三张图的外轮廓相同）。原图那条 path 是一圈
**有厚度的填充带**（外缘走一圈再沿内缘回来）；这里用同样粗细的描边画它的外缘，18 px 上
看不出差别，也不用把那条自交 path 拆成内外两圈。"
  (let ((thickness (max 1 (* size (/ 1.15 16)))))
    (flet ((gx (u) (+ x (* size (/ u 16))))
           (gy (u) (+ y (* size (/ u 16)))))
      (eikonal.clim:draw-polygon*
       pane
       (loop for (cx cy) in '((2.00 4.20) (2.05 3.55) (2.35 3.20)
                              (6.40 1.70) (8.00 1.55) (9.60 1.70)
                              (13.65 3.20) (13.95 3.55) (14.00 4.20)
                              (14.00 6.90) (8.00 14.50) (2.00 6.90))
             collect (gx cx)
             collect (gy cy))
       :filled nil :closed t :line-thickness thickness :ink ink))))

(defun ai-status-draw-permission-icon (pane x y size ink mode)
  "画 dsh web 的权限线稿：盾牌 + 模式里面那一笔，画进 (X, Y) 左上、边长 SIZE 的方框。

三张图与 dsh web 的 `PermissionIconReadOnlyRegular' /
`PermissionIconWorkspaceWriteRegular' / `PermissionIconFullAccessRegular' 对应：

- `:READ-ONLY'      盾牌里一个勾；
- `:WORKSPACE-WRITE' 盾牌里两行字 + 右下角一支铅笔；
- `:DANGER-FULL-ACCESS' 盾牌里一个感叹号。

其余值什么都不画（图标与标签都由调用方按模式挑，走到这里说明模式不认识）。"
  (let ((thickness (max 1 (* size (/ 1.15 16)))))
    (flet ((gx (u) (+ x (* size (/ u 16))))
           (gy (u) (+ y (* size (/ u 16)))))
      (ai-status-draw-shield pane x y size ink)
      (case mode
        (:read-only
         ;; M5.08545 8.13775 L7.18455 10.2368 L11.5148 5.61194（原图带一点圆角）
         (eikonal.clim:draw-line* pane (gx 5.09) (gy 8.14)
                                  (gx 7.18) (gy 10.24)
                                  :line-thickness (* thickness 1.15) :ink ink)
         (eikonal.clim:draw-line* pane (gx 7.18) (gy 10.24)
                                  (gx 11.51) (gy 5.61)
                                  :line-thickness (* thickness 1.15) :ink ink))
        (:workspace-write
         ;; 两行「字」
         (eikonal.clim:draw-line* pane (gx 5.26) (gy 6.60)
                                  (gx 10.74) (gy 6.60)
                                  :line-thickness thickness :ink ink)
         (eikonal.clim:draw-line* pane (gx 5.26) (gy 9.87)
                                  (gx 8.33) (gy 9.87)
                                  :line-thickness thickness :ink ink)
         ;; 右下角那支斜着的铅笔：笔身、笔尖、笔尾横线
         (eikonal.clim:draw-line* pane (gx 10.03) (gy 13.22)
                                  (gx 14.78) (gy 8.64)
                                  :line-thickness (* thickness 1.8) :ink ink)
         (eikonal.clim:draw-polygon*
          pane
          (list (gx 9.45) (gy 13.75)
                (gx 10.45) (gy 13.32)
                (gx 9.86) (gy 12.72))
          :filled t :ink ink)
         (eikonal.clim:draw-line* pane (gx 12.65) (gy 12.60)
                                  (gx 15.27) (gy 12.55)
                                  :line-thickness thickness :ink ink))
        (:danger-full-access
         ;; M8 4.39209 V9.89209 与 M8 10.8081 V11.8081
         (eikonal.clim:draw-line* pane (gx 8) (gy 4.39)
                                  (gx 8) (gy 9.89)
                                  :line-thickness thickness :ink ink)
         (eikonal.clim:draw-line* pane (gx 8) (gy 10.81)
                                  (gx 8) (gy 11.81)
                                  :line-thickness thickness :ink ink))
        (t nil)))))

(defun ai-status-piece-width (pane piece)
  "一项占多宽：图标（有的话）+ 缝 + 文字。"
  (+ (if (ai-status-piece-icon piece)
         (+ (ui-ai-status-icon-size) (ui-ai-status-icon-gap))
         0)
     (ai-status-text-width pane (ai-status-piece-text piece))))

(defun ai-status-pieces-width (pane pieces)
  (let ((separator-width (ai-status-text-width pane (ui-ai-status-separator))))
    (+ (loop for piece in pieces
             sum (ai-status-piece-width pane piece))
       (* (max 0 (1- (length pieces))) separator-width))))

(defun ai-status-muted-ink (fallback)
  "顶栏次要文字/分隔线：优先主题的 `shadow' face。"
  (or (with-noted-errors () (eikonal.theme:face-ink :shadow :foreground nil))
      fallback))

(defun ai-status-hover-record (frame pane)
  "当前这条顶栏上被 CLIM 高亮的可点项；不是它自己的 presentation 就给 NIL。"
  (let* ((highl (and (typep frame 'eikonal)
                     (eikonal.clim:frame-highlighted-presentation frame))))
    (when (and highl (eq (cdr highl) pane))
      (let* ((record (car highl))
             (type (and (typep record 'eikonal.clim:standard-presentation)
                        (eikonal.clim:presentation-type record))))
        (when (and type (ai-status-hover-type-p type))
          record)))))

(defun ai-status-hover-ink ()
  "悬停底色：复用主题的中性灰（和选择卡徽标同档），深浅主题都不突兀。"
  (or (with-noted-errors () (eikonal.theme:face-ink :choice-badge :background nil))
      (eikonal.clim:make-gray-color 0.95)))

(defun ai-status-draw-hover (pane record)
  "在 RECORD 的 bounds 后面铺一块圆角灰底；文字由后面的绘制盖上去。"
  (when record
    (multiple-value-bind (x1 y1 x2 y2)
        (eikonal.clim:bounding-rectangle* record)
      (let* ((pane-width (eikonal.clim:bounding-rectangle-width pane))
             (pane-height (eikonal.clim:bounding-rectangle-height pane))
             (left (max 0 (- x1 +ai-status-hover-pad-x+)))
             (top (max 0 (- y1 +ai-status-hover-pad-y+)))
             (right (min pane-width (+ x2 +ai-status-hover-pad-x+)))
             (bottom (min pane-height (+ y2 +ai-status-hover-pad-y+)))
             (width (- right left))
             (height (- bottom top)))
        (when (and (plusp width) (plusp height))
          (eikonal.clim.extensions:draw-rounded-rectangle*
           pane left top right bottom
           :radius (max 0 (min +ai-status-hover-radius+
                               (floor (min width height) 2)))
           :filled t
           :ink (ai-status-hover-ink)))))))

(defun ai-status-draw-pieces (pane pieces x y)
  "从 X 起横着画 PIECES（AI-STATUS-PIECE），项之间画灰色分隔。"
  (let ((separator-width (ai-status-text-width pane (ui-ai-status-separator))))
    (loop for piece in pieces
          for first = t then nil
          do (unless first
               (eikonal.clim:draw-text* pane (ui-ai-status-separator) x y
                                        :align-y :center
                                        :ink (ai-status-muted-ink eikonal.clim:+gray75+))
               (incf x separator-width))
             (when (ai-status-piece-icon piece)
               (let ((icon-x x)
                     (icon-y (+ (- y (floor (ui-ai-status-icon-size) 2))
                                +ai-status-icon-drop+))
                     (size (ui-ai-status-icon-size))
                     (ink (ai-status-piece-ink piece))
                     (mode (ai-status-piece-icon piece))
                     (presentation (ai-status-piece-icon-presentation piece)))
                 (if (and presentation
                          (eikonal.clim:output-recording-stream-p pane)
                          (eikonal.clim:stream-recording-p pane))
                     (eikonal.clim:with-output-as-presentation
                         (pane mode presentation :single-box t)
                       (ai-status-draw-permission-icon
                        pane icon-x icon-y size ink mode))
                     (ai-status-draw-permission-icon
                      pane icon-x icon-y size ink mode)))
               (incf x (+ (ui-ai-status-icon-size) (ui-ai-status-icon-gap))))
             (ai-status-draw-piece-text pane piece x y)
             (incf x (ai-status-text-width pane
                                           (ai-status-piece-text piece))))))

(defun ai-status-draw-piece-text (pane piece x y)
  "Draw PIECE's text, recording it as a presentation when the piece asks for one."
  (let ((presentation (ai-status-piece-presentation piece)))
    (if (and presentation
             (eikonal.clim:output-recording-stream-p pane)
             (eikonal.clim:stream-recording-p pane))
        (eikonal.clim:with-output-as-presentation
            (pane (ai-status-piece-text piece) presentation :single-box t)
          (eikonal.clim:draw-text* pane (ai-status-piece-text piece) x y
                                   :align-y :center
                                   :ink (ai-status-piece-ink piece)))
        (eikonal.clim:draw-text* pane (ai-status-piece-text piece) x y
                                 :align-y :center
                                 :ink (ai-status-piece-ink piece)))))

(defun ai-status-fit-right-pieces (pane left right width)
  "把右组 RIGHT 右对齐到 WIDTH，必要时从**末尾**丢项，给左组 LEFT 让位。

返回 (VALUES 缩过的 RIGHT 起点)。编辑区展开时顶栏只有 560 宽，左边「身份 · 权限」已经
占去大半，右边再画「子代理 / 后台」就会压在左边的字上。取舍是刻意的：权限是用户
2026-10-25 要随时看到的那一项，计数是锦上添花，所以先丢「后台」，再丢「子代理」——
丢到能装下为止；一项都装不下就干脆不画右组，左组照旧。"
  (let ((left-width (ai-status-pieces-width pane left))
        (pieces right)
        (start nil))
    (loop
      (setf start (max (+ (ui-ai-status-margin) 40)
                       (- width (ui-ai-status-margin)
                          (ai-status-pieces-width pane pieces))))
      (when (or (null pieces)
                (>= start (+ (ui-ai-status-margin) left-width
                             (ui-ai-status-piece-gap))))
        (return (values pieces start)))
      (setf pieces (butlast pieces)))))

(defgeneric ai-status-segment-value (key data)
  (:documentation "一个 AI 顶栏段的 (values TEXT INK WIDTH-HINT)；TEXT 为 NIL 表示不画。")
  (:method ((key (eql :identity)) data)
    (values (getf data :identity) eikonal.clim:+gray20+ nil))
  (:method ((key (eql :mode)) data)
    (values (ai-status-mode-label (getf data :mode) (getf data :self-dev)
                                  (getf data :action-space-mode))
            eikonal.clim:+gray40+ nil))
  (:method ((key (eql :action)) data)
    ;; 自开发档的动作空间短标签（rdev / rdev-l）不画：那一段已由 :mode 的
    ;; 「自开发模式」承担。:standard 的动作标签也不画：那一段已经是模式名
    ;; 「标准模式」本身。其余档位（read / act / rread / …）仍保留英文短标签。
    (values (and (not (getf data :self-dev))
                 (not (eq (getf data :action-space-mode) :standard))
                 (getf data :action-space))
            eikonal.clim:+gray40+ nil))
  ;; 2026-12-13：`:live` 段已删，用户不再要 `live` 标签。
  (:method ((key (eql :live)) data)
    (declare (ignore data))
    (values nil eikonal.clim:+gray40+ nil))
  (:method ((key (eql :permission)) data)
    (values (ai-status-permission-label (getf data :permission))
            eikonal.clim:+gray40+ nil))
  (:method ((key (eql :plan)) data)
    (let ((plan (getf data :plan)))
      (values (and plan (or (getf plan :active) (getf plan :pending))
                   (if (getf plan :pending) "计划…" "计划"))
              eikonal.clim:+blue+ nil)))
  (:method ((key (eql :goal)) data)
    (let ((goal (getf data :goal)))
      (values (and goal (not (eq (getf goal :phase) :complete))
                   (case (getf goal :phase)
                     (:active "目标") (:paused "目标·暂停") (:blocked "目标·受阻")
                     (t "目标")))
              eikonal.clim:+gray40+ nil)))
  (:method ((key (eql :todos)) data)
    (let ((todos (getf data :todos)))
      (when (and todos (plusp (length todos)))
        (let ((done (count :completed todos
                           :key (lambda (todo) (getf todo :status)))))
          (values (format nil "待办 ~d/~d" done (length todos))
                  eikonal.clim:+gray40+ nil)))))
  (:method ((key (eql :subagents)) data)
    (let ((count (getf data :subagents)))
      (values (and count (plusp count) (format nil "子代理 ~d" count))
              eikonal.clim:+gray40+ nil)))
  (:method ((key (eql :jobs)) data)
    (let ((count (getf data :jobs)))
      (values (and count (plusp count) (format nil "后台 ~d" count))
              eikonal.clim:+gray40+ nil))))

(defun ai-status-piece-for-segment (key data)
  "按 KEY 的多个值建一个 piece；TEXT 为 NIL 时 NIL。"
  (multiple-value-bind (text ink) (ai-status-segment-value key data)
    (when text
      (make-ai-status-piece
       text ink
       :icon (and (eq key :permission) (getf data :permission))
       :presentation (case key
                       (:identity 'ai-status-identity)
                       (:mode 'ai-status-mode))))))

(defun ai-status-left-pieces (data editor-open)
  "顶栏左组：按 :AI-STATUS-SEGMENTS 过滤身份/模式/动作空间/权限。

模式段始终保留：它现在是可点击的模式选择入口（标准模式 / 自开发模式），编辑区
展开时收起它就点不到了。动作空间段在自开发档与 :standard 返回 NIL（见
AI-STATUS-SEGMENT-VALUE），其余档位照画英文短标签。"
  (declare (ignore editor-open))
  (let ((segments (ui-ai-status-segments)))
    (loop for key in '(:identity :mode :action :permission)
          when (member key segments)
            append (let ((piece (ai-status-piece-for-segment key data)))
                     (when piece (list piece))))))

(defun ai-status-right-pieces (data)
  "顶栏右组：按 :AI-STATUS-SEGMENTS 的默认右组顺序建段。"
  (let ((segments (ui-ai-status-segments)))
    (loop for key in '(:plan :goal :todos :subagents :jobs)
          when (member key segments)
            append (let ((piece (ai-status-piece-for-segment key data)))
                     (when piece (list piece))))))

(defun display-ai-status (frame pane)
  "把状态栏画出来。左边身份 / 模式 / 动作空间 / 权限，右边子代理 / 后台。

自开发档（`runtime-dev` / `runtime-dev-lite`）左边是「身份 · 自开发模式 · 权限」：
动作空间短标签 rdev / rdev-l 收进「自开发模式」，`live` 标签自 2026-12-13 起不再画；
标准档（:standard）显示「标准模式」且不画 std 短标签。**编辑区展开时模式段仍保留**，
因为它是点击切换模式的入口（2026-12-16）；右边计数仍收起。顶栏不重复底部 info 的
模型/思考强度。权限那一段在两种布局里都画（用户 2026-10-25 要在顶上看到它）。运行
状态在哪种布局里都不画：面板底下那行已经写着「深度求索中，用时 N 秒」
（用户 2026-10-26）。"
  (let* ((width (with-noted-errors () (round (eikonal.clim:bounding-rectangle-width pane))))
         (height (with-noted-errors () (round (eikonal.clim:bounding-rectangle-height pane))))
         (width (or width 800))
         ;; 窗格比实际窗口宽时（离屏抓图 / 窗口管理器给的实际尺寸比布局常量小），
         ;; 右边那一组按**实际窗口**的右缘对齐，别画到窗口外面去。
         (width (min width
                     (or (with-noted-errors () (nth-value 0 (frame-window-dimensions frame)))
                         width)))
         (height (or height +ai-status-bar-height+))
         (y (floor height 2))
         (data (ai-status-data frame))
         (editor-open (frame-editor-visible-p frame))
         (hover (and *ai-status-draw-hover-p*
                     (ai-status-hover-record frame pane)))
         ;; 顶栏只写身份/模式/动作空间/live/权限/子代理/后台：模型名与思考强度留在
         ;; 窗口底部那条 info 行，回合状态留在面板底下那行。
         (left (when data (ai-status-left-pieces data editor-open)))
         (right (when data
                  (ai-status-right-pieces data))))
    (cond
      ((null data)
       (eikonal.clim:draw-text* pane "没有会话" (ui-ai-status-margin) y
                                :align-y :center
                                :ink (ai-status-muted-ink eikonal.clim:+gray60+)))
      (t
       (multiple-value-bind (right right-start)
           (ai-status-fit-right-pieces pane left right width)
         (when hover
           (ai-status-draw-hover pane hover))
         (ai-status-draw-pieces pane left (ui-ai-status-margin) y)
         (when right
           (ai-status-draw-pieces pane right right-start y)))))))

;;; ---------------------------------------------------------------------------
;;; 刷新
;;; ---------------------------------------------------------------------------

(defclass ai-status-tick-event (eikonal.clim:timer-event) ())

(defun schedule-ai-status-tick (frame)
  (with-noted-errors ()
    (eikonal.clim.extensions:schedule-event
     (eikonal.clim:frame-top-level-sheet frame)
     (make-instance 'ai-status-tick-event
                    :sheet (eikonal.clim:frame-top-level-sheet frame))
     1.0)))

(defvar *ai-status-last-keys* (make-hash-table :test #'eq :weakness :key)
  "FRAME -> 上次真正画状态栏时的内容键（数据 + 编辑区显隐 + 宽高）。

状态栏是 INFO-PANE，不是 document surface：它没有内容指纹，`REDISPLAY-FRAME-PANE`
一次就要重画整条（2000 条会话实测 ~65ms）。跟底追加/流式刷新时顶栏的身份/模式/
权限/目标/待办根本没变，这一笔是白画。键一致就跳过重画；主题/缩放走的是
`REDISPLAY-FRAME-PANES :FORCE-P T`，不受这里影响。")

(defun refresh-ai-status-bar (frame)
  "立即重画状态栏（切换会话、回合状态变化时用），顺带同步输入卡片上的任务条。

顶栏那一遍已经把后端状态读进缓存（AI-STATUS-DATA → CHAT-BACKEND-STATUS-CACHED），
所以任务条这一遍只用缓存：内容变了才重画卡片（见 REFRESH-CHAT-TASK-BAR）。"
  ;; Fill the status cache *outside* the display function; AI-STATUS-DATA peeks
  ;; only.  No FORCE: the cache TTL keeps the 1 s tick from hammering the backend.
  (with-noted-errors () (%chat-call "CHAT-BACKEND-STATUS-CACHED" frame))
  (let ((bar (and (typep frame 'eikonal) (frame-ai-status-bar frame))))
    (when (and bar (eikonal.clim:sheet-grafted-p bar))
      ; swallow-ok: AI 状态栏只做展示；缺元数据时显示为空/默认值
      (let ((key (list (ignore-errors (ai-status-data frame))
                       ; swallow-ok: AI 状态栏只做展示；缺元数据时显示为空/默认值
                       (ignore-errors (frame-editor-visible-p frame))
                       ; swallow-ok: AI 状态栏只做展示；缺元数据时显示为空/默认值
                       (ignore-errors (round (eikonal.clim:bounding-rectangle-width bar)))
                       ; swallow-ok: AI 状态栏只做展示；缺元数据时显示为空/默认值
                       (ignore-errors (round (eikonal.clim:bounding-rectangle-height bar))))))
        (unless (equal key (gethash frame *ai-status-last-keys*))
          (setf (gethash frame *ai-status-last-keys*) key)
          (eikonal.clim:redisplay-frame-pane frame bar)))))
  (with-noted-errors () (%chat-call "REFRESH-CHAT-TASK-BAR" frame)))

(defmethod eikonal.clim:handle-event ((sheet eikonal.clim:sheet)
                                      (event ai-status-tick-event))
  (declare (ignore event))
  (let ((frame (with-noted-errors () (eikonal.clim:pane-frame sheet))))
    (when (typep frame 'eikonal)
      (refresh-ai-status-bar frame)
      (schedule-ai-status-tick frame))))

;; 由 BUFFER-SWITCH 的 ENABLE-FRAME :after 统一调用：同一个特殊化上只能有一个
;; `:after` 方法，各模块各写一个会互相覆盖。

;;; ---------------------------------------------------------------------------
;;; 身份：顶栏可点击选取（用户 2026-11-27）
;;; ---------------------------------------------------------------------------
;;;
;;; 身份原来只是文字；用户要能直接点它选身份。菜单用 CLIM 的 MENU-CHOOSE，
;;; 选完立刻落盘并刷新顶栏（下一回合生效，与 M-x chat-persona 同一条路径）。

(eikonal.clim:define-presentation-type ai-status-identity () :inherit-from t)
(eikonal.clim:define-presentation-type ai-status-mode () :inherit-from t)
(eikonal.clim:define-presentation-type ai-status-errors () :inherit-from t)
(eikonal.clim:define-presentation-type ai-status-permission () :inherit-from t)

(eikonal.editor.base:define-internal-command (com-ai-status-show-error-inbox
                                               :name "Show error inbox from the status bar"
                                               :command-table global-table) ()
  "Click handler for the status bar error count."
  (help-show-topic '(:error-inbox)))

(eikonal.clim:define-presentation-to-command-translator
    ai-status-errors->show-inbox
    (ai-status-errors com-ai-status-show-error-inbox global-table
     :gesture :select
     :priority 1)
    (object)
  nil)

;;; 权限图标：点一下说明当前权限档（只读信息；档位由 dsh 后端配置）。

(eikonal.editor.base:define-internal-command (com-ai-status-permission-info
                                               :name "Explain permission mode from the status bar"
                                               :command-table global-table)
    ((object t))
  "Click handler for the permission shield: report the mode and where it comes from."
  (declare (ignore object))
  (let ((mode (getf (ai-status-data eikonal.clim:*application-frame*) :permission)))
    (display-message
     "权限：~a（由 dsh 后端配置，M-x 不能改）"
     (or (ai-status-permission-label mode) "未知"))))

(eikonal.clim:define-presentation-to-command-translator
    ai-status-permission->info
    (ai-status-permission com-ai-status-permission-info global-table
     :gesture :select
     :priority 1)
    (object)
  nil)

(defun ai-status-persona-menu-items ()
  "身份菜单项（无 overlay rack 时的旧菜单回退）：auto 加全部登记身份。"
  (cons (list "auto（按页面）" :value :auto)
        (loop for name in (rest (eikonal.chat:chat-persona-names))
              for key = (eikonal.chat:chat-persona-from-name name)
              when (eikonal.chat:chat-persona-p key)
                collect (list (or (eikonal.chat:chat-persona-label key) name)
                              :value key))))

(defun chat-persona-choice-items (session)
  "身份选择卡的条目：全部登记身份；当前项带 :CURRENT-P。
用户 2026-12-15：身份卡片里去掉了 auto 项，只列身份本身。"
  (let ((current (eikonal.chat:chat-session-persona session)))
    (loop for name in (rest (eikonal.chat:chat-persona-names))
          for key = (eikonal.chat:chat-persona-from-name name)
          when (eikonal.chat:chat-persona-p key)
            collect (list :label (or (eikonal.chat:chat-persona-label key)
                                     name)
                          :value key
                          :description
                          (or (eikonal.chat:chat-persona-summary key)
                              "")
                          :current-p (eq current key)))))

(defun chat-persona-choice-default-index (items)
  (or (position-if #'chooser-item-current-p items) 0))

(defun choose-chat-persona (frame)
  "打开身份选择卡；选完写回会话并刷新顶栏。没有 overlay rack 时返回 NIL。

顶栏身份标签和 M-x chat-persona 共用这一条路径。身份仍写回
`CHAT-SESSION-PERSONA` 并调用 `CHAT-STORE-NOTE-CHANGE`；下一回合生效。
"
  (let ((session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (if (null session)
        (progn
          (display-message "还没有对话：C-M-O 先打开一个目录或文件")
          nil)
        (let* ((items (chat-persona-choice-items session))
               (index (chat-persona-choice-default-index items)))
          (choose-from-list
          items
          :eyebrow "身份"
          :title "选择对话身份"
          :default-index index
          ;; 用户 2026-12-25：身份卡点条目就直接确认，不用再按 Enter。
          :click-confirms t
          ;; 从顶栏点身份打开：贴在顶栏下面、从左侧对齐，不要默认的窗口底部居中。
          :anchor (frame-ai-status-bar frame)
          :anchor-align :left
          :anchor-gap 6
          :callback
           (lambda (value cancelled)
             (unless cancelled
               (setf (eikonal.chat:chat-session-persona session) value)
               (eikonal.chat:chat-store-note-change session)
               (refresh-ai-status-bar frame)
               (display-message
                "身份：~a（下一回合生效）"
                (if value
                    (eikonal.chat:chat-persona-label value)
                    "auto（按页面）")))))))))

(defun ai-status-choose-persona (frame)
  "Open the persona chooser for FRAME's chat session and apply the choice."
  (let* ((session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (cond
      ((null session)
       (display-message "还没有对话：C-M-O 先打开一个目录或文件"))
      (t
       (or (choose-chat-persona frame)
           (let* ((current (eikonal.chat:chat-session-persona session))
                  (default (or current :auto))
                  (choice (eikonal.clim:menu-choose
                           (ai-status-persona-menu-items)
                           :associated-window (eikonal.clim:frame-top-level-sheet frame)
                           :label "身份"
                           :default-item default)))
             (when choice
               (let ((key (if (eq choice :auto) nil choice)))
                 (setf (eikonal.chat:chat-session-persona session) key)
                 (eikonal.chat:chat-store-note-change session)
                 (refresh-ai-status-bar frame)
                 (display-message
                  "身份：~a（下一回合生效）"
                  (if key
                      (eikonal.chat:chat-persona-label key)
                      "auto（按页面）"))))))))))

(eikonal.editor.base:define-internal-command (com-ai-status-choose-persona
                                              :name "Choose persona from the status bar"
                                              :command-table global-table) ()
  "Click handler for the identity label: choose the chat persona from a menu."
  (ai-status-choose-persona eikonal.clim:*application-frame*))

(eikonal.clim:define-presentation-to-command-translator
    ai-status-identity->choose-persona
    (ai-status-identity com-ai-status-choose-persona global-table
     :gesture :select
     :priority 1)
    (object)
  nil)

;;; ---------------------------------------------------------------------------
;;; 模式：顶栏可点击选取（2026-12-16）
;;; ---------------------------------------------------------------------------
;;;
;;; 顶栏模式段以前只是文字。用户要能点它切「标准模式 / 自开发模式」；标准模式
;;; 仍给 Lisp 工具（lisp-inspect/eval/load/source），但按日常工作而不是自开发
;;; 验收来定 prompt。选择卡与身份卡同一条路径；切换本身走后端的
;;; `CHAT-BACKEND-SET-ACTION-SPACE`，立即改当前 agent，下一回合生效。

(defun ai-status-mode-choices ()
  "顶栏模式选择卡的三个条目：(关键字 标签 说明)。"
  '((:standard "标准模式"
      "日常工作：编辑、文件、shell、检索；保留 lisp-inspect/eval/load/source")
    (:runtime-dev "自开发模式"
      "Eikonal 开发：完整平台工具面（含 run-test/run-probe/bug/repair-verify）")
    (:runtime-dev-lite "自开发模式（精简）"
      "自开发常用工具；不挂 run-test/run-probe/bug/repair-verify")))

(defun ai-status-mode-display-name (mode)
  (second (assoc mode (ai-status-mode-choices))))

(defun ai-status-mode-items (current)
  (loop for (value label description) in (ai-status-mode-choices)
        collect (list :label label
                      :value value
                      :description description
                      :current-p (eq current value))))

(defun ai-status-choose-mode (frame)
  "让 FRAME 的当前聊天切动作空间模式（标准 / 自开发）。

先走选择卡；没有 overlay rack 时退回 CLIM 的 MENU-CHOOSE。切换立即作用于
后端与当前活着的 agent；顶栏缓存清掉后重画。"
  (let* ((session (and (typep frame 'eikonal) (frame-chat-session frame)))
         (backend (and session (eikonal.chat:chat-session-backend session))))
    (cond
      ((null session)
       (display-message "还没有对话：C-M-O 先打开一个目录或文件"))
      ((null backend)
       (display-message "当前对话没有后端，不能切换模式"))
      (t
       (let* ((current (getf (ai-status-data frame) :action-space-mode))
              (items (ai-status-mode-items current))
              (default-index (or (position-if #'chooser-item-current-p items) 0))
              (apply-choice
                (lambda (value cancelled)
                  (unless cancelled
                    (handler-case
                        (multiple-value-bind (text error-p)
                            (eikonal.chat:chat-backend-set-action-space backend value)
                          (if error-p
                              (display-message "~a" text)
                              (progn
                                (setf (frame-chat-status-cache frame) nil)
                                (refresh-ai-status-bar frame)
                                (display-message
                                 "模式：~a（下一回合生效）"
                                 (or (ai-status-mode-display-name value)
                                     (string-downcase (symbol-name value)))))))
                      (error (condition)
                        (display-message "切换模式失败：~a" condition)))))))
         (or (choose-from-list
              items
              :eyebrow "模式"
              :title "选择工作模式"
              :default-index default-index
              ;; 用户 2026-12-25：模式卡点条目就直接确认，不用再按 Enter。
              :click-confirms t
              :anchor (frame-ai-status-bar frame)
              :anchor-align :left
              :anchor-gap 6
              :callback apply-choice)
             (let* ((choices (ai-status-mode-choices))
                    (default (or current :standard))
                    (choice (eikonal.clim:menu-choose
                             (loop for (value label description) in choices
                                   collect (list (format nil "~a  —  ~a"
                                                         label description)
                                                 :value value))
                             :associated-window (eikonal.clim:frame-top-level-sheet frame)
                             :label "模式"
                             :default-item default)))
               (when choice
                 (funcall apply-choice choice nil)))))))))

(eikonal.editor.base:define-internal-command (com-ai-status-choose-mode
                                              :name "Choose mode from the status bar"
                                              :command-table global-table) ()
  "Click handler for the mode label: choose the action-space mode."
  (ai-status-choose-mode eikonal.clim:*application-frame*))

(eikonal.clim:define-presentation-to-command-translator
    ai-status-mode->choose-mode
    (ai-status-mode com-ai-status-choose-mode global-table
     :gesture :select
     :priority 1)
    (object)
  nil)
