;;;; chat-list.lisp --- `*Chats*` 对话清单（缓冲区 + 渲染 + 行↔会话）。
;;;;
;;;; 用户 2026-11-15 问「对话窗口管理系统」：原来只有 `C-x l` 的迷你缓冲补全，只能看
;;;; 当前工作区、不能命名/归档/删除。这里给一个真正的清单缓冲区（模式照
;;;; PACKAGES-MENU 的文本菜单那套）：
;;;;
;;;;   测试任务条收起来了吗…       eikonal · 11-15 13:52 · 12 条
;;;;   短消息时间戳               eikonal · 11-15 09:10 · 31 条   运行中
;;;;   harness 的 goal 投影       eikonal · 11-14 22:03 · 8 条
;;;;
;;;; 行首不画折叠箭头/状态点；当前**光标选择**的行用 `choice-selected` 整行蓝底，
;;;; 面板正在显示的那条只靠「当前」chip。标题/工作区/时间/条数各占固定显示列宽，
;;;; 超长用 `…` 截断；列用独立的等宽网格字形（不跟正文族走），所以显示列宽真的能
;;;; 对齐。清单还关掉阅读面的 60em 版心，整页窗口里铺满窗格。状态 chip 只在有话说
;;;; 时出现。每行底色是**整行底色**（铺满可用宽、相邻行之间不留缝），不是按文字
;;;; 宽度截出来的卡片。
;;;; 命令与键位在 CHAT-LIST-COMMANDS.LISP；数据是 `EIKONAL.CHAT` 的
;;;; CHAT-SESSION-LIST / CHAT-SESSION-SET-FOLDER。
;;;;
;;;; 清单是一个**普通缓冲区**，开在编辑区（M-x eikonal.editor.chat:list-chats / C-x l）：`RET` 让左侧面板
;;;; 显示那一行。面板跟着「当前标签页的锚点」走，所以打开会话时顺手把清单缓冲区的
;;;; `:CHAT-ANCHOR` 设成那条会话的锚点（见 BUFFER-ANCHOR 的覆盖），之后再切标签回来
;;;; 面板仍是这条对话。

