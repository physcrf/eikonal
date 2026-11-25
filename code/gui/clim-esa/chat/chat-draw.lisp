;;; 聊天绘制辅助：ink、宽度、标题、目录/model 行。
;;; 显示函数见 CHAT.LISP / CHAT-COMPOSER.LISP；折叠状态见 CHAT-FOLD-STATE.LISP。
(cl:in-package #:eikonal.editor.base)

(defun chat-transcript-cursor-ink ()
  "聊天窗格光标的底色：优先主题的 `cursor' face，取不到才用旧常量。"
  (or (with-noted-errors () (theme:face-ink :cursor :background nil))
      +chat-transcript-cursor-ink+))

(defparameter +chat-fold-ink+ (eikonal.clim:make-gray-color 0.50)
  "**过程噪音**（思考 / 工具调用 / 工具结果 / 打断）用的灰：折叠行那一行、展开后的正文、
实时思考框都是它。

原来是 CLIM 的 `+GRAY+`（0.7451，偏「银灰」）。用户 2026-10-15 报「折叠的消息灰色有点淡」
—— 白底上太浅、读着费劲。这里换成自定的中灰 0.50：比正文黑淡（过程噪音不该抢正文的风头），
但读得清。想再深/再浅改这一个数就行（正文黑与报错红都不动）。")

(defun chat-fold-ink ()
  "折叠摘要/过程行的墨色：优先主题的 `shadow' face。"
  (or (with-noted-errors () (theme:face-ink :shadow :foreground nil))
      +chat-fold-ink+))

(defun chat-assistant-ink ()
  "助手正文的墨色：优先主题的 `chat-assistant' face，取不到才用正文黑。"
  (or (with-noted-errors () (theme:face-ink :chat-assistant :foreground nil))
      eikonal.clim:+black+))

(defun chat-warning-ink ()
  "聊天里的警告墨色：优先主题的 `warning' face，取不到才用旧橙色。"
  (or (with-noted-errors () (theme:face-ink :warning :foreground nil))
      (eikonal.clim:make-rgb-color 0.60 0.40 0.00)))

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
    ((:reasoning) (chat-fold-ink))
    ((:interrupt) (chat-warning-ink))
    ((:text) (if (eq (eikonal.chat:chat-message-role message) :assistant)
                 (chat-assistant-ink)
                 eikonal.clim:+black+))
    (:question eikonal.clim:+blue+)
    (t eikonal.clim:+black+)))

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

;;; 折叠/展开、点击命中与图标记录不在这个文件：当前显示走 document surface 的投影，
;;; 展开状态在 CHAT-FOLD-STATE.LISP，命中在 surface 的节点/区间上。旧自绘窗格的
;;; 折叠框、图标输出记录与实时框说明已随 T8c-3③ 删除；这里只剩配色与宽度/标题辅助。

(defun chat-string-width (stream string)
  "STRING 在 STREAM 上有多宽（像素）。量不到按 0 算。"
  (or (with-noted-errors () (eikonal.clim:stream-string-width stream string)) 0))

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
  (let* ((frame (with-noted-errors () (eikonal.clim:pane-frame stream)))
         (top (and frame (with-noted-errors ()
                          (eikonal.clim:frame-top-level-sheet frame))))
         (x (with-noted-errors ()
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
    (let ((title (with-noted-errors ()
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
         (page (with-noted-errors () (eikonal.clim.extensions:stream-line-width stream))))
    (let ((room0 (chat-visible-line-width stream page)))
      (if (null room0)
          ;; 量不到宽度（不是流窗格）：照老样子拼一行就是了。
          (format nil "~{~a~^  ~}" (remove nil (list directory title model)))
          (let* ((space (or (with-noted-errors ()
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
