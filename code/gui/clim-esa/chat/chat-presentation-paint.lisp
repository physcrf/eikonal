;;;; chat-presentation-paint.lisp --- 聊天主题外观的绘制层。
;;;;
;;;; 从 CHAT-PRESENTATION.LISP 拆出（LF1 文件大小 ratchet）：气泡、代码卡、表格框、
;;;; 右侧时间、复制按钮以及它们的前景/背景绘制钩子。分组与段落样式仍在
;;;; CHAT-PRESENTATION.LISP —— 那些是「哪些行属于同一条消息/代码块」，这一份只负责
;;;; 「按主题数据画出来」。
(cl:in-package #:eikonal.editor.chat)

(declaim (ftype (function (t) t) chat-transcript-empty-p)
         (ftype (function (t) t) chat-draw-empty-logo))

;;; ---------------------------------------------------------------------------
;;; 背景：用户气泡、代码卡、表格框
;;; ---------------------------------------------------------------------------

(defvar *chat-presentation-last-auto-dump* 0
  "上次自动倒 dump 的时刻（内部时间），用来限流：最多每 5 秒一份。")

(defun chat-presentation-auto-dump (pane)
  "气泡异常高时把版面 dump 到 `chat-layout-dump-auto.txt'（限流 5 秒一次）。"
  (let ((now (get-internal-real-time)))
    (when (> (- now *chat-presentation-last-auto-dump*)
             (* 5 internal-time-units-per-second))
      (setf *chat-presentation-last-auto-dump* now)
      (with-noted-errors () (eikonal.editor.chat:chat-write-layout-dump (eikonal.clim:pane-frame pane))))))

;;; ---------------------------------------------------------------------------
;;; 时间标签：HH:MM 的文字、宽度与气泡最小内宽
;;; ---------------------------------------------------------------------------

(defun chat-presentation-time-label (timestamp)
  (when (integerp timestamp)
    (multiple-value-bind (second minute hour) (decode-universal-time timestamp)
      (declare (ignore second))
      (format nil "~2,'0d:~2,'0d" hour minute))))

(defun chat-presentation-time-text-style ()
  (eikonal.clim:make-text-style :sans-serif :roman :small))

(defvar *chat-presentation-time-width-cache* (make-hash-table :test #'equal)
  "时间标签的宽度，按 (文字样式 字符串) 缓存。

每次重绘都要为每个用户气泡量一次「HH:MM 有多宽」；标签一分钟才变一次，字号更是整场
不变，量出来存着就行。`equal' 认文字样式对象，换主题改字号时自然换 key。")

(defun chat-presentation-time-width (pane label)
  "LABEL 用时间的小号字画出来有多宽；没有窗格/量不出来时给 NIL。"
  (when (and pane label)
    (let* ((style (chat-presentation-time-text-style))
           (key (list style label)))
      (or (gethash key *chat-presentation-time-width-cache*)
          (let ((width
                  (or (with-noted-errors ()
                        (eikonal.clim:stream-string-width
                         pane label :text-style style))
                      ;; 有的窗格不认 `:text-style'：退回按当前样式量，至少还有个数。
                      (with-noted-errors ()
                        (eikonal.clim:stream-string-width pane label)))))
            (when (and width (plusp width))
              ;; 标签一分钟一个，一天也就一千多条；攒太多就整表丢掉重来，别让它无限长。
              (when (> (hash-table-count *chat-presentation-time-width-cache*) 512)
                (clrhash *chat-presentation-time-width-cache*))
              (setf (gethash key *chat-presentation-time-width-cache*) width)))))))

(defun chat-presentation-group-time-label (document group)
  "GROUP（一条消息的行）右下角要画的时间文字；没有时间戳给 NIL。"
  (let ((line (first (cdr group))))
    (and line
         (chat-presentation-time-label
          (getf (eikonal.editor.chat:chat-presentation-line-attributes document line) :timestamp)))))