(cl:in-package #:eikonal.editor.chat)

;;; 清单里**要能移光标选**（用户 2026-11-16 要求）：继承只读 surface 那张表，
;;; 方向键 / PageUp / PageDown / Home / End 才有落点；`q` / `Esc` 在本表里改回
;;; 「关清单」（父表那两个键是关窗/退出，清单是**一次性整页视图**，关掉就该销毁）。
(eikonal.clim:define-command-table chats-table
  :inherit-from (document-surface-table))

;; DEFINE-MODE 的 :COMMAND-TABLE 是符号求值后再引用；给它一个同名变量。
(defparameter chats-table 'chats-table)

(base:define-mode chats-mode
    (:description "Chats"
     :documentation
     "对话清单：RET 打开 · n 新建 · r 重命名 · a 归档 · d 删除 · u 恢复 ·
TAB 展开/收起一条 · S-TAB 全收/全开 · s 换范围（本工作区 / 全部 / 归档）· g 刷新 · q 退出。"
     :lighter "Chats"
     :priority 10
     :command-table chats-table)
  nil)

(defparameter +chats-title-width+ 34
  "清单里标题列的显示列宽（汉字按 2 列算）；超出用 `…` 截断。")

(defparameter +chats-workspace-width+ 16
  "清单里工作区列的显示列宽（汉字按 2 列算）；超出用 `…` 截断。")

(defparameter +chats-time-width+ 11
  "清单里最后活动列的显示列宽：`MM-DD HH:MM` 正好 11 列。")

(defparameter +chats-count-width+ 7
  "清单里条数列的显示列宽；超出用 `…` 截断。")

(defun chats-buffer-p (buffer)
  "BUFFER 是不是对话清单；NIL 直接答否。

NIL 不是「模式未知的缓冲区」：`.eikon` / `.md` 这类 tree 页面根本没有 buffer
（`(current-buffer)` 给 NIL）。以前这里照样去问 BUFFER-MODE，Escape 在页面上按
一下就经 WITH-NOTED-ERRORS 往错误收件箱记一条 NO-APPLICABLE-METHOD，底部状态栏
从此挂着红字「错误 1」（用户 2026-12-04 报）。"
  (and buffer
       (typep buffer 'base:buffer)
       (eq (with-noted-errors () (base:buffer-mode buffer)) chats-mode)))

(defmethod eikonal.editor.surface:document-surface-measure-cap-p
    ((pane eikonal.editor.surface:document-surface-pane))
  "清单是整页网格：不走阅读面的 60em 版心（封顶 + 居中）。

用户把正文族设成比例字体（例如 HarmonyOS Sans SC）后，清单缓冲区会被当成
阅读面套上 60em 版心；不关掉版心，列表就只剩页面中间一列。"
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (document (and session (base:session-document session))))
    (if (chats-buffer-p document)
        nil
        (call-next-method))))

(defun find-chats-buffer (&optional (frame eikonal.clim:*application-frame*))
  (and frame
       (typep frame 'eikonal)
       (find-if #'chats-buffer-p (eikonal.clim.esa.frame:buffers frame))))

(defun chats-list-scope (buffer)
  "清单范围：`:WORKSPACE`（本工作区）/ `:ALL`（全部工作区）/ `:ARCHIVED`（归档+废纸篓）。"
  (or (base:buffer-local-value buffer :chats-scope) :workspace))

(defun (setf chats-list-scope) (scope buffer)
  (setf (base:buffer-local-value buffer :chats-scope) scope))

(defun chats-list-anchor (buffer)
  "清单盯的工作区：打开时记下来；没有就退回进程当前目录。"
  (or (base:buffer-local-value buffer :chat-anchor)
      (uiop:ensure-directory-pathname (uiop:getcwd))))

(defun (setf chats-list-anchor) (anchor buffer)
  (setf (base:buffer-local-value buffer :chat-anchor)
        (and anchor (uiop:ensure-directory-pathname anchor))))

(defun chats-scope-folders (scope)
  (ecase scope
    (:workspace '(:inbox))
    (:all '(:inbox))
    (:archived '(:archived :trash))))

(defun chats-sessions (&optional (buffer (current-buffer)))
  "当前这一份清单里的会话（与行一一对应）；渲染时记进缓冲区。"
  (base:buffer-local-value buffer :chats-sessions '()))

(defun chats-current-session (&optional (buffer (current-buffer)))
  "光标所在行对应的会话；表头/空行给 NIL。

行表在渲染时记进 `:CHATS-LINE-SESSIONS`：折叠之后一条对话会占好几行。"
  (let* ((line (current-line-number buffer))
         (map (base:buffer-local-value buffer :chats-line-sessions #())))
    (and line (>= line 0) (< line (length map))
         (aref map line))))

(defparameter +chats-selection-tag+ :chats-selection
  "当前选择的整行蓝底用的装饰 tag；改选时按它整批摘掉。")

(defvar *chats-rendering-p* nil
  "重画清单期间为真：重画自己会挂选择底色，别让光标旁路再触发一次整块重画。")

(defun chats-heading-line-for (buffer line)
  "LINE 所在的那条对话标题行；表头/空行给 NIL。"
  (let ((headings (base:buffer-local-value buffer :chats-heading-lines '())))
    (and line
         (car (last (remove-if (lambda (heading) (> heading line))
                               headings))))))

(defun chats-apply-selection (buffer line)
  "把蓝色选择底色挂到 LINE 所在的对话标题行；返回是否真的换了行。

整行底色由版式铺满可用宽，这里只负责在标题行上叠一层
`:choice-selected`；换行时先按 tag 摘掉旧的那层。"
  (let* ((heading (chats-heading-line-for buffer line))
         (old (base:buffer-local-value buffer :chats-selection-line)))
    (unless (eql heading old)
      (base:remove-decorations-with-tag buffer +chats-selection-tag+)
      (when heading
        (let* ((lengths (base:buffer-local-value buffer :chats-line-lengths #()))
               (length (and (< heading (length lengths))
                            (aref lengths heading))))
          (when (and (integerp length) (plusp length))
            (base:add-decoration
             buffer heading 0 heading length
             (list :row-background-face :choice-selected
                   :row-background-radius nil
                   :row-background-inset 0
                   :tag +chats-selection-tag+)))))
      (setf (base:buffer-local-value buffer :chats-selection-line) heading)
      t)))

(defun chats-pane-caret-line (pane)
  "PANE 里清单光标的行号与缓冲区；不是清单或没有光标给 NIL。"
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (buffer (and session (base:session-document session))))
    (when (chats-buffer-p buffer)
      (let* ((state (base:session-view-state session))
             (caret (and state (base:view-state-caret state))))
        (when caret
          (values (nth-value 0 (base:document-position-line-column buffer caret))
                  buffer))))))

;;; ---------------------------------------------------------------------------
;;; 工作区名与各列
;;; ---------------------------------------------------------------------------

(defun chats-workspace-name (session)
  "工作区名：锚点目录的最后一段；没有锚点（临时会话）写 `scratch`。"
  (let ((anchor (eikonal.chat:chat-session-anchor session)))
    (if anchor
        (let ((name (car (last (pathname-directory anchor)))))
          (if name (string name) (namestring anchor)))
        "scratch")))

(defun chats-time-label (universal-time)
  "`MM-DD HH:MM`（本机墙上时间）。"
  (multiple-value-bind (second minute hour day month)
      (decode-universal-time (or universal-time (get-universal-time)))
    (declare (ignore second))
    (format nil "~2,'0d-~2,'0d ~2,'0d:~2,'0d" month day hour minute)))

(defun chats-heading-style ()
  (eikonal.rich-text:content-face-text-style :heading))

(defun chats-muted-ink ()
  (eikonal.rich-text:content-face-ink :mode-line-inactive eikonal.clim:+gray40+))

(defun chats-mono-style ()
  "清单的标题和列用独立的等宽网格字形。

列宽按显示列算（CJK/`…` 两列、其它一列），只有等宽字体的 ASCII/CJK 步进
真能对上；`eikonal` 和 `eikonal.harness` 两行才有同一个像素列。`:FIX` 会被
`SET-BODY-FONT-FAMILY` 换成用户的比例正文族（如 HarmonyOS Sans SC），所以这里
用 BASE 里单独装的 `:CHATS-GRID`（Noto Sans Mono CJK SC）。"
  (eikonal.clim:make-text-style
   (eikonal.editor.base:chats-grid-font-family)
   :roman :normal))

(defun chats-chip-attrs (face)
  "清单 chip 的属性：底色走 FACE，圆角/上下内缩让 pill 四角只出现一次。"
  (list :face face
        :background-radius (design-px base:+radius-card+)
        :background-inset (design-px base:+space-1+)))

(defun chats-status-label (session &optional (current nil))
  "兼容旧调用：状态点文字；新清单行首不再画状态点，状态由 chip 显示。"
  (let ((folder (eikonal.chat:chat-session-folder session))
        (running (eq (eikonal.chat:chat-session-state session) :running)))
    (cond ((and current running) "●⟳")
          (current "●")
          (running "⟳")
          ((eq folder :archived) "A")
          ((eq folder :trash) "D")
          (t " "))))

(defun chats-status-text (session &optional (current nil))
  "状态 chip 的文字；正常对话给 NIL（不画空 chip）。"
  (let ((folder (eikonal.chat:chat-session-folder session))
        (running (eq (eikonal.chat:chat-session-state session) :running)))
    (cond ((and current running) "当前 · 运行中")
          (current "当前")
          (running "运行中")
          ((eq folder :archived) "归档")
          ((eq folder :trash) "废纸篓")
          (t nil))))

(defun chats-status-chip-face (session current-p)
  "状态 chip 的 face：当前/运行中用强调 chip，归档/废纸篓用弱 chip。"
  (let ((folder (eikonal.chat:chat-session-folder session))
        (running (eq (eikonal.chat:chat-session-state session) :running)))
    (cond ((or current-p running) :list-chip)
          ((or (eq folder :archived) (eq folder :trash)) :list-chip-muted)
          (t nil))))

(defun chats-wide-char-p (char)
  "CHAR 在本清单字体下按 2 个显示列算吗。

U+2026（…）在中文字体里占一个全角字宽，不能当 1 列；否则截断出来的列会比
同列里没有省略号的行短一格，后面的列就对不齐。"
  (let ((code (char-code char)))
    (or (> code #x2E80) (= code #x2026))))

(defun chats-display-width (text)
  "TEXT 的显示列宽（CJK 和 `…` 算 2 列）。"
  (loop for char across text
        sum (if (chats-wide-char-p char) 2 1)))

(defun chats-segment (text &optional attrs)
  "清单行的一段：TEXT + 可选属性表 ATTRS。"
  (list :text text :attrs attrs))

(defun chats-segments-line (segments &key row-background-face
                                       row-background-radius
                                       (row-background-inset 0)
                                       session heading-p)
  "把 SEGMENTS 拼成一条带属性 span 的行记录。"
  (let ((column 0)
        (out (make-string-output-stream))
        (spans '()))
    (dolist (segment segments)
      (let* ((text (or (getf segment :text) ""))
             (attributes (getf segment :attrs))
             (start column)
             (end (+ column (length text))))
        (write-string text out)
        (when attributes
          (push (list start end attributes) spans))
        (setf column end)))
    (list :text (get-output-stream-string out)
          :spans (nreverse spans)
          :row-background-face row-background-face
          :row-background-radius row-background-radius
          :row-background-inset row-background-inset
          :session session
          :heading-p heading-p)))

(defun chats-truncate (text width)
  "按显示列宽（CJK/`…` 算 2 列）把 TEXT 截到不超过 WIDTH 列；不补空格。"
  (let ((out (make-string-output-stream))
        (used 0))
    (loop for char across text
          for wide = (chats-wide-char-p char)
          for cost = (if wide 2 1)
          while (<= (+ used cost) width)
          do (write-char char out)
             (incf used cost))
    (get-output-stream-string out)))

(defun chats-pad (text width)
  "按显示列宽（CJK/`…` 算 2 列）把 TEXT 截到 WIDTH 列，不够补空格。"
  (let* ((text (chats-truncate text width))
         (used (chats-display-width text)))
    (concatenate 'string text
                 (make-string (max 0 (- width used)) :initial-element #\Space))))

(defun chats-align (text width)
  "把 TEXT 排进 WIDTH 个显示列：超长用 `…` 截断，不够补空格。"
  (let ((used (chats-display-width text))
        (ellipsis "…"))
    (if (<= used width)
        (concatenate 'string text
                     (make-string (- width used) :initial-element #\Space))
        (let* ((ellipsis-width (chats-display-width ellipsis))
               (prefix (chats-truncate
                        text (max 0 (- width ellipsis-width))))
               (used (chats-display-width prefix)))
          (concatenate 'string prefix ellipsis
                       (make-string
                        (max 0 (- width used ellipsis-width))
                        :initial-element #\Space))))))

(defun chats-row-segments (session current-p)
  "一行对话的现代布局：标题、工作区 · 时间 · 条数、按需的状态 chip。

行首不再画折叠箭头/状态点；标题/工作区/时间/条数各占固定显示列宽，超长用 `…`
截断并补齐；列用等宽字形，列与列对齐；状态 chip 只在当前/运行中/归档/废纸篓时
出现。"
  (let* ((title (chats-align (eikonal.chat:chat-session-display-title session)
                             +chats-title-width+))
         (workspace (chats-align (chats-workspace-name session)
                                 +chats-workspace-width+))
         (when-label (chats-align
                      (chats-time-label
                       (eikonal.chat:chat-session-last-active session))
                      +chats-time-width+))
         (count-label (chats-align
                       (format nil "~d 条"
                               (eikonal.chat:chat-session-message-count session))
                       +chats-count-width+))
         (status-label (chats-status-text session current-p))
         (status-face (and status-label (chats-status-chip-face session current-p)))
         (muted (list :ink (chats-muted-ink)))
         (meta (list :ink (chats-muted-ink)
                     :text-style (chats-mono-style)))
         (title-style (list :text-style (chats-mono-style))))
    (append
     (list
      (chats-segment "  " muted)
      (chats-segment title title-style)
      (chats-segment "  " muted)
      (chats-segment workspace meta)
      (chats-segment "  ·  " muted)
      (chats-segment when-label meta)
      (chats-segment "  ·  " muted)
      (chats-segment count-label meta))
     (when status-label
       (list
        (chats-segment "  " muted)
        (chats-segment (format nil " ~a " status-label)
                       (chats-chip-attrs status-face)))))))

(defun chats-line (session current-p &key (expanded nil))
  "兼容旧调用：返回不带属性的清单行文本。渲染走 CHATS-ROW-SEGMENTS。"
  (declare (ignore expanded))
  (getf (chats-segments-line
         (chats-row-segments session current-p))
        :text))

(defun chats-scope-label (scope)
  "范围的人话名字（表头右侧那一小段，与 CHATS-CYCLE-SCOPE 的提示同一套说法）。"
  (case scope
    (:workspace "本工作区")
    (:all "全部工作区")
    (:archived "已归档 + 废纸篓")
    (t "本工作区")))

(defun chats-row-prefix (expanded current-p)
  "兼容旧调用：旧版行前缀；新清单行首不再画折叠箭头/状态点。"
  (format nil "~a ~a " (if expanded "▾" "▸") (if current-p "●" " ")))

(defun chats-header-segments (scope session-count)
  "现代清单标题栏：大标题 + 范围 chip + 计数 chip + 键位提示。"
  (list
   (chats-segment "  " nil)
   (chats-segment "对话" (list :text-style (chats-heading-style)))
   (chats-segment "   " nil)
   (chats-segment (format nil " ~a " (chats-scope-label scope))
                  (chats-chip-attrs :list-chip))
   (chats-segment "  ")
   (chats-segment (format nil " ~d 条 " session-count)
                  (chats-chip-attrs :list-chip-muted))
   (chats-segment "     ↑↓ 选 · RET 打开 · TAB 展开 · s 范围"
                  (list :ink (chats-muted-ink)))))

(defun chats-header-line (&optional (scope :workspace) (session-count 0))
  "兼容旧调用：返回不带属性的标题栏文本。"
  (getf (chats-segments-line (chats-header-segments scope session-count))
        :text))

(defun chats-header-record (scope session-count)
  (chats-segments-line (chats-header-segments scope session-count)))

(defun chats-empty-line (scope)
  "空清单的提示行：没有对话不是坏了，顺手说清下一步。

用户 2026-11-15 把 `~/.eikonal.d/chats/<工作区>/` 清掉之后再开清单，只看见表头，
看着像「打不开」；空范围得有一句人话。"
  (format nil "  ~a"
          (case scope
            (:workspace "（这个工作区还没有对话：n 新建一条，s 看全部工作区）")
            (:all "（还没有对话：n 新建一条）")
            (:archived "（没有归档或删除的对话）")
            (t "（没有对话）"))))

(defun chats-empty-record (scope)
  (chats-segments-line
   (list (chats-segment (chats-empty-line scope)
                        (list :ink (chats-muted-ink))))))

(defun chats-visible-sessions (buffer)
  "按当前范围取清单；当前范围是本工作区时只要这个锚点的。

例外：**正在跑回合的会话永远列出来**，即使它属于别的工作区。用户切到另一个工作区/
标签页时，当前工作区的清单不能把还在后台跑的对话藏掉 —— 那会变成「有一个正在运行的
对话查看不到」。跑着的行照常显示工作区名与「运行中」chip，RET 仍走 SWITCH-CHAT-SESSION。
"
  (let* ((scope (chats-list-scope buffer))
         (anchor (and (eq scope :workspace) (chats-list-anchor buffer)))
         (sessions (eikonal.chat:chat-session-list
                    :folders (chats-scope-folders scope))))
    (if anchor
        (remove-if-not
         (lambda (session)
           (or (equal (eikonal.chat:chat-session-anchor session) anchor)
               (eq (eikonal.chat:chat-session-state session) :running)))
         sessions)
        sessions)))

;;; ---------------------------------------------------------------------------
;;; 渲染
;;; ---------------------------------------------------------------------------

(defun chats-render (buffer)
  "按当前范围重画 BUFFER；光标留在原来那一行（越界就收到最后一行）。

清单是**另一块** document：命令循环会给当前缓冲区（多半是聊天输入框）开一条事务，
而重画清单要编辑 `*Chats*` 自己的 document。两条事务不能跨 document 嵌套（见
DOCUMENT/TRANSACTION.LISP），所以外层事务不是清单自己时就先挂起它，等重画完再恢复；
`g` 在本清单里刷新时外层事务本来就在清单上，照旧并进去。"
  (flet ((render ()
           ;; 擦除 + 插入 + 装饰是一次重画：包进一个事务，中途失败不会留下空清单。
           (doc:with-document-transaction (buffer)
             (let* ((*chats-rendering-p* t)
                    (row (max 0 (or (current-line-number buffer) 0)))
                    (sessions (chats-visible-sessions buffer))
                    (current (and (typep eikonal.clim:*application-frame* 'eikonal)
                                  (frame-chat-session
                                   eikonal.clim:*application-frame*)))
                    (scope (chats-list-scope buffer))
                    (header (chats-header-record scope (length sessions)))
                    (body
                      (if sessions
                          (loop for session in sessions
                                for current-p = (and current (eq session current))
                                for expanded = (chats-expanded-p buffer session)
                                append (cons (chats-segments-line
                                              (chats-row-segments session current-p)
                                              :row-background-face :surface-1
                                              :session session
                                              :heading-p t)
                                             (when expanded
                                               (loop for text in (chats-child-lines session)
                                                     collect (chats-segments-line
                                                              (list (chats-segment
                                                                     text
                                                                     (list :ink
                                                                           (chats-muted-ink))))
                                                              :session session)))))
                          (list (chats-empty-record scope))))
                    (records (cons header body))
                    (cursor-line (min row (max 0 (1- (length records)))))
                    (line-lengths (mapcar (lambda (record)
                                            (length (getf record :text)))
                                          records))
                    (text (with-output-to-string (out)
                              (dolist (record records)
                                (write-string (getf record :text) out)
                                (terpri out))))
                    (session-map (mapcar (lambda (record)
                                           (getf record :session))
                                         records))
                    (heading-lines (loop for record in records
                                         for index from 0
                                         when (getf record :heading-p)
                                           collect index)))
             (base:with-undo-suppressed
               (let ((base:*allow-read-only-edit* t)
                     (cursor (edit:point buffer)))
                 (erase-buffer-document buffer)
                 (base:clear-decorations buffer)
                 (setf (base:buffer-local-value buffer :chats-selection-line) nil)
                 (insert-characters buffer cursor text)
                 (edit:move-cursor-to-line cursor cursor-line 0)
                 ;; 行底色是「整行底色」属性，由版式铺满可用宽（不是按文字宽度截的
                 ;; 卡片）；先挂它，再叠标题/弱化/chip 等 span。
                 (loop for record in records
                       for index from 0
                       do (let ((line-text (getf record :text)))
                            (when (getf record :row-background-face)
                              (base:add-decoration
                               buffer index 0 index (length line-text)
                               (list
                                :row-background-face
                                (getf record :row-background-face)
                                :row-background-radius
                                (getf record :row-background-radius)
                                :row-background-inset
                                (getf record :row-background-inset))))
                            (dolist (span (getf record :spans))
                              (destructuring-bind (start end attributes) span
                                (base:add-decoration
                                 buffer index start index end attributes)))))
                 (doc:document-clear-undo-history buffer)
                 (base:note-buffer-saved buffer)))
               (setf (base:buffer-local-value buffer :chats-sessions) sessions)
               (setf (base:buffer-local-value buffer :chats-line-sessions)
                     (coerce session-map 'vector))
               (setf (base:buffer-local-value buffer :chats-heading-lines)
                     heading-lines)
               (setf (base:buffer-local-value buffer :chats-line-lengths)
                     (coerce line-lengths 'vector))
               (chats-apply-selection buffer cursor-line)
               (let ((frame (and (typep eikonal.clim:*application-frame* 'eikonal)
                                 eikonal.clim:*application-frame*)))
                 (when (and frame (fboundp 'chats-detail-tick))
                   (funcall 'chats-detail-tick frame :force t)))
               buffer))))
    (let ((transaction (doc:current-document-transaction)))
      (if (and transaction
               (not (eq (doc:document-transaction-document transaction)
                        buffer)))
          (doc:call-with-document-transaction-suspended #'render buffer)
          (render)))))

(defun chats-caret-selection-tick (pane)
  "光标移到另一条对话时，把整行蓝底换到那一条；没换行就不重画。"
  (unless *chats-rendering-p*
    (multiple-value-bind (line buffer) (chats-pane-caret-line pane)
      (when (and buffer (chats-buffer-p buffer))
        (when (chats-apply-selection buffer line)
          (let ((frame (with-noted-errors () (eikonal.clim:pane-frame pane))))
            (when (typep frame 'eikonal)
              (chats-repaint-pane frame))))))))

(defun ensure-chats-buffer (&optional (frame eikonal.clim:*application-frame*))
  "拿 `*Chats*` 缓冲区（没有就造一个）：只读、`chats-mode`。"
  (or (find-chats-buffer frame)
      (let ((buffer (base:make-text-buffer-from-string "")))
        (setf (eikonal.clim.esa.utils:name buffer) (unique-buffer-name frame "*Chats*"))
        (set-buffer-mode buffer chats-mode nil)
        (base:enable-minor-mode buffer base:read-only-mode)
        buffer)))

;;; ---------------------------------------------------------------------------
;;; 一次性整页窗口
;;; ---------------------------------------------------------------------------
;;;
;;; 用户 2026-11-16：清单应该是**临时窗口，占满整页，关掉就销毁**，光标能移着选。
;;; 以前它只是编辑区里一块普通缓冲区：聊天列还在，字（以及 q）仍归聊天输入框，
;;; 所以光标不动、q 关掉的也不是清单。
;;;
;;; 「临时窗口」本身是通用概念（`TEMPORARY-WINDOW.LISP`）：整页、一次性、关闭时先还原
;;; 打开前的布局再销毁缓冲区；这里只负责「把清单装进去」与「关掉它」。

(defun chats-show (&optional (frame eikonal.clim:*application-frame*))
  "打开对话清单（M-x eikonal.editor.chat:list-chats / C-x l）：**一次性整页窗口**。

整页：聊天列收起、清单铺满；一次性：`q` / `Esc` 关掉就销毁这份缓冲区，并还原
打开前的布局。光标用方向键 / PageUp / PageDown / Home / End 移，`RET` 打开光标那条。
范围默认「本工作区」—— 当前标签页的锚点目录。"
  (unless (typep frame 'eikonal)
    (return-from chats-show nil))
  (let* ((anchor (eikonal.editor.chat:frame-chat-anchor frame))
         (buffer (ensure-chats-buffer frame)))
    (setf (chats-list-anchor buffer) anchor)
    ;; 面板跟着锚点走：清单自己的锚点就是它盯着的工作区（见 BUFFER-ANCHOR 的覆盖）。
    (chats-render buffer)
    (open-temporary-window buffer frame)
    ;; 光标落到第一条对话上：清单是拿来选的，停在表头上 TAB/RET 都没对象（org 也把
    ;; point 放在第一个标题上）。走**命令**而不是直接改 point —— 选择光标归窗格，
    ;; 直接改 point 它不跟（实测方向键会从旧位置接着走）。
    (when (plusp (length (chats-sessions buffer)))
      (eikonal.clim:execute-frame-command frame
                                           '(eikonal.editor.surface:com-document-surface-down)))
    ;; 初始帧就把第一条对话的蓝底挂上，不等下一次光标移动。
    (let ((pane (eikonal.editor.surface:document-surface-pane-of-frame frame)))
      (when pane
        (chats-caret-selection-tick pane)))
    ;; 光标放好后再挂底部详情；关闭时由通用 CLOSE-TEMPORARY-WINDOW 摘掉。
    (when (fboundp 'chats-detail-mount)
      (funcall 'chats-detail-mount frame buffer))
    (display-message
     "对话清单：↑↓ 选 · RET 打开 · TAB 展开/收起 · S-TAB 全收/全开 · s 范围 · g 刷新 · q 关闭")
    buffer))
;;; FM1-LEGACY: direct caret/point writes remain; see dev/cursor-writes.json.
