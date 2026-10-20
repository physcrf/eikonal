;;; 聊天面板的富内容渲染：用户消息、实时思考、Markdown、代码块、标题。
;;;
;;; 从 chat.lisp 拆出来：这些函数只负责「一段内容怎么画」，不参与面板生命周期、
;;; 命令或会话管理。加载顺序在 chat.lisp 之后（它用那里的消息样式、页宽和折叠状态）。
(cl:in-package #:eikonal.clim.base)

;;; ---------------------------------------------------------------------------
;;; 一条聊天消息的 presentation
;;; ---------------------------------------------------------------------------
;;; 折叠行照旧先画、再在同一个矩形上记一条 presentation（见 INLINE-OBJECT 的
;;; PRESENT-TEXT-SPAN）：这样命令可以指到某条消息，而绘制与坐标都不变。
;;; 点击由 CHAT-DISPATCH-PRESENTATION-CLICK 翻译；translator 只绑 Shift + 左键，
;;; 普通左键仍走面板自己的折叠命中。

(eikonal.clim:define-presentation-type chat-message-presentation ())

(defmethod inline-object-presentation-type ((message chat:chat-message))
  "The presentation type a chat message is recorded under."
  'chat-message-presentation)

(eikonal.clim:define-presentation-method eikonal.clim:present
    (object (type chat-message-presentation) stream view &key)
  "Present MESSAGE's text when a command asks for it."
  (let ((view view))
    (declare (ignore view))
    (format stream "~a" (chat:chat-message-text object))))

(defun chat-dispatch-presentation-click (pane event)
  "Dispatch PANE's pointer EVENT to the presentation under it, answering T when
a translator ran.

Only a gesture with an applicable translator reaches THROW-HIGHLIGHTED-PRESENTATION;
the chat message translator uses Shift + left, so a plain click still falls through
to the fold hit test.  A click outside any presentation, or a frame whose input
context is not active, answers NIL and lets the caller keep its own handling."
  (handler-case
      (let ((context eikonal.clim:*input-context*))
        (when context
          (multiple-value-bind (presentation translator translator-context)
              (eikonal.clim:find-innermost-applicable-presentation
               context pane
               (eikonal.clim:pointer-event-x event)
               (eikonal.clim:pointer-event-y event)
               :frame (eikonal.clim:pane-frame pane)
               :event event)
            (declare (ignore translator-context))
            ;; 只有真的找到适用的 translator 才吞掉这次点击。只判断
            ;; PRESENTATION 非 NIL 会把普通左键也吃掉：折叠框上正好压着一条
            ;; 消息 presentation 时，点击就不再翻框（实测）。
            (when (and presentation translator)
              (eikonal.clim:throw-highlighted-presentation presentation context event)
              t))))
    (error () nil)))

;;; ---------------------------------------------------------------------------
;;; 你发的消息：整块靠右，发送时间跟在正文下面
;;; ---------------------------------------------------------------------------
;;;
;;; 用户 2026-10-15 要的：自己发的那条在面板上**靠右**显示，并且带上发送时间；2026-10-16
;;; 又要「我输入的内容用浅蓝色框住」；2026-10-18 进一步要求**只要填充、不要边框**，于是整块
;;; 填一层很淡的浅蓝（见 +CHAT-USER-MESSAGE-FILL-INK+）；同日又说「字体不用黑体」——那条的
;;; 正文字重从粗体改回常规（见 CHAT-MESSAGE-TEXT-STYLE），身份全靠靠右 + 框 + 下面的时间。
;;; 面板仍是纯文本流（没有填色气泡），所以「靠右」这样落实：正文先按可用宽度**自己折行**，
;;; 再整块贴到面板右沿 —— 每行的左沿对齐（块内仍是左对齐），块的右沿与 dsh 那边靠左的正文
;;; 形成对照。一行一行各自右对齐（行尾齐、行首参差）也能叫靠右，可多行正文读起来是散的，
;;; 所以取「整块靠右、块内左对齐」。
;;;
;;; 折行**不能交给窗格自己**：对话区的 :END-OF-LINE-ACTION 是 :WRAP，自动折出来的续行从
;;; 窗格左沿起排，右沿就保不住了。所以像折叠行那样先量宽、再自己写（CHAT-WRAP-LINES 是
;;; 实时思考框那套现成的：按像素贪心折、保留原有换行）。宽度按消息那一档样式量 —— 量宽用
;;; 什么样式就得用什么样式画，不然右沿会漂。
;;;
;;; 时间取自消息自己的时间戳（CHAT-MESSAGE-TIMESTAMP，落盘会 round-trip）：**画在正文
;;; 下面**、只写 `HH:MM`，不写「你」（用户 2026-10-16 要的：我输入的内容不用写「你」，
;;; 时间放内容下面）；旧会话里没有这一格就**整行不画**，不硬编一个时间、也不留占位。
;;; 取的是**本机时区的墙上时间**（DECODE-UNIVERSAL-TIME 不传时区）—— 面板是给人看的，
;;; 人看的是自己墙上的钟。
;;;
;;; 框**不套在正文外面画**（不用 SURROUNDING-OUTPUT-WITH-BORDER）：那会把正文收进一条记录
;;; 里，里面的坐标变成**局部坐标**（见 CHAT-DRAW-FOLDED 的实测），探针与别处量正文位置靠
;;; 的又正是顶层记录的外接矩形。所以正文照旧是顶层记录，框另画（见
;;; CHAT-DRAW-USER-MESSAGE-BOX）：左右按**正文块**算，别按记录量（前导空格也在记录里，
;;; 按记录量框会撑到页区左沿）。**框自己是一条顶层输出记录**，不是直接画在镜像上 ——
;;; 直接画的那几像素不进输出历史，面板一滚就没了（2026-10-16 用户报「没有蓝色框」的原因）。

(defparameter +chat-user-message-right-margin+ (round (* 20 *ui-scale*))
  "你的消息**正文**右边给面板边沿留的空白（像素）。

折叠行那边留 56（见 +CHAT-FOLD-RIGHT-MARGIN+，那是给长摘要截到哪儿为止留的）；你的消息
这里留 20。**2026-10-16 起这条消息外面多了一圈浅蓝边框**（见
+CHAT-USER-MESSAGE-BORDER-INK+），框自己还往外撑 +CHAT-USER-MESSAGE-BORDER-PADDING-X+
像素（14），所以边框离面板右沿其实只剩 6 像素 —— 还是留着了一档，正文没变、靠右的量法
（CHAT-PAGE-RIGHT-EDGE 减这个数）也没变。")

(defparameter +chat-user-message-max-width-fraction+ 0.82
  "你的消息最多占可用宽度的几分之几。

不留这一块空当的话，长消息会铺满整幅、右沿贴着边，「靠右」就看不出来了。0.82 是「短
消息本来就靠右、长消息也留出左边一截」的折中，也正好是 dsh web userStack 的 82% 上限；
算出来是像素，不是字符数。2026-10-17 从 0.85 改成 0.82。")

(defparameter +chat-user-message-fill-ink+ (eikonal.clim:make-rgb-color 0.93 0.96 1.00)
  "你自己那条消息的**浅蓝填充**色（用户 2026-10-16 先要框、2026-10-18 又明确「只要填充
不要边框」）。

填充要很淡：0.93/0.96/1.00 在白底上是一层看得出的浅蓝，正文黑、时间灰都不动；不画任何
描边。要更深/更浅改这一个数就行。")

(defparameter +chat-user-message-border-padding-x+ (round (* 14 *ui-scale*))
  "框的左右两条边离正文各留多少像素（见 CHAT-DRAW-USER-MESSAGE 画的圆角矩形）。
2026-10-17 从 12 改成 14，向 dsh 用户气泡的 16px 横向内边距靠。")

(defparameter +chat-user-message-border-padding-y+ (round (* 5 *ui-scale*))
  "框的上下两条边离正文各留多少像素（见 CHAT-DRAW-USER-MESSAGE 画的圆角矩形）。

上下仍是 5：上面只有对话区 16 像素的上边距，再大框的上边就贴到窗格顶了（见
+CHAT-TRANSCRIPT-VERTICAL-MARGIN+）。")

(defparameter +chat-user-message-border-radius+ (round (* 20 *ui-scale*))
  "框的圆角半径（像素）。7 是 CLIM 默认值，看着还是个直角框；dsh web 的用户气泡是
`--dsw-radius-xl: 20px`（正文 14px），面板正文 26 仍取同一个 token，不按字号放大 ——
再大就会把一条正文框成胶囊。2026-10-17 从 16 改成 20。")

(defun chat-user-message-p (message)
  "这条是不是**你自己发**的那条：`:USER` 的正文（面板把它靠右画，见 CHAT-DRAW-USER-MESSAGE）。"
  (and (eq (chat:chat-message-role message) :user)
       (eq (chat:chat-message-kind message) :text)))

(defun chat-format-message-time (message)
  "这条消息的发送时间，写成 `HH:MM`（本机时区）；没有时间戳（旧会话）就是 NIL。

**纯函数**：给定时间戳就只做格式化，审计直接调它 —— 时间显示不必靠真时钟才能验。"
  (let ((stamp (chat:chat-message-timestamp message)))
    (when stamp
      (multiple-value-bind (second minute hour) (decode-universal-time stamp)
        (declare (ignore second))
        (format nil "~2,'0d:~2,'0d" hour minute)))))

(defun chat-page-width (stream)
  "面板这一块可用的行宽（像素）：STREAM-LINE-WIDTH；量不到或小得不像话按 600。

这是**宽**，不是右沿的坐标 —— 页区左右都让了一档、右边还多让一档墨余量（见
+CHAT-TRANSCRIPT-SIDE-MARGIN+ 与 +CHAT-TRANSCRIPT-RIGHT-INK-SLACK+），
要靠右定位得用 CHAT-PAGE-RIGHT-EDGE。Markdown 分隔线那种只问「多宽」的地方才用它。"
  (let ((page (ignore-errors (eikonal.clim.extensions:stream-line-width stream))))
    (if (and page (numberp page) (> page 80)) page 600)))

(defun chat-page-right-edge (stream)
  "面板页区的**右沿绝对 x**（像素）：STREAM-TEXT-MARGIN；量不到就退回页宽加左边距。

靠右的东西（折叠行摘要截到哪儿为止、你的消息贴哪条边）要的是右沿本身，不是页宽：
页区左右都让了一档、右边还多让一档墨余量（见 +CHAT-TRANSCRIPT-SIDE-MARGIN+ 与
+CHAT-TRANSCRIPT-RIGHT-INK-SLACK+），拿页宽当右沿会把左边让出的那
一段漏掉，于是算出来的右沿偏左、留白比常量说的大。STREAM-TEXT-MARGIN 在 CLIM 里就是
页区外接矩形的 max-x，正好是它。"
  (let ((margin (ignore-errors (eikonal.clim:stream-text-margin stream))))
    (if (and margin (numberp margin) (> margin 80))
        margin
        (+ (chat-page-width stream) +chat-transcript-side-margin+))))

(defun chat-draw-user-message-box (pane x1 y1 x2 y2)
  "把你自己那条消息的**浅蓝填充**画成一条**顶层输出记录**（不含正文；坐标是流坐标）。

**为什么必须走记录**：`DRAW-ROUNDED-RECTANGLE*` 在这个窗格上画出来的墨**不进输出历史**
（2026-10-16 实测：顶层记录里只有文本记录，没有矩形那条）—— 它只挂在「画的那一瞬间」的
镜像上，面板一滚动或重绘就被擦掉、再也画不回来。长会话里发一条消息面板就会滚，于是填充
当场消失。所以这一笔用 `WITH-OUTPUT-TO-OUTPUT-RECORD` 收进一条记录、再
`STREAM-ADD-OUTPUT-RECORD` 挂到输出历史：滚动重放时填充跟着正文一起重画。

**填在正文之前画**：这条记录先挂上，正文/时间随后写在它上面；否则填充会把字盖住。
**只填充、不描边**：用户 2026-10-18 明确「只要填充不要边框」。"
  (let* ((type 'eikonal.clim:standard-sequence-output-record)
         (record
           (eikonal.clim:with-output-to-output-record (pane type)
             (eikonal.clim.extensions:draw-rounded-rectangle*
              pane x1 y1 x2 y2
              :ink +chat-user-message-fill-ink+
              :radius +chat-user-message-border-radius+
              :filled t))))
    (eikonal.clim:stream-add-output-record pane record)
    record))

(defun chat-draw-user-message (pane message)
  "把**你自己发**的那条画在面板**右边**、整块垫在**淡蓝填充**上：正文是一整块贴右沿的
段落，**下面**跟一行发送时间（用户 2026-10-16 要的「我输入的内容用浅蓝色框住」，
2026-10-18 又明确「只要填充不要边框」，墨色见 +CHAT-USER-MESSAGE-FILL-INK+）。

右沿 = 页区右沿（CHAT-PAGE-RIGHT-EDGE） - +CHAT-USER-MESSAGE-RIGHT-MARGIN+；正文的可用宽
再乘 +CHAT-USER-MESSAGE-MAX-WIDTH-FRACTION+（长消息留出左边一截）。正文自己折行（见
CHAT-WRAP-LINES），整块的左沿 = 右沿 - 块宽，每行补空格顶到那个左沿 —— 所以多行正文在
块内仍是左对齐，读起来不散。

**框不套在正文外面画**：`SURROUNDING-OUTPUT-WITH-BORDER` 会把正文收进一条记录里，那条记录
里的坐标是**外层记录的局部坐标**、跟面板的流坐标不是一回事（折叠框那套踩过，见
CHAT-DRAW-FOLDED 的注释）；探针与别处量正文位置靠的又正是**顶层**记录的外接矩形，套起来会
把它们全带偏。所以框另画成**单独一条顶层输出记录**（见 CHAT-DRAW-USER-MESSAGE-BOX），
正文照旧是顶层记录。框的上下沿按**光标 y**（见 CHAT-USER-MESSAGE-DRAWN-EXTENT：**不能按
顶层子记录的下标**量，那个顺序不是绘制顺序）加一圈内边距算，左右两条边按**正文块**算
（`块左沿 - +PADDING-X+` 到 `右沿 + +PADDING-X+`），不是按记录的外接矩形 —— 前导空格也在
记录里，按记录量会把框撑到页区左沿。

时间那一行只写 `14:32`（**不写「你」**，用户 2026-10-16 要的），用灰色画、右沿与正文
一致、跟在正文**下面**；那条消息没有时间戳（旧会话）就整行不画。"
  ;; 先收一下文本记录：下面要用**画之前的光标 y**当上沿（见
  ;; CHAT-USER-MESSAGE-DRAWN-EXTENT）。
  (eikonal.clim:stream-close-text-output-record pane)
  (multiple-value-bind (x0 y0)
      (eikonal.clim:stream-cursor-position pane)
    (let* ((edge (chat-page-right-edge pane))
           (right (max 40 (- edge +chat-user-message-right-margin+)))
           (room (max 40 (- right x0)))
           (avail (max 40 (floor (* room +chat-user-message-max-width-fraction+))))
           (text (string-right-trim '(#\Newline #\Return)
                                    (chat:chat-message-text message))))
      ;; 正文按消息那一档样式量宽、折行（见本函数注释）。
      (eikonal.clim:with-text-style (pane (chat-message-text-style message))
        (let* ((lines (or (chat-wrap-lines pane text avail) (list "")))
               (block (reduce (lambda (width line)
                                (max width (chat-string-width pane line)))
                              lines :initial-value 0))
               (indent (max 0 (- right x0 block)))
               (pad (chat-fold-pad-string pane indent))
               (left (+ x0 (chat-string-width pane pad)))
               ;; 时间那一行用**它自己那一档样式**量宽（不跟着正文）：量宽用什么样式就得用
               ;; 什么样式画，不然量出来的左沿会漂 —— 短消息时时间可能比正文还宽，那时框的
               ;; 左沿得让给时间（见 TIME-LEFT）。
               (time (chat-format-message-time message))
               (time-width (if time
                               (eikonal.clim:with-text-style (pane *info-pane-text-style*)
                                 (chat-string-width pane time))
                               0))
               (time-left (max x0 (- right time-width)))
               (content-left (min left time-left))
               ;; 填充的上下沿先按行高估：正文行数 × 正文行高 + 时间那一行；画在正文
               ;; 之前，文字才会盖在填充上面。
               (text-height (max 1 (or (ignore-errors
                                         (eikonal.clim:stream-line-height pane))
                                       0)))
               (time-height (if time
                                (eikonal.clim:with-text-style (pane *info-pane-text-style*)
                                  (max 1 (or (ignore-errors
                                               (eikonal.clim:stream-line-height pane))
                                             0)))
                                0))
               (fill-top (- y0 +chat-user-message-border-padding-y+))
               (fill-bottom (+ y0 (* (max 1 (length lines)) text-height)
                                time-height
                                +chat-user-message-border-padding-y+)))
          (chat-draw-user-message-box
           pane
           (- content-left +chat-user-message-border-padding-x+)
           fill-top
           (+ right +chat-user-message-border-padding-x+)
           fill-bottom)
          ;; 正文：每行前面补空格，把整块顶到右边那个左沿（块内左对齐）。
          (eikonal.clim:with-drawing-options (pane :ink (chat-message-ink message))
            (dolist (line lines)
              (if (zerop (length line))
                  (terpri pane)
                  (format pane "~a~a~%" pad line))))
          ;; 时间那一行：跟在正文**下面**、只写 `HH:MM`（**不写「你」**，用户 2026-10-16
          ;; 要的），不跟着正文（时间不该抢正文），右沿与正文一致；没有时间戳就整行不画。
          (let ((time-pad (when time
                            (eikonal.clim:with-text-style (pane *info-pane-text-style*)
                              (chat-fold-pad-string
                               pane (max 0 (- right x0 (chat-string-width pane time))))))))
            (when time
              (eikonal.clim:with-text-style (pane *info-pane-text-style*)
                (eikonal.clim:with-drawing-options (pane :ink eikonal.clim:+gray+)
                  (format pane "~a~a~%" time-pad time)))))
          ;; 光标挪到填充下沿：后面的内容才会排在填充下面，不压在填充的下边上。
          (setf (eikonal.clim:stream-cursor-position pane)
                (values x0
                        (max (nth-value 1 (eikonal.clim:stream-cursor-position pane))
                             fill-bottom))))))))

(defun chat-draw-folded-member (pane message)
  "把一串过程内容里的**一条**画成它自己的折叠行（照 dsh web 的 DisclosureRow）。

略缩时是「[图标] 标题 · 一句话总结」（图标放大一档、不画边框、行尾也没有箭头 —— 用户
2026-10-15 要的样子，见「折叠行的排版」那一节）—— 总结是本地模型现生成的（见
CHAT-FOLD-ITEM-SUMMARY）；展开时那行下面跟这条的全文。区间按**这条消息**记进
CHAT-TRANSCRIPT-FOLDED-REGIONS，于是点它只翻这一条；整串那行总账另有自己的区间（见
CHAT-FOLDED-MEMBER 的调用者 CHAT-DRAW-FOLDED）—— 点整串那行才翻整串。

只在外层那一串**已经展开**时才会被画到（收着时整串只剩一行总账）。它是整串框的**兄弟**
（顶层记录，坐标就是流坐标；套在里面会拿到局部坐标，点击撞不上，见 CHAT-DRAW-FOLDED 的
注释）。整串自己的展开状态另记在 *CHAT-EXPANDED-GROUPS* 上，与这一条的状态分开。"
  (let ((expanded (chat-message-expanded-p message)))
    (eikonal.clim:stream-close-text-output-record pane)
    (multiple-value-bind (cx cy)
        (eikonal.clim:stream-cursor-position pane)
      (let* ((frame (eikonal.clim:pane-frame pane))
             (summary (or (chat:chat-message-summary message :context frame)
                          (chat:chat-summary-preview message)))
             (record
               (eikonal.clim:with-drawing-options (pane :ink (chat-message-ink message))
                 ;; `:filled t` 是「留着记录、别描边」：白底填白看不见，见「折叠行的排版」一节。
                 (eikonal.clim:surrounding-output-with-border
                     (pane :shape :rounded :padding-x 6 :padding-y 2 :filled t)
                   (chat-draw-fold-line
                    pane
                    (chat:chat-message-display-category message)
                    (format nil "~a · ~a"
                            (chat:chat-message-display-title message)
                            (if (zerop (length summary)) "（空）" summary)))
                   (when expanded
                     (chat-draw-message-unfolded pane message))))))
        ;; 收掉文本记录，框记录这时才在流坐标里（见 CHAT-DRAW-FOLDED 的注释）。
        (eikonal.clim:stream-close-text-output-record pane)
        (multiple-value-bind (x1 y1 x2 y2)
            (eikonal.clim:bounding-rectangle* record)
          ;; 框记录是在这一项的记录里量的，外接矩形的 y 比流坐标多出「项首到框顶」那一截
          ;; （实测 +26，见 CHAT-DRAW-FOLDED 的注释）；命中与展示都改用**画框前的光标 CY**
          ;; 起算、高度不变。
          (let ((height (- y2 y1)))
            (push (list message cy (+ cy height)) (chat-transcript-folded-regions pane))
            (present-text-span message pane x1 y1 x2 y2))
          ;; 光标挪到框下沿：下一条成员 / 后面的内容排在它下面。
          (setf (eikonal.clim:stream-cursor-position pane) (values cx y2)))))))

(defun chat-draw-folded (pane item)
  "把一项要略缩的内容画成一个框：略缩时框里只有一行摘要，展开时框住全文。

ITEM 要么是一条消息（很长的正文，或单独一条过程内容），要么是一串过程内容（相邻的思考/
工具调用/工具结果并成的一个消息列表，见 EIKONAL.CHAT 的 CHAT-TRANSCRIPT-ITEMS）。合并之后
两个回答之间只占**一个**框、报个总账（见 CHAT-FOLD-ITEM-SUMMARY）；展开时框里一条条按
时间顺序各画成一个**自己的折叠行**（见 CHAT-DRAW-FOLDED-MEMBER，行级展开是用户
2026-10-13 要的）。展开状态按**项**记：整串一格（*CHAT-EXPANDED-GROUPS*）、每条成员
各一格（*CHAT-EXPANDED-MESSAGES*），两者分开（见 *CHAT-EXPANDED-GROUPS* 的注释）。

摘要那一行由界面按语言中立那一层造（见 CHAT-FOLD-ITEM-SUMMARY）：单条过程行是「[图标]
标题 · 一句话总结」（总结由本地模型现生成，等待时先显示本机预览），串起来那块是
CHAT-PROCESS-GROUP-SUMMARY 的总账。这一行的**样子**由 CHAT-DRAW-FOLD-LINE 与「折叠行的
排版」那一节说了算（图标放大一档、不画边框、没有行尾箭头 —— 用户 2026-10-15 定的）；
墨色：过程串是灰的，单条按它自己的颜色（见 CHAT-FOLD-ITEM-INK）。展开时一串里的每一条各
画成一个自己的折叠行（见 CHAT-DRAW-FOLDED-MEMBER），**作为整串框的兄弟接在它下面**、缩进
16 像素 —— 不套在整串框里面：内层记录的坐标是外层记录的局部坐标（见下），点击撞的是流
坐标。

**两处区间**：整串那行总账一个区间（只有那一行高）、里面每条成员各自一个（画在它下面，
互不重叠）。命中取**最矮**那条（见 CHAT-FOLDED-REGION-AT）：点总账那行翻整串，点某条
成员翻那一条。

**可点现在没有任何视觉提示**：原来那句「（点一下展开 / 收起）」用户嫌没用先去了，
2026-10-15 连箭头也去了（见「折叠行的排版」那一节）—— 只剩点上去会翻。这一段原来还写着
「耗时顺带画在箭头旁边、算不出来就只留箭头」，那个 `CHAT-FOLD-ITEM-DURATION` 如今源码里
已经没有调用者了（用时显示的正主在回合那一级），一并删掉，免得有人照着它去找一个不存在的
函数。

顺带把框的纵向区间记进 CHAT-TRANSCRIPT-FOLDED-REGIONS（点击靠它命中）。区间直接取**框那条
输出记录**的外接矩形，**不靠文本光标** —— 在真窗口的重画路上光标靠不住（2026-10-09 实测）：

  1. `FINISH-OUTPUT` 在重画期间可能被推迟：`STREAM-FINISH-OUTPUT` 的 `:AROUND` 方法在
     `*CHANGING-STREAM*` 非 NIL 时把整件事压后，文本输出记录因此不收，
     `STREAM-CURSOR-POSITION` 读到的还是画框之前那个 y —— 于是每个框都记成同一个零高度
     区间，点它永远不中（原来那条「先 FINISH-OUTPUT 就好了」只在某些重画路上成立）。
  2. 就算改用 `STREAM-CLOSE-TEXT-OUTPUT-RECORD` 直接把文本记录收掉，`SURROUNDING-OUTPUT-
     WITH-BORDER` 插进来的那条框记录也**不会让文本光标往下走** —— 实测两个框画在同一行
     上（后一个 x 接着前一个），后面的正文跟着排到框右边。

  3. **记录套记录时坐标不是流坐标**：成员行要是画在整串那条框的 `WITH-OUTPUT-TO-OUTPUT-
     RECORD` 里面，它的外接矩形是**外层记录的局部坐标**（实测：整串 y=(727 891)，成员
     却是 (56 94)），拿它去撞点击的流坐标永远不中。所以成员行是整串框的**兄弟**，各是
     顶层记录。

所以这里：画完框先收掉文本记录，再取外接矩形。**但 y 不能直接拿来当区间**：框记录是在
这一项自己的记录里量的，纵坐标比流坐标多出「项首到框顶」那一截（实测 +26：项 55..105、
框记录却报 81..130），拿它去撞光标 y 永远差一行 —— 用户 2026-10-20 报的「光标停在折叠框
上却不在框的区间里」就是这个。区间改用**画框前的流光标 CY** 起算、高度用框记录自己的高，
再把光标显式挪到框下沿 —— 后面的内容（下一个框、正文）才会排在它下面。"
  (let ((expanded (chat-fold-item-expanded-p item))
        (messages (if (consp item) item (list item))))
    (eikonal.clim:stream-close-text-output-record pane)
    (multiple-value-bind (cx cy)
        (eikonal.clim:stream-cursor-position pane)
      (let* ((frame (eikonal.clim:pane-frame pane))
             (record
               (eikonal.clim:with-drawing-options (pane :ink (chat-fold-item-ink item))
                 ;; `:filled t` 是「留着记录、别描边」：白底填白看不见，见「折叠行的排版」一节。
                 (eikonal.clim:surrounding-output-with-border
                     (pane :shape :rounded :padding-x 6 :padding-y 4 :filled t)
                   ;; 单条过程行跟 dsh web 一样带自己的图标（串起来的那块不加 —— web 那块
                   ;; 总账行本来就没有图标，见 CHAT-DRAW-FOLDED 的注释）。图标与正文是**两段
                   ;; 分开画**的：图标那一截用放大一档的样式（见 CHAT-DRAW-FOLD-LINE）。
                   (chat-draw-fold-line
                    pane
                    (if (consp item) nil (chat:chat-message-display-category item))
                    (chat-fold-item-summary item :context frame))
                   (when (and expanded (not (consp item)))
                     ;; 单独一条：框上那行摘要已经报过是哪一种、也画过图标了，正文不再重复。
                     ;; 一串的成员**不画在这里** —— 它们要作为兄弟框接在整串下面画（理由见
                     ;; 函数注释里那条「内层记录是局部坐标」的实测）。
                     (chat-draw-message-unfolded pane (first messages)))))))
        ;; 收掉文本记录，框记录这时才在流坐标里（见函数注释）。
        (eikonal.clim:stream-close-text-output-record pane)
        (multiple-value-bind (x1 y1 x2 y2)
            (eikonal.clim:bounding-rectangle* record)
          ;; 框记录是在这一项的记录里量的，外接矩形的 y 比流坐标多出「项首到框顶」那一截
          ;; （实测 +26）；命中与展示都改用**画框前的光标 CY** 起算、高度不变。
          (let ((height (- y2 y1)))
            (push (list item cy (+ cy height)) (chat-transcript-folded-regions pane))
            ;; A single message is one presentation; a group's members are recorded
            ;; by CHAT-DRAW-FOLDED-MEMBER below.
            (when (not (consp item))
              (present-text-span item pane x1 y1 x2 y2)))
          ;; 光标挪到框下沿：后面的内容排在框下面（不这么做会接着画在框右边）。
          (setf (eikonal.clim:stream-cursor-position pane) (values cx y2))
          ;; 一串展开：里面每条各画一个自己的折叠行，作为整串框的**兄弟**接在下面，右边
          ;; 缩进 16 像素表示从属。**不能套在整串框里面**：内层 `SURROUNDING-OUTPUT-WITH-
          ;; BORDER` 记录建在外层那条 `WITH-OUTPUT-TO-OUTPUT-RECORD` 的局部坐标里，它的
          ;; 外接矩形是局部坐标（实测：整串区间 y=(727 891)，成员却是 (56 94)），点击
          ;; 撞的是流坐标，套在里面永远不中。兄弟框各是顶层记录，坐标就是流坐标。
          (when (and expanded (consp item))
            (setf (eikonal.clim:stream-cursor-position pane) (values (+ cx 16) y2))
            (dolist (message messages)
              (chat-draw-folded-member pane message))
            ;; 收尾把 x 挪回这一项的左沿：后面的项不跟着缩进。
            (multiple-value-bind (ex ey)
                (eikonal.clim:stream-cursor-position pane)
              (declare (ignore ex))
              (setf (eikonal.clim:stream-cursor-position pane) (values cx ey)))))))))

;;; ---------------------------------------------------------------------------
;;; 模型此刻正在生成的思考：一行实时行（见 EIKONAL.CHAT 的会话实时槽）
;;; ---------------------------------------------------------------------------
;;;
;;; 轮询那条路只能看到**已经落盘**的消息，而助手那一步要整步跑完才落盘 —— 模型思考的
;;; 几十秒里面板本来是空的（只有底下那行「深度求索中」在走）。dsh 的流式分片
;;; （`:reasoning-delta`）由后端写进会话的实时槽（见 DSH 桥的 WATCH-LIVE-REASONING），
;;; 这里画出来：**不画框、只占一行**，一行里是「⚛ 思考（实时） · 最新那一行」思考（用户
;;; 2026-10-13 要的「思考框留一行滚动思考内容」；2026-10-16 又要「不显式把框画出来，只占
;;; 一行」—— 边框去掉、标题与内容并成一行，与折叠行同一档；再早是固定 6 行看尾部，中间还
;;; 试过整段铺开 —— 都作废）；那一步一落盘就清空、换成正式那条「思考」消息（回合收尾后折
;;; 进过程框，见 DSH 桥的 EMIT-TURN-ROWS）。
;;;
;;; 局部重画：这一行跟选择框（QUESTIONS.LISP）一样包在 UPDATING-OUTPUT 里并记下返回的
;;; 记录，刷新只 REDISPLAY 这一条，不整段重放对话面板 —— 实时内容每 0.25 秒来一段，
;;; 整段重放的代价全出在这儿（长会话尤其）。一行的高度不随内容变，重画的那块尺寸稳定，
;;; 成本比整段铺开时还低。

(defparameter +chat-live-reasoning-tail-chars+ 4000
  "折行前只看正文尾部这么多字符：框里只留一行，用不着每条分片都把整段思考重折一遍。")

(defun chat-wrap-lines (stream text width)
  "把 TEXT 按 WIDTH 像素贪心折成若干行，返回字符串列表。

**按字符折**（不是按词）：这里多半是中文，空格断不开；宽度现量（STREAM-CHARACTER-WIDTH），
量不到按 0 算。空行也保留 —— 模型的思考里有换行时，每一行的形状才对得上。"
  (let ((lines '())
        (buffer (make-string-output-stream))
        (line-width 0))
    (flet ((flush ()
             (push (get-output-stream-string buffer) lines)
             (setf line-width 0)))
      (loop for char across text
            do (cond
                 ((member char '(#\Newline #\Return))
                  (flush))
                 (t
                  (let ((char-width
                          (or (ignore-errors
                               (eikonal.clim:stream-character-width stream char))
                              0)))
                    (when (and (plusp line-width) (> (+ line-width char-width) width))
                      (flush))
                    (write-char char buffer)
                    (incf line-width char-width)))))
      (flush))
    (nreverse lines)))

(defun chat-live-reasoning-tail (text)
  "从尾部取够折出那一行的一截：先找 +CHAT-LIVE-REASONING-TAIL-CHARS+ 之后的第一个换行
（从那里起是新的一段），找不到就从那个位置切。"
  (let* ((limit +chat-live-reasoning-tail-chars+)
         (length (length text)))
    (if (<= length limit)
        text
        (let* ((start (- length limit))
               (newline (position #\Newline text :start start)))
          (subseq text (or newline start))))))

(defun chat-live-reasoning-line (stream text)
  "实时行要画的那**一行**：把尾部一截按窗宽折行，取最后一行（结尾的空行不算）。

用户 2026-10-13 要「思考框留一行滚动思考内容」：内容跟着最新那一行走，整行只有一行高
（2026-10-16 起边框也没了、标题并进这一行；原来固定 6 行看尾部，中间还试过整段铺开，
都作废）。取尾部一截再折是为了不为最后一行把整段思考重折一遍（见
+CHAT-LIVE-REASONING-TAIL-CHARS+）。"
  (let* ((page (ignore-errors (eikonal.clim.extensions:stream-line-width stream)))
         (width (if (and page (> page 80)) (- page 28) 600))
         (lines (chat-wrap-lines stream (chat-live-reasoning-tail text) width))
         (last-nonempty (position-if-not (lambda (line) (zerop (length line)))
                                         lines :from-end t)))
    (or (and last-nonempty (nth last-nonempty lines)) "")))

(defun chat-draw-live-reasoning (pane session)
  "把模型此刻正在生成的思考/回答画成**不画框、只占一行**的实时行。

思考与回答共用这一行：`agent/assistant-stream` 的 `:reasoning-delta` 先来，`:text-delta`
后到；两个槽哪个非空就画哪个（回答优先），标签随之写成「思考（实时）」或「回答（实时）」。
只有一行是这一版面板的排版约束：多行会在生成中不断改高度、把滚动位置和输入框往下推
（2026-10-16 定的一行，见 CHAT-LIVE-REASONING-LINE）；正式回答仍在那一步落盘后整段出现。

行整体包在 UPDATING-OUTPUT 里（固定 UNIQUE-ID），返回的记录记进
CHAT-TRANSCRIPT-LIVE-REASONING-RECORD：刷新只 REDISPLAY 这一条（见 REFRESH-LIVE-REASONING）。
收尾与 CHAT-DRAW-FOLDED 同一套（收文本记录、取外接矩形、把光标挪到行下沿），否则后面的
内容会接着画在行右边。

**正文在更新块里现读会话的槽，不是外面传进来的字符串**：UPDATING-OUTPUT 的显示体是一段
闭包，REDISPLAY 时重跑它 —— 闭包捕获的字符串永远是建记录那一刻的旧值（实测局部刷新之后
抠出来的文本一直不动）。传进来的 SESSION 是个可变对象，重跑时读到的就是此刻的槽，与选择框
那套（QUESTIONS.LISP 捕获可变的 CHOICE）同一个道理。"
  (terpri pane)
  (eikonal.clim:stream-close-text-output-record pane)
  (multiple-value-bind (cx cy)
      (eikonal.clim:stream-cursor-position pane)
    (declare (ignore cy))
    (let ((record
            (eikonal.clim:updating-output (pane :unique-id 'chat-live-reasoning)
              (eikonal.clim:with-drawing-options (pane :ink +chat-fold-ink+)
                (let* ((answer (chat:chat-session-live-answer session))
                       (reasoning (chat:chat-session-live-reasoning session))
                       (answer-p (and answer (plusp (length answer))))
                       (text (if answer-p answer reasoning))
                       (category (if answer-p :text :think)))
                  ;; **不显式画框、只占一行**（用户 2026-10-16 要的，与折叠行同一套）：走
                  ;; CHAT-DRAW-FOLD-LINE，超宽按像素截断补「…」，不会自己折成第二行。
                  (chat-draw-fold-line
                   pane
                   category
                   (format nil "~a（实时） · ~a"
                           (if answer-p "回答" "思考")
                           (chat-live-reasoning-line pane text))))))))
      (eikonal.clim:stream-close-text-output-record pane)
      (setf (chat-transcript-live-reasoning-record pane) record)
      (multiple-value-bind (x1 y1 x2 y2)
          (eikonal.clim:bounding-rectangle* record)
        (declare (ignore x1 x2 y1))
        (setf (eikonal.clim:stream-cursor-position pane) (values cx y2))))))

;;; ---------------------------------------------------------------------------
;;; 助手回答的富文本（本地 Markdown，不请云端模型）
;;; ---------------------------------------------------------------------------
;;;
;;; 模型用 Markdown 写回答（`**粗体**`、`*斜体*`、行内 `代码`、标题、列表、围栏代码、
;;; 引用、链接……）。面板不做完整的 Markdown 渲染，也**不请云端模型再转一遍** —— 解析在
;;; 本机做（EIKONAL.CHAT 的 CHAT-MARKDOWN-BLOCKS，语言中立、无窗可验），这里只按解析出来
;;; 的块与 run 分段画：粗体/斜体换字形、行内代码与代码块换颜色、链接蓝色、引用灰色、标题
;;; 加粗放大、列表加项目符号、分隔线一条灰线。
;;;
;;; **只对助手的正常回答这么做**（CHAT-MARKDOWN-MESSAGE-P）：用户那条、思考、工具过程、
;;; 报错照旧整段纯文本 —— 那些不是给人「读」的正文，转它们只会让日志更难认（过程性的那
;;; 些本来就是折起来的，展开也按原文看）。

(defun chat-markdown-message-p (message)
  "这条消息是不是「助手的正常回答」：只有这种消息渲染 Markdown。"
  (and (eq (chat:chat-message-role message) :assistant)
       (eq (chat:chat-message-kind message) :text)))

;;; ---------------------------------------------------------------------------
;;; 围栏代码块：一整块浅灰底卡片（照 dsh web 的 markdown code block）
;;; ---------------------------------------------------------------------------
;;;
;;; dsh web 的代码块是一整块浅灰卡片：语言标签在左上角，代码行在下面。
;;; 面板原来一行一个 `:CODE` 块、各自缩进四格画成暗红正文，块与块之间没有「这是一整块」的
;;; 视觉边界。这里把相邻的 `:CODE` 块合成一张卡片：**背景是一条输出记录**（直接画不进
;;; 输出历史，滚一下就没了 —— 同 CHAT-DRAW-USER-MESSAGE-BOX 那条实测），代码行照旧是顶层
;;; 文本记录，卡片只负责底色与内边距。
;;;
;;; 字号比正文小一档（正文 26、代码 22）：dsh web 的代码块也是 11px 对正文 14px。语言标签
;;; 再小一档、灰色；代码本身沿用原来的暗红。**不做语法高亮**：那要词法分析器，这一轮
;;; 只对齐「一整块灰底卡片」这个形。

(defparameter +chat-code-font-size+ (max 9 (round (* 22 *ui-scale*)))
  "代码块字号：比正文小一档（dsh web 的代码块也比正文小）。")

(defparameter +chat-code-block-padding-x+ (round (* 12 *ui-scale*)))
(defparameter +chat-code-block-padding-y+ (round (* 8 *ui-scale*)))
(defparameter +chat-code-block-header-height+ (round (* 24 *ui-scale*)))
(defparameter +chat-code-block-radius+ (round (* 8 *ui-scale*)))
(defparameter +chat-code-block-gap+ (round (* 6 *ui-scale*))
  "卡片与上一段 / 下一段之间的空隙（像素）。")

(defparameter +chat-code-block-ink+ (eikonal.clim:make-gray-color 0.955)
  "代码块底色：白底上极浅的一层灰。")

(defparameter +chat-code-block-border-ink+ (eikonal.clim:make-gray-color 0.88)
  "代码块那圈更浅的描边（dsh web 有一圈 0.5px 的边框）。")

(defparameter +chat-code-block-header-ink+ (eikonal.clim:make-gray-color 0.92)
  "代码块 banner 的底色（比代码体 0.955 深一点；0.94 太淡，改成 0.92）。")

(defun chat-code-line-chunks (pane line available style)
  "把一行代码按 AVAILABLE 像素宽切成若干段（每段都放得下），返回字符串列表。

**自己切，不交给窗格的 `:wrap`**：CLIM 折出来的续行从页区左沿（16）起排，不会从卡片
的代码内边距（x0+12）起排；长代码行会贴着卡片左边，看着像漏出去了。按字符量宽自己切，
每一段都从同一个 x 开始画，卡片高度也就等于段数，不必再估折行。
"
  (if (zerop (length line))
      (list "")
      (eikonal.clim:with-text-style (pane style)
        (let ((chunks '())
              (start 0)
              (length (length line)))
          (loop while (< start length)
                do (let ((end start)
                         (width 0))
                     (loop while (< end length)
                           for char = (char line end)
                           for char-width = (or (ignore-errors
                                                 (eikonal.clim:stream-character-width
                                                  pane char))
                                                0)
                           while (<= (+ width char-width) available)
                           do (incf width char-width)
                              (incf end))
                     (when (= end start) (incf end))
                     (push (subseq line start end) chunks)
                     (setf start end)))
          (nreverse chunks)))))

(defun chat-draw-markdown-code-block (pane codes)
  "把相邻的若干 `:CODE` 块画成一整张浅灰卡片；CODES 至少一块。

卡片顶从当前光标 y 往下让 +CHAT-CODE-BLOCK-GAP+，高度按「内边距 + 可选语言标签 + 行数×
行高 + 内边距」算；底是另一条边界。**背景先画**（一条输出记录），代码行后画，于是文字压
在底色上。画完把光标挪到卡片下方，后面的正文不会压到卡片上。"
  (when codes
    (let* ((x0 (nth-value 0 (eikonal.clim:stream-cursor-position pane)))
           (y0 (nth-value 1 (eikonal.clim:stream-cursor-position pane)))
           (right (chat-page-right-edge pane))
           (style (eikonal.clim:make-text-style :fix :roman +chat-code-font-size+))
           (ascent (eikonal.clim:text-style-ascent style pane))
           (descent (eikonal.clim:text-style-descent style pane))
           (line-height (+ ascent descent))
           (language (getf (first codes) :language))
           (label-p (and language (plusp (length language))))
           (header-p label-p)
           (header-style (eikonal.clim:make-text-style :fix :roman
                                                       (max 8 (- +chat-code-font-size+ 4))))
           (header-height (if header-p +chat-code-block-header-height+ 0))
           (available (max 1 (- right x0 (* 2 +chat-code-block-padding-x+))))
           ;; 每一行先按可用宽度切成若干段（见 CHAT-CODE-LINE-CHUNKS）：段数就是卡片里
           ;; 真正的显示行数，长行不会从卡片底下漏出去，续行也从代码内边距起排。
           (code-chunks
             (loop for code in codes
                   append (chat-code-line-chunks
                           pane (getf code :text) available style)))
           (code-rows (length code-chunks))
           (top (+ y0 +chat-code-block-gap+))
           (bottom (+ top +chat-code-block-padding-y+ header-height
                      (* line-height code-rows)
                      +chat-code-block-padding-y+)))
      (eikonal.clim:stream-close-text-output-record pane)
      (let ((record
              (eikonal.clim:with-output-to-output-record
                  (pane 'eikonal.clim:standard-sequence-output-record)
                (eikonal.clim.extensions:draw-rounded-rectangle*
                 pane x0 top right bottom
                 :ink +chat-code-block-ink+
                 :radius +chat-code-block-radius+
                 :filled t)
                (when header-p
                  (eikonal.clim.extensions:draw-rounded-rectangle*
                   pane x0 top right (+ top +chat-code-block-padding-y+ header-height)
                   :ink +chat-code-block-header-ink+
                   :radius 4
                   :filled t))
                (eikonal.clim.extensions:draw-rounded-rectangle*
                 pane x0 top right bottom
                 :ink +chat-code-block-border-ink+
                 :radius +chat-code-block-radius+
                 :filled nil))))
        (eikonal.clim:stream-add-output-record pane record))
      (when header-p
        (setf (eikonal.clim:stream-cursor-position pane)
              (values (+ x0 +chat-code-block-padding-x+)
                      (+ top +chat-code-block-padding-y+)))
        (when label-p
          (eikonal.clim:with-text-style (pane header-style)
            (eikonal.clim:with-drawing-options (pane :ink +chat-fold-ink+)
              (format pane "~a" language)))))
      (setf (eikonal.clim:stream-cursor-position pane)
            (values (+ x0 +chat-code-block-padding-x+)
                    (+ top +chat-code-block-padding-y+ header-height)))
      (eikonal.clim:with-text-style (pane style)
        (eikonal.clim:with-drawing-options (pane :ink eikonal.clim:+dark-red+)
          (dolist (chunk code-chunks)
            (format pane "~a~%" chunk))))
      (setf (eikonal.clim:stream-cursor-position pane)
            (values x0 (+ bottom +chat-code-block-gap+))))))

;;; 标题（用户说的「大字」）用黑体，而且是真正的粗体字重。
;;;
;;; 正文的汉字走 McCLIM 那个全局回退字体 GBSN00LP（宋体，见 documentation/local-progress.md
;;; §6.2），拿它画放大的标题不好看。系统给中文准备的黑体（Noto Sans CJK 那类）是
;;; OpenType/PostScript（CFF）轮廓、还常是 .ttc 集合，zpb-ttf 读不了 —— 但它经
;;; libfreetype 读得进来（见 mcclim 的 freetype-font.lisp），而且自带真正的 Bold。
;;; 这里把 Noto Sans CJK SC 的 Bold 注册成 McCLIM 的 :HEI 族，只给标题用；机器上没有
;;; 就退回纯 .ttf 的黑体 LXGW Neo XiHei（Regular），再没有就不换族（随窗格默认）。
(defparameter *chat-heading-freetype-fonts*
  '((:path #p"/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc" :index 2))
  "标题黑体里走 FreeType 的候选：Noto Sans CJK SC Bold（.ttc 里 SC 那张脸，索引 2）。")

(defparameter *chat-heading-truetype-fonts*
  '(#p"/usr/share/texlive/texmf-dist/fonts/truetype/public/lxgw-fonts/LXGWNeoXiHei.ttf")
  "标题黑体里走 zpb-ttf 的候选（纯 .ttf，作为退回）。")

(defun chat-register-heading-font-family ()
  "把标题黑体注册成 McCLIM 的 :HEI 族；注册到给 T，否则 NIL。

优先 FreeType 那一份（系统里的中文黑体基本是 CFF，zpb-ttf 拒开，而它正好有真 Bold），
再退到 zpb-ttf 能读的 LXGW Neo XiHei（Regular）。除 :ROMAN 外，:BOLD / :ITALIC 也指到
同一份文件：标题里可以嵌 `**加粗**`，不指过去的话，一个粗体 run 会让 TEXT-STYLE-MAPPING
报「can't map the text style」，把整段回答打断。"
  (let ((freetype (find-if (lambda (source) (probe-file (getf source :path)))
                           *chat-heading-freetype-fonts*))
        (truetype (find-if #'probe-file *chat-heading-truetype-fonts*))
        (faces '(:roman :bold :italic (:bold :italic) (:italic :bold))))
    (cond (freetype
           (dolist (face faces t)
             (pushnew (cons (list :hei face) freetype)
                      eikonal.mcclim.truetype:*freetype-families/faces*
                      :test #'equal :key #'car)))
          (truetype
           (dolist (face faces t)
             (pushnew (cons (list :hei face) truetype)
                      eikonal.mcclim.truetype:*families/faces*
                      :test #'equal :key #'car)))
          (t nil))))

(defparameter *chat-heading-font-family*
  (and (chat-register-heading-font-family) :hei)
  "助手回答里 Markdown 标题用的族：:HEI（黑体）。没有那份字体文件就是 NIL，随窗格默认。")

(defun chat-markdown-run-style (run base-style &optional size family)
  "把 RUN 的字形属性并到 BASE-STYLE 上（换族 / face / 字号，缺省都随 BASE-STYLE）。"
  (let ((bold (getf run :bold))
        (italic (getf run :italic)))
    (eikonal.clim:merge-text-styles
     (eikonal.clim:make-text-style
      family
      (cond ((and bold italic) :bold-italic)
            (bold :bold)
            (italic :italic)
            (t nil))
      size)
     base-style)))

(defun chat-draw-markdown-runs (pane runs base-style base-ink &key size ink family)
  "把一串 run 连着画出来。

SIZE 给标题那档放大，FAMILY 给标题那档换族（黑体）；INK 给引用那档换灰，缺省用 BASE-INK。
链接一律蓝、行内代码一律暗红（这两个是「这是链接 / 这是代码」的记号，不跟消息颜色走）。"
  (dolist (run runs)
    (let ((text (getf run :text)))
      (when (plusp (length text))
        (eikonal.clim:with-text-style (pane (chat-markdown-run-style run base-style size family))
          (eikonal.clim:with-drawing-options
              (pane :ink (cond ((getf run :link) eikonal.clim:+blue+)
                               ((getf run :code) eikonal.clim:+dark-red+)
                               ((or ink base-ink))))
            (write-string text pane)))))))

(defun chat-draw-markdown-rule (pane)
  "分隔线：按窗格宽度铺一列灰 `─`（`─` 是单宽，字宽量不到就按 8 像素估）。"
  (let* ((room (or (ignore-errors (eikonal.clim.extensions:stream-line-width pane)) 320))
         (char-width (or (ignore-errors
                          (eikonal.clim:stream-character-width pane #\─))
                         8))
         (count (max 1 (floor room char-width))))
    (eikonal.clim:with-drawing-options (pane :ink eikonal.clim:+gray+)
      (format pane "~a~%" (make-string count :initial-element #\─)))))

(defun chat-draw-markdown-indented-block (pane marker marker-ink thunk &key bar)
  "画一个带悬挂缩进的块：MARKER 画在左边，正文（THUNK）从 MARKER 右边起排。

列表项 / 引用原先只把 `• ` / `1. ` / `│ ` 写在行首，长起来交给窗格 `:wrap`，续行就回到
页区左沿（16），看起来像另起一段、而不是同一项。这里用 CLIM 的 `WITH-TEMPORARY-MARGINS`
把**这一块的页区左沿**挪到正文起点，续行于是和第一行文字对齐；MARKER 在临时页区外面画，
不跟着缩进。画完把光标 x 摆回原处（y 已经由 `TERPRI` 往下走了一行）。

BAR 为真时（引用）不画 `│ ` 那个字，改成在整块左边画一条 2 像素竖线（一条输出记录）：
dsh web 的引用是 CSS `border-left`，每一行都有；只画第一行那个 `│` 会让续行像普通缩进
段落。竖线画在 MARKER 的宽度以内，不会压到正文。"
  (multiple-value-bind (x0 y0)
      (eikonal.clim:stream-cursor-position pane)
    (let* ((marker-width (or (ignore-errors
                              (eikonal.clim:stream-string-width pane marker))
                             0))
           (indent (+ x0 marker-width)))
      (unless bar
        (eikonal.clim:with-drawing-options (pane :ink marker-ink)
          (format pane "~a" marker)))
      (setf (eikonal.clim:stream-cursor-position pane) (values indent y0))
      (eikonal.clim.extensions:with-temporary-margins
          (pane :left `(:absolute ,indent))
        (funcall thunk)
        (terpri pane))
      (when bar
        (let ((y-end (nth-value 1 (eikonal.clim:stream-cursor-position pane))))
          (eikonal.clim:stream-close-text-output-record pane)
          (let ((record
                  (eikonal.clim:with-output-to-output-record
                      (pane 'eikonal.clim:standard-sequence-output-record)
                    (eikonal.clim:draw-rectangle* pane (+ x0 4) y0 (+ x0 6) y-end
                                                  :filled t :ink marker-ink))))
            (eikonal.clim:stream-add-output-record pane record))))
      (setf (eikonal.clim:stream-cursor-position pane)
            (values x0 (nth-value 1 (eikonal.clim:stream-cursor-position pane)))))))

(defparameter +chat-heading-size-steps+
  (mapcar (lambda (n) (round (* n *ui-scale*))) '(13 9 7 0 0 0))
  "Markdown 标题相对正文字号的增量，按 H1…H6。

dsh web 的 markdown 标题是 21/19/18/14 px（正文 14）；面板正文 26，按同一比例就是
39/35/33/26。原来取 +8/+5/+3/+1（34/31/29/27），H1 比 dsh web 的比例小一截、H4 反而
大一档；这里按 dsh web 的比例重排。H4 以下与正文同号（仍用标题黑体，靠字重区分）。")

(defun chat-heading-size (level)
  "H1…H6 的字号（像素）；LEVEL 不合法时按 H1。"
  (let* ((level (or level 1))
         (level (if (and (integerp level) (<= 1 level 6)) level 1)))
    (+ *font-size* (nth (1- level) +chat-heading-size-steps+))))

(defparameter +chat-table-border-ink+ (eikonal.clim:make-gray-color 0.72)
  "Markdown 表格的竖线 / 表头横线颜色。")

(defparameter +chat-table-cell-padding+ (round (* 8 *ui-scale*))
  "表格单元格左右各留的像素。dsh web 的表格单元有横向内边距；4 时文字几乎贴着竖线，
  2026-10-17 改成 8。")

(defparameter +chat-table-outer-border-ink+ (eikonal.clim:make-gray-color 0.78)
  "表格外框的颜色（比内部竖线略深一点，但仍是淡灰）。0.82 在真窗里偏淡，2026-10-17
改成 0.78。")

(defparameter +chat-table-header-ink+ (eikonal.clim:make-gray-color 0.95)
  "表格表头那一行的浅灰底（dsh web 的表头有底色）。0.965 在真窗里几乎和白底一样，
2026-10-17 改成 0.95。")

(defun chat-table-fit-widths (pane widths available)
  "把列宽 WIDTHS 缩到总宽（含竖线）不超过 AVAILABLE；最小每列 8 像素。"
  (let* ((sep-width (chat-string-width pane " │ "))
         (space (max 1 (or (ignore-errors
                             (eikonal.clim:stream-character-width pane #\Space))
                           1))))
    (loop
      for total = (+ (reduce #'+ widths) (* sep-width (1- (length widths))))
      while (> total available)
      do (let* ((widest (reduce #'max widths))
                (index (position widest widths)))
           (when (<= widest 8) (return))
           (decf (nth index widths) space)))
    widths))

(defun chat-runs-text (runs)
  "把 run 表拼回纯文本（量宽 / 截断用）。"
  (with-output-to-string (out)
    (dolist (run runs)
      (write-string (or (getf run :text) "") out))))

(defun chat-table-draw-cell (pane runs text width align style ink)
  "在当前位置画一个单元格：RUNS 有样式就按 run 画，放不下就截纯文本补「…」。

画完把光标摆到「单元格左沿 + WIDTH」，后面的竖线 / 下一列从这个位置起排；这样不管
单元格里是粗体、行内代码还是普通字，列边界都不会漂。
"
  (let* ((x (nth-value 0 (eikonal.clim:stream-cursor-position pane)))
         (y (nth-value 1 (eikonal.clim:stream-cursor-position pane)))
         (text (or text ""))
         (truncated-p nil)
         (shown text)
         (shown-width 0)
         (padding 0)
         (left 0))
    (eikonal.clim:with-text-style (pane style)
      (let ((text-width (chat-string-width pane text)))
        (if (> text-width width)
            (setf truncated-p t
                  shown (chat-fold-fit pane text width)
                  shown-width (chat-string-width pane shown))
            (setf shown-width text-width))
        (setf padding (max 0 (- width shown-width)))
        (setf left (case align
                     (:right padding)
                     (:center (floor padding 2))
                     (t 0)))))
    (setf (eikonal.clim:stream-cursor-position pane) (values (+ x left) y))
    (if (and (not truncated-p) runs)
        (chat-draw-markdown-runs pane runs style ink)
        (eikonal.clim:with-text-style (pane style)
          (eikonal.clim:with-drawing-options (pane :ink ink)
            (format pane "~a" shown))))
    (setf (eikonal.clim:stream-cursor-position pane) (values (+ x width) y))))

(defun chat-draw-markdown-table (pane block base-style base-ink)
  "把 `:TABLE` 块画成一张对齐的表格：表头加粗、竖线 `│`、表头下面一条 `─`。

单元格按**行内 run** 画（粗体 / 行内代码 / 链接保留），列宽按纯文本的像素宽算；总宽超过
页宽就从最宽列开始缩，单元格放不下截纯文本补「…」。列宽是像素，所以中英文混排也能对齐。
"
  (let* ((header (getf block :header))
         (rows (getf block :rows))
         (aligns (getf block :aligns))
         (cols (length header))
         (header-runs (or (getf block :header-runs)
                          (mapcar (lambda (cell) (list (list :text cell))) header)))
         (row-runs (or (getf block :row-runs)
                       (mapcar (lambda (row)
                                 (mapcar (lambda (cell) (list (list :text cell)))
                                         row))
                               rows)))
         (x0 (nth-value 0 (eikonal.clim:stream-cursor-position pane)))
         (right (chat-page-right-edge pane))
         (available (max 40 (- right x0)))
         (widths
           (loop for col below cols
                 collect (+ +chat-table-cell-padding+
                            (loop for runs in (cons header-runs row-runs)
                                  maximize (chat-string-width
                                            pane (chat-runs-text (nth col runs)))))))
         (widths (chat-table-fit-widths pane widths available))
         (header-style (eikonal.clim:merge-text-styles
                        (eikonal.clim:make-text-style nil :bold nil)
                        base-style))
         (total (+ (reduce #'+ widths)
                   (* (chat-string-width pane " │ ") (1- cols))))
         (y0 (nth-value 1 (eikonal.clim:stream-cursor-position pane)))
         (header-height (+ (eikonal.clim:text-style-ascent header-style pane)
                           (eikonal.clim:text-style-descent header-style pane))))
    ;; 表头那一行先铺一层浅灰底；画完再把光标放回表头左上，正文照常排。
    (eikonal.clim:with-drawing-options (pane :ink +chat-table-header-ink+)
      (eikonal.clim.extensions:draw-rounded-rectangle*
       pane x0 y0 (+ x0 total) (+ y0 header-height)
       :radius 4 :filled t))
    ;; 整张表外面再套一个圆角外框；画在表头底色之后、文字之前，边框不会被底色盖住。
    (let* ((line-height (max 1 (or (ignore-errors
                                     (eikonal.clim:stream-line-height pane))
                                   39)))
           (table-bottom (+ y0 (* line-height (+ 2 (length rows))))))
      (eikonal.clim:with-drawing-options (pane :ink +chat-table-outer-border-ink+)
        (eikonal.clim.extensions:draw-rounded-rectangle*
         pane x0 y0 (+ x0 total) table-bottom
         :radius 8 :filled nil :line-thickness 1)))
    (setf (eikonal.clim:stream-cursor-position pane) (values x0 y0))
    (labels ((draw-row (cells cell-runs style)
               (let ((y (nth-value 1 (eikonal.clim:stream-cursor-position pane)))
                     (x x0))
                 (loop for cell in cells
                       for runs in cell-runs
                       for align in aligns
                       for width in widths
                       for index from 0
                       do (setf (eikonal.clim:stream-cursor-position pane)
                                (values x y))
                          (chat-table-draw-cell pane runs (chat-runs-text runs)
                                                width align style base-ink)
                          (when (< index (1- cols))
                            (setf (eikonal.clim:stream-cursor-position pane)
                                  (values (+ x width) y))
                            (eikonal.clim:with-drawing-options
                                (pane :ink +chat-table-border-ink+)
                              (format pane " │ "))
                            (incf x (+ width (chat-string-width pane " │ ")))))
                 (terpri pane))))
      (draw-row header header-runs header-style)
      (let* ((char-width (max 1 (or (ignore-errors
                                      (eikonal.clim:stream-character-width pane #\─))
                                    8))))
        (eikonal.clim:with-drawing-options (pane :ink +chat-table-border-ink+)
          (format pane "~a~%"
                  (make-string (max 1 (floor total char-width))
                               :initial-element #\─))))
      (loop for row in rows
            for runs in row-runs
            do (draw-row row runs base-style)))))


(defun chat-draw-markdown-block (pane block base-style base-ink)
  "画一个块（见 EIKONAL.CHAT 的 CHAT-MARKDOWN-BLOCKS）。"
  (case (getf block :kind)
    (:blank (terpri pane))
    (:rule (chat-draw-markdown-rule pane))
    (:heading
     (let* ((level (or (getf block :level) 1))
            (size (chat-heading-size level)))
       (chat-draw-markdown-runs pane (getf block :runs) base-style base-ink
                                :size size :family *chat-heading-font-family*)
       (terpri pane)))
    (:table
     (chat-draw-markdown-table pane block base-style base-ink))
    (:bullet
     (chat-draw-markdown-indented-block
      pane "• " base-ink
      (lambda ()
        (chat-draw-markdown-runs pane (getf block :runs) base-style base-ink))))
    (:numbered
     (chat-draw-markdown-indented-block
      pane (format nil "~a " (getf block :marker)) base-ink
      (lambda ()
        (chat-draw-markdown-runs pane (getf block :runs) base-style base-ink))))
    (:quote
     (chat-draw-markdown-indented-block
      pane "│ " eikonal.clim:+gray+
      (lambda ()
        (chat-draw-markdown-runs pane (getf block :runs) base-style base-ink
                                 :ink eikonal.clim:+gray+))
      :bar t))
    (:code
     ;; CHAT-DRAW-MARKDOWN 会把相邻的 :CODE 块并成一组交给
     ;; CHAT-DRAW-MARKDOWN-CODE-BLOCK；这一支只兜底单块调用。
     (chat-draw-markdown-code-block pane (list block)))
    (t
     (chat-draw-markdown-runs pane (getf block :runs) base-style base-ink)
     (terpri pane))))

(defun chat-draw-markdown (pane message text)
  "把助手回答的 Markdown 画成富文本：本地解析（EIKONAL.CHAT 的 CHAT-MARKDOWN-BLOCKS），
按块与 run 分段画。**不调用云端模型**，解析全在本机。

相邻的 `:CODE` 块并成一组交给 CHAT-DRAW-MARKDOWN-CODE-BLOCK（一整张灰底卡片）；别的块
逐块画。"
  (declare (ignore text))
  (let ((base-style (chat-message-text-style message))
        (base-ink (chat-message-ink message))
        (blocks (chat:chat-message-markdown-blocks message))
        (previous nil))
    (loop while blocks
          do (let ((block (first blocks)))
               (cond
                 ((eq (getf block :kind) :code)
                  (let ((codes '()))
                    (loop while (and blocks
                                     (eq (getf (first blocks) :kind) :code))
                          do (push (pop blocks) codes))
                    (chat-draw-markdown-code-block pane (nreverse codes))
                    (setf previous (car (last codes)))))
                 (t
                  ;; dsh web 的标题有上下 margin；Markdown 里没写空行时这里补一档空行，
                  ;; 免得标题贴住上一段 / 下一段。已经有 `:BLANK` 的不重复补。
                  (when (and (eq (getf block :kind) :heading)
                             previous
                             (not (eq (getf previous :kind) :blank)))
                    (terpri pane))
                  (pop blocks)
                  (chat-draw-markdown-block pane block base-style base-ink)
                  (when (and (eq (getf block :kind) :heading)
                             blocks
                             (not (eq (getf (first blocks) :kind) :blank)))
                    (terpri pane))
                  (setf previous block)))))))