(defun chat-presentation-group-min-inner-width (pane document group)
  "这一组气泡的文字区至少要有多宽：右侧时间要能整个画在气泡里。

时间贴着气泡右下角、按 `padding-x' 缩进画；气泡内宽（文字区宽度）比 `HH:MM' 还窄时，
时间就会露到气泡左边去。绘制层以前遇到这种组直接**不画** —— 于是两三个字的消息
（用户 2026-11-15 报的「测试」）看着根本没有时间。现在把内宽的下限告诉气泡矩形，
气泡向左长一点，时间永远有地方落。"
  (when (eikonal.chat:chat-presentation-right-time-p)
    (chat-presentation-time-width pane
                                  (chat-presentation-group-time-label document group))))

(defun chat-presentation-draw-user-bubbles (pane document layout draw-y scroll pane-height)
  (let ((bubble (eikonal.chat:chat-presentation-value :user-bubble)))
    (when (and (listp bubble) (getf bubble :enabled))
      (let ((radius (or (getf bubble :radius) base:+radius-bubble+))
            (pad-x (or (getf bubble :padding-x) (design-px base:+space-4+)))
            (pad-y (or (getf bubble :padding-y) (design-px base:+space-1+)))
            (pad-bottom (or (getf bubble :padding-bottom) (design-px base:+space-4+)))
            (ink (eikonal.editor.chat:chat-presentation-ink
                  (or (getf bubble :face) :chat-user) :background
                  (eikonal.clim:make-rgb-color 0.93 0.96 1.00))))
        (dolist (group (eikonal.editor.chat:chat-presentation-message-groups document layout))
          (when (eq (eikonal.editor.chat:chat-presentation-line-role document (first (cdr group))) :user)
            (let ((lines (cdr group)))
              (when (some (lambda (line)
                            (eikonal.editor.chat:chat-presentation-visible-p line draw-y scroll pane-height))
                          lines)
                (multiple-value-bind (x1 y1 x2 y2)
                    (eikonal.editor.chat:chat-presentation-group-rect
                     group draw-y pad-x pad-y pad-bottom
                     ;; 气泡内宽至少要容下右下角的时间，否则短消息的时间画不出来。
                     :min-inner-width (chat-presentation-group-min-inner-width
                                       pane document group))
                  (when x1
                    ;; 气泡正常只有几十~一百多像素高。超过 320 就是出问题了（用户
                    ;; 2026-11-03 反复报「撑满界面」）—— **自动倒一份 dump**，省得用户
                    ;; 在忙的时候还要去按 M-x。
                    (when (> (- y2 y1) 320)
                      (chat-presentation-auto-dump pane))
                    ;; 「用户气泡跑到最左」：气泡矩形和它的文字取的是版面里同一组盒，
                    ;; 正常不可能分家。左沿落在内容原点、气泡又没占满版面，就是版面自己
                    ;; 把整组留在了 X=0 —— 组对齐的 DX 只会为正时移动
                    ;;（`%SHIFT-LINE-X`），DX ≤ 0 的组（最宽的一行比可用宽还宽：长
                    ;; token / URL / 行内代码）就这样紧贴左边。自动倒一份带 x 的 dump，
                    ;; 下一次报告直接量，不用再换猜想。
                    (let ((wrap (eikonal.editor.surface:document-surface-wrap-width pane))
                          (origin (eikonal.editor.surface:document-surface-content-origin-x pane)))
                      (when (and (numberp wrap)
                                 (plusp wrap)
                                 origin
                                 (<= x1 (+ origin 1.0))
                                 (< (- x2 x1) (* 0.6 wrap)))
                        (chat-presentation-auto-dump pane)))
                    (eikonal.editor.chat:chat-presentation-draw-rounded
                     pane x1 y1 x2 y2 radius ink)))))))))))

(defun chat-presentation-code-card-x-range (card content-width)
  "代码卡左右沿：内容宽 CONTENT-WIDTH 时卡片画到哪。

正文从 `+DOCUMENT-SURFACE-INSET+` 起排；卡片在正文外再留 PADDING。用户 2026-11-04 报
「代码框左右两边离边界也应该有一点距离」：光靠 PADDING 让卡片离窗格边只剩 4px，看
上去还是贴着。`MARGIN-X`（主题 `:code-card :margin-x`，缺省 8）给外沿兜底。"
  (let* ((padding (or (getf card :padding) (design-px base:+space-2+)))
         (margin (or (getf card :margin-x) (design-px base:+space-2+)))
         (pane-width (+ content-width (* 2 (eikonal.editor.surface:document-surface-content-origin-x))))
         (left (+ (eikonal.editor.surface:document-surface-content-origin-x) (- padding)))
         (right (+ (eikonal.editor.surface:document-surface-content-origin-x) content-width padding)))
    (values (max margin left)
            (min (- pane-width margin) right))))

