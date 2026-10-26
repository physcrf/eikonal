;;;; chat-render.lisp --- 聊天面板共享的样式与 Markdown / 实时行口径。
;;;;
;;;; 旧消息面板已经不在了：新窗格（CHAT-TRANSCRIPT-VIEW.LISP）把消息排成带样式的行，
;;;; 再按页画。这个文件只留**两边都会用到**的东西：
;;;;
;;;;   - 一条消息的 presentation（Shift+左键 describe 用）；
;;;;   - 用户消息的配色 / 宽度 / 圆角常量，时间格式；
;;;;   - 实时思考/回答那一行的尾部截取与折行；
;;;;   - Markdown 的标题字号、字体族与 run 样式；
;;;;   - 代码卡 / 表格的配色常量。
;;;;
;;;; 具体怎么画（用户气泡、代码卡、表格、图标、光标）都在 CHAT-TRANSCRIPT-VIEW.LISP。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 一条聊天消息的 presentation
;;; ---------------------------------------------------------------------------
;;; 新窗格在每一行文字外面记一条 presentation；Shift+左键走 translator 的 describe，
;;; 普通左键仍落文本光标。

(eikonal.clim:define-presentation-type chat-message-presentation ())

(defmethod inline-object-presentation-type ((message eikonal.chat:chat-message))
  "The presentation type a chat message is recorded under."
  'chat-message-presentation)

(eikonal.clim:define-presentation-method eikonal.clim:present
    (object (type chat-message-presentation) stream view &key)
  "Present MESSAGE's text when a command asks for it."
  (let ((view view))
    (declare (ignore view))
    (format stream "~a" (eikonal.chat:chat-message-text object))))

(eikonal.clim:define-presentation-method eikonal.clim:highlight-presentation
    ((type chat-message-presentation) record stream state)
  "聊天消息不做悬停高亮：鼠标扫过文字时不该重画字形 / 画框。"
  (let ((type type) (record record) (stream stream) (state state))
    (declare (ignore type record stream state))
    nil))

(defun chat-dispatch-presentation-click (pane event)
  "Dispatch PANE's pointer EVENT to the presentation under it, answering T when
a translator ran.

Only a gesture with an applicable translator reaches THROW-HIGHLIGHTED-PRESENTATION;
the chat message translator uses Shift + left, so a plain click still falls through
to the text-cursor hit test."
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
            (when (and presentation translator)
              (eikonal.clim:throw-highlighted-presentation presentation context event)
              t))))
    (error () nil)))

;;; ---------------------------------------------------------------------------
;;; 你发的消息：配色、宽度、时间
;;; ---------------------------------------------------------------------------

(defparameter +chat-user-message-right-margin+ (round (* 20 *ui-scale*))
  "你的消息**正文**右边给面板边沿留的空白（像素）。")

(defparameter +chat-user-message-max-width-fraction+ 0.82
  "你的消息最多占可用宽度的几分之几（dsh web userStack 的 82% 上限）。")

(defparameter +chat-user-message-fill-ink+ (eikonal.clim:make-rgb-color 0.93 0.96 1.00)
  "你自己那条消息的**浅蓝填充**色（只填充、不描边）。")

(defun chat-user-message-fill-ink ()
  "用户消息气泡的底色：优先主题的 `chat-user' face。"
  (or (ignore-errors (theme:face-ink :chat-user :background nil))
      +chat-user-message-fill-ink+))

(defparameter +chat-user-message-border-padding-x+ (round (* 14 *ui-scale*))
  "气泡左右两条边离正文各留多少像素（向 dsh 用户气泡的 16px 横向内边距靠）。")

(defparameter +chat-user-message-border-padding-y+ (round (* 5 *ui-scale*))
  "气泡上下两条边离正文各留多少像素。")

(defparameter +chat-user-message-border-radius+ (round (* 20 *ui-scale*))
  "气泡的圆角半径（dsh web 的 --dsw-radius-xl: 20px）。")

(defun chat-user-message-p (message)
  "这条是不是**你自己发**的那条：`:USER` 的正文。"
  (and (eq (eikonal.chat:chat-message-role message) :user)
       (eq (eikonal.chat:chat-message-kind message) :text)))

(defun chat-format-message-time (message)
  "这条消息的发送时间，写成 `HH:MM`（本机时区）；没有时间戳就是 NIL。"
  (let ((stamp (eikonal.chat:chat-message-timestamp message)))
    (when stamp
      (multiple-value-bind (second minute hour) (decode-universal-time stamp)
        (declare (ignore second))
        (format nil "~2,'0d:~2,'0d" hour minute)))))

;;; ---------------------------------------------------------------------------
;;; 实时思考 / 回答：一行
;;; ---------------------------------------------------------------------------

(defparameter +chat-live-reasoning-tail-chars+ 4000
  "折行前只看正文尾部这么多字符：实时行只留一行，用不着每条分片都把整段重折一遍。")

