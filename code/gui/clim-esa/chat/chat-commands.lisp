;;; 聊天面板的命令、命令表与按键绑定。
;;;
;;; 从 chat.lisp 拆出来：命令是界面入口，不参与对话排版；加载顺序在 chat.lisp 与
;;; chat-status.lisp 之后。
(cl:in-package #:eikonal.editor.base)

;; Defined after this file (it uses CHAT-TRANSCRIPT-HEADER /
;; CHAT-MESSAGE-TRANSCRIPT-TEXT); the command bodies only run after load.
(declaim (ftype (function (t t) t) render-chat-transcript)
         (ftype (function (t t) t) chat-transcript-intervals)
         (ftype (function (t t) t) decorate-chat-transcript))

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(defun show-chat-session (frame session)
  "让面板显示 SESSION，并重画一遍（对话、底下那行状态、输入行）。"
  ;; 换了会话：输入框的翻历史状态要复位，否则会把上一条会话的历史串过来（游标按输入框
  ;; 缓冲区存，会话换了它自己发现不了）。还是同一条会话就别动 —— 用户在翻历史时面板
  ;; 因为重画/切回同一个锚点又走一遍这里，复位会把正在翻的位置清掉。
  (let ((changed (not (eq (frame-chat-session frame) session))))
    (setf (frame-chat-session frame) session)
    (when changed
      (reset-chat-input-history frame)
      ;; 换了会话：视图与光标都重新落到新会话末尾。
      (let ((pane (frame-chat-buffer-pane frame)))
        (when pane
          (setf (chat-transcript-buffer-view pane) nil
                (chat-transcript-buffer-view-stamp pane) nil
                (chat-transcript-buffer-point-line pane) nil
                (chat-transcript-buffer-anchor-line pane) nil))))
    ;; 换了会话才重画：还是同一条会话时，面板上已经画着同一段对话，
    ;; SHOW-BUFFER 切到 `*chat-transcript*` 之类不该把整段几千条消息重放一遍
    ;; （实测 4000 条要 5.5 秒，C-c C-t 的时间大半花在这里）。
    (when changed
      (refresh-chat-transcript frame :follow t)))
  ;; 底下那行状态也跟着换（每会话各记各的回合计时与用量）。
  (refresh-chat-status frame)
  ;; 输入行同样只在挂载之后才重画：ENABLE-FRAME 那一次它可能还没挂上（同
  ;; REFRESH-CHAT-TRANSCRIPT 的道理）。
  (let ((input (frame-chat-input frame)))
    (when (and input (eikonal.clim:sheet-grafted-p input))
      (eikonal.clim:redisplay-frame-pane frame input :force-p t)))
  session)

(defun refresh-chat-panel (frame)
  "让面板显示 FRAME **当前标签页**的那条会话。

切标签（SHOW-BUFFER）与 frame 刚启用时都调它；面板因此永远跟着当前标签页走，不再需要
「看项目聊天 / 看本标签页聊天」这样两条命令。"
  ;;
  ;; 当前标签页取 `PRESENT-BUFFER FRAME`，不是 `FRAME:CURRENT-BUFFER`：后者不收参数，
  ;; 读的是 **动态变量** `*ESCLADOS-INSTANCE*`，而这两条调用路（`ENABLE-FRAME` 钩子与
  ;; `SHOW-BUFFER`）里它未必绑在这个 frame 上 —— 实测 `ENABLE-FRAME` 那一趟传 frame 进去
  ;; 直接报「invalid number of arguments: 1」，窗口还没显示就整个崩掉。frame 自己就是
  ;; esclados 实例，直接问它。
  (when (typep frame 'eikonal)
    ;; 同样问编辑区那一块（见 EDITOR-PAGE-BUFFER）：字在输入框里时，面板该显示的还是
    ;; 那块页面所属的会话。布局刚起、编辑窗格还没挂上时没有页面缓冲区，就退回进程当前
    ;; 目录 —— 否则 frame 会停在「没有会话」，info 只能写「写一条给 AI」，顶栏也没有
    ;; 身份。退回目录仍然走 CHAT-SESSION-FOR-ANCHOR，和正常标签页是同一条会话。
    (let* ((buffer (editor-page-buffer frame))
           (anchor (if buffer
                       (buffer-anchor buffer)
                       (uiop:ensure-directory-pathname (uiop:getcwd)))))
      (show-chat-session frame (chat:chat-session-for-anchor anchor)))))

(defun chat-transcript-header (session)
  "The transcript snapshot's opening line (the anchor, when there is one)."
  (format nil "~@[~a~%~]" (chat:chat-session-anchor session)))

(defvar *chat-message-transcript-cache*
  (make-hash-table :test #'eq :weakness :key)
  "message → (TEXT ROLE KIND TOOL . RENDERED), so a streaming turn only re-renders
the message whose TEXT actually changed.

UPDATE-CHAT-TRANSCRIPT-BUFFER walks every message on every refresh; formatting
all of them again made a 4000-message session pay the whole transcript cost for
one appended token.  The key is weak, and the value does not refer back to the
message, so finished messages do not keep the session alive.
")

(defun chat-message-transcript-text (message)
  "One message as the plain-text snapshot renders it, including its heading."
  (let* ((role (chat:chat-message-role message))
         (kind (chat:chat-message-kind message))
         (tool (chat:chat-message-tool-name message))
         (text (chat:chat-message-text message))
         (cached (gethash message *chat-message-transcript-cache*)))
    (if (and cached
             (eq text (first cached))
             (eq role (second cached))
             (eq kind (third cached))
             (equal tool (fourth cached)))
        (fifth cached)
        (let ((rendered
                (with-output-to-string (out)
                  (format out "~a~%"
                          (cond
                            ((eq role :user) "【你】")
                            ((eq role :assistant)
                             (if (and tool kind (eq kind :tool))
                                 (format nil "【工具 ~a】" tool)
                                 "【助手】"))
                            (t (format nil "【~(~a~)】" role))))
                  (format out "~a~%~%" text))))
          (setf (gethash message *chat-message-transcript-cache*)
                (list text role kind tool rendered))
          rendered))))

(defun chat-transcript-text (session)
  "SESSION 的纯文本副本：每条消息一段，带角色/工具抬头。"
  (with-output-to-string (out)
    (write-string (chat-transcript-header session) out)
    (dolist (message (chat:chat-session-messages session))
      (write-string (chat-message-transcript-text message) out))))

(defvar *chat-transcript-snapshots* (make-hash-table :test #'eq)
  "frame → (HEADER . ENTRIES) 的上一份镜像，ENTRIES 是 (MESSAGE . TEXT) 列表。")

(defvar *chat-transcript-follow* (make-hash-table :test #'eq)
  "frame → 真 表示「跟随」开着：面板每次整段重放，也把 *CHAT-TRANSCRIPT* 缓冲区原地刷新
（见 COM-CHAT-TRANSCRIPT-FOLLOW 与 UPDATE-CHAT-TRANSCRIPT-BUFFER）。

2026-10-20 补上这个定义：CHAT-COMMANDS / CHAT-LIFECYCLE 里已经在读写它，但前面几处
`GETHASH` 没有 `BOUNDP` 保护，漏了定义会让每次 `REFRESH-CHAT-TRANSCRIPT`（以及面板的
点击/重画）在运行时炸「variable unbound」。默认全空 = 跟随关着，行为与以前一样。")

(defun %transcript-common-prefix (previous current)
  "How many leading (MESSAGE . TEXT) entries PREVIOUS and CURRENT share."
  (loop for old in previous
        for new in current
        while (and old new
                   (eq (car old) (car new))
                   (string= (cdr old) (cdr new)))
        count 1))

(defun %buffer-position-of-offset (buffer offset)
  "Return (VALUES LINE COLUMN) of character OFFSET in BUFFER's plain text."
  (let ((text (base:buffer-text buffer)))
    (loop with line = 0
          with column = 0
          for index from 0 below (min offset (length text))
          for character = (char text index)
          do (if (char= character #\Newline)
                 (progn (incf line) (setf column 0))
                 (incf column))
          finally (return (values line column)))))

(defun %clear-line-items (line)
  "Remove every item from LINE and keep the buffer's item counts honest.

CLEAR-LINE is a direct cluffer edit, so unlike INSERT-ITEM/DELETE-ITEM it does
not update the node's ITEM-COUNT; the transcript buffer asks for the buffer's
total item count when it moves the point to the end, and a stale count there is
exactly the kind of error that shows up as \"end of buffer\" in the middle of the
text.
"
  (let ((old (eikonal.cluffer:item-count line)))
    (eikonal.cluffer:clear-line line)
    (unless (zerop old)
      (eikonal.cluffer.internal:notify-item-count-changed
       (eikonal.cluffer.internal:dock line) (- old)))
    old))

(defun clear-buffer-text (buffer)
  "Drop BUFFER's text, line by line, leaving one empty line.

The old REPLACE-BUFFER-TEXT deleted one item at a time; for a long transcript
that is one EDIT:PERFORM per character (740k characters ≈ 3 seconds).  Clearing
a line is a single gap move, and the joins below concatenate empty lines, so the
whole clear is proportional to the number of LINES, not characters.
"
  (let ((line-count (eikonal.cluffer:line-count buffer)))
    (dotimes (index line-count)
      (%clear-line-items (eikonal.cluffer:find-line buffer index)))
    ;; All lines are empty now: joining two empty lines is a vector
    ;; concatenation of length 0, so this is cheap even for 20k lines.
    (loop while (> (eikonal.cluffer:line-count buffer) 1)
          do (eikonal.cluffer:join-line
              (eikonal.cluffer:find-line buffer
                                          (- (eikonal.cluffer:line-count buffer) 2))))
    (base:clear-decorations buffer)
    buffer))

(defun truncate-buffer-at (buffer line column)
  "Delete BUFFER's text from (LINE, COLUMN) to the end.

The current line is cut with one bulk gap move; the following lines are cleared
and joined away as empty lines (see CLEAR-BUFFER-TEXT).  Leaves the point on
LINE/COLUMN when it was after the cut.
"
  (let* ((line-object (eikonal.cluffer:find-line buffer line))
         (old (eikonal.cluffer:item-count line-object)))
    (when (< column old)
      (eikonal.cluffer:delete-items-at-position line-object column
                                                 (- old column))
      (eikonal.cluffer.internal:notify-item-count-changed
       (eikonal.cluffer.internal:dock line-object) (- old column))))
  (let ((line-count (eikonal.cluffer:line-count buffer)))
    (loop for index from (1+ line) below line-count
          do (%clear-line-items (eikonal.cluffer:find-line buffer index))))
  (loop while (> (eikonal.cluffer:line-count buffer) (1+ line))
        do (eikonal.cluffer:join-line
            (eikonal.cluffer:find-line buffer
                                        (- (eikonal.cluffer:line-count buffer) 2))))
  (base:clear-decorations buffer)
  buffer)

(defun replace-buffer-tail (buffer offset text)
  "Replace BUFFER's text from character OFFSET onward with TEXT, without undo."
  (let ((current (base:buffer-text buffer)))
    (if (<= offset (length current))
        (multiple-value-bind (old-line old-column at-end-p)
            (%transcript-point-location buffer)
          (multiple-value-bind (line column)
              (%buffer-position-of-offset buffer offset)
            (truncate-buffer-at buffer line column)
            (let ((point (edit:point buffer)))
              (edit:move-cursor-to-line point line column)
              (base:with-undo-suppressed
                (insert-document buffer (list text) :cursor point)))
            (base:note-whole-buffer-change buffer))
          (unless at-end-p
            (%restore-transcript-point buffer old-line old-column)))
        (error "替换尾巴的偏移 ~d 超过缓冲区长度 ~d。" offset (length current))))
  text)

(defun %transcript-point-location (buffer)
  "Return (VALUES LINE COLUMN AT-END-P) for BUFFER's point."
  (let ((point (edit:point buffer)))
    (values (eikonal.cluffer:line-number point)
            (eikonal.cluffer:cursor-position point)
            (eikonal.cluffer:end-of-buffer-p point))))

(defun %restore-transcript-point (buffer line column)
  "Put BUFFER's point back at LINE/COLUMN, clamping to the line end."
  (let ((point (edit:point buffer)))
    (handler-case
        (edit:move-cursor-to-line point line column)
      (error ()
        (edit:move-cursor-to-line point line :end))))
  buffer)

(defun append-buffer-text (buffer text)
  "Append TEXT at BUFFER's end without undo, preserving a point that was not at end.

Keeping the point is what lets a reader keep a selection while new messages arrive;
only a point already at the end follows the new tail.
"
  (multiple-value-bind (line column at-end-p)
      (%transcript-point-location buffer)
    (let ((point (edit:point buffer)))
      (edit:move-cursor-to-line point (1- (eikonal.cluffer:line-count buffer)) :end)
      (base:with-undo-suppressed
        (insert-document buffer (list text) :cursor (edit:point buffer)))
      (unless at-end-p
        (%restore-transcript-point buffer line column))))
  text)

(defun update-chat-transcript-buffer (frame &key buffer (force nil))
  "Refresh BUFFER (default: the *chat-transcript* snapshot) in place.

Only the changed message tail is rewritten: the snapshot stores each message's
rendered text, so appending a message is one append and a streaming last message
replaces just that message's segment.  FORCE updates the pane's own buffer even
when the user has not turned on C-c C-f for the snapshot.
"
  (when (or force (gethash frame *chat-transcript-follow*))
    (let ((buffer (or buffer
                      (buffer-for-name "*chat-transcript*"
                                       (frame:buffers frame))))
          (session (and (typep frame 'eikonal) (frame-chat-session frame))))
      (when (and buffer session)
        (let ((base:*allow-read-only-edit* t))
          (let* ((header (chat-transcript-header session))
                 (entries (mapcar (lambda (message)
                                    (cons message
                                          (chat-message-transcript-text message)))
                                  (chat:chat-session-messages session)))
                 (previous (gethash buffer *chat-transcript-snapshots*))
                 (old-header (car previous))
                 (old-entries (cdr previous))
                 (common (if (and (equal header old-header) old-entries)
                             (%transcript-common-prefix old-entries entries)
                             0)))
            (if (and previous (= common (length old-entries)))
                (let ((tail (with-output-to-string (out)
                              (loop for entry in (nthcdr common entries)
                                    do (write-string (cdr entry) out)))))
                  ;; 先清装饰再追加：INSERT-CHARACTERS 每插一个字都会遍历全部
                  ;; decoration 调整位置，4000 条消息时一次追加会变成几十万次比较；
                  ;; 追加完统一重建（下面 DECORATE-CHAT-TRANSCRIPT）更便宜。
                  (base:clear-decorations buffer)
                  (append-buffer-text buffer tail))
                (let* ((offset (+ (length header)
                                  (loop for entry in (subseq entries 0 common)
                                        sum (length (cdr entry)))))
                       (tail (with-output-to-string (out)
                               (loop for entry in (nthcdr common entries)
                                     do (write-string (cdr entry) out)))))
                  (if (zerop common)
                      (replace-buffer-text
                       buffer (concatenate 'string header tail)
                       :record-undo-p nil)
                      (replace-buffer-tail buffer offset tail))))
            (let ((intervals (chat-transcript-intervals header entries)))
              (setf (gethash buffer *chat-transcript-snapshots*)
                    (cons header entries)
                    (gethash buffer *chat-transcript-intervals*) intervals
                    (gethash buffer *chat-transcript-interval-vectors*)
                    (coerce intervals 'vector))
              (decorate-chat-transcript buffer intervals))))))
    t))

(defun replace-buffer-text (buffer text &key (record-undo-p t))
  "Replace BUFFER's whole text with TEXT, answering TEXT.

Used by the chat-transcript snapshot: the same buffer can be refreshed in place
instead of accumulating `*chat-transcript*<2>`, `<3>`.  The old text goes away in
one bulk clear (see CLEAR-BUFFER-TEXT), and the generation bump tells every
view/analyzer to rebuild instead of trusting the per-line timestamps that a
direct cluffer edit never updated.

RECORD-UNDO-P is accepted for the callers that still pass it; the bulk clear is
not recorded (the transcript buffer is read-only, so there is nothing to undo).
"
  (declare (ignore record-undo-p))
  (let ((point (edit:point buffer)))
    (clear-buffer-text buffer)
    (edit:move-cursor-to-line point 0 0)
    (base:with-undo-suppressed
      (insert-document buffer (list text) :cursor point))
    (base:note-whole-buffer-change buffer)
    text))

(eikonal.editor.base:define-command (com-chat-transcript-buffer
                                :name "Open the chat transcript in a buffer"
                                :command-table global-table) ()
  "把当前会话的纯文本副本放进一个普通缓冲区（可搜索、复制、另存）。

面板仍是渲染层；这个命令先给「把对话拿出来」一条实用路径，不假装已经替换面板。
"
  (let* ((frame eikonal.clim:*application-frame*)
         (session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (if (null session)
        (mini:display-message "还没有对话。")
        (let* ((buffer (or (buffer-for-name "*chat-transcript*"
                                           (frame:buffers frame))
                           (make-new-buffer frame "*chat-transcript*"))))
          ;; 同一个缓冲区原地刷新，不攒 *chat-transcript*<2>；渲染器同时建立
          ;; 消息区间表（供 message-at-point / 后续 presentation 用）。
          (render-chat-transcript buffer session)
          (show-buffer buffer frame)
          buffer))))

(eikonal.editor.base:define-command (com-chat-transcript-follow
                                :name "Follow the chat in *chat-transcript*"
                                :command-table global-table) ()
  "开关对话缓冲区的跟随：开着时每次面板整段重放，也把 *chat-transcript* 原地刷新。

这是「把对话拿出来」的第二层：不再是手动快照，而是面板的纯文本镜像。面板仍是渲染层。
"
  (let* ((frame eikonal.clim:*application-frame*)
         (session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (cond
      ((null session)
       (mini:display-message "还没有对话。"))
      ((gethash frame *chat-transcript-follow*)
       (remhash frame *chat-transcript-follow*)
       (mini:display-message "对话缓冲区：停止跟随。"))
      (t
       (let ((buffer (or (buffer-for-name "*chat-transcript*"
                                          (frame:buffers frame))
                         (make-new-buffer frame "*chat-transcript*"))))
         ;; 用同一个渲染器：只读、lazy 布局、消息区间与快照都会一起建好；
         ;; 否则下面的 REFRESH 会因为快照是空的再把整段替换一遍（多花约 1 秒）。
         (render-chat-transcript buffer session)
         (base:enable-minor-mode buffer base:read-only-mode)
         (setf (gethash frame *chat-transcript-follow*) t)
         (show-buffer buffer frame)
         (mini:display-message "对话缓冲区：跟随中（C-c C-f 停止）。"))))))

(defun chat-transcript-buffer-scroll-by (frame delta)
  "把聊天窗格向旧消息 / 新消息方向翻 DELTA 段（正数 = 更旧），返回新偏移。"
  (let ((pane (and (typep frame 'eikonal)
                   (frame-chat-buffer-pane frame))))
    (when (and pane (eikonal.clim:sheet-grafted-p pane))
      (if (chat-transcript-document-mode-p pane)
          (let* ((pane-height (or (ignore-errors
                                    (round (eikonal.clim:bounding-rectangle-height
                                            pane)))
                                  0))
                 (limit (max 0 (- (+ (chat-transcript-document-content-height pane)
                                     (* 2 +chat-transcript-vertical-margin+))
                                  pane-height)))
                 ;; DELTA 的单位是「段」；document 视图按像素滚，一段约 48px。
                 (scroll (max 0 (min limit
                                     (- (chat-transcript-document-scroll pane)
                                        (* delta 48))))))
            (setf (chat-transcript-document-scroll pane) scroll)
            (setf (chat-transcript-document-follow-p pane) (>= scroll limit))
            (refresh-chat-buffer-pane frame)
            scroll)
          (let ((scroll (max 0 (+ (chat-transcript-buffer-scroll pane) delta))))
            (setf (chat-transcript-buffer-scroll pane) scroll)
            (refresh-chat-buffer-pane frame)
            (refresh-chat-status frame)
            scroll)))))

(eikonal.editor.base:define-command (com-chat-transcript-buffer-scroll-up
                                :name "Scroll the chat panel up"
                                :command-table global-table) ()
  "聊天窗格向旧消息方向翻 10 段。"
  (chat-transcript-buffer-scroll-by eikonal.clim:*application-frame* 10))

(eikonal.editor.base:define-command (com-chat-transcript-buffer-scroll-down
                                :name "Scroll the chat panel down"
                                :command-table global-table) ()
  "聊天窗格向新消息方向翻 10 段。"
  (chat-transcript-buffer-scroll-by eikonal.clim:*application-frame* -10))

(eikonal.editor.base:define-command (com-chat-transcript-buffer-scroll-bottom
                                :name "Jump the chat panel to the latest"
                                :command-table global-table) ()
  "聊天窗格跳回最新一页。"
  (chat-scroll-transcript-to-bottom eikonal.clim:*application-frame*))

(eikonal.editor.base:define-command (com-chat-write :name "Write a chat message"
                                             :command-table global-table) ()
  "把字交给输入框（也可以直接点它那三行）。

这时**当前窗格就是输入框**（见 GUI.LISP 的 PRESENT-WINDOW），于是打的字进它；回车
发出、Escape 或点一下编辑区就交回编辑器。"
  (let ((frame eikonal.clim:*application-frame*))
    (if (null (frame-chat-session frame))
        (mini:display-message "还没有对话：C-M-O 先打开一个目录或文件")
        (chat-input-focus frame))))

(eikonal.editor.base:define-command (com-chat-scroll-to-bottom
                                :name "Scroll the chat panel to the bottom"
                                :command-table global-table) ()
  "把对话面板滚回最新一条（与状态行右端那个 `↓` 同一个动作）。"
  (chat-scroll-transcript-to-bottom eikonal.clim:*application-frame*))

(eikonal.editor.base:define-command (com-chat-toggle-folded :name "Fold or unfold long messages"
                                                     :command-table global-table) ()
  "全部展开 / 全部收起这条会话里**要略缩的消息与过程串**（思考 + 超限的工具/正文；串打开
后里面每条也一起翻）。

一条一条地翻也可以：**点那个框 / 那条行**（见「长消息（含思考）：略缩框」）。这条键是
「都给我看 / 都收起来」那个整体开关 —— 思考框那套推广过来之后，它管的就不只是思考了。"
  (let* ((frame eikonal.clim:*application-frame*)
         (session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (when session
      (toggle-all-chat-message-expanded session)
      (refresh-chat-transcript frame))))

;; Shift + 左键点一条消息：走它的 presentation，不翻折叠框。普通左键的手感不变。
(eikonal.clim:define-gesture-name :describe-chat-message :pointer-button-press
  (:left :shift))

(eikonal.editor.base:define-command (com-describe-chat-message
                                :name "Describe chat message"
                                :command-table global-table)
    ((message 'chat-message-presentation :prompt "message"))
  "在迷你缓冲里报一条消息的 role/kind/字数/工具名与前 80 个字。"
  (let* ((text (chat:chat-message-text message))
         (preview (if (> (length text) 80)
                      (concatenate 'string (subseq text 0 80) "…")
                      text)))
    (mini:display-message "~(~a~)/~(~a~) · ~d 字~@[ · ~a~]：~a"
                          (chat:chat-message-role message)
                          (chat:chat-message-kind message)
                          (length text)
                          (chat:chat-message-tool-name message)
                          preview)))

(eikonal.clim:define-presentation-to-command-translator
    chat-message->com-describe-chat-message
    (chat-message-presentation com-describe-chat-message global-table
     :gesture :describe-chat-message
     :priority 1)
    (object)
  (list object))

(defmethod inline-object-presentation-type ((object chat:chat-message))
  "消息的 decoration 用 CHAT-MESSAGE-PRESENTATION，点击才能走 translator。"
  'chat-message-presentation)

;; 不给普通左键挂 translator：点击由 CHAT-TRANSCRIPT-BUFFER-PANE 的 HANDLE-EVENT
;; 直接按画出来的记录/行区间处理（它还要做重画与兜底）。挂了 :SELECT 之后，CLIM
;; 的 input context 会先吃掉点击，窗格的 HANDLE-EVENT 根本收不到 —— 第一次切换
;; 时 presentation 命中又用的是旧坐标，表现就是“偏两行且调不到”。
;; Shift+左键 describe 仍走上面的 :DESCRIBE-CHAT-MESSAGE。

(eikonal.editor.base:define-command (com-new-chat :name "Start a new chat"
                                           :command-table global-table) ()
  "为当前标签页的目录开一条**新对话**：面板清空，模型侧的上下文从头开始（M-x 里叫
\"Start a new chat\"，也可按 C-x n）。

旧的那条对话不删，仍留在登记表里（照常落盘，见 CHAT 的 NEW-CHAT-SESSION）；上一回合还在
跑时不开，提示等它答完。"
  (let* ((frame eikonal.clim:*application-frame*)
         (buffer (and (typep frame 'eikonal) (editor-page-buffer frame))))
    (if (null buffer)
        (mini:display-message "没有可用的标签页，开不了新对话")
        (let ((session (chat:new-chat-session (buffer-anchor buffer))))
          (if (null session)
              (mini:display-message "上一回合还在跑，等它答完再开新对话")
              (progn
                (show-chat-session frame session)
                (mini:display-message "开了一条新对话")))))))

(eikonal.editor.base:define-command (com-chat-interrupt :name "Interrupt the running turn"
                                                 :command-table global-table) ()
  "请后端打断当前会话正在跑的那一个回合（M-x 里叫 \"Interrupt the running turn\"，也可按 C-c C-c）。

回合线程不会被硬杀：请求送给后端的 AGENT-CANCEL 那条路（见 DSH 后端），它清掉排队的工作、
中止当前活动的信号，跑回合那个线程在下一个检查点收尾；面板接着显示已经产出的部分，并落一条
打断说明。没有在跑的回合、或者后端接不了这一请求，就只提示一下，什么也不动。"
  (let* ((frame eikonal.clim:*application-frame*)
         (session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (cond
      ((null session)
       (mini:display-message "还没有对话：C-M-O 先打开一个目录或文件"))
      ((not (eq (chat:chat-session-state session) :running))
       (mini:display-message "现在没有在跑的回合"))
      ((chat:chat-interrupt-turn session)
       ;; 记号已经立起来，底下那行状态立刻写成「打断中……」；真正收尾后由回合线程
       ;; 排队刷新（见 SEND-CHAT-MESSAGE 的收尾）。
       (refresh-chat-status frame)
       (mini:display-message "已请求打断这一回合，等它收尾"))
      (t
       (mini:display-message "这一回合已经收尾，没打断成")))
    t))

;;; 输入框自己那张命令表：它**继承 fundamental-table**，所以打字、退格、移动、C-k
;;; 这些编辑键照旧有效（输入框是一个真缓冲区，那些命令本来就作用于当前窗格），
;;; 这里只挑出两个键换掉 —— 回车改成「发出去」、Escape 改成「开/收编辑区」。
(eikonal.clim:define-command-table chat-input-table
  :inherit-from (eikonal.editor.fundamental-view:fundamental-table))

(eikonal.editor.base:define-command (com-chat-send :name "Send chat message"
                                            :command-table chat-input-table) ()
  (chat-input-send eikonal.clim:*application-frame*))

(eikonal.editor.base:define-command (com-chat-toggle-editor :name "Toggle the editor panel (Escape)"
                                                   :command-table chat-input-table) ()
  "Escape：编辑区收着就先把它打开（在聊天面板右边），再把字交回编辑区；已经展开就把
编辑区收起，聊天面板回到整幅。"
  (chat-input-toggle-editor eikonal.clim:*application-frame*))

;;; 上/下：翻历史。这张表继承 fundamental-table，而上下在 motion-table 里绑的是「按显示行
;;; 移动」—— 在这里直接绑就**覆盖**了那一对，编辑区照旧按显示行移动（见
;;; BASE/MOTION-TABLE.LISP，那里一个字不动）。手势是**键名** `(:up)` / `(:down)`：SDL2
;;; 把箭头键报成没有字符的键名，写成字符手势永远匹配不上。
(eikonal.editor.base:define-command (com-chat-history-previous :name "Previous chat input history"
                                                        :command-table chat-input-table) ()
  (chat-input-history eikonal.clim:*application-frame* :previous))

(eikonal.editor.base:define-command (com-chat-history-next :name "Next chat input history"
                                                    :command-table chat-input-table) ()
  (chat-input-history eikonal.clim:*application-frame* :next))

(bind-key 'chat-input-table '(#\Return) 'com-chat-send)
(bind-key 'chat-input-table '(#\Newline) 'com-chat-send)
;;; Escape 两种形状都绑：真键盘上 SDL2 报的是**键名** `:ESCAPE`（编辑键不发 text-input，
;;; 没有字符），而合成按键 / 审计用 `#\Escape` 字符。只绑字符时真键盘永远匹配不上，
;;; 按 Escape 就报 `ESCAPE is not bound`（用户 2026-10-23 报的）。
(bind-key 'chat-input-table '(:escape) 'com-chat-toggle-editor)
(bind-key 'chat-input-table '(#\Escape) 'com-chat-toggle-editor)
(bind-key 'chat-input-table '(:up) 'com-chat-history-previous)
(bind-key 'chat-input-table '(:down) 'com-chat-history-next)

;; C-c C-t：把当前对话倒进普通缓冲区（可搜索/复制/另存）。
(eikonal.editor.base:define-command (com-chat-toggle-document-view
                                :name "Toggle chat document view"
                                :command-table global-table) ()
  "在 message-node 的 document 视图和旧的富文本/折叠视图之间切换。"
  (let* ((frame eikonal.clim:*application-frame*)
         (pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame))))
    (if (null pane)
        (mini:display-message "当前不是聊天窗口")
        (progn
          (setf (chat-transcript-document-mode-p pane)
                (not (chat-transcript-document-mode-p pane)))
          (refresh-chat-buffer-pane frame :follow t)
          (mini:display-message "聊天面板：~a"
                                (if (chat-transcript-document-mode-p pane)
                                    "document 视图"
                                    "富文本视图"))))))

(eikonal.editor.base:define-command (com-chat-copy-markdown
                                :name "Copy chat as Markdown"
                                :command-table global-table) ()
  "把当前会话按 Markdown 复制到 kill ring（每条消息一个角色标题）。"
  (let* ((frame eikonal.clim:*application-frame*)
         (session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (if (null session)
        (mini:display-message "当前没有聊天会话")
        (let ((text (chat:chat-session-markdown session)))
          (base:kill-ring-push text)
          (mini:display-message "已复制 Markdown（~d 字）。" (length text))))))

(tbl:set-key 'com-chat-transcript-buffer 'global-table
             '((#\c :control) (#\t :control)))
(tbl:set-key 'com-chat-copy-markdown 'global-table
             '((#\c :control) (#\m :control)))
(tbl:set-key 'com-chat-toggle-document-view 'global-table
             '((#\c :control) (#\d :control)))
(tbl:set-key 'com-chat-transcript-follow 'global-table '((#\c :control) (#\f :control)))
(tbl:set-key 'com-chat-transcript-buffer-scroll-up 'global-table
             '((#\c :control) (#\u :control)))
(tbl:set-key 'com-chat-transcript-buffer-scroll-down 'global-table
             '((#\c :control) (#\n :control)))
(tbl:set-key 'com-chat-transcript-buffer-scroll-bottom 'global-table
             '((#\c :control) (#\e :control)))

;;; 输入框那个缓冲区的模式：它给的就是上面那张表，所以「按键查哪张表」这件事跟着
;;; 当前窗格走，GUI 那边不用为输入框判任何开关（见 MAKE-VIEW-FOR-BUFFER 与
;;; fundamental 的 COMMAND-TABLE）。
(base:define-mode chat-input-mode
    (:description "Chat input"
     :command-table 'chat-input-table))

(defun prepare-chat-input-buffer (buffer)
  "把输入框那个缓冲区设成它该有的样子（见 CHAT-INPUT-MODE），返回它。"
  (set-buffer-mode buffer chat-input-mode)
  buffer)

;;; C-M-R 写一条（打开路径那几条键在 files.lisp：C-M-O / C-x C-f / C-x C-s / C-x C-w）。
;;; 面板自己跟着当前标签页走，所以不再有「切到哪条会话」的按键。
;;; （C-M-B 是 backward-expression、C-M-T 是 transpose，都已有主，避开。）
(bind-key 'global-table '(#\r :control :meta) 'com-chat-write)

;;; C-x t：略缩消息（思考 + 超限的工具/正文）「全部展开 / 全部收起」。C-x 那一族里 t 还
;;; 空着（b 切缓冲区、e 收放编辑区、C-f/C-s/C-w 文件、u 撤销、x 换光标与 mark 都已有主）。
(tbl:set-key 'com-chat-toggle-folded 'global-table '((#\x :control) (#\t)))

;;; C-x n：开一条新对话（n = new；M-x 里那条命令叫 "Start a new chat"）。C-x 那一族里
;;; n 也空着 —— C-M-N 是新缓冲区，两回事。
(tbl:set-key 'com-new-chat 'global-table '((#\x :control) (#\n)))

;;; C-c C-c：打断正在跑的那个回合（照终端里 Ctrl-C 的习惯）。C-c 此前**整条都空着**
;;; （C-x C-c 是退出，那是另一条前缀），所以给它开一个 C-c 前缀、下面只挂这一条。
;;; 绑在 global-table 上，编辑区（fundamental-table）与输入框（chat-input-table）都继承
;;; 得到，字打在哪儿都按得动。
(tbl:set-key 'com-chat-interrupt 'global-table '((#\c :control) (#\c :control)))

;;; ---------------------------------------------------------------------------
;;; 输出面板那张命令表：光标在对话区上时按键查它
;;; ---------------------------------------------------------------------------
;;;
;;; 面板不是文本窗格（没有缓冲区、没有 point），所以不继承 fundamental-table：那里
;;; 的插入/删除/按词移动对它没有意义。它只继承 global-table（C-x 一族、C-c C-c 这些
;;; 全局键照旧），另加下面那一组（上下左右四个方向、Tab、Escape、吞字符）。焦点怎么
;;; 落到面板上见 CHAT-TRANSCRIPT-FOCUS：
;;; ---------------------------------------------------------------------------
;;; C-g 取消选区
;;; ---------------------------------------------------------------------------
;;;
;;; C-g 在 *ABORT-GESTURES* 里，命令处理器**查命令表之前**就把它吃掉了，所以「C-g 取消
;;; 选区」不能靠键绑定，只能挂在 abort 钩子上（见 COMMAND-PROCESSING.LISP 的
;;; *ABORT-HOOKS*）。编辑区和聊天面板的选区一起清。

(defun chat-clear-selection (frame)
  "清掉聊天面板的选区，返回真的清了没有。

document 模式的选区是 MARK/CARET（Shift+方向键拉出来的），旧的视图用 ANCHOR-LINE；
两套都清。**只清选区，不清 CARET** —— C-g 退出选区模式之后光标还要留在原处，接着按
方向键就是普通移动（用户 2026-10-25 报的「Shift+方向键之后进了选区模式，应该按 C-g
可以退出」）。"
  (let ((pane (and (typep frame 'eikonal)
                   (ignore-errors (frame-chat-buffer-pane frame)))))
    (when pane
      (let ((changed nil))
        ;; 两套都清，不按当前模式分支：切过 C-c C-d 之后另一套里可能还留着旧状态。
        (when (or (chat-transcript-document-mark pane)
                  (chat-transcript-document-anchor pane)
                  (chat-transcript-document-point pane))
          (setf (chat-transcript-document-mark pane) nil
                (chat-transcript-document-anchor pane) nil
                (chat-transcript-document-point pane) nil
                changed t))
        (when (chat-transcript-buffer-anchor-line pane)
          (setf (chat-transcript-buffer-anchor-line pane) nil
                changed t))
        (when changed
          (ignore-errors (chat-transcript-buffer-redraw frame pane)))
        changed))))

(defun cancel-selection (&optional command-processor)
  "C-g：取消编辑区与聊天面板的选区。挂在 abort 钩子上。"
  (let ((frame (or (and (typep command-processor 'eikonal) command-processor)
                   (and (boundp 'eikonal.clim:*application-frame*)
                        eikonal.clim:*application-frame*))))
    (when (typep frame 'eikonal)
      (when (chat-clear-selection frame)
        (mini:display-message "已取消选区。"))
      ;; 编辑区：把 mark 停用（Shift 松开后它本来就还 active）。
      (let ((buffer (ignore-errors (current-buffer))))
        (when buffer
          (ignore-errors (edit:perform buffer 'edit:deactivate-mark)))))))

(pushnew 'cancel-selection cmd:*abort-hooks*)

;;; 点面板、或者按 C-c C-p；从面板按 Escape 回输入框。
(eikonal.clim:define-command-table chat-transcript-table
  :inherit-from (global-table))

(eikonal.editor.base:define-command (com-chat-transcript-previous
                              :name "Move the chat cursor up"
                              :command-table chat-transcript-table) ()
  "面板光标上移一行。"
  (chat-transcript-buffer-move eikonal.clim:*application-frame* :previous))

(eikonal.editor.base:define-command (com-chat-transcript-next
                              :name "Move the chat cursor down"
                              :command-table chat-transcript-table) ()
  "面板光标下移一行。"
  (chat-transcript-buffer-move eikonal.clim:*application-frame* :next))

(eikonal.editor.base:define-command (com-chat-transcript-left
                              :name "Move the chat cursor left"
                              :command-table chat-transcript-table) ()
  "面板光标左移一个字。"
  (chat-transcript-buffer-move eikonal.clim:*application-frame* :left))

(eikonal.editor.base:define-command (com-chat-transcript-right
                              :name "Move the chat cursor right"
                              :command-table chat-transcript-table) ()
  "面板光标右移一个字。"
  (chat-transcript-buffer-move eikonal.clim:*application-frame* :right))

;;; 面板里的常用移动：行首 / 行尾（C-a / C-e）、逐词（C-左/右）、逐段（C-上/下）。
;;; 面板没有缓冲区，只有视图行，所以边界在视图文本上算（词 = 非空白、非标点的一段，
;;; 和编辑区的 WORD 单位同一套判定）。

(defun chat-transcript-word-char-p (character)
  (and (not (edit:whitespacep character))
       (not (edit:punctuationp character))))

(defun chat-transcript-blank-line-p (text)
  (every (lambda (character)
           (or (char= character #\Space) (char= character #\Tab)))
         text))

(defun chat-transcript-view-line-text (view line)
  (let ((lines (chat-transcript-buffer-view-lines view)))
    (and lines (< -1 line (length lines)) (aref lines line))))

(defun chat-transcript-move-to (frame line column)
  "把面板光标放到 (LINE, COLUMN)，并重画。"
  (let ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame))))
    (when pane
      (chat-transcript-buffer-focus frame :line line :column column)
      (chat-transcript-buffer-redraw frame pane)
      t)))

(defun chat-transcript-line-end-column (pane view line)
  (chat-transcript-buffer-visible-line-length pane view line))

(eikonal.editor.base:define-command (com-chat-transcript-line-start
                              :name "Move the chat cursor to line start"
                              :command-table chat-transcript-table) ()
  "C-a：面板光标到行首。"
  (let* ((frame eikonal.clim:*application-frame*)
         (pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (line (and pane (chat-transcript-buffer-point-line pane))))
    (if (and pane (chat-transcript-document-mode-p pane))
        (chat-document-move-to-line-edge frame :start)
        (when line
          (chat-transcript-move-to frame line 0)))))

(eikonal.editor.base:define-command (com-chat-transcript-line-end
                              :name "Move the chat cursor to line end"
                              :command-table chat-transcript-table) ()
  "C-e：面板光标到行尾（截断的折叠行到省略号前）。"
  (let* ((frame eikonal.clim:*application-frame*)
         (pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (view (and pane (chat-transcript-buffer-view pane)))
         (line (and pane (chat-transcript-buffer-point-line pane))))
    (if (and pane (chat-transcript-document-mode-p pane))
        (chat-document-move-to-line-edge frame :end)
        (when (and pane view line)
          (chat-transcript-move-to
           frame line (chat-transcript-line-end-column pane view line))))))

(defun chat-transcript-forward-word-position (lines line column)
  "从 (LINE, COLUMN) 起下一个词尾，返回 (VALUES LINE COLUMN)。

和 Emacs 的 forward-word 一样：先跳过非词字符，再走过一个词；行尾不够就跨到下一行。"
  (let ((last (1- (length lines))))
    (loop for current from line to last
          for text = (aref lines current)
          for start = (if (= current line) column 0)
          for length = (length text)
          do (let ((position start))
               (loop while (and (< position length)
                                (not (chat-transcript-word-char-p
                                      (char text position))))
                     do (incf position))
               (when (< position length)
                 (loop while (and (< position length)
                                  (chat-transcript-word-char-p
                                   (char text position)))
                       do (incf position))
                 (return-from chat-transcript-forward-word-position
                   (values current position))))
          finally (return (values last (length (aref lines last)))))))

(defun chat-transcript-backward-word-position (lines line column)
  "从 (LINE, COLUMN) 起上一个词首，返回 (VALUES LINE COLUMN)。

行首不够就跨到上一行（跳过空行），和 Emacs 的 backward-word 一致。"
  (loop for current from line downto 0
        for text = (aref lines current)
        for start = (if (= current line) column (length text))
        do (let ((position start))
             (loop while (and (> position 0)
                              (not (chat-transcript-word-char-p
                                    (char text (1- position)))))
                   do (decf position))
             (when (plusp position)
               (loop while (and (> position 0)
                                (chat-transcript-word-char-p
                                 (char text (1- position))))
                     do (decf position))
               (return-from chat-transcript-backward-word-position
                 (values current position))))
        finally (return (values 0 0))))

(defun chat-transcript-paragraph-start (lines line)
  "LINE 所在段的第一行：往上走到空行或上一行为空为止。"
  (let ((start line))
    (loop while (and (> start 0)
                     (not (chat-transcript-blank-line-p (aref lines start)))
                     (not (chat-transcript-blank-line-p (aref lines (1- start)))))
          do (decf start))
    start))

(defun chat-transcript-forward-paragraph-line (lines line)
  "从 LINE 起下一段的段首（跳过本段剩下的行和空行）；没有就给最后一行。"
  (let* ((last (1- (length lines)))
         (index (1+ line)))
    (loop while (and (<= index last)
                     (not (chat-transcript-blank-line-p (aref lines index))))
          do (incf index))
    (loop while (and (<= index last)
                     (chat-transcript-blank-line-p (aref lines index)))
          do (incf index))
    (min index last)))

(defun chat-transcript-backward-paragraph-line (lines line)
  "从 LINE 起本段（已经在段首就是上一段）的段首；没有就给 0。"
  (let* ((start (chat-transcript-paragraph-start lines line)))
    (if (< start line)
        start
        (let ((index (1- start)))
          (loop while (and (>= index 0)
                           (chat-transcript-blank-line-p (aref lines index)))
                do (decf index))
          (if (< index 0)
              0
              (chat-transcript-paragraph-start lines index))))))

(eikonal.editor.base:define-command (com-chat-transcript-forward-word
                              :name "Move the chat cursor forward by word"
                              :command-table chat-transcript-table) ()
  "C-右：面板光标到下一个词尾。"
  (let* ((frame eikonal.clim:*application-frame*)
         (pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (view (and pane (chat-transcript-buffer-view pane)))
         (line (and pane (chat-transcript-buffer-point-line pane)))
         (column (and pane (chat-transcript-buffer-point-column pane))))
    (if (and pane (chat-transcript-document-mode-p pane))
        (chat-document-move-word frame :forward)
        (when (and pane view line)
          (multiple-value-bind (new-line new-column)
              (chat-transcript-forward-word-position
               (chat-transcript-buffer-view-lines view) line column)
            (chat-transcript-move-to frame new-line new-column))))))

(eikonal.editor.base:define-command (com-chat-transcript-backward-word
                              :name "Move the chat cursor backward by word"
                              :command-table chat-transcript-table) ()
  "C-左：面板光标到上一个词首。"
  (let* ((frame eikonal.clim:*application-frame*)
         (pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (view (and pane (chat-transcript-buffer-view pane)))
         (line (and pane (chat-transcript-buffer-point-line pane)))
         (column (and pane (chat-transcript-buffer-point-column pane))))
    (if (and pane (chat-transcript-document-mode-p pane))
        (chat-document-move-word frame :backward)
        (when (and pane view line)
          (multiple-value-bind (new-line new-column)
              (chat-transcript-backward-word-position
               (chat-transcript-buffer-view-lines view) line column)
            (chat-transcript-move-to frame new-line new-column))))))

(eikonal.editor.base:define-command (com-chat-transcript-forward-paragraph
                              :name "Move the chat cursor forward by paragraph"
                              :command-table chat-transcript-table) ()
  "C-下：面板光标到下一段段首（空行之后的第一条非空行）。"
  (let* ((frame eikonal.clim:*application-frame*)
         (pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (view (and pane (chat-transcript-buffer-view pane)))
         (line (and pane (chat-transcript-buffer-point-line pane))))
    (if (and pane (chat-transcript-document-mode-p pane))
        (chat-document-move-paragraph frame :forward)
        (when (and pane view line)
          (chat-transcript-move-to
           frame
           (chat-transcript-forward-paragraph-line
            (chat-transcript-buffer-view-lines view) line)
           0)))))

(eikonal.editor.base:define-command (com-chat-transcript-backward-paragraph
                              :name "Move the chat cursor backward by paragraph"
                              :command-table chat-transcript-table) ()
  "C-上：面板光标到本段 / 上一段的段首。"
  (let* ((frame eikonal.clim:*application-frame*)
         (pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (view (and pane (chat-transcript-buffer-view pane)))
         (line (and pane (chat-transcript-buffer-point-line pane))))
    (if (and pane (chat-transcript-document-mode-p pane))
        (chat-document-move-paragraph frame :backward)
        (when (and pane view line)
          (chat-transcript-move-to
           frame
           (chat-transcript-backward-paragraph-line
            (chat-transcript-buffer-view-lines view) line)
           0)))))

(eikonal.editor.base:define-command (com-chat-transcript-extend-previous
                              :name "Extend the chat selection up"
                              :command-table chat-transcript-table) ()
  "Shift+↑：从当前光标向上拉一行选区。"
  (chat-transcript-buffer-move eikonal.clim:*application-frame* :previous :extend t))

(eikonal.editor.base:define-command (com-chat-transcript-extend-next
                              :name "Extend the chat selection down"
                              :command-table chat-transcript-table) ()
  "Shift+↓：从当前光标向下拉一行选区。"
  (chat-transcript-buffer-move eikonal.clim:*application-frame* :next :extend t))

(eikonal.editor.base:define-command (com-chat-transcript-extend-left
                              :name "Extend the chat selection left"
                              :command-table chat-transcript-table) ()
  "Shift+←：从当前光标向左拉一个字。"
  (chat-transcript-buffer-move eikonal.clim:*application-frame* :left :extend t))

(eikonal.editor.base:define-command (com-chat-transcript-extend-right
                              :name "Extend the chat selection right"
                              :command-table chat-transcript-table) ()
  "Shift+→：从当前光标向右拉一个字。"
  (chat-transcript-buffer-move eikonal.clim:*application-frame* :right :extend t))

(eikonal.editor.base:define-command (com-chat-transcript-toggle-fold
                              :name "Unfold the message under the chat cursor"
                              :command-table chat-transcript-table) ()
  "Tab：展开 / 收起光标下面的那个折叠框。"
  (unless (chat-transcript-buffer-toggle-fold-at-point
           eikonal.clim:*application-frame*)
    (mini:display-message "光标下面没有可展开的内容")))

(eikonal.editor.base:define-command (com-chat-transcript-set-mark
                              :name "Start a selection in the chat output"
                              :command-table chat-transcript-table) ()
  "C-SPC：把选区锚点放在当前光标处；再按一次取消选区（Esc 也行）。
之后的移动键（以及 Shift+方向键）都从锚点拉开选区。"
  (let* ((frame eikonal.clim:*application-frame*)
         (pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame))))
    (when (and pane (chat-transcript-buffer-shown-p frame))
      (when (chat-transcript-document-mode-p pane)
        (return-from com-chat-transcript-set-mark
          (chat-document-toggle-mark frame)))
      (if (chat-transcript-buffer-anchor-line pane)
          (progn
            (setf (chat-transcript-buffer-anchor-line pane) nil)
            (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
            (mini:display-message "已取消选区。"))
          (progn
            (setf (chat-transcript-buffer-anchor-line pane)
                  (chat-transcript-buffer-point-line pane)
                  (chat-transcript-buffer-anchor-column pane)
                  (chat-transcript-buffer-point-column pane))
            (mini:display-message "选区起点已设；移动光标即可选取，再按 C-SPC 取消。"))))))

(eikonal.editor.base:define-command (com-chat-transcript-copy
                              :name "Copy the chat selection"
                              :command-table chat-transcript-table) ()
  "C-c C-w：把选区（没有选区时当前行）复制到系统剪贴板。"
  (chat-transcript-buffer-copy eikonal.clim:*application-frame*))

(eikonal.editor.base:define-command (com-chat-transcript-select-all
                              :name "Select the whole chat transcript"
                              :command-table chat-transcript-table) ()
  "C-x h：选中整份视图文本。"
  (chat-transcript-buffer-select-all eikonal.clim:*application-frame*))

(eikonal.editor.base:define-command (com-chat-transcript-leave
                              :name "Leave the chat output"
                              :command-table chat-transcript-table) ()
  "Escape：有选区先取消选区；没有选区才把焦点交回输入框（接着打字）。
再按一次 Escape 才回编辑区。"
  (let* ((frame eikonal.clim:*application-frame*)
         (pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame))))
    (cond
      ((and pane
            (chat-transcript-document-mode-p pane)
            (chat-transcript-document-anchor pane))
       (setf (chat-transcript-document-anchor pane) nil
             (chat-transcript-document-point pane) nil
             (chat-transcript-document-mark pane) nil
             (chat-transcript-document-caret pane) nil
             (chat-transcript-document-caret-line pane) nil)
       (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
       (mini:display-message "已取消选区。"))
      ((and pane
            (chat-transcript-buffer-shown-p frame)
            (chat-transcript-buffer-anchor-line pane))
       (setf (chat-transcript-buffer-anchor-line pane) nil)
       (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
       (mini:display-message "已取消选区。"))
      (t (chat-input-focus frame)))))

(eikonal.editor.base:define-command (com-chat-transcript-ignore
                              :name "Ignore the key"
                              :command-table chat-transcript-table) ()
  "焦点在面板上时打出来的普通字符：什么也不做（见
CMD:COMMAND-FOR-UNBOUND-GESTURES 上的方法）。"
  nil)

;;; 输出面板 / 输入框之间那道门：C-c C-p 去面板（p = panel），面板里 Escape / C-M-R 回
;;; 输入框。C-c C-p 在 C-c 前缀下还没有主（那条前缀目前只有 C-c C-c）。
(eikonal.editor.base:define-command (com-chat-focus-transcript
                              :name "Focus the chat output"
                              :command-table global-table) ()
  "把焦点交给输出面板：方向键移动光标（上下按行、左右按字），Tab 展开光标下的折叠框。"
  (let ((frame eikonal.clim:*application-frame*))
    (if (and (typep frame 'eikonal)
             (chat-transcript-buffer-shown-p frame))
        (chat-transcript-buffer-focus frame)
        (mini:display-message "还没有对话面板"))))

(tbl:set-key 'com-chat-focus-transcript 'global-table '((#\c :control) (#\p :control)))

;;; 反方向：编辑区里按 Escape 回聊天输入框（编辑区保持打开）。Escape 在编辑区原本没有
;;; 直接绑定，只被 `TBL:SET-KEY` 给 M-方向键补的 ESC 前缀占着，于是按一下会变成「在等
;;; 下一个键」或者报 `ESCAPE is not bound`。这一条给它一个明确的落点，顺便让
;;; 「聊天 ESC -> 编辑区、编辑区 ESC -> 聊天」成为一条闭环。
(eikonal.editor.base:define-command (com-focus-chat-input
                              :name "Focus the chat input"
                              :command-table global-table) ()
  "把焦点交给聊天输入框（M-x 用；编辑区里的 Escape 现在管聊天面板的开/收）。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'eikonal)
      (chat-input-focus frame))))

(eikonal.editor.base:define-command (com-toggle-chat-panel
                              :name "Toggle the chat panel (Escape)"
                              :command-table global-table) ()
  "编辑区里按 Escape：收起聊天面板，编辑区铺满整幅；再按一次放回来。

**放回来时字直接交给聊天输入框**：收起状态下按 Escape 是「把聊天框调出来」，
光标应当已经在那条输入框里，而不是还留在编辑区。收起时仍把字留在编辑区。
"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'eikonal)
      (if (frame-chat-visible-p frame)
          (set-chat-visible frame nil)
          (chat-input-focus frame)))))

(bind-key 'eikonal.editor.fundamental-view:fundamental-table
          '(:escape) 'com-toggle-chat-panel)
(bind-key 'eikonal.editor.fundamental-view:fundamental-table
          '(#\Escape) 'com-toggle-chat-panel)

;;; ---------------------------------------------------------------------------
;;; M-方向键：在聊天框与编辑区之间搬焦点
;;; ---------------------------------------------------------------------------
;;;
;;; 这个 frame 只有两块「窗」：左边聊天面板、右边编辑区（见 GUI.LISP 的 :LAYOUTS）。
;;; 用户 2026-10-23 要 M-方向键切换，举的例子是「M-上 光标进聊天框，M-下 切回来」。
;;;
;;; 落点按**语义**分，不按屏幕坐标：聊天输入框在面板**底下**、编辑区是整幅高的，编辑区
;;; 「上面」并没有窗格（几何上算的话 M-上 哪里也去不了）。所以：
;;;
;;;   M-上   编辑区 -> 聊天输入框；输入框 -> 对话区；对话区已在最上面，不动
;;;   M-下   对话区 -> 输入框；输入框 -> 编辑区；编辑区已经在最下面，不动
;;;   M-左   去聊天（从编辑区进输入框；已经在聊天里就不动）
;;;   M-右   回编辑区（从输入框或对话区离开）
;;;
;;; 「编辑区 -> M-上 -> 写一句 -> 回车 -> M-下 -> 接着编辑」因此是一条闭环；聊天面板内部
;;; 的上下也是一条：输入框 M-上 看对话、对话区 M-下 回输入框。Escape / C-c C-p 那条老路
;;; 一个字没动（见 CHAT-INPUT-FOCUS 与 COM-CHAT-TRANSCRIPT-LEAVE）。
;;;
;;; 键名用 `(:up :meta)` 这种写法：SDL2 把箭头报成**键名**（:UP），不是 #\Up 字符（同
;;; MOTION-TABLE 里的说明）。`TBL:SET-KEY` 还会顺带补上 ESC 前缀那一串，终端里送
;;; ESC ↑ 也认。

(defun focus-editor-area (frame)
  "把字交回编辑区，返回 T；编辑区收着时只提示，返回 NIL。

**收着时不能假装切过去**：`FRAME:PRESENT-WINDOW` 在 `EDITOR-VISIBLE-P` 为 NIL 时本来就
指向输入框（见 GUI.LISP），清掉焦点标记画面一个字都不会变，按 M-下 会像「坏了」。
提示 C-x e 才是可操作的下一步。"
  (if (frame-editor-visible-p frame)
      (progn (chat-input-leave frame) t)
      (progn (mini:display-message "编辑区收着：C-x e 先把它开出来")
             nil)))

(defun chat-input-focused-p (frame)
  "字是不是已经打在聊天输入框里。

**不能只看 `FRAME-CHAT-INPUT-ACTIVE`**：编辑区收着时 `FRAME:PRESENT-WINDOW` 本来就指向
输入框（见 GUI.LISP 那条 `(not EDITOR-VISIBLE-P)` 分支），但那个开关还是 NIL。只看开关
的话，收着编辑区按 M-上 会被当成「从编辑区出发」，又去聚焦一次输入框 —— 要按两下才上到
对话区。"
  (or (frame-chat-input-active frame)
      (and (frame-chat-input frame)
           (eq (frame:present-window frame) (frame-chat-input frame)))))

(defun window-focus-up (frame)
  "M-上：进聊天；已经在输入框就上到对话区。"
  (cond ((frame-chat-transcript-active frame) nil)
        ((chat-input-focused-p frame)
         (and (frame-chat-session frame)
              (chat-transcript-buffer-shown-p frame)
              (chat-transcript-buffer-focus frame)))
        (t (chat-input-focus frame) t)))

(defun window-focus-down (frame)
  "M-下：对话区 -> 输入框，输入框 -> 编辑区。"
  (cond ((frame-chat-transcript-active frame)
         (chat-input-focus frame)
         t)
        ((chat-input-focused-p frame)
         (focus-editor-area frame))
        (t nil)))

(defun window-focus-left (frame)
  "M-左：去左边的聊天面板（编辑区 -> 输入框）。"
  (cond ((or (frame-chat-transcript-active frame)
             (chat-input-focused-p frame))
         nil)
        (t (chat-input-focus frame) t)))

(defun window-focus-right (frame)
  "M-右：回右边的编辑区。"
  (cond ((or (frame-chat-transcript-active frame)
             (chat-input-focused-p frame))
         (focus-editor-area frame))
        (t nil)))

(eikonal.editor.base:define-command (com-window-focus-up
                              :name "Move focus up (editor / chat)"
                              :command-table global-table) ()
  "M-上：编辑区 -> 聊天输入框，输入框 -> 对话区。"
  (window-focus-up eikonal.clim:*application-frame*))

(eikonal.editor.base:define-command (com-window-focus-down
                              :name "Move focus down (chat / editor)"
                              :command-table global-table) ()
  "M-下：对话区 -> 输入框，输入框 -> 编辑区。"
  (window-focus-down eikonal.clim:*application-frame*))

(eikonal.editor.base:define-command (com-window-focus-left
                              :name "Move focus left (to the chat)"
                              :command-table global-table) ()
  "M-左：去左边的聊天输入框。"
  (window-focus-left eikonal.clim:*application-frame*))

(eikonal.editor.base:define-command (com-window-focus-right
                              :name "Move focus right (to the editor)"
                              :command-table global-table) ()
  "M-右：回右边的编辑区。"
  (window-focus-right eikonal.clim:*application-frame*))

(bind-key 'global-table '(:up :meta) 'com-window-focus-up)
(bind-key 'global-table '(:down :meta) 'com-window-focus-down)
(bind-key 'global-table '(:left :meta) 'com-window-focus-left)
(bind-key 'global-table '(:right :meta) 'com-window-focus-right)

;;; 方向键在面板上：上下按**行**走（不是按项）；左右按**字**走。正式回答可能几十行，
;;; 一项一项跳会把中间全略过；一行里也要能停到某个字上（用户 2026-10-19 报「光标只能
;;; 在行首」之后补的）。
(bind-key 'chat-transcript-table '(:up) 'com-chat-transcript-previous)
(bind-key 'chat-transcript-table '(:down) 'com-chat-transcript-next)
(bind-key 'chat-transcript-table '(:left) 'com-chat-transcript-left)
(bind-key 'chat-transcript-table '(:right) 'com-chat-transcript-right)

;; Shift+方向键：从当前光标拉选区（与 C-SPC 的 mark 同一条路，只是起点自动放在按下前的位置）。
(bind-key 'chat-transcript-table '(:up :shift) 'com-chat-transcript-extend-previous)
(bind-key 'chat-transcript-table '(:down :shift) 'com-chat-transcript-extend-next)
(bind-key 'chat-transcript-table '(:left :shift) 'com-chat-transcript-extend-left)
(bind-key 'chat-transcript-table '(:right :shift) 'com-chat-transcript-extend-right)

;;; 常用移动（用户 2026-10-22）：C-a/C-e 行首行尾，C-左/右逐词，C-上/下逐段。
(bind-key 'chat-transcript-table '(#\a :control) 'com-chat-transcript-line-start)
(bind-key 'chat-transcript-table '(#\e :control) 'com-chat-transcript-line-end)
(bind-key 'chat-transcript-table '(:left :control) 'com-chat-transcript-backward-word)
(bind-key 'chat-transcript-table '(:right :control) 'com-chat-transcript-forward-word)
(bind-key 'chat-transcript-table '(:up :control) 'com-chat-transcript-backward-paragraph)
(bind-key 'chat-transcript-table '(:down :control) 'com-chat-transcript-forward-paragraph)

;;; Tab 展开 / 收起。SDL2 那边 Tab 既可能是字符 `#\Tab`，也可能是键名 `:TAB`；Shift-Tab
;;; 是 `:BACKTAB` —— 三种都收（与输入框那套读手势的写法一致，见 CHAT-READ-LINE 的补全）。
(bind-key 'chat-transcript-table '(#\Tab) 'com-chat-transcript-toggle-fold)
(bind-key 'chat-transcript-table '(:tab) 'com-chat-transcript-toggle-fold)
(bind-key 'chat-transcript-table '(:backtab) 'com-chat-transcript-toggle-fold)
(bind-key 'chat-transcript-table '(:iso-left-tab) 'com-chat-transcript-toggle-fold)

(bind-key 'chat-transcript-table '(:escape) 'com-chat-transcript-leave)
(bind-key 'chat-transcript-table '(#\Escape) 'com-chat-transcript-leave)

;;; 选区与复制：C-SPC 放锚点（再按一次取消）/ Shift+方向键拉选区、C-c C-w 复制，
;;; C-x h 全选。C-g 是 *ABORT-GESTURES* 里的全局 abort（命令处理器在查表之前就吃掉），
;;; 不能用它清选区；Escape 在面板上也会先取消选区（见 COM-CHAT-TRANSCRIPT-LEAVE）。
(bind-key 'chat-transcript-table '(#\Space :control) 'com-chat-transcript-set-mark)
(tbl:set-key 'com-chat-transcript-copy 'chat-transcript-table '((#\c :control) (#\w :control)))
(tbl:set-key 'com-chat-transcript-select-all 'chat-transcript-table '((#\x :control) (#\h)))

;;; Shift-Tab 从输入框直接上到面板（Tab 在输入框里是补全/缩进，不动它）。这样不开鼠标
;;; 也能进面板：C-c C-p，或者 Shift-Tab。
(bind-key 'chat-input-table '(:backtab) 'com-chat-focus-transcript)
(bind-key 'chat-input-table '(:iso-left-tab) 'com-chat-focus-transcript)

;;; 输出面板的光标/选区/翻页命令：它们自己就只重画该重画的那一块（方向键只动光标格，
;;; 选区变化重画这一页，翻页改页偏移后重画），不必让 EXECUTE-FRAME-COMMAND 再整帧
;;; REDISPLAY-FRAME-PANES 一遍 —— 那一遍会把编辑区与输入框的 UPDATE-VIEW 也跑一次，
;;; 实测每个方向键多出约 70ms。焦点不在面板上时这些命令本来也不会进来。
(defmethod frame:command-inhibits-frame-redisplay-p ((frame eikonal) command)
  (declare (ignore frame))
  (and (consp command)
       (member (first command)
               '(com-chat-transcript-previous
                 com-chat-transcript-next
                 com-chat-transcript-left
                 com-chat-transcript-right
                 com-chat-transcript-extend-previous
                 com-chat-transcript-extend-next
                 com-chat-transcript-extend-left
                 com-chat-transcript-extend-right
                 com-chat-transcript-toggle-fold
                 com-chat-transcript-set-mark
                 com-chat-transcript-copy
                 com-chat-transcript-select-all
                 com-chat-transcript-leave
                 com-chat-transcript-ignore
                 com-chat-focus-transcript
                 ;; M-方向键换焦点：两条路各自已经做完整帧重画（CHAT-INPUT-FOCUS /
                 ;; CHAT-INPUT-LEAVE / CHAT-TRANSCRIPT-BUFFER-FOCUS），命令边界再来一遍
                 ;; 只会让「按一下 M-上」多花一次整帧重放。
                 com-window-focus-up
                 com-window-focus-down
                 com-window-focus-left
                 com-window-focus-right
                 com-chat-transcript-buffer-scroll-up
                 com-chat-transcript-buffer-scroll-down
                 com-chat-transcript-buffer-scroll-bottom
                 ;; 回合线程/那口钟排来的刷新：各自已经重画了自己那块窗格或记录，
                 ;; 不必再让命令边界做一次整帧 redisplay（鲸鱼 20fps 时这一下最贵）。
                 com-chat-refresh
                 com-chat-refresh-all
                 com-chat-refresh-live
                 com-chat-refresh-status
                 com-chat-animate-whale))))

;;; ---------------------------------------------------------------------------
;;; 会话的 document 视图
;;; ---------------------------------------------------------------------------

(defvar *chat-document-window* nil
  "最近打开的聊天 document 窗口；再按 M-x show-chat-document 时复用。")

(defun show-chat-document-window (session)
  "打开或复用 SESSION 的 document 窗口，返回那个 frame。

复用时把 builder 换成当前会话（会话可能已经换了），再 raise + 强制重画；builder 的
定时器本来就在跑。"
  (let ((frame *chat-document-window*))
    (if (and frame
             (member (eikonal.clim:frame-state frame) '(:enabled :shrunk)))
        (progn
          (setf (document-window-builder frame)
                (lambda ()
                  (let ((chat:*message-expanded-p* #'chat-message-expanded-p))
                    (chat:chat-session-document session)))
                (document-window-follow-bottom-p frame) t)
          (ignore-errors (eikonal.clim:raise-frame frame))
          (ignore-errors
           (eikonal.clim:redisplay-frame-pane
            frame (document-window-document-pane frame) :force-p t))
          frame)
        (setf *chat-document-window*
              (open-document-window
               nil
               :builder (lambda ()
                          (let ((chat:*message-expanded-p*
                                 #'chat-message-expanded-p))
                            (chat:chat-session-document session)))
               :title "*Chat Document*"
               :follow-bottom t)))))

(eikonal.editor.base:define-command (com-show-chat-document
                                :name "Show chat document"
                                :command-table global-table) ()
  "把当前会话显示成一个 document 窗口：一条消息一个 message-node（Phase 5 的起点）。

文档窗口的源是 builder：每次按 g 都从会话现取消息，所以新消息一出现就能看到；流式
回答的中间状态还没落成消息，暂时不在这个视图里。
"
  (let* ((frame eikonal.clim:*application-frame*)
         (session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (cond ((null session)
           (mini:display-message "还没有对话。"))
          (t
           (show-chat-document-window session)
           (mini:display-message "聊天 document 窗口已打开。")))))

(tbl:set-key 'com-show-chat-document 'global-table
             '((#\c :control) (#\d :control)))