(defun chat-presentation-code-ink-bounds (line draw-y)
  "代码块**内容**的上下沿：去掉块盒的段距与缩进。

代码块现在是块节点（UD1 3.3）：整块是版面里的一行，行高含块自己的
`SPACING-BEFORE/AFTER` 与 `INDENT`。卡片要贴着代码文字，不能把块留白也算进去，
否则卡片比原来高出一圈（视觉基线的 code 场景会整块变样）。
"
  (let ((top (eikonal.editor.chat:chat-presentation-line-top line draw-y))
        (bottom (eikonal.editor.chat:chat-presentation-line-bottom line draw-y)))
    (dolist (box (eikonal.typesetting:line-box-boxes line))
      (when (eikonal.typesetting:block-box-p box)
        (incf top (+ (eikonal.typesetting:block-box-spacing-before box)
                     (eikonal.typesetting:block-box-indent box)))
        (decf bottom (+ (eikonal.typesetting:block-box-spacing-after box)
                        (eikonal.typesetting:block-box-indent box)))))
    (values top bottom)))

(defun chat-presentation-draw-code-cards (pane document layout draw-y scroll pane-height)
  (let ((card (eikonal.chat:chat-presentation-value :code-card)))
    (when (and (listp card) (getf card :enabled))
      (let ((radius (or (getf card :radius) base:+radius-card+))
            (padding (or (getf card :padding) 8))
            (fill (eikonal.editor.chat:chat-presentation-ink
                   (or (getf card :face) :chat-code) :background
                   (eikonal.clim:make-gray-color 0.955)))
            (border (eikonal.editor.chat:chat-presentation-ink
                     (or (getf card :border-face) :chat-code-border) :foreground
                     (eikonal.clim:make-gray-color 0.88)))
            (header-ink (eikonal.editor.chat:chat-presentation-ink
                         (or (getf card :header-face) :chat-code-header)
                         :background (eikonal.clim:make-gray-color 0.92)))
            (content-width (or (eikonal.editor.surface:document-surface-wrap-width pane) 0)))
        (dolist (group (eikonal.editor.chat:chat-presentation-code-groups document layout))
          (let* ((lines (cdr group))
                 (first (first lines))
                 (last (car (last lines))))
            (when (and (some (lambda (line)
                               (eikonal.editor.chat:chat-presentation-visible-p
                                line draw-y scroll pane-height))
                             lines)
                       (plusp content-width)
                       ;; **空的代码卡不画**：没有一行有可见文字时，卡片只剩语言标签和
                       ;; 「复制」按钮，看着就是个莫名其妙的空框（用户 2026-11-03 报）。
                       ;; 这是最后一道闸：投影那边已经丢空围栏了，画这一层再兜一次。
                       (some (lambda (line)
                               (let ((node (eikonal.editor.chat:chat-presentation-line-node document line)))
                                 (and node
                                      (some (lambda (ch)
                                              (not (or (member ch '(#\Space #\Tab
                                                                    #\Newline #\Return
                                                                    #\`))
                                                       (member (char-code ch)
                                                               '(160 8203 65279)))))
                                            (doc:node-plain-text node)))))
                             lines))
              (let* ((language (getf (eikonal.editor.chat:chat-presentation-line-attributes
                                      document first)
                                     :code-language))
                     (header-height (if (getf card :header t) 22 0))
                     (x1 (nth-value 0 (chat-presentation-code-card-x-range
                                       card content-width)))
                     (x2 (nth-value 1 (chat-presentation-code-card-x-range
                                       card content-width)))
                     (y1 (- (nth-value 0 (chat-presentation-code-ink-bounds
                                          first draw-y))
                            padding header-height))
                     ;; 下沿只多出 2px：版面在代码块**下面**不留空，留满 padding 会让框
                     ;; 盖住下一行的上沿，看着像「下一句也被框进去了」（用户 2026-11-03 报）。
                     (y2 (+ (nth-value 1 (chat-presentation-code-ink-bounds
                                          last draw-y))
                            2)))
                (eikonal.editor.chat:chat-presentation-draw-rounded
                 pane x1 y1 x2 y2 radius fill)
                (when (plusp header-height)
                  ;; 抬头带跟着卡片圆角走：整块方形会盖住卡片顶部两个圆角。先画一个
                  ;; 顶部圆角矩形，再把底部补成方角（卡身接缝是直的）。
                  (if (plusp radius)
                      (progn
                        (eikonal.clim.extensions:draw-rounded-rectangle*
                         pane x1 y1 x2 (+ y1 header-height)
                         :radius radius :filled t :ink header-ink)
                        (when (> header-height radius)
                          (eikonal.clim:draw-rectangle*
                           pane x1 (+ y1 radius) x2 (+ y1 header-height)
                           :filled t :ink header-ink)))
                      (eikonal.clim:draw-rectangle*
                       pane x1 y1 x2 (+ y1 header-height)
                       :filled t :ink header-ink))
                  (eikonal.clim:with-drawing-options
                      (pane :ink (eikonal.editor.chat:chat-presentation-ink :shadow :foreground
                                                        (eikonal.clim:make-gray-color 0.45))
                            :text-style (eikonal.clim:make-text-style
                                         :sans-serif :roman :small))
                    ;; 没有语言标签也要有一条抬头：旧视图写 “code”，dsh 的代码卡
                    ;; 同样有头栏。以前只在有语言时画，没语言的卡片内容直接顶到
                    ;; 卡片上沿、复制按钮也压在第一行上。
                    (eikonal.clim:draw-text* pane (if language (string language) "code")
                                             (eikonal.editor.surface:document-surface-content-origin-x)
                                             (- (+ y1 header-height) 6))))
                ;; 边框最后画：标题带和底色都不能盖掉它。
                (eikonal.clim:draw-rectangle* pane x1 y1 x2 y2
                                               :filled nil :line-thickness 1
                                               :ink border)))))))))

(defun chat-presentation-table-x-range (table max-width pane-width)
  "表格外框的左右沿。

正文从 `+DOCUMENT-SURFACE-INSET+` 起排；表格只靠 PADDING 往外伸，宽表离面板边就只剩
6px，窄表也贴着左边。`MARGIN-X`（主题 `:table :margin-x`，缺省 8）给左右外沿兜底，
和代码卡一致（用户 2026-11-04 要「表格左边也离边界有一点距离」）。"
  (let* ((padding (or (getf table :padding) 6))
         (margin (or (getf table :margin-x) 8))
         (left (max margin (+ (eikonal.editor.surface:document-surface-content-origin-x) (- padding))))
         (right (min (- pane-width margin)
                     (+ (eikonal.editor.surface:document-surface-content-origin-x) max-width padding))))
    (values left (max left right))))

(defun chat-presentation-draw-table-frames (pane document layout draw-y scroll pane-height)
  "已废弃：表格是块节点后由通用块框画（见 DOCUMENT-SURFACE-BLOCK-FRAME-KINDS）。"
  (let ((table (eikonal.chat:chat-presentation-value :table)))
    (when (and (listp table) (getf table :frame))
      (let ((padding (or (getf table :padding) 6))
            (radius (max 0 (or (getf table :radius) 6)))
            (border (eikonal.editor.chat:chat-presentation-ink
                     (or (getf table :border-face) :chat-table-border) :foreground
                     (eikonal.clim:make-gray-color 0.78)))
            (header-ink (eikonal.editor.chat:chat-presentation-ink
                         (or (getf table :header-face) :chat-table-header)
                         :background (eikonal.clim:make-gray-color 0.95)))
            (accent (eikonal.editor.chat:chat-presentation-ink
                     (or (getf table :accent-face) :chat-table-accent) :foreground
                     (eikonal.clim:make-rgb-color 0.72 0.79 0.91)))
            (content-width (or (eikonal.editor.surface:document-surface-wrap-width pane) 0)))
        (when (plusp content-width)
          (dolist (group (eikonal.editor.chat:chat-presentation-table-groups document layout))
            (let* ((lines (cdr group))
                   (first (first lines))
                   (last (car (last lines))))
              (when (some (lambda (line)
                            (eikonal.editor.chat:chat-presentation-visible-p
                             line draw-y scroll pane-height))
                          lines)
                (let* ((max-width (loop for line in lines
                                        maximize (eikonal.typesetting:box-width line)))
                       (pane-width (+ content-width (* 2 (eikonal.editor.surface:document-surface-content-origin-x))))
                       (x1 (nth-value 0 (chat-presentation-table-x-range
                                         table max-width pane-width)))
                       (x2 (nth-value 1 (chat-presentation-table-x-range
                                         table max-width pane-width)))
                       (y1 (- (eikonal.editor.chat:chat-presentation-line-top first draw-y) padding))
                       (y2 (+ (eikonal.editor.chat:chat-presentation-line-bottom last draw-y) padding)))
                  ;; 表头：上角跟着外框圆，底边保持平直（先画圆角带，再把下半截
                  ;; 补成方角）。表头底色不再从圆角框里漏出两个小角。
                  (when (getf table :header)
                    (dolist (line lines)
                      (let ((attributes (eikonal.editor.chat:chat-presentation-line-attributes document line)))
                        (when (getf attributes :table-header)
                          (let ((bottom (eikonal.editor.chat:chat-presentation-line-bottom line draw-y)))
                            (when (plusp radius)
                              (eikonal.clim.extensions:draw-rounded-rectangle*
                               pane x1 y1 x2 bottom :radius radius
                               :filled t :ink header-ink)
                              (eikonal.clim:draw-rectangle*
                               pane x1 (+ y1 radius) x2 bottom
                               :filled t :ink header-ink))
                            (when (zerop radius)
                              (eikonal.clim:draw-rectangle*
                               pane x1 y1 x2 bottom :filled t :ink header-ink))
                            (eikonal.clim:draw-line*
                             pane x1 bottom x2 bottom
                             :line-thickness 1 :ink border))))))
                  ;; 左边一条淡淡的高亮：表格不是一摞线，是一块「卡」。
                  (when (and (plusp radius) (> (- y2 y1) (* 2 radius)))
                    (eikonal.clim:draw-rectangle*
                     pane (+ x1 1) (+ y1 radius) (+ x1 3) (- y2 radius)
                     :filled t :ink accent))
                  ;; 外框最后画：表头底色和强调条都不能盖掉它。
                  (if (plusp radius)
                      (eikonal.clim.extensions:draw-rounded-rectangle*
                       pane x1 y1 x2 y2 :radius radius :filled nil
                       :line-thickness 1 :ink border)
                      (eikonal.clim:draw-rectangle*
                       pane x1 y1 x2 y2 :filled nil :line-thickness 1
                       :ink border)))))))))))

(defun chat-presentation-paint-background (pane layout draw-y scroll pane-height)
  "document surface 的背景绘制钩子：按主题数据画画。"
  (when eikonal.chat:*chat-presentation*
    (let ((document (with-noted-errors ()
                     (and (eikonal.editor.surface:document-surface-session pane)
                          (base:session-document (eikonal.editor.surface:document-surface-session pane))))))
      (when document
        (chat-presentation-draw-user-bubbles
         pane document layout draw-y scroll pane-height)
        (chat-presentation-draw-code-cards
         pane document layout draw-y scroll pane-height)))))

;;; ---------------------------------------------------------------------------
;;; 前景：用户消息右侧的时间
;;; ---------------------------------------------------------------------------

(defun chat-presentation-draw-times (pane document layout draw-y scroll pane-height)
  (when (eikonal.chat:chat-presentation-right-time-p)
    (let ((bubble (eikonal.chat:chat-presentation-value :user-bubble))
          (ink (eikonal.editor.chat:chat-presentation-ink :shadow :foreground
                                      (eikonal.clim:make-gray-color 0.55))))
      (when (listp bubble)
        (let ((pad-x (or (getf bubble :padding-x) 14))
              (pad-top (or (getf bubble :padding-y) 5))
              (pad-bottom (or (getf bubble :padding-bottom) 18)))
          (dolist (group (eikonal.editor.chat:chat-presentation-message-groups document layout))
            (when (eq (eikonal.editor.chat:chat-presentation-line-role
                       document (first (cdr group)))
                      :user)
              (let* ((lines (cdr group))
                     (label (chat-presentation-group-time-label document group)))
                (when (and label
                           (some (lambda (line)
                                   (eikonal.editor.chat:chat-presentation-visible-p
                                    line draw-y scroll pane-height))
                                 lines))
                  ;; 和气泡用同一份矩形：`MIN-INNER-WIDTH` 让短消息的气泡也容得下
                  ;; 时间（否则「测试」这种两三字的消息一个时间都看不见）。
                  (multiple-value-bind (x1 y1 x2 y2)
                      (eikonal.editor.chat:chat-presentation-group-rect
                       group draw-y pad-x pad-top pad-bottom
                       :min-inner-width (chat-presentation-group-min-inner-width
                                         pane document group))
                    (declare (ignore y1))
                    (let ((width (chat-presentation-time-width pane label)))
                      (when width
                        (eikonal.clim:with-drawing-options
                            (pane :ink ink
                                  :text-style (chat-presentation-time-text-style))
                          (eikonal.clim:draw-text*
                           pane label
                           (max (+ x1 pad-x) (- x2 pad-x width))
                           (- y2 6)))))))))))))))

(defun chat-presentation-paint-foreground (pane layout draw-y scroll pane-height)
  "document surface 的前景绘制钩子：右侧时间、代码卡的复制按钮。"
  ;; 空对话先画品牌 logo：有消息后这里的 `CHAT-TRANSCRIPT-EMPTY-P` 为 NIL，logo
  ;; 自动让位给正文。
  (let ((frame (with-noted-errors () (eikonal.clim:pane-frame pane))))
    (when (and (typep frame 'eikonal)
               (chat-transcript-empty-p frame))
      (chat-draw-empty-logo pane)))
  (if eikonal.chat:*chat-presentation*
      (let ((document (with-noted-errors ()
                       (and (eikonal.editor.surface:document-surface-session pane)
                            (base:session-document (eikonal.editor.surface:document-surface-session pane))))))
        (when document
          (chat-presentation-draw-times pane document layout draw-y scroll pane-height)
          (chat-presentation-draw-actions pane document layout draw-y scroll pane-height)))
      (with-noted-errors () (setf (eikonal.editor.surface:document-surface-action-regions pane) nil
                       (eikonal.editor.surface:document-surface-hover-action pane) nil))))


;;; ---------------------------------------------------------------------------
;;; 交互：代码卡右上角的“复制”（表格已去掉）
;;; ---------------------------------------------------------------------------

(defun chat-presentation-box-text (box)
  "盒（含块里嵌套的行/单元格）里的纯文本；块内行之间补换行。

聊天里代码块现在是**块节点**（UD1 3.3），文字在块盒的子行里，不再平铺在顶层行里；
复制按钮的文本必须递归取，否则代码卡能点但复制到空串。
"
  (typecase box
    (eikonal.typesetting:text-box
     (eikonal.typesetting:text-box-string box))
    (eikonal.typesetting:line-box
     (with-output-to-string (out)
       (dolist (child (eikonal.typesetting:line-box-boxes box))
         (write-string (chat-presentation-box-text child) out))))
    (eikonal.typesetting:block-box
     (with-output-to-string (out)
       (loop for child in (eikonal.typesetting:vbox-children box)
             for first = t then nil
             do (unless first (terpri out))
                (write-string (chat-presentation-box-text child) out))))
    (eikonal.typesetting:vbox
     (with-output-to-string (out)
       (dolist (child (eikonal.typesetting:vbox-children box))
         (write-string (chat-presentation-box-text child) out))))
    (eikonal.typesetting:hbox
     (with-output-to-string (out)
       (dolist (child (eikonal.typesetting:hbox-children box))
         (write-string (chat-presentation-box-text child) out))))
    (t "")))

(defun chat-presentation-line-text (line)
  "一行里的文本（递归进块盒；对象盒跳过）。"
  (chat-presentation-box-text line))

(defun chat-presentation-group-text (group)
  "一组行的纯文本：逐行拼接，换行分隔。"
  (with-output-to-string (out)
    (loop for line in (cdr group)
          for first = t then nil
          do (unless first (terpri out))
             (write-string (chat-presentation-line-text line) out))))

(defun chat-presentation-copy-button (pane x1 y1 x2 y2 kind text key hovered)
  "画一个“复制”小按钮并回答它的命中区 (X1 Y1 X2 Y2)；TEXT 是点击后复制的文本。"
  (declare (ignore x1 y2))
  (let* ((label "复制")
         (width (or (with-noted-errors () (eikonal.clim:stream-string-width pane label)) 28))
         (button-width (+ width 10))
         (button-height 16)
         (bx1 (- x2 button-width 2))
         (bx2 (- x2 2))
         (by1 (+ y1 2))
         (by2 (+ by1 button-height)))
    (when hovered
      (eikonal.editor.chat:chat-presentation-draw-rounded
       pane bx1 by1 bx2 by2 4
       (eikonal.editor.chat:chat-presentation-ink :highlight :background
                              (eikonal.clim:make-gray-color 0.90))))
    (eikonal.clim:with-drawing-options
        (pane :ink (if hovered
                       (eikonal.editor.chat:chat-presentation-ink :link :foreground
                                              eikonal.clim:+blue+)
                       (eikonal.editor.chat:chat-presentation-ink :shadow :foreground
                                              (eikonal.clim:make-gray-color 0.55)))
              :text-style (eikonal.clim:make-text-style :sans-serif :roman :small))
      (eikonal.clim:draw-text* pane label (+ bx1 5) (- by2 4)))
    (list bx1 by1 bx2 by2 :copy text :kind kind :key key)))

(defun chat-presentation-code-action-region (pane document group draw-y scroll pane-height card)
  "一个代码卡组的“复制”命中区；不可见给 NIL。"
  (declare (ignore document))
  (let* ((lines (cdr group))
         (first (first lines))
         (padding (or (getf card :padding) 8))
         (content-width (or (eikonal.editor.surface:document-surface-wrap-width pane) 0))
         (header-height (if (getf card :header t) 22 0)))
    (when (and (plusp content-width)
               (some (lambda (line)
                       (eikonal.editor.chat:chat-presentation-visible-p line draw-y scroll pane-height))
                     lines))
      (let* ((x1 (nth-value 0 (chat-presentation-code-card-x-range
                               card content-width)))
             (x2 (nth-value 1 (chat-presentation-code-card-x-range
                               card content-width)))
             (y1 (- (nth-value 0 (chat-presentation-code-ink-bounds first draw-y))
                    padding header-height))
             (key (list :code (eikonal.typesetting:line-box-node-first first))))
        (chat-presentation-copy-button
         pane x1 y1 x2 y1 :code
         (chat-presentation-group-text group)
         key
         (equal (with-noted-errors () (eikonal.editor.surface:document-surface-hover-action pane)) key))))))

(defun chat-presentation-draw-actions (pane document layout draw-y scroll pane-height)
  "给可见的代码卡画“复制”按钮，并把命中区存回 PANE。

表格右上角不再有复制按钮（用户 2026-11-05 要求去掉）：表格要复制的话直接选中文字，
不再在表头里占一个按钮。"
  (let ((regions '())
        (card (eikonal.chat:chat-presentation-value :code-card)))
    (when (and (listp card) (getf card :enabled))
      (dolist (group (eikonal.editor.chat:chat-presentation-code-groups document layout))
        (let ((region (chat-presentation-code-action-region
                       pane document group draw-y scroll pane-height card)))
          (when region (push region regions)))))
    (with-noted-errors () (setf (eikonal.editor.surface:document-surface-action-regions pane) (nreverse regions)))))

(defun chat-presentation-region-at (pane x y)
  "PANE 当前生效的交互区里包含 (X, Y) 的那个；没有给 NIL。"
  (find-if (lambda (region)
             (destructuring-bind (x1 y1 x2 y2 &rest rest) region
               (declare (ignore rest))
               (and (<= x1 x x2) (<= y1 y y2))))
           (eikonal.editor.surface:document-surface-action-regions pane)))