(defun chat-wrap-lines (stream text width)
  "把 TEXT 按 WIDTH 像素贪心折成若干行，返回字符串列表。

**按字符折**（不是按词）：这里多半是中文，空格断不开；宽度现量。
空行也保留 —— 模型的思考里有换行时，每一行的形状才对得上。"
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
  "实时行要画的那**一行**：把尾部一截按窗宽折行，取最后一行（结尾的空行不算）。"
  (let* ((page (ignore-errors (eikonal.clim.extensions:stream-line-width stream)))
         (width (if (and page (> page 80)) (- page 28) 600))
         (lines (chat-wrap-lines stream (chat-live-reasoning-tail text) width))
         (last-nonempty (position-if-not (lambda (line) (zerop (length line)))
                                         lines :from-end t)))
    (or (and last-nonempty (nth last-nonempty lines)) "")))

;;; ---------------------------------------------------------------------------
;;; 助手回答的 Markdown：字号 / 字体族 / run 样式
;;; ---------------------------------------------------------------------------

(defun chat-markdown-message-p (message)
  "这条消息是不是「助手的正常回答」：只有这种消息渲染 Markdown。"
  (and (eq (eikonal.chat:chat-message-role message) :assistant)
       (eq (eikonal.chat:chat-message-kind message) :text)))

;;; 围栏代码块：颜色与圆角（绘制在新窗格；这里只留常量，两边口径一致）。
(defparameter +chat-code-block-radius+ (round (* 8 *ui-scale*)))
(defparameter +chat-code-block-ink+ (eikonal.clim:make-gray-color 0.955))

(defun chat-code-block-ink ()
  "代码块底色：优先主题的 `chat-code' face。"
  (or (ignore-errors (theme:face-ink :chat-code :background nil))
      +chat-code-block-ink+))
(defparameter +chat-code-block-border-ink+ (eikonal.clim:make-gray-color 0.88))
(defparameter +chat-code-block-header-ink+ (eikonal.clim:make-gray-color 0.92))

(defun chat-code-block-border-ink ()
  (or (ignore-errors (theme:face-ink :chat-code-border :foreground nil))
      +chat-code-block-border-ink+))

(defun chat-code-block-header-ink ()
  (or (ignore-errors (theme:face-ink :chat-code-header :background nil))
      +chat-code-block-header-ink+))

;;; 标题用真 Bold 黑体：系统里的 Noto Sans CJK Bold（CFF / .ttc，经 FreeType），
;;; 没有再退回纯 .ttf 的 LXGW Neo XiHei。
(defparameter *chat-heading-freetype-fonts*
  '((:path #p"/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc" :index 2)))
(defparameter *chat-heading-truetype-fonts*
  '(#p"/usr/share/texlive/texmf-dist/fonts/truetype/public/lxgw-fonts/LXGWNeoXiHei.ttf"))

(defun chat-register-heading-font-family ()
  "把标题黑体注册成 CLIM 的 :HEI 族；注册到给 T，否则 NIL。"
  (let ((freetype (find-if (lambda (source) (probe-file (getf source :path)))
                           *chat-heading-freetype-fonts*))
        (truetype (find-if #'probe-file *chat-heading-truetype-fonts*))
        (faces '(:roman :bold :italic (:bold :italic) (:italic :bold))))
    (cond (freetype
           (dolist (face faces t)
             (pushnew (cons (list :hei face) freetype)
                      eikonal.clim.truetype:*freetype-families/faces*
                      :test #'equal :key #'car)))
          (truetype
           (dolist (face faces t)
             (pushnew (cons (list :hei face) truetype)
                      eikonal.clim.truetype:*families/faces*
                      :test #'equal :key #'car)))
          (t nil))))

(defparameter *chat-heading-font-family*
  (and (chat-register-heading-font-family) :hei)
  "助手回答里 Markdown 标题用的族：:HEI（黑体）。没有那份字体文件就是 NIL。")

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

(defparameter +chat-heading-size-steps+
  (mapcar (lambda (n) (round (* n *ui-scale*))) '(13 9 7 0 0 0))
  "Markdown 标题相对正文字号的增量，按 H1…H6（照 dsh web 的 21/19/18/14）。")

(defun chat-heading-size (level)
  "H1…H6 的字号（像素）；LEVEL 不合法时按 H1。"
  (let* ((level (or level 1))
         (level (if (and (integerp level) (<= 1 level 6)) level 1)))
    (+ *font-size* (nth (1- level) +chat-heading-size-steps+))))

;;; 表格：新窗格按字符网格排版，这里只留配色。
(defparameter +chat-table-outer-border-ink+ (eikonal.clim:make-gray-color 0.78))
(defparameter +chat-table-header-ink+ (eikonal.clim:make-gray-color 0.95))

(defun chat-table-outer-border-ink ()
  (or (ignore-errors (theme:face-ink :chat-table-border :foreground nil))
      +chat-table-outer-border-ink+))

(defun chat-table-header-ink ()
  (or (ignore-errors (theme:face-ink :chat-table-header :background nil))
      +chat-table-header-ink+))
