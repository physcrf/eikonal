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
;;;; 清单是一个**普通缓冲区**，开在编辑区（M-x list-chats / C-x l）：`RET` 让左侧面板
;;;; 显示那一行。面板跟着「当前标签页的锚点」走，所以打开会话时顺手把清单缓冲区的
;;;; `:CHAT-ANCHOR` 设成那条会话的锚点（见 BUFFER-ANCHOR 的覆盖），之后再切标签回来
;;;; 面板仍是这条对话。

(cl:in-package #:eikonal.editor.base)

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
TAB 切范围（本工作区 / 全部 / 归档）· g 刷新 · q 退出。"
     :lighter "Chats"
     :priority 10
     :command-table chats-table)
  nil)

(defparameter +chats-title-width+ 34
  "清单里标题那一列的宽度（汉字按 2 列算）。")

(defun chats-buffer-p (buffer)
  (eq (with-noted-errors ("chats-buffer-p:43") (base:buffer-mode buffer)) chats-mode))

(defun find-chats-buffer (&optional (frame eikonal.clim:*application-frame*))
  (and frame
       (typep frame 'eikonal)
       (find-if #'chats-buffer-p (frame:buffers frame))))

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
  "光标所在行对应的会话；表头/空行给 NIL。"
  (let* ((line (current-line-number buffer))
         (sessions (chats-sessions buffer))
         (index (and line (1- line))))
    (and index (>= index 0) (< index (length sessions))
         (nth index sessions))))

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

(defun chats-line (session current-p)
  "清单的一行：`标记 工作区 最后活动 标题 条数 状态`。"
  (format nil "~a ~a ~a ~a ~3d  ~a"
          (if current-p "*" " ")
          (chats-pad (chats-workspace-name session) 22)
          (chats-time-label (eikonal.chat:chat-session-last-active session))
          (chats-pad (eikonal.chat:chat-session-display-title session)
                     +chats-title-width+)
          (eikonal.chat:chat-session-message-count session)
          (chats-status-label session current-p)))

(defun chats-header-line ()
  (format nil "  ~a ~a ~a ~a ~a"
          (chats-pad "工作区" 22)
          "最后活动     "
          (chats-pad "标题" +chats-title-width+)
          "条数"
          "状态"))

(defun chats-empty-line (scope)
  "空清单的提示行：没有对话不是坏了，顺手说清下一步。

用户 2026-11-15 把 `~/.eikonal.d/chats/<工作区>/` 清掉之后再开清单，只看见表头，
看着像「打不开」；空范围得有一句人话。"
  (format nil "  ~a"
          (case scope
            (:workspace "（这个工作区还没有对话：n 新建一条，TAB 看全部工作区）")
            (:all "（还没有对话：n 新建一条）")
            (:archived "（没有归档或删除的对话）")
            (t "（没有对话）"))))

(defun chats-visible-sessions (buffer)
  "按当前范围取清单；当前范围是本工作区时只要这个锚点的。"
  (let ((scope (chats-list-scope buffer)))
    (eikonal.chat:chat-session-list
     :anchor (and (eq scope :workspace) (chats-list-anchor buffer))
     :folders (chats-scope-folders scope))))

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
           (eikonal.document:with-document-transaction (buffer)
             (let* ((row (max 0 (or (current-line-number buffer) 0)))
                  (sessions (chats-visible-sessions buffer))
                  (current (and (typep eikonal.clim:*application-frame* 'eikonal)
                                (eikonal.editor.base::frame-chat-session
                                 eikonal.clim:*application-frame*)))
                  (lines (cons (chats-header-line)
                               (if sessions
                                   (loop for session in sessions
                                         collect (chats-line
                                                  session
                                                  (and current (eq session current))))
                                   (list (chats-empty-line
                                          (chats-list-scope buffer))))))
                  (text (with-output-to-string (out)
                          (dolist (line lines)
                            (write-string line out)
                            (terpri out)))))
             (base:with-undo-suppressed
               (let ((base:*allow-read-only-edit* t)
                     (cursor (edit:point buffer)))
                 (erase-buffer-document buffer)
                 (base:clear-decorations buffer)
                 (insert-characters buffer cursor text)
                 (edit:move-cursor-to-line cursor
                                           (min row (max 0 (1- (length lines))))
                                           0)
                 ;; 表头加粗；当前那一行用 face 标出来。
                 (base:add-decoration buffer 0 0 0 (length (first lines))
                                      (list :text-style
                                            (eikonal.rich-text:content-face-text-style
                                             :strong)))
                 (loop for session in sessions
                       for index from 1
                       when (and current (eq session current))
                         do (base:add-decoration
                             buffer index 0 index (length (nth index lines))
                             (list :text-style
                                   (eikonal.rich-text:content-face-text-style
                                    :strong))))
                 (eikonal.document:document-clear-undo-history buffer)
                 (base:note-buffer-saved buffer)))
               (setf (base:buffer-local-value buffer :chats-sessions) sessions)
               buffer))))
    (let ((transaction (eikonal.document:current-document-transaction)))
      (if (and transaction
               (not (eq (eikonal.document:document-transaction-document transaction)
                        buffer)))
          (eikonal.document:call-with-document-transaction-suspended #'render buffer)
          (render)))))

(defun ensure-chats-buffer (&optional (frame eikonal.clim:*application-frame*))
  "拿 `*Chats*` 缓冲区（没有就造一个）：只读、`chats-mode`。"
  (or (find-chats-buffer frame)
      (let ((buffer (base:make-text-buffer-from-string "")))
        (setf (utils:name buffer) (unique-buffer-name frame "*Chats*"))
        (set-buffer-mode buffer chats-mode nil)
        (base:enable-minor-mode buffer base:read-only-mode)
        buffer)))

;;; ---------------------------------------------------------------------------
;;; 一次性整页窗口
;;; ---------------------------------------------------------------------------
;;;
;;; 用户 2026-11-16：清单应该是**一次性窗口，占满整页，关掉就销毁**，光标能移着选。
;;; 以前它只是编辑区里的一块普通缓冲区：聊天列还在，字（以及 q）仍归聊天输入框，
;;; 所以光标不动、q 关掉的也不是清单。
;;;
;;; 打开：收起聊天列、放出编辑区、把焦点交给清单，并记下打开前的布局；
;;; 关闭（q / Esc）：先还原布局再 CLOSE-BUFFER —— 反过来的话用户会先看到编辑区、等
;;; 布局还原才回到聊天列（帮助页踩过同一个坑，见 *PENDING-HELP-QUIT*）。

(defun chats-layout-state (buffer)
  "(CHAT-VISIBLE EDITOR-VISIBLE 替换缓冲区)；不是本函数记的就给 NIL。"
  (base:buffer-local-value buffer :chats-layout nil))

(defun (setf chats-layout-state) (state buffer)
  (setf (base:buffer-local-value buffer :chats-layout) state))

(defun chats-enter-full-page (frame buffer)
  "让清单占满整页：收起聊天列、放出编辑区、焦点交给清单；返回 BUFFER。

只在第一次进入时记布局：重复 C-x l 不该把「已经收起的聊天列」记成原状。"
  (unless (chats-layout-state buffer)
    (let ((window (with-noted-errors ("chats-enter-full-page:editor-window")
                    (editor-window frame))))
      (setf (chats-layout-state buffer)
            (list (frame-chat-visible-p frame)
                  (frame-editor-visible-p frame)
                  (and window (buffer-of-pane window))))))
  (set-chat-visible frame nil)
  (set-editor-visible frame t)
  ;; 焦点必须交给清单：否则方向键和 q 都落在聊天输入框上（光标不动、q 关错缓冲区）。
  (setf (focus-target frame) :editor)
  buffer)

(defun chats-leave-full-page (frame buffer)
  "还原打开前的布局；返回该换回去的缓冲区（可能 NIL）。"
  (let ((state (chats-layout-state buffer)))
    (when state
      (destructuring-bind (chat-visible editor-visible replacement) state
        (setf (chats-layout-state buffer) nil)
        (set-chat-visible frame chat-visible)
        (set-editor-visible frame editor-visible)
        replacement))))

(defun chats-show (&optional (frame eikonal.clim:*application-frame*))
  "打开对话清单（M-x list-chats / C-x l）：**一次性整页窗口**。

整页：聊天列收起、清单铺满；一次性：`q` / `Esc` 关掉就销毁这份缓冲区，并还原
打开前的布局。光标用方向键 / PageUp / PageDown / Home / End 移，`RET` 打开光标那条。
范围默认「本工作区」—— 当前标签页的锚点目录。"
  (unless (typep frame 'eikonal)
    (return-from chats-show nil))
  (let* ((page (editor-page-buffer frame))
         (anchor (or (and page (buffer-anchor page))
                     (uiop:ensure-directory-pathname (uiop:getcwd))))
         (buffer (ensure-chats-buffer frame)))
    (setf (chats-list-anchor buffer) anchor)
    ;; 面板跟着锚点走：清单自己的锚点就是它盯着的工作区（见 BUFFER-ANCHOR 的覆盖）。
    (chats-enter-full-page frame buffer)
    (chats-render buffer)
    (show-buffer buffer frame)
    (setf (focus-target frame) :editor)
    (mini:display-message
     "对话清单：↑↓ 选 · RET 打开 · n 新建 · r 重命名 · a 归档 · d 删除 · u 恢复 · TAB 范围 · g 刷新 · q 关闭")
    buffer))
