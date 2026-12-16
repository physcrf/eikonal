;;; 聊天面板的命令、命令表与按键绑定。
;;;
;;; 从 chat.lisp 拆出来：命令是界面入口，不参与对话排版；加载顺序在 chat.lisp 与
;;; chat-status.lisp 之后。
(cl:in-package #:eikonal.editor.chat)

(defvar *hold-chat-panel* nil
  "T 时 REFRESH-CHAT-PANEL 不动面板（不换会话、不重放转录）。

agent 改源码时为了拿到 buffer 会 OPEN-PATH 一个源文件；源文件的路径锚点常和
用户当前页不同，切页会顺带把聊天面板切到另一个工作区的会话（可能是几千条
历史的那条），重放一次就能把 frame 线程卡住几秒（2026-12-15 用户报「思考时
卡住、编辑面板打开源代码」）。源码写在自己内部临时切页时绑这个开关，写完
还原页面，面板保持用户原来那条会话。")

;; 定义在本文件之后（它用到 CHAT-TRANSCRIPT-HEADER /
;; CHAT-MESSAGE-TRANSCRIPT-TEXT）；命令体只会在加载完成后运行。
(declaim (ftype (function (t t) t) eikonal.editor.chat:render-chat-transcript)
         (ftype (function (t t) t) eikonal.editor.chat:chat-transcript-intervals)
         (ftype (function (t t) t) eikonal.editor.chat:decorate-chat-transcript))

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(defun cycle-chat-session (direction)
  "DIRECTION 为 +1/-1 时切到本工作区下一条/上一条对话。

只换当前会话（`SWITCH-CHAT-SESSION` + `SHOW-CHAT-SESSION`），消息一条不动；当前那条
还在跑回合时 `SWITCH-CHAT-SESSION` 会拒绝，这里把理由报在迷你缓冲里。"
  (let* ((frame eikonal.clim:*application-frame*)
         (current (and (typep frame 'eikonal) (frame-chat-session frame)))
         (anchor (and current (eikonal.chat:chat-session-anchor current)))
         (sessions (and anchor (eikonal.chat:chat-workspace-sessions anchor))))
    (cond
      ((or (null current) (null sessions))
       (display-message "当前没有可切换的对话。"))
      ((null (rest sessions))
       (display-message "这个工作区只有这一条对话。"))
      (t
       (let* ((at (or (position current sessions) 0))
              (next (nth (mod (+ at direction) (length sessions)) sessions)))
         (if (eq next current)
             (display-message "这个工作区只有这一条对话。")
             (if (eikonal.chat:switch-chat-session next)
                 (progn
                   (show-chat-session frame next)
                   (display-message "对话：~a"
                                    (eikonal.chat:chat-session-display-title next)))
                 (display-message "切不了这条对话。"))))))))

(defun show-chat-session (frame session)
  "让面板显示 SESSION，并重画一遍（对话、底下那行状态、输入行）。"
  ;; 换了会话：输入框的翻历史状态要复位，否则会把上一条会话的历史串过来（游标按输入框
  ;; 缓冲区存，会话换了它自己发现不了）。还是同一条会话就别动 —— 用户在翻历史时面板
  ;; 因为重画/切回同一个锚点又走一遍这里，复位会把正在翻的位置清掉。
  (let ((changed (not (eq (frame-chat-session frame) session))))
    (when changed (eikonal.editor.chat:chat-goal-cancel-if-active frame) (eikonal.editor.chat:chat-input-swap-session-draft frame session))
    (setf (frame-chat-session frame) session)
    (when changed
      ;; 换到另一条对话后，实时窗格的“上次已见长度”属于旧会话；清掉，
      ;; 否则新会话长度碰巧相同会少画一拍。时钟也只跟当前显示的那条会话走。
      (setf (frame-chat-live-reasoning-seen frame) nil)
      (if (eq (eikonal.chat:chat-session-state session) :running)
          (start-chat-clock frame session)
          (stop-chat-clock frame))
      (eikonal.editor.chat:reset-chat-input-history frame)
      (when (fboundp 'eikonal.editor.surface:note-input-trace-transition)
        (eikonal.editor.surface:note-input-trace-transition frame :session
                                     :detail (list :changed t))))
    ;; 换了会话才重画：还是同一条会话时，面板上已经画着同一段对话，
    ;; SHOW-BUFFER 切到 `*chat-transcript*` 之类不该把整段几千条消息重放一遍
    ;; （实测 4000 条要 5.5 秒，C-c C-t 的时间大半花在这里）。
    (when changed
      (eikonal.editor.chat:refresh-chat-transcript frame :force-follow t)))
  ;; 底下那行状态也跟着换（每会话各记各的回合计时与用量）。
  (eikonal.editor.chat:refresh-chat-status frame)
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
  (unless *hold-chat-panel*
    (when (typep frame 'eikonal)
      ;; 锚点只算一处（FRAME-CHAT-ANCHOR）：缓冲区标签页、`.md`/`.eikon` 的 tree 文档、
      ;; 布局刚起时没有页面 —— 三种都回答，面板不会因为「当前页面不是缓冲区」停在没有
      ;; 会话上（info 写「写一条给 AI」、顶栏没有身份就是这条）。
      (show-chat-session frame
                         (eikonal.chat:chat-session-for-anchor
                          (eikonal.editor.chat:frame-chat-anchor frame))))))

(defun chat-transcript-header (session)
  "The transcript snapshot's opening line (the anchor, when there is one)."
  (format nil "~@[~a~%~]" (eikonal.chat:chat-session-anchor session)))

(defvar *chat-message-transcript-cache*
  (make-hash-table :test #'eq :weakness :key)
  "message → (TEXT ROLE KIND TOOL . RENDERED), so a streaming turn only re-renders
the message whose TEXT actually changed.

UPDATE-CHAT-TRANSCRIPT-BUFFER 每次刷新都会遍历每条消息；格式化
all of them again made a 4000-message session pay the whole transcript cost for
one appended token.  The key is weak, and the value does not refer back to the
message, so finished messages do not keep the session alive.
")

(defun chat-message-transcript-text (message)
  "One message as the plain-text snapshot renders it, including its heading."
  (let* ((role (eikonal.chat:chat-message-role message))
         (kind (eikonal.chat:chat-message-kind message))
         (tool (eikonal.chat:chat-message-tool-name message))
         (text (eikonal.chat:chat-message-text message))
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
(defvar *chat-transcript-snapshots* (make-hash-table :test #'eq :weakness :key)
  "转录缓冲区 → (HEADER . ENTRIES) 的上一份镜像，ENTRIES 是 (MESSAGE . TEXT) 列表。

键是**缓冲区**（手动快照 `*chat-transcript*`），不是 frame；关窗清理也按缓冲区摘
（见 CHAT-FORGET-FRAME）。")

(defvar *chat-transcript-follow* (make-hash-table :test #'eq :weakness :key)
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

(defun replace-buffer-tail (buffer offset text)
  "Replace BUFFER's text from character OFFSET onward with TEXT, without undo."
  (let ((current (base:buffer-text buffer)))
    (if (<= offset (length current))
        (multiple-value-bind (old-line old-column at-end-p)
            (%transcript-point-location buffer)
          (multiple-value-bind (line column)
              (%buffer-position-of-offset buffer offset)
            (base:truncate-buffer-at buffer line column)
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
    (values (edit:cursor-line-number point)
            (edit:cursor-column point)
            (edit:cursor-at-end-of-buffer-p point))))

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
      (edit:move-cursor-to-line point (1- (edit:buffer-line-count buffer)) :end)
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
                                       (eikonal.clim.esa.frame:buffers frame))))
          (session (and (typep frame 'eikonal) (frame-chat-session frame))))
      (when (and buffer session)
        (let ((base:*allow-read-only-edit* t))
          (let* ((header (chat-transcript-header session))
                 (entries (mapcar (lambda (message)
                                    (cons message
                                          (chat-message-transcript-text message)))
                                  (eikonal.chat:chat-session-messages session)))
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
            (let ((intervals (eikonal.editor.chat:chat-transcript-intervals header entries)))
              (setf (gethash buffer *chat-transcript-snapshots*)
                    (cons header entries)
                    (gethash buffer eikonal.editor.chat:*chat-transcript-intervals*) intervals
                    (gethash buffer eikonal.editor.chat:*chat-transcript-interval-vectors*)
                    (coerce intervals 'vector))
              (eikonal.editor.chat:decorate-chat-transcript buffer intervals))))))
    t))

(defun replace-buffer-text (buffer text &key (record-undo-p t))
  "Replace BUFFER's whole text with TEXT, answering TEXT.

Used by the chat-transcript snapshot: the same buffer can be refreshed in place
instead of accumulating `*chat-transcript*<2>`, `<3>`.  The old text goes away in
one bulk clear (see CLEAR-BUFFER-TEXT), and the generation bump tells every
view/analyzer to rebuild instead of trusting the per-line timestamps that a
direct buffer edit never updated.

RECORD-UNDO-P 只是为仍会传它的调用方保留；批量清空
not recorded (the transcript buffer is read-only, so there is nothing to undo).
"
  (declare (ignore record-undo-p))
  (let ((point (edit:point buffer)))
    (base:clear-buffer-text buffer)
    (edit:move-cursor-to-line point 0 0)
    (base:with-undo-suppressed
      (insert-document buffer (list text) :cursor point))
    (base:note-whole-buffer-change buffer)
    text))

(eikonal.editor.base:define-internal-command (com-chat-transcript-buffer
                                :name "Open the chat transcript in a buffer"
                                :command-table global-table) ()
  "把当前会话的纯文本副本放进一个普通缓冲区（可搜索、复制、另存）。

面板仍是渲染层；这个命令先给「把对话拿出来」一条实用路径，不假装已经替换面板。
"
  (let* ((frame eikonal.clim:*application-frame*)
         (session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (if (null session)
        (display-message "还没有对话。")
        (let* ((buffer (or (buffer-for-name "*chat-transcript*"
                                           (eikonal.clim.esa.frame:buffers frame))
                           (make-new-buffer frame "*chat-transcript*"))))
          ;; 同一个缓冲区原地刷新，不攒 *chat-transcript*<2>；渲染器同时建立
          ;; 消息区间表（供 message-at-point / 后续 presentation 用）。
          (eikonal.editor.chat:render-chat-transcript buffer session)
          (show-buffer buffer frame)
          buffer))))

(eikonal.editor.base:define-internal-command (com-chat-transcript-follow
                                :name "Follow the chat in *chat-transcript*"
                                :command-table global-table) ()
  "开关对话缓冲区的跟随：开着时每次面板整段重放，也把 *chat-transcript* 原地刷新。

这是「把对话拿出来」的第二层：不再是手动快照，而是面板的纯文本镜像。面板仍是渲染层。
"
  (let* ((frame eikonal.clim:*application-frame*)
         (session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (cond
      ((null session)
       (display-message "还没有对话。"))
      ((gethash frame *chat-transcript-follow*)
       (remhash frame *chat-transcript-follow*)
       (display-message "对话缓冲区：停止跟随。"))
      (t
       (let ((buffer (or (buffer-for-name "*chat-transcript*"
                                          (eikonal.clim.esa.frame:buffers frame))
                         (make-new-buffer frame "*chat-transcript*"))))
         ;; 用同一个渲染器：只读、lazy 布局、消息区间与快照都会一起建好；
         ;; 否则下面的 REFRESH 会因为快照是空的再把整段替换一遍（多花约 1 秒）。
         (eikonal.editor.chat:render-chat-transcript buffer session)
         (base:enable-minor-mode buffer base:read-only-mode)
         (setf (gethash frame *chat-transcript-follow*) t)
         (show-buffer buffer frame)
         (display-message "对话缓冲区：跟随中（C-c C-f 停止）。"))))))

(eikonal.editor.base:define-internal-command (com-chat-write :name "Write a chat message"
                                             :command-table global-table) ()
  "把字交给输入框（也可以直接点它那三行）。

这时**当前窗格就是输入框**（见 GUI.LISP 的 PRESENT-WINDOW），于是打的字进它；回车
发出、Escape 或点一下编辑区就交回编辑器。"
  (let ((frame eikonal.clim:*application-frame*))
    (if (null (frame-chat-session frame))
        (display-message "还没有对话：C-M-O 先打开一个目录或文件")
        (eikonal.editor.chat:chat-layout-intent frame :type))))

(eikonal.editor.base:define-internal-command (com-chat-scroll-to-bottom
                                :name "Scroll the chat panel to the bottom"
                                :command-table global-table) ()
  "把对话面板滚回最新一条（与状态行右端那个 `↓` 同一个动作）。"
  (eikonal.editor.chat:chat-scroll-transcript-to-bottom eikonal.clim:*application-frame*))

(eikonal.editor.base:define-internal-command (com-chat-toggle-folded :name "Fold or unfold long messages"
                                                     :command-table global-table) ()
  "全部展开 / 全部收起这条会话里**要略缩的消息与过程串**（思考 + 超限的工具/正文；串打开
后里面每条也一起翻）。

一条一条地翻也可以：**点那个框 / 那条行**（见「长消息（含思考）：略缩框」）。这条键是
「都给我看 / 都收起来」那个整体开关 —— 思考框那套推广过来之后，它管的就不只是思考了。"
  (let* ((frame eikonal.clim:*application-frame*)
         (session (and (typep frame 'eikonal) (frame-chat-session frame)))
         (pane (and (typep frame 'eikonal)
                    (frame-chat-transcript-surface-pane frame)))
         (editor-session
           (and pane (eikonal.editor.surface:document-surface-session pane)))
         (document (and editor-session (base:session-document editor-session))))
    (when session
      (eikonal.editor.chat:toggle-all-chat-fold-state
       session editor-session document)
      (eikonal.editor.chat:refresh-chat-transcript frame))))

;; Shift + 左键点一条消息：走它的 presentation，不翻折叠框。普通左键的手感不变。
(eikonal.clim:define-gesture-name :describe-chat-message :pointer-button-press
  (:left :shift))

(eikonal.editor.base:define-internal-command (com-describe-chat-message
                                :name "Describe chat message"
                                :command-table global-table)
    ((message 'chat-message-presentation :prompt "message"))
  "在迷你缓冲里报一条消息的 role/kind/字数/工具名与前 80 个字。"
  (let* ((text (eikonal.chat:chat-message-text message))
         (preview (if (> (length text) 80)
                      (concatenate 'string (subseq text 0 80) "…")
                      text)))
    (display-message "~(~a~)/~(~a~) · ~d 字~@[ · ~a~]：~a"
                          (eikonal.chat:chat-message-role message)
                          (eikonal.chat:chat-message-kind message)
                          (length text)
                          (eikonal.chat:chat-message-tool-name message)
                          preview)))

(eikonal.clim:define-presentation-to-command-translator
    chat-message->describe-chat-message
    (chat-message-presentation eikonal.editor.chat:describe-chat-message global-table
     :gesture :describe-chat-message
     :priority 1)
    (object)
  (list object))
;;; FM1-LEGACY: direct caret/point writes remain; see dev/cursor-writes.json.
