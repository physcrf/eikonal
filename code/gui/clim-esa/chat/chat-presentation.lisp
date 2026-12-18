;;; chat-presentation.lisp --- 聊天转录的主题化外观（分组与段落样式）。
;;;
;;; 这一半只回答「哪些行属于同一条消息 / 同一块代码 / 同一张表」以及用户消息怎么
;;; 右对齐、消息之间留多少空；具体画气泡/代码卡/表格/时间在 CHAT-PRESENTATION-PAINT
;;; （按 EIKONAL.CHAT:*CHAT-PRESENTATION* 的数据，主题见
;;; code/themes/eikonal-chat-dsh/）。没有 presentation 时两半都不画，surface 仍是
;;; 通用文档窗格。
;;;
;;; 数据提示（:MESSAGE / :ROLE / :KIND / :CODE / :CODE-BLOCK / :CODE-FIRST /
;;; :CODE-LANGUAGE / :TABLE-ROW / :TABLE-HEADER / :TIMESTAMP）由 eikonal.chat 的摊平
;;; 投影与 eikonal.markdown 的块转换提供；本文件只消费，不解析文本。

(cl:in-package #:eikonal.editor.chat)

;;; ---------------------------------------------------------------------------
;;; 读版面：一行属于哪条消息 / 是不是代码 / 是不是表格
;;; ---------------------------------------------------------------------------

(defun chat-presentation-line-node (document line)
  "LINE 的第一个盒对应的 document 节点；空行/越界给 NIL。"
  (let ((boxes (eikonal.typesetting:line-box-boxes line)))
    (when (and document boxes)
      (let ((index (eikonal.typesetting:line-box-node-first line)))
        (when (< index (doc:document-node-count document))
          (doc:document-node-at document index))))))

(defun chat-presentation-line-attributes (document line)
  (let ((node (chat-presentation-line-node document line)))
    (and node (doc:node-attributes node))))

(defun chat-presentation-line-top (line draw-y)
  (+ draw-y (eikonal.typesetting:line-box-y line)))

(defun chat-presentation-line-bottom (line draw-y)
  (+ draw-y
     (eikonal.typesetting:line-box-y line)
     (eikonal.typesetting:box-height line)))

(defun chat-presentation-visible-p (line draw-y scroll pane-height)
  "LINE 在窗格里看不看得见。

DRAW-Y 已经是**窗格坐标**（`INSET - SCROLL`，见 DOCUMENT-SURFACE-DISPLAY），拿它
算出来的 top/bottom 直接和 0..PANE-HEIGHT 比。以前还拿 SCROLL 去比，等于把「版面里
第几行」和「窗格上第几像素」混在一套数里：滚动到底（SCROLL 很大）时所有行都被判成
不可见，用户气泡、代码卡、表格框、右侧时间就全部消失。SCROLL 只用来算 DRAW-Y。"
  (declare (ignore scroll))
  (and (> (chat-presentation-line-bottom line draw-y) 0)
       (< (chat-presentation-line-top line draw-y) pane-height)))

;;; ---------------------------------------------------------------------------
;;; 分组
;;; ---------------------------------------------------------------------------

(defparameter +chat-presentation-max-line-height+ 200
  "一行高过这个像素数就当成「量错了的怪行」，不参与气泡/代码卡/表格的分组。

  例外：含块盒的行本来就是整块（代码块/表格等）占一行，块高会远超这个数，
  不能把它当成「怪行」丢掉——否则窄列里折行后的代码块整块拿不到卡片底色与抬头。")

(defun chat-presentation-group-lines (document layout key-function
                                      &key (continue-on-nil t))
  "按 KEY-FUNCTION (ATTRIBUTES) 的返回值把连续行分组。

返回 ((KEY . LINES) ...)；KEY 为 NIL 的行不参与。CONTINUE-ON-NIL 决定它们打不打
断当前组：

  * 消息组用 T —— 消息里的空行/额外节点不该把一条消息拆成两个气泡；
  * 代码卡/表格用 NIL —— 必须是**连续**的代码/表格行。以前一律不断，于是版面上
    所有代码块被当成一个组，一张巨大的卡片从第一块代码盖到最后一块，把中间的用户
    气泡、正文全糊成同一种底色（用户 2026-11-03 报「气泡和代码卡都不对了」）。"
  (let ((groups '())
        (current '())
        (current-key nil))
    (flet ((flush ()
             (when current
               (push (cons current-key (nreverse current)) groups)
               (setf current '() current-key nil))))
      (loop for line across (eikonal.typesetting:layout-lines layout)
            for attributes = (chat-presentation-line-attributes document line)
            for key = (and attributes (funcall key-function attributes))
            ;; **超高行不进组**：正常一行 26~40px；实测出现过 651px / 1068px 的怪行
            ;; （末尾那串换行被量成一行），它一进用户消息组，气泡就撑满整个界面
            ;; （用户 2026-11-03 反复报）。真正的成因还在查，这里先把可见症状挡住。
            ;; 例外：带块盒的行是真正的整块占一行（UD3 以后代码块/表格就是）；
            ;; 块高本来就大，不能按「怪行」丢掉。窄列里代码折行后整块高度 > 200，
            ;; 丢掉它等于整张代码卡不画，光标局域重画后左边露白（用户 2026-12-14）。
            ;; 局域重画只重画损坏区，旧卡底色停在未损坏的右半，看起来就是
            ;; 「光标走过的左边整列变白」。
            do (cond
                 ((and (> (eikonal.typesetting:box-height line)
                          +chat-presentation-max-line-height+)
                       (not (some #'eikonal.typesetting:block-box-p
                                  (eikonal.typesetting:line-box-boxes line))))
                  (unless continue-on-nil
                    (flush)))
                 ((null key)
                  ;; CONTINUE-ON-NIL 只表示「空行不打断这一组」——**不把这些行算进组里**。
                  ;; 算进去的话，组尾就是最后一条空行：流式刚开始时消息末尾还挂着一串空
                  ;; 行，用户气泡的矩形会被拉到视口底部，整个界面糊成一片蓝（用户 2026-11-03
                  ;; 报「每次输入后蓝色气泡不停打换行、界面被蓝色填满」）。
                  (unless continue-on-nil
                    (flush)))
                 ((equal key current-key)
                  (push line current))
                 (t
                  (flush)
                  (setf current (list line) current-key key))))
      (flush))
    (nreverse groups)))

(defvar *chat-presentation-group-cache* (make-hash-table :test #'eq :weakness :key)
  "版面对象 → (VERSION . ((KIND . GROUPS) ...))。

分组只跟版面有关，而版面在两次重绘之间是同一份。以前每次重绘都从头分组：2000 条消息
（约 4000 行）要分三遍组、每行还要取节点属性 —— 一次重绘十几毫秒，光标移动就卡在这里
（用户 2026-11-02 报）。缓存按 (版面, 版本) 认，版面一改就重算。")

(defun chat-presentation-groups (document layout kind key-function
                                 &key (continue-on-nil t))
  "版面 LAYOUT 上按 KIND 缓存的分组；没有就现算并记下。"
  (let* ((version (eikonal.typesetting:layout-version layout))
         (entry (gethash layout *chat-presentation-group-cache*))
         (fresh (and entry (eql version (car entry))))
         (hit (and fresh (assoc kind (cdr entry)))))
    (if hit
        (cdr hit)
        (let ((groups (chat-presentation-group-lines
                       document layout key-function
                       :continue-on-nil continue-on-nil)))
          (setf (gethash layout *chat-presentation-group-cache*)
                (cons version
                      (acons kind groups (if fresh (cdr entry) '()))))
          groups))))

(defun chat-presentation-message-groups (document layout)
  "按 :MESSAGE 分成消息组；返回 ((MESSAGE . LINES) ...)。"
  (chat-presentation-groups
   document layout :message (lambda (attributes) (getf attributes :message))))

(defun chat-presentation-code-groups (document layout)
  "连续的**块级**代码行各成一组；不连续就断开（见 CHAT-PRESENTATION-GROUP-LINES）。

只看 `:CODE-BLOCK`，不看 `:CODE`：后者在行内代码上也成立，拿它分组会把「这一行
以 `行内代码` 开头」的正文也当成代码卡的一行，卡片于是从一块代码一直盖到很远的
另一行，正文全被灰底罩住。块级/行内由 markdown 的节点转换标开。"
  (chat-presentation-groups
   document layout :code (lambda (attributes)
           (and (getf attributes :code-block)
                ;; 按**块身份**分组：同一块的相邻行才成一组，两块内容一样的代码也
                ;; 不会被并成一张卡（`:BLOCK-ID` 是内容事实，见 markdown 节点转换）。
                (getf attributes :block-id)))
   :continue-on-nil nil))

(defun chat-presentation-table-groups (document layout)
  "连续的表格行各成一组；不连续就断开。"
  (chat-presentation-groups
   document layout :table (lambda (attributes)
            (and (eq :table (getf attributes :block-kind))
                 (getf attributes :block-id)))
   :continue-on-nil nil))

;;; ---------------------------------------------------------------------------
;;; 小工具：颜色、圆角矩形、消息矩形
;;; ---------------------------------------------------------------------------

(defun chat-presentation-ink (face attribute fallback)
  (or (with-noted-errors () (eikonal.theme:face-ink face attribute nil)) fallback))

(defun chat-presentation-draw-rounded (pane x1 y1 x2 y2 radius ink)
  "填圆角矩形，但把几何限制在当前可见带内。

`DRAW-ROUNDED-RECTANGLE*` 会先把整条圆角路径建好，CLIM 再裁剪。长代码卡可以有
几千像素高，光标一格的重画不该先建整张卡的路径：可见带只穿过平的中段时改画
普通矩形；只穿过一个圆角时，画一个越过可见带、再把远端方掉的圆角帽。可见带
会裁掉多余几何，屏上像素与整张圆角填充相同（由光标像素探针验证）。可见带同时
穿过上下两个圆角时仍走完整路径：卡片短，圆角填充不贵，而且两个圆角帽重叠会把
角画方。"
  (when (and (< x1 x2) (< y1 y2))
    (let* ((width (- x2 x1))
           (height (- y2 y1))
           (radius (max 0 (min radius (floor width 2) (floor height 2))))
           ;; 局域重画用 surface 的 damage 带；整页刷新时 surface 带为 NIL，
           ;; 但 `*PAINT-CLIP-BAND*` 已带上窗格视口，卡片仍然只画可见段。
           (band (or eikonal.editor.surface:*document-surface-clip-band*
                     eikonal.typesetting.clim:*paint-clip-band*))
           (clip-y1 (if band (max y1 (car band)) y1))
           (clip-y2 (if band (min y2 (cdr band)) y2))
           (top-cap-visible (and (< clip-y1 clip-y2) (< clip-y1 (+ y1 radius))))
           (bottom-cap-visible (and (< clip-y1 clip-y2) (> clip-y2 (- y2 radius)))))
      (when (< clip-y1 clip-y2)
        (labels ((fill-rect (top bottom)
                   (when (< top bottom)
                     (eikonal.clim:draw-rectangle* pane x1 top x2 bottom
                                                    :filled t :ink ink)))
                 (fill-rounded (top bottom)
                   (eikonal.clim.extensions:draw-rounded-rectangle*
                    pane x1 top x2 bottom
                    :radius radius :filled t :ink ink)))
          (cond
            ;; Unrounded, too small to clip meaningfully, or the whole card is
            ;; visible: one rounded fill is already the right shape.
            ((zerop radius)
             (fill-rect y1 y2))
            ((or (<= height (* 2 radius))
                 (and (<= clip-y1 y1) (>= clip-y2 y2))
                 (and top-cap-visible bottom-cap-visible))
             (fill-rounded y1 y2))
            (t
             ;; Flat middle: no corners are on screen.
             (fill-rect (max clip-y1 (+ y1 radius))
                        (min clip-y2 (- y2 radius)))
             ;; Top cap: extend the rounded part to at least two radii so the
             ;; top arc keeps its true curvature, then square off the bottom
             ;; of that temporary ring.
             (when top-cap-visible
               (let ((bottom (min y2
                                 (max clip-y2 (+ y1 (* 2 radius))))))
                 (fill-rounded y1 bottom)
                 (fill-rect (+ y1 radius) bottom)))
             ;; Bottom cap, mirror of the top.
             (when bottom-cap-visible
               (let ((top (max y1
                               (min clip-y1 (- y2 (* 2 radius))))))
                 (fill-rounded top y2)
                 (fill-rect top (- y2 radius)))))))))))

(defun chat-presentation-group-rect (group draw-y pad-x pad-top pad-bottom
                                    &key min-inner-width)
  "一组行（同一消息）的矩形 (values X1 Y1 X2 Y2)；没有盒给 NIL。

MIN-INNER-WIDTH 是文字区（不含 PAD-X）的最小宽度：不够就把**左沿往左推**，右沿不动。
用户气泡用它容下右下角的 `HH:MM` —— 时间贴右边画，气泡窄到只看得到两三个字时就整个
露到框外；绘制层以前索性不画（用户 2026-11-15 报「测试」下面没有时间）。往左长而不是
往右长：右对齐的版面右边就是页区右沿，再往右要出界。"
  (let ((lines (cdr group))
        (min-x nil)
        (max-x nil)
        (top nil)
        (bottom nil))
    (dolist (line lines)
      (let ((boxes (eikonal.typesetting:line-box-boxes line)))
        (when boxes
          (let ((left (eikonal.typesetting:box-x (first boxes)))
                (right (+ (eikonal.typesetting:box-x (first boxes))
                          (eikonal.typesetting:box-width line))))
            (setf min-x (if min-x (min min-x left) left)
                  max-x (if max-x (max max-x right) right)))
          (setf top (if top (min top (chat-presentation-line-top line draw-y))
                        (chat-presentation-line-top line draw-y)))
          (setf bottom (if bottom
                           (max bottom (chat-presentation-line-bottom line draw-y))
                           (chat-presentation-line-bottom line draw-y))))))
    (when (and min-x max-x top bottom)
      (when (and min-inner-width (< (- max-x min-x) min-inner-width))
        (decf min-x (- min-inner-width (- max-x min-x))))
      (values (+ (eikonal.editor.surface:document-surface-content-origin-x) min-x (- pad-x))
              (- top pad-top)
              (+ (eikonal.editor.surface:document-surface-content-origin-x) max-x pad-x)
              (+ bottom pad-bottom)))))

(defun chat-presentation-line-role (document line)
  "LINE 所属消息的角色（:user / :assistant …）；没有属性就给 NIL。

**别再按消息号从头扫版面**：老写法每条消息都把整份版面扫一遍，一次重绘是 O(消息数²)，
2000 条消息实测 16 ms/次 —— 光标移动的卡顿就出在这里（用户 2026-11-02 报）。组里第一行
的属性本来就有 :ROLE，O(1) 就够。"
  (let ((attributes (chat-presentation-line-attributes document line)))
    (and attributes (getf attributes :role))))

;;; ---------------------------------------------------------------------------
;;; 排版：用户消息按主题的最大宽度右对齐 + 消息间距
;;; ---------------------------------------------------------------------------

(defun chat-paragraph-style (nodes width &optional base)
  "段落样式：聊天主题的用户消息右对齐/限宽，消息首行留间距。

NODES 是一段（在摊平投影里就是一行）的节点；WIDTH 是可用宽度；BASE 是这段首
节点在文档里的下标（引擎的段落样式契约，见 %TYPESET-PARAGRAPH-FLOW），聊天
不用它，也不缩进段首——那是文档页的事。返回
`(:width :align :align-width :group :before :after)` 或 NIL。"
  (when (and eikonal.chat:*chat-presentation* nodes)
    (let* ((attributes (doc:node-attributes (first nodes)))
           (message (getf attributes :message))
           (role (getf attributes :role))
           (kind (getf attributes :kind))
           (first-p (getf attributes :message-first))
           (bubble (eikonal.chat:chat-presentation-value :user-bubble))
           (style '()))
      ;; 消息首行：按消息类型留间距（dsh 的 12/4px）。
      ;;
      ;; **紧跟过程串总账行的那条正文（`:AFTER-SUMMARY`，见 chat 的摊平投影）用过程间距**：
      ;; 总账行本身是一整行「已完成 · N 次工具调用 · …」，再留一整个消息间距，看上去就是
      ;; 总账和正文之间夹了一行空白（用户 2026-11-04 报「已完成那一行和下面内容之间的空行
      ;; 去掉」）。用户消息不吃这条：气泡前面留一档仍然对。
      (when first-p
        (let ((gap (cond
                     ((and (getf attributes :after-summary)
                           (not (eq role :user)))
                      (eikonal.chat:chat-presentation-gap :process 4))
                     ((eq kind :text)
                      (eikonal.chat:chat-presentation-gap :message 16))
                     (t
                      (eikonal.chat:chat-presentation-gap :process 4)))))
          (when (and gap (plusp gap))
            (setf (getf style :before) gap))))
      ;; 标题与上一段/下一段之间留一点气口。聊天投影关掉了源码空行（用消息间距
      ;; 代替），没有这条时 `# h1` / `## h2` / 正文三行紧贴在一起（2026-11-16 GUI
      ;; 审查 §4.2）。:before 给标题上方，:after 给标题下方；同一消息里的标题只吃
      ;; 这一档，不会再叠一个完整消息间距。
      (when (getf attributes :heading-level)
        (incf (getf style :before 0) 6)
        (incf (getf style :after 0) 4))
      ;; 过程串**展开**之后，成员行缩进一档：它们在总账那一行里面，整串仍是一个框
      ;; （用户 2026-11-04 要「总账行是一个总框包含其他折叠行」）。缩进交给
      ;; `typeset-document` 的 `:indent`：宽度让出来、行整体右移，光标/命中跟着走。
      (when (getf attributes :group-member)
        (let ((indent (or (getf (eikonal.chat:chat-presentation-value :process)
                                :member-indent)
                          16)))
          (when (and indent (plusp indent))
            (setf (getf style :indent) indent))))
      ;; 代码卡有抬头（有语言写语言，没语言写 code）时，第一行给抬头留出高度
      ;; （painter 在那个空隙里画语言），再留 8px 和上一块隔开。看 :CODE-BLOCK 而不是
      ;; :CODE-LANGUAGE：没语言标签的代码块同样有抬头。
      (when (getf attributes :block-first)
        (incf (getf style :before 0)
              (if (eikonal.chat:chat-presentation-feature :code-card)
                  30 0)))
      ;; 表格第一行上方留一档：表格和上一段之间要分得开。以前这里留 30px 是给
      ;; 表格上方的「复制」按钮让位；按钮已经从表头去掉（用户 2026-11-05），不用再
      ;; 空那么大一块。有外框 8px、纯文本档 4px。
      (when (getf attributes :table-header)
        (incf (getf style :before 0)
              (if (eikonal.chat:chat-presentation-feature :table :frame)
                  8 4)))
      ;; 表格最后一行下面留一档：表格外框自己在下沿多画 PADDING 像素，下一段文字
      ;; 紧贴着行盒起排就会压进框里（用户 2026-11-04 报「表格下面和文字挨上了」）。
      ;; 留白是主题数据（` :table :after`），缺省 12 = 6px 外框 + 6px 空隙。
      (when (getf attributes :block-last)
        (let ((table (eikonal.chat:chat-presentation-value :table)))
          (incf (getf style :after 0)
                (or (and (listp table) (getf table :after))
                    12))))
      ;; 用户消息：按 82% 宽折行，整条消息贴右；同一 :MESSAGE 的行是一组。
      ;;
      ;; 右对齐的**文字右沿**要让出气泡自己的 padding-x：气泡是在文字外面再补
      ;; padding 的，拿整幅宽当 align-width 会把气泡右沿顶出页区（实测贴到窗口边、
      ;; 右边一个像素的留白都不剩，dsh 的用户气泡离内容右沿还有一档）。减掉 padding
      ;; 之后文字右沿 = 页区右沿 - padding，气泡外沿正好落在页区右沿。
      (when (and (eq role :user)
                 (listp bubble)
                 (getf bubble :enabled))
        (let* ((max-width (or (getf bubble :max-width) 0.82))
               (pad-x (or (getf bubble :padding-x) 14))
               (pad-bottom (or (getf bubble :padding-bottom) 0))
               (align-width (max 1 (- width pad-x))))
          (setf (getf style :width) (* width max-width)
                (getf style :align) :right
                (getf style :align-width) align-width
                (getf style :group) (cons :message message)
                ;; 气泡在**文字下沿之外**还有一圈 padding（右下角的时间就画在那里）。
                ;; 只按行盒量间距的话，下一段从「文字下沿 + 间距」起排，正好落在气泡
                ;; 的下沿里 —— 过程串总账那行于是和蓝框重合（用户 2026-11-04 报
                ;; 「已完成…用时…和气泡有重合部分」）。把 padding-bottom 记成段后留白，
                ;; 版面才真的把气泡当成占高度的盒子，而不只是一行字。
                (getf style :after) (max 0 pad-bottom))))
      (when style style))))

;;; ---------------------------------------------------------------------------
;;; 过程行图标：行内对象的尺寸与绘制
;;; ---------------------------------------------------------------------------

(defmethod inline-object-metrics ((object eikonal.chat:chat-icon-object) stream)
  "图标在行内占一个 +CHAT-ICON-BOX+ 见方的盒子，坐在基线上。"
  (declare (ignore stream))
  (values eikonal.editor.chat:+chat-icon-box+ eikonal.editor.chat:+chat-icon-box+ 0))

(defmethod draw-inline-object ((object eikonal.chat:chat-icon-object) stream x y ascent)
  "在 (X, Y) 的基线上把图标画进 ASCENT 高的盒子里（淡色见 CHAT-DRAW-ICON-OBJECT）。"
  (eikonal.editor.chat:chat-draw-icon-object object stream x y ascent))

;;; ---------------------------------------------------------------------------
;;; 正在运行的过程行上的实时计时（工具调用 / 临时思考行）
;;; ---------------------------------------------------------------------------

(defparameter +chat-live-tool-timer-samples+ '("59.9s" "99h59m")
  "计时可能出现的最宽两种写法（秒带一位小数 / 时+分）；对象宽度固定按它们取最大值，
免得秒数进位时整行重排。")

(defun chat-live-tool-timer-format (seconds)
  "实时计时的写法：不到一分钟带一位小数，之后到分钟、到小时。"
  (let ((seconds (max 0 seconds)))
    (cond
      ((< seconds 60)
       (format nil "~,1fs" seconds))
      ((< seconds 3600)
       (multiple-value-bind (minutes rest) (floor seconds 60)
         (format nil "~dm~2,'0ds" minutes (floor rest))))
      (t
       (multiple-value-bind (hours rest) (floor seconds 3600)
         (format nil "~dh~2,'0dm" hours (floor rest 60)))))))

(defun chat-live-tool-timer-token (seconds)
  "计时显示的粒度：秒带一位小数 / 整秒 / 整分。数字相等就不必重画这一格。"
  (let ((seconds (max 0 seconds)))
    (cond
      ((< seconds 60) (round (* 10 seconds)))
      ((< seconds 3600) (floor seconds))
      (t (floor seconds 60)))))

(defun chat-live-tool-timer-metrics (stream)
  "计时对象的固定 (宽 ascent descent)：宽按最宽写法量，免得数字变宽把后面挤走。"
  (let ((style (or (eikonal.clim:medium-text-style stream)
                   eikonal.editor.base:*default-text-style*))
        (width 0)
        (ascent 0)
        (descent 0))
    (dolist (sample +chat-live-tool-timer-samples+)
      (multiple-value-bind (w a d)
          (eikonal.editor.base:text-render-metrics sample stream style)
        (setf width (max width (or w 0))
              ascent (max ascent (or a 0))
              descent (max descent (or d 0)))))
    (values width ascent descent)))

(defun chat-live-tool-timer-width (stream)
  "供摘要截断预先让出的计时宽度（见 CHAT-FIT-PROCESS-SUMMARY）。"
  (nth-value 0 (chat-live-tool-timer-metrics stream)))

(defmethod inline-object-metrics ((object eikonal.chat:chat-live-tool-timer) stream)
  (declare (ignore object))
  (chat-live-tool-timer-metrics stream))

(defmethod draw-inline-object ((object eikonal.chat:chat-live-tool-timer) stream x y ascent)
  (declare (ignore ascent))
  (let* ((style (or (eikonal.clim:medium-text-style stream)
                    eikonal.editor.base:*default-text-style*))
         (text (chat-live-tool-timer-format
                (eikonal.chat:chat-live-tool-timer-seconds object)))
         (ink (or (eikonal.chat:chat-live-tool-timer-ink object)
                  eikonal.clim:+black+)))
    (eikonal.clim:with-drawing-options (stream :ink ink :text-style style)
      (eikonal.clim:draw-text* stream text x y))))

(defmethod animated-inline-object-p ((object eikonal.chat:chat-live-tool-timer))
  (declare (ignore object))
  t)

(defmethod animated-inline-object-frame-token ((object eikonal.chat:chat-live-tool-timer))
  (chat-live-tool-timer-token
   (eikonal.chat:chat-live-tool-timer-seconds object)))

(defmethod animated-inline-object-next-delay ((object eikonal.chat:chat-live-tool-timer))
  (declare (ignore object))
  0.1)

(defmethod animated-inline-object-tick ((object eikonal.chat:chat-live-tool-timer))
  (declare (ignore object))
  nil)
