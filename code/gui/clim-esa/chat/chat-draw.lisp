;;; 聊天绘制辅助：ink、折叠摘要、宽度、目录/model 行。
;;; 显示函数见 CHAT.LISP / CHAT-COMPOSER.LISP。
(cl:in-package #:eikonal.editor.base)

(defun chat-transcript-cursor-ink ()
  "聊天窗格光标的底色：优先主题的 `cursor' face，取不到才用旧常量。"
  (or (ignore-errors (theme:face-ink :cursor :background nil))
      +chat-transcript-cursor-ink+))

(defparameter +chat-fold-ink+ (eikonal.clim:make-gray-color 0.50)
  "**过程噪音**（思考 / 工具调用 / 工具结果 / 打断）用的灰：折叠行那一行、展开后的正文、
实时思考框都是它。

原来是 CLIM 的 `+GRAY+`（0.7451，偏「银灰」）。用户 2026-10-15 报「折叠的消息灰色有点淡」
—— 白底上太浅、读着费劲。这里换成自定的中灰 0.50：比正文黑淡（过程噪音不该抢正文的风头），
但读得清。想再深/再浅改这一个数就行（正文黑与报错红都不动）。")

(defun chat-fold-ink ()
  "折叠摘要/过程行的墨色：优先主题的 `shadow' face。"
  (or (ignore-errors (theme:face-ink :shadow :foreground nil))
      +chat-fold-ink+))

(defun chat-error-ink ()
  "聊天里的报错墨色：走 rich-text 的 content face 解析（:error）。"
  (eikonal.rich-text:content-face-ink :error eikonal.clim:+red+))

(defun chat-message-ink (message)
  "一条消息用什么颜色画：**报错是红的**（`:error` 那种，以及带 error-p 的「工具报错」），
别的工具过程（思考、工具调用、没出错的工具结果）是折叠灰（见 +CHAT-FOLD-INK+），
问题显眼一点，正文是黑的。"
  (case (eikonal.chat:chat-message-kind message)
    (:error (chat-error-ink))
    ;; 合并后的工具行仍是 :TOOL-CALL（见 CHAT-MERGE-TOOL-CALL-AND-RESULT），
    ;; 结果报错也要红。
    ((:tool-call :tool-result) (if (eikonal.chat:chat-message-error-p message)
                                   (chat-error-ink)
                                   (chat-fold-ink)))
    ((:reasoning :interrupt) (chat-fold-ink))
    (:question eikonal.clim:+blue+)
    (t eikonal.clim:+black+)))
;;; ---------------------------------------------------------------------------
;;; 长消息（含思考）：略缩框
;;; ---------------------------------------------------------------------------
;;;
;;; 模型想什么、工具调用的参数与工具结果都可以很长（一个回合几十上百行，会话里工具结果
;;; 能到几万字），全铺在面板上会把对话挤没，也让每次整段重画去排那几十万字符。所以**要
;;; 折的消息一律画成一个框**：默认略缩成一行摘要（单条是「[图标] 标题 · 一句话总结」，那句
;;; 总结由本地模型现生成、等待时先显示正文第一句的本机预览，见 CHAT-FOLD-ITEM-SUMMARY），
;;; **点那个框**展开成全文，再点一下收回。展开状态按**消息对象**记（同一个会话
;;; 里可以只展开你关心的那几段）；键盘另有 `C-x t` 一条「全部展开 / 全部收起」。
;;;
;;; **一串过程内容里还能逐行展开**（用户 2026-10-13 要的，照 dsh web 的行级 DisclosureRow）：
;;; 两个正式回答之间的东西并成一个框（见 CHAT-TRANSCRIPT-ITEMS）—— 具体说是**助手两段
;;; 正文之间**（正式回答与中间叙述都不折，都会把截断串，见 CHAT-MESSAGE-DEFAULT-FOLD-P），
;;; 整串收着时只有一行总账；
;;; 展开之后**总账那一行留着**（它是整串的抬头，也是折叠回去的把手），里面**每一条**各是
;;; 一个自己的折叠行（图标 + 标题 · 摘要），缩进 16 px 接在抬头下面 —— 整串仍是一个框
;;; 包着这些行，而不是把抬头换成它们（用户 2026-11-04 报「总账行展开之后无法再折叠」，
;;; 要「总账行是一个总框包含其他折叠行」；投影见 CHAT-SESSION-FLAT-NODES 的
;;; `:GROUP-HEADER` / `:GROUP-MEMBER`）。点哪条翻哪条。串自己的状态与成员各自的状态
;;; 分开两个 FOLD-STATE（*CHAT-EXPANDED-GROUPS* / *CHAT-EXPANDED-MESSAGES*，见
;;; CHAT-FOLD-STATE.LISP；机制在核心系统 EIKONAL.FOLD）。
;;;
;;; 那一行不跟耗时（2026-10-15 起照 DSH 默认：它的单行没有耗时，用时在回合那一级）；
;;; 原来那句「（点一下展开 / 收起）」用户嫌它没用，早去掉了，之后一直靠行尾那个箭头表示
;;; 「这里能点」——**2026-10-15 连箭头也去掉了**（用户要的）。于是这一行**没有任何「能点」
;;; 的视觉提示**了，只剩点上去会翻；可点区域不受影响，命中只看 y（见 CHAT-FOLDED-REGION-AT）。
;;;
;;; 折哪些、摘要写什么由**语言中立那一层**判断（EIKONAL.CHAT 的
;;; CHAT-MESSAGE-DEFAULT-FOLD-P / CHAT-MESSAGE-FOLD-SUMMARY，见 code/chat/fold.lisp）：
;;; **助手写的正文一律整段铺开** —— 正式回答（助手那步没有工具调用的 text，FINAL-P）与
;;; **中间叙述**（模型在两步工具调用之间写的说明）都不折、也不并进过程块（用户 2026-10-15
;;; 要「中间叙述不折叠，也不放进折叠框」）；**要折的只有过程噪音** —— 思考、工具调用与
;;; 结果；报错、打断、系统消息也不折（DSH 默认把 turn-error 当独立节点），它们整段显示、
;;; 也把过程串截断；你的消息与模型提问照旧整段显示。一串要折的内容里含报错时框画成红色
;;; （见 CHAT-FOLD-ITEM-INK）。这里只管画框、记区间、翻状态 —— 思考框那套原样推广过来。
;;;
;;; **回合跑着时也折，只是先不并串**（用户 2026-10-13 改的口径）：会话状态是 `:RUNNING`
;;; 时，判断在语言中立那一层不并串（CHAT-TRANSCRIPT-ITEMS 的 `:RUNNING` 关键字），每条过程
;;; 各自成一项、由 CHAT-DRAW-ITEM 各折成**自己那一行**摘要；收尾那一下才并成最终那一条
;;; 总账。模型正在生成的那段思考另有一个固定一行的实时框（见 CHAT-DRAW-LIVE-REASONING）。
;;;
;;; 点得到哪一块，靠显示时记下的纵向区间：面板每次整段重画，画每个框 / 每条成员行之后
;;; 取**它那条输出记录**的外接矩形，得到 (item y1 y2)（不是文本光标，理由见
;;; CHAT-DRAW-FOLDED）；HANDLE-EVENT 拿点击的 y 去撞这些区间（有多个同时盖住时取最矮
;;; 那条，见 CHAT-FOLDED-REGION-AT），于是成员行不会跟整串那行总账抢点击。

;;; 展开状态与状态包装在 CHAT-FOLD-STATE.LISP（核心 EIKONAL.FOLD 的 FOLD-STATE）；
;;; 这里只剩聊天语义的配色（下面 CHAT-FOLD-ITEM-INK）。

(defun chat-fold-item-ink (item)
  "这一项用什么颜色画框：一串里**只要含报错就红**（整段之间藏过错误，摘要一行看不出全部，
  红色是最省事的一眼提示）；别的过程串是灰的；单条消息按它自己（见 CHAT-MESSAGE-INK）。"
  (cond
    ((consp item)
     (if (some (lambda (message)
                 (or (eq (eikonal.chat:chat-message-kind message) :error)
                     (eikonal.chat:chat-message-error-p message)))
               item)
         (chat-error-ink)
         (chat-fold-ink)))
    (t (chat-message-ink item))))

;;; ---------------------------------------------------------------------------
;;; 过程行前面那个图标（照 dsh web 的工具行）
;;; ---------------------------------------------------------------------------
;;;
;;; dsh web 每一行是「[图标] 标题 · 摘要 [chevron]」，行首那个图标是 ui-primitives 里
;;; 14–16 px 的**线稿**（VARIANT_ICONS：search=放大镜、read=带横线的文档框、bash=圆角框里的
;;; `>_`、write/edit=铅笔、code=井号、others=四角星；另加 web_search=子午线地球、
;;; reasoning=**交织的环结**（+ 中心一点）、todo_write=清单、提问=圈里的问号）。
;;;
;;; 面板原来拿一个字符顶替它们（⚛ ⌕ ⊕ ▤ ❯ ✎ λ ✦），而字符做不出地球、方框终端、文档框与
;;; 清单 —— 两边一直对不上（用户 2026-10-17：「图标和 dsh web 仍然没有对齐」）。现在这些
;;; 图标是**照那些 SVG 的几何在 16×16 网格上画**的，见 CHAT-ICONS.LISP：这里只负责给
;;; 「哪一档」（CHAT-MESSAGE-DISPLAY-CATEGORY）与把那 16 px 方框排进这一行。
;;;
;;; 图标画在**一条输出记录**里再挂到输出历史（CHAT-DRAW-CATEGORY-ICON-RECORD）：直接画的
;;; 墨不进输出历史，面板一滚动或重绘就没了（同 CHAT-DRAW-USER-MESSAGE-BORDER 那条实测）。

;;; ---------------------------------------------------------------------------
;;; 折叠行的排版：图标 + 标题 · 摘要，靠左一行，超宽截断
;;; ---------------------------------------------------------------------------
;;;
;;; 用户 2026-10-15 定的样子：**行首图标比正文显眼**（见 CHAT-ICONS.LISP 的 16 px 方框）、
;;; **不画边框**、**最右边的箭头去掉**。那之前是 2026-10-13 定的一套：[图标] 标题 · 摘要 …
;;; （空格顶开）箭头贴最右、整条外面套一个圆角框。箭头是这一行里唯一要贴右沿的东西，它一去，
;;; 「用空格把摘要顶开、让整行写满」那半截也跟着去 —— 现在就是靠左的一段文字。
;;;
;;; **行宽缩到文字宽度，点击不受影响**：命中只看 y（见 CHAT-FOLDED-REGION-AT，它不碰 x），
;;; 一行里点哪儿都翻这一项，所以不必再撑满整行去凑可点区域。
;;;
;;; 摘要可能很长（模型那句一般短；本机预览**不设字数上限** —— 正文第一句多长就多长，用户
;;; 2026-10-16 要的「显示长度根据面板宽度来定，不用提前省略号」），放不下就按**像素**截断
;;; 补「…」—— 不能让它自己折行：窗格的 `:END-OF-LINE-ACTION` 是 `:WRAP`，折出来的续行从
;;; 窗格左沿起排，行首那个图标就对不上了。截到哪儿为止由 +CHAT-FOLD-RIGHT-MARGIN+ 说了算。
;;;
;;; **边框不画了，那条框记录还得留着**：这一项的纵向区间（y1 y2）只有它给，点击就靠它
;;; （见 CHAT-DRAW-FOLDED 的注释）。所以还是拿 SURROUNDING-OUTPUT-WITH-BORDER 建记录，只是
;;; 让描边一笔不落：`:filled t` 时 CLIM 那两遍画法都不描边（bordered-output.lisp 里
;;; `:rounded` 那两条 —— over 那一遍被 `(and (not filled) …)` 挡掉，under 那一遍用的是
;;; **窗格自己的背景色**），面板底是白的，白底上填白＝看不见。

(defun chat-string-width (stream string)
  "STRING 在 STREAM 上有多宽（像素）。量不到按 0 算。"
  (or (ignore-errors (eikonal.clim:stream-string-width stream string)) 0))

(defun chat-reasoning-effort-label (effort)
  "把后端报的思考强度写成中文标签；不认识就原样显示。"
  (let ((key (and effort (string-downcase effort))))
    (cond ((or (null key) (string= key "")) nil)
          ((string= key "off") "关闭")
          ((string= key "low") "低")
          ((string= key "high") "高")
          ((string= key "max") "最高")
          (t effort))))

(defun chat-header-model-name (session)
  "这条会话用的模型名 + 思考强度（后端不报模型就给 NIL，比如自带的 echo 后端）。"
  (let* ((backend (eikonal.chat:chat-session-backend session))
         (model (and backend (eikonal.chat:chat-backend-model backend)))
         (effort (and backend (eikonal.chat:chat-backend-reasoning-effort backend)))
         (label (chat-reasoning-effort-label effort)))
    (cond ((and model label)
           (format nil "~a · 思考强度 ~a" model label))
          (model model)
          (t nil))))

(defun chat-fit-directory (stream directory room)
  "把 DIRECTORY **从前面丢整段**，直到不宽于 ROOM 像素；丢过就冠一个「…」。

末尾那几段才是有用的信息（`/home/crf/…/eikonal/` 里要看的是 eikonal），所以从前面丢。
一个都放不下就给 NIL —— 那就只画模型名（模型名短，留得住）。
没有 `/` 的（比如「（没有锚点）」那种标签）不截：它不是路径，截出来只会是怪字符串。

**为什么非截不可**：info 行只有一行高，那一行只要比窗格宽就会折行，折到第二行的部分
**看不见** —— 实测窗口 1600 时那一行 1420 像素（目录 1060 + 模型名 360）装得下，
缩到 1200（窗格 1248）时退化成「目录 + 两个空格 + 模型名」= 1460 像素，于是模型名被折出去，
看上去就是「缩放一下模型名就不见了」。"
  (if (<= (chat-string-width stream directory) room)
      directory
      (when (position #\/ directory)
        (let ((parts (delete "" (uiop:split-string directory :separator "/")
                             :test #'string=))
              (tail '())
              (best nil))
          (dolist (part (reverse parts) best)
            (push part tail)
            (let ((text (format nil "…/~{~a~^/~}/" tail)))
              (when (<= (chat-string-width stream text) room)
                (setf best text))))))))

(defun chat-visible-line-width (stream page)
  "这一行**看得见**的宽度（像素）：PAGE 与「窗口宽 - 窗格左边距」里小的那个。

PAGE 是 STREAM 自己那份可用宽度（`STREAM-LINE-WIDTH`），可**窗格不一定整条都在窗口里**：
status 窗格比顶层 sheet（就是窗口）宽 **48 像素**（实测 sheet 1600 时窗格 1648、sheet 1000
时 1048、sheet 1400 时 1448），右边那一截落在窗口外面 —— 画在那儿的东西（右对齐的模型名）
就是「不见了」。所以再拿窗口截一次。

量不到（不是流窗格、算不出窗格左边距）就把 PAGE 原样给它 —— 老样子总比不画好。"
  (unless page
    (return-from chat-visible-line-width nil))
  (let* ((frame (ignore-errors (eikonal.clim:pane-frame stream)))
         (top (and frame (ignore-errors
                          (eikonal.clim:frame-top-level-sheet frame))))
         (x (ignore-errors
             (round (nth-value
                     0
                     (eikonal.clim:transform-position
                      (eikonal.clim:sheet-native-transformation stream) 0 0)))))
         (visible (and top x
                       (- (round (eikonal.clim:bounding-rectangle-width
                                  (eikonal.clim:sheet-region top)))
                          x))))
    (if (and visible (plusp visible))
        (min page visible)
        page)))

(defun chat-fit-text (stream text room)
  "把 TEXT 缩到不宽于 ROOM 像素，超出补「…」；一个字符都放不下给 NIL。"
  (cond
    ((null text) nil)
    ((<= (chat-string-width stream text) room) text)
    (t
     (let ((ellipsis "…"))
       (loop for length downfrom (1- (length text)) to 1
             for candidate = (concatenate 'string (subseq text 0 length) ellipsis)
             when (<= (chat-string-width stream candidate) room)
               return candidate)))))

(defun chat-info-title (session)
  "info 行上「哪条对话」那一段：标题；空对话（没有用户消息）就不占地方。"
  (when session
    (let ((title (with-noted-errors ("chat-info-title:355")
                   (eikonal.chat:chat-session-display-title session))))
      (and title
           (not (string= title "（空对话）"))
           title))))

(defun chat-directory-and-model-line (stream session)
  "「目录在左、模型名在右」这一行的字符串 —— **窗口最下面那条 info 行用它**。

「后端：…    AI 管着：…」那一句不要了（用户要求）；目录与模型名在窗口底下这条 info
行里（见 GUI.LISP 的 DISPLAY-INFO），顶上的 AI 状态栏另有模型身份/思考强度。

宽度是拿 STREAM 量出来的：模型名靠右放，中间的空格按余量摊；**余量不够就把目录从前面截短**
（见 CHAT-FIT-DIRECTORY），免得那一行折行、把模型名折到看不见的地方去。取不到模型名（自带的
echo 后端）就只写目录。

可用宽度走 CHAT-VISIBLE-LINE-WIDTH（不只是窗格自己那份，还有窗口那一刀）。
`STREAM-LINE-WIDTH` 是 CLIM 扩展（`eikonal.clim` 没导出，在 `eikonal.clim.extensions`
里），所以这里按全名引。"
  (let* ((directory (chat-session-label session))
         (model (chat-header-model-name session))
         (title (chat-info-title session))
         (page (ignore-errors (eikonal.clim.extensions:stream-line-width stream))))
    (let ((room0 (chat-visible-line-width stream page)))
      (if (null room0)
          ;; 量不到宽度（不是流窗格）：照老样子拼一行就是了。
          (format nil "~{~a~^  ~}" (remove nil (list directory title model)))
          (let* ((space (or (ignore-errors
                             (eikonal.clim:stream-character-width stream #\Space))
                            0))
                 ;; 留一格保险：折行是按 PAGE 判的，算到刚好会擦边折出去。
                 (room (- room0 space))
                 (model-px (if model (chat-string-width stream model) 0))
                 ;; 标题最多占三分之一：目录和模型名都比它要紧，挤不下时先截标题。
                 (title-text (and title (chat-fit-text stream title
                                                       (max 0 (floor room 3)))))
                 (title-px (if title-text
                               (+ (chat-string-width stream title-text)
                                  (chat-string-width stream "  ·  "))
                               0))
                 (dir (chat-fit-directory stream directory
                                         (if model
                                             (max 0 (- room model-px title-px))
                                             room)))
                 (left (format nil "~{~a~^  ·  ~}" (remove nil (list dir title-text)))))
            (cond ((null model) left)
                  ((zerop (length left)) model)
                  (t (let* ((left-px (chat-string-width stream left))
                            (gaps (if (and (plusp space)
                                           (> room (+ left-px model-px)))
                                      (max 1 (floor (- room left-px model-px) space))
                                      1)))
                       (format nil "~a~a~a" left
                               (make-string gaps :initial-element #\Space)
                               model)))))))))

;;; ---------------------------------------------------------------------------
;;; 新窗格的折叠视图：项 → 文本 + 区间 + 折叠行
;;; ---------------------------------------------------------------------------
;;;
;;; 视图把 `CHAT-TRANSCRIPT-ITEMS` 的项排成带样式的行：正式回答整段铺开，过程内容
;;; 收成一行摘要，点摘要展开。光标、选区、点击、Tab 翻折都只认这份视图的 (行, 列)，
;;; 不碰 buffer 正文，也不给 2 万行做全量布局；具体样式在 CHAT-TRANSCRIPT-VIEW.LISP。
;;;
;;; 视图文本是**每次重画现拼**的：每条消息的文本已有缓存（CHAT-MESSAGE-TRANSCRIPT-TEXT），
;;; 拼 740k 字符是毫秒级；真正贵的是按窗格宽度折行，那一步本来就要做。
