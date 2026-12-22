;;;; chat-list.lisp --- `*Chats*` 对话清单（缓冲区 + 渲染 + 行↔会话）。
;;;;
;;;; 用户 2026-11-15 问「对话窗口管理系统」：原来只有 `C-x l` 的迷你缓冲补全，只能看
;;;; 当前工作区、不能命名/归档/删除。这里给一个真正的清单缓冲区（模式照
;;;; PACKAGES-MENU 的文本菜单那套）：
;;;;
;;;;   工作区                最后活动      标题                          条数  状态
;;;; * eikonal-7c3a91e2      11-15 13:52   测试任务条收起来了吗…          12   ●
;;;;   eikonal-7c3a91e2      11-15 09:10   短消息时间戳                    31
;;;;   eikonal.harness-…     11-14 22:03   harness 的 goal 投影             8
;;;;
;;;; 状态列：`●` 这是面板正在显示的那条；`⟳` 回合在跑；`A` 归档；`D` 废纸篓。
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
  "清单里标题那一列的宽度（汉字按 2 列算）。")

(defun chats-buffer-p (buffer)
  "BUFFER 是不是对话清单；NIL 直接答否。

NIL 不是「模式未知的缓冲区」：`.eikon` / `.md` 这类 tree 页面根本没有 buffer
（`(current-buffer)` 给 NIL）。以前这里照样去问 BUFFER-MODE，Escape 在页面上按
一下就经 WITH-NOTED-ERRORS 往错误收件箱记一条 NO-APPLICABLE-METHOD，底部状态栏
从此挂着红字「错误 1」（用户 2026-12-04 报）。"
  (and buffer
       (typep buffer 'base:buffer)
       (eq (with-noted-errors () (base:buffer-mode buffer)) chats-mode)))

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

(defun chats-strong-style ()
  (eikonal.rich-text:content-face-text-style :strong))

(defun chats-muted-ink ()
  (eikonal.rich-text:content-face-ink :mode-line-inactive eikonal.clim:+gray40+))

(defun chats-status-label (session &optional (current nil))
  "状态列：当前 / 在跑 / 归档 / 废纸篓；正常对话给空格。"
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
    (cond ((and current running) "运行中")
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

(defun chats-status-dot-ink (session current-p)
  "状态点的墨色：当前蓝、运行中绿、废纸篓红，其余弱化。"
  (let ((folder (eikonal.chat:chat-session-folder session))
        (running (eq (eikonal.chat:chat-session-state session) :running)))
    (cond (current-p (eikonal.rich-text:content-face-ink :link eikonal.clim:+blue+))
          (running (eikonal.rich-text:content-face-ink :success eikonal.clim:+blue+))
          ((eq folder :trash)
           (eikonal.rich-text:content-face-ink :error eikonal.clim:+red+))
          (t (chats-muted-ink)))))

(defun chats-display-width (text)
  "TEXT 的显示列宽（CJK 算 2 列）。"
  (loop for char across text
        sum (if (> (char-code char) #x2E80) 2 1)))

(defun chats-segment (text &optional attrs)
  "清单行的一段：TEXT + 可选属性表 ATTRS。"
  (list :text text :attrs attrs))

(defun chats-segments-line (segments &key face radius session heading-p)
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
          :face face
          :radius radius
          :session session
          :heading-p heading-p)))

(defun chats-pad (text width)
  "按显示列宽（汉字 2 列）把 TEXT 截到 WIDTH 列，不够补空格。"
  (let ((out (make-string-output-stream))
        (used 0))
    (loop for char across text
          for wide = (> (char-code char) #x2E80)
          for cost = (if wide 2 1)
          while (<= (+ used cost) width)
          do (write-char char out)
             (incf used cost))
    (let ((text (get-output-stream-string out)))
      (concatenate 'string text (make-string (max 0 (- width used)) :initial-element #\Space)))))

(defparameter +chats-workspace-width+ 20
  "清单里「工作区」那一列的显示列宽（汉字算 2 列）。")

(defparameter +chats-time-width+ 11
  "「最后活动」那一列：`MM-DD HH:MM` 正好 11 列。")

(defparameter +chats-count-width+ 7
  "「条数」chip 的显示列宽。")

(defparameter +chats-status-width+ 8
  "状态 chip 的显示列宽。")

(defun chats-row-segments (session current-p &key (expanded nil))
  "一行对话的现代布局：折叠/状态点、标题、工作区、时间、条数 chip、状态 chip。

标题放前面，元数据弱化；条数与状态各占一个 chip。所有字段仍按固定显示列宽截断/
补齐，行宽由 CHATS-RENDER 统一补齐到同一个卡片宽度。"
  (let* ((title (chats-pad (eikonal.chat:chat-session-display-title session)
                           +chats-title-width+))
         (workspace (chats-pad (chats-workspace-name session)
                               +chats-workspace-width+))
         (when-label (chats-pad
                      (chats-time-label
                       (eikonal.chat:chat-session-last-active session))
                      +chats-time-width+))
         (count-label (chats-pad
                       (format nil "~d 条"
                               (eikonal.chat:chat-session-message-count session))
                       +chats-count-width+))
         (status-label (chats-status-text session current-p))
         (status-face (and status-label (chats-status-chip-face session current-p)))
         (muted (list :ink (chats-muted-ink)))
         (title-style (list :text-style (chats-strong-style)))
         (dot (chats-pad (chats-status-label session current-p) 2)))
    (list
     (chats-segment "  " muted)
     (chats-segment (if expanded "▾ " "▸ ") muted)
     (chats-segment dot (list :ink (chats-status-dot-ink session current-p)))
     (chats-segment title title-style)
     (chats-segment "  " muted)
     (chats-segment workspace muted)
     (chats-segment "  " muted)
     (chats-segment when-label muted)
     (chats-segment "  " muted)
     (chats-segment count-label '(:face :list-chip-muted))
     (chats-segment "  " muted)
     (chats-segment (chats-pad (or status-label "") +chats-status-width+)
                    (and status-face (list :face status-face))))))

(defun chats-line (session current-p &key (expanded nil))
  "兼容旧调用：返回不带属性的清单行文本。渲染走 CHATS-ROW-SEGMENTS。"
  (getf (chats-segments-line
         (chats-row-segments session current-p :expanded expanded))
        :text))

(defun chats-scope-label (scope)
  "范围的人话名字（表头右侧那一小段，与 CHATS-CYCLE-SCOPE 的提示同一套说法）。"
  (case scope
    (:workspace "本工作区")
    (:all "全部工作区")
    (:archived "已归档 + 废纸篓")
    (t "本工作区")))

(defun chats-row-prefix (expanded current-p)
  "兼容旧调用的行前缀；新布局用 CHATS-ROW-SEGMENTS 分段。"
  (format nil "~a ~a " (if expanded "▾" "▸") (if current-p "●" " ")))

(defun chats-header-segments (scope session-count)
  "现代清单标题栏：标题 + 范围 chip + 计数 chip + 键位提示。"
  (list
   (chats-segment "  对话" (list :text-style (chats-strong-style)))
   (chats-segment "  ")
   (chats-segment (format nil " ~a " (chats-scope-label scope))
                  '(:face :list-chip))
   (chats-segment "  ")
   (chats-segment (format nil " ~d 条 " session-count)
                  '(:face :list-chip-muted))
   (chats-segment "   ↑↓ 选 · RET 打开 · TAB 展开 · s 范围"
                  (list :ink (chats-muted-ink)))))

(defun chats-header-line (&optional (scope :workspace) (session-count 0))
  "兼容旧调用：返回不带属性的标题栏文本。"
  (getf (chats-segments-line (chats-header-segments scope session-count))
        :text))

(defun chats-header-record (scope session-count)
  (chats-segments-line (chats-header-segments scope session-count)
                       :face :surface-1
                       :radius (design-px base:+radius-card+)))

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
                        (list :ink (chats-muted-ink))))
   :face :surface-1
   :radius (design-px base:+radius-card+)))

(defun chats-pad-line (line width)
  "把带底色的行补到同一显示列宽，留两列右呼吸；返回更新后的行记录。"
  (let* ((text (getf line :text))
         (current (chats-display-width text)))
    (when (< current width)
      (setf (getf line :text)
            (concatenate 'string text
                         ;; 默认排版会吃掉行尾普通空格；用 NBSP 撑住卡片右缘。
                         (make-string (- width current)
                                      :initial-element (code-char #x00A0)))))
    line))

(defun chats-visible-sessions (buffer)
  "按当前范围取清单；当前范围是本工作区时只要这个锚点的。

例外：**正在跑回合的会话永远列出来**，即使它属于别的工作区。用户切到另一个工作区/
标签页时，当前工作区的清单不能把还在后台跑的对话藏掉 —— 那会变成「有一个正在运行的
对话查看不到」。跑着的行照常显示工作区名与状态列的 `⟳`，RET 仍走 SWITCH-CHAT-SESSION。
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
             (let* ((row (max 0 (or (current-line-number buffer) 0)))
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
                                              (chats-row-segments
                                               session current-p :expanded expanded)
                                              :face (if current-p
                                                        :choice-selected
                                                        :surface-1)
                                              :radius (design-px base:+radius-card+)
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
                    (target-width
                      (reduce #'max
                              (mapcar (lambda (record)
                                        (if (getf record :face)
                                            (chats-display-width (getf record :text))
                                            0))
                                      records)
                              :initial-value 0))
                    (text (progn
                            (dolist (record records)
                              (when (getf record :face)
                                (chats-pad-line record (+ target-width 2))))
                            (with-output-to-string (out)
                              (dolist (record records)
                                (write-string (getf record :text) out)
                                (terpri out)))))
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
                 (insert-characters buffer cursor text)
                 (edit:move-cursor-to-line cursor
                                           (min row (max 0 (1- (length records))))
                                           0)
                 ;; 每条带底色的行先铺整行圆角底，再叠标题/弱化/chip 等 span。
                 (loop for record in records
                       for index from 0
                       do (let ((line-text (getf record :text)))
                            (when (getf record :face)
                              (base:add-decoration
                               buffer index 0 index (length line-text)
                               (list :face (getf record :face)
                                     :background-radius (getf record :radius))))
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
    ;; 光标放好后再挂底部详情；关闭时由通用 CLOSE-TEMPORARY-WINDOW 摘掉。
    (when (fboundp 'chats-detail-mount)
      (funcall 'chats-detail-mount frame buffer))
    (display-message
     "对话清单：↑↓ 选 · RET 打开 · TAB 展开/收起 · S-TAB 全收/全开 · s 范围 · g 刷新 · q 关闭")
    buffer))
;;; FM1-LEGACY: direct caret/point writes remain; see dev/cursor-writes.json.
