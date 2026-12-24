;;; 临时窗口：占满整页、一次性、关闭即销毁内容。
;;;
;;; 这套 CLIM 没有 resize / maximize 帧的 API（SDL3 后端只处理 `:MAXIMIZED` **事件**，
;;; 没有「把这个 frame 最大化」的请求），另开一个顶层 frame 只能拿端口的默认尺寸，
;;; 占不满整页。所以「临时窗口」在这里是**主窗口里的整页视图**：聊天列收成 0 宽、
;;; 编辑区铺满，焦点交给它；关闭时先还原打开前的布局，再销毁它自己的缓冲区。
;;;
;;; 用户 2026-11-16 定的口径：`eikonal.editor.chat:list-chats` 开的就是这种窗口（关闭即销毁）；
;;; 帮助页那条 `PLACE-HELP-FULL-WINDOW` 是同一件事的另一份实现，以后可以收敛过来。
(cl:in-package #:eikonal.editor.base)

(defvar *temporary-window-states* (make-hash-table :test #'eq)
  "临时窗口 BUFFER → (FRAME CHAT-VISIBLE EDITOR-VISIBLE FOCUS REPLACEMENT)。

只登记**当前打开**的那些；一次只允许一个（见 `OPEN-TEMPORARY-WINDOW`）——
同时铺两块整页视图没有意义，后开的直接把前一个收掉。")

(defun temporary-window-open-p (buffer)
  "BUFFER 现在是不是一块打开的临时窗口。"
  (and buffer (gethash buffer *temporary-window-states*) t))

(defun temporary-window-frame (buffer)
  "BUFFER 那块临时窗口开在哪个 frame 上。"
  (first (gethash buffer *temporary-window-states*)))

(defun %temporary-window-of-frame (frame)
  "FRAME 上已经打开的那个临时窗口缓冲区（没有给 NIL）。"
  (loop for buffer being the hash-keys of *temporary-window-states*
        using (hash-value state)
        when (eq (first state) frame)
          return buffer))

(defun set-temporary-window-return-focus (buffer focus)
  "改掉临时窗口 BUFFER 关闭时要恢复的焦点（:editor / :input / :transcript）。

聊天清单里新建空会话时，关闭清单后该回到输入框，而不是打开清单前那个只读对话区
（2026-12-23：清单 n 出来的新会话按 C-y/M-y 报未绑定）。"
  (let ((state (gethash buffer *temporary-window-states*)))
    (when state
      (setf (fourth state) focus)))
  buffer)

(defun temporary-window-enter (buffer frame)
  "让 BUFFER 占满整页并把焦点交给它；记下打开前的布局与替换缓冲区。"
  (unless (temporary-window-open-p buffer)
    (let ((window (with-noted-errors ()
                    (editor-window frame))))
      (setf (gethash buffer *temporary-window-states*)
            (list frame
                  (frame-chat-visible-p frame)
                  (frame-editor-visible-p frame)
                  (with-noted-errors ()
                    (eikonal.editor.surface:focus-target-kind (eikonal.editor.surface:focus-target frame)))
                  (and window (buffer-of-pane window))))))
  (eikonal.editor.surface:push-focus-owner frame :temporary :pane (editor-window frame))
  (set-chat-visible frame nil)
  (set-editor-visible frame t)
  ;; 焦点必须交给临时窗口：否则方向键和 q 都落在聊天输入框上（光标不动、q 关错缓冲区）。
  (eikonal.editor.surface:focus-frame-on frame :editor)
  buffer)

(defun open-temporary-window (buffer &optional (frame eikonal.clim:*application-frame*))
  "把 BUFFER 开成一块**临时窗口**（占满整页、一次性）；返回 BUFFER（失败给 NIL）。

一次只允许一个：已经开着别的临时窗口时，先把那个**关掉**（它会还原布局并销毁自己
的缓冲区），再开这一个。"
  (unless (and buffer (typep frame 'eikonal))
    (return-from open-temporary-window nil))
  (when (temporary-document-open-p frame)
    (close-temporary-document frame))
  (let ((existing (%temporary-window-of-frame frame)))
    (when (and existing (not (eq existing buffer)))
      (close-temporary-window existing frame)))
  (temporary-window-enter buffer frame)
  (show-buffer buffer frame)
  (eikonal.editor.surface:focus-frame-on frame :editor)
  buffer)

(defun close-temporary-window (buffer &optional (frame eikonal.clim:*application-frame*))
  "关掉 BUFFER 这块临时窗口：**先还原打开前的布局，再销毁缓冲区**；返回 BUFFER。

顺序不能反：先 `CLOSE-BUFFER` 会把编辑区换成别的缓冲区，用户先看到编辑区、等布局
还原才回到聊天列（帮助页踩过同一个坑，见 `*PENDING-HELP-QUIT*`）。

不是临时窗口的缓冲区不会被销毁：这里不负责普通的 `C-x k`。
"
  (declare (ignore frame))
  (let ((state (gethash buffer *temporary-window-states*)))
    (unless state
      (return-from close-temporary-window nil))
    (remhash buffer *temporary-window-states*)
    (destructuring-bind (frame chat-visible editor-visible focus replacement) state
      (eikonal.editor.surface:pop-focus-owner frame :temporary)
      (set-chat-visible frame chat-visible)
      (set-editor-visible frame editor-visible)
      ;; 列表临时的底部详情只属于这一页；布局标志恢复之后先摘掉，再销毁缓冲区。
      (detail-pane-detach frame)
      ;; **临时窗口的缓冲区必须销毁**：CLOSE-BUFFER 在「没有别的缓冲区」时会拒绝
      ;; （"最后一个缓冲区不能关"），于是从「只聊天」打开的清单按 Esc 会把布局还原、
      ;; 却把那页留在编辑窗格里（用户 2026-11-16 报）。没有可换回去的缓冲区就现造一块
      ;; scratch 当替换目标 —— 替换目标只是那块窗格的落脚点，销毁的仍是临时窗口这一页。
      (let* ((remaining (remove buffer (eikonal.clim.esa.frame:buffers frame) :test #'eq))
             (target (or (and replacement
                              (member replacement remaining :test #'eq)
                              replacement)
                         (first remaining)
                         ;; 新造的 scratch 要**先登记**：CLOSE-BUFFER 只认已登记的
                         ;; 缓冲区当替换目标，没登记的会被当成「没有替换目标」拒绝关。
                         (note-buffer-shown (make-new-buffer frame) frame))))
        (close-buffer buffer frame nil target))
      ;; 焦点放回打开前那一块（聊天列回来时可能是输入框/对话区）。
      (with-noted-errors ()
        (eikonal.editor.surface:focus-frame-on frame (or focus :editor))))
    buffer))

;;; 缓冲区被**别的**路径关掉（`C-x k`、扩展自己 `CLOSE-BUFFER`）时把登记清掉：
;;; 不然 `*TEMPORARY-WINDOW-STATES*` 会留一条指向死缓冲区的记录，下一次
;;; `%TEMPORARY-WINDOW-OF-FRAME` 还会去「关」它。
(defun %temporary-window-forget-closed-buffer (buffer &optional file)
  (declare (ignore file))
  (let ((state (gethash buffer *temporary-window-states*)))
    (when state (eikonal.editor.surface:pop-focus-owner (first state) :temporary)))
  (remhash buffer *temporary-window-states*)
  nil)

(base:add-hook base:buffer-closed-hook #'%temporary-window-forget-closed-buffer)

;;; ---------------------------------------------------------------------------
;;; 临时 document 页（dired 这类没有 buffer 的整页视图）
;;; ---------------------------------------------------------------------------
;;;
;;; eikonal.editor.chat:list-chats 的临时窗口以 buffer 为键；dired 的真相是 tree document/session，
;;; 没有普通 buffer。这里用 frame 为键保存“打开前的整页状态”，把 session 装进主
;;; surface，关闭时原样装回去。

(defvar *temporary-document-states* (make-hash-table :test #'eq)
  "FRAME -> 临时 document 页状态（一次一页）。")

(defun temporary-document-open-p (frame)
  (and frame (gethash frame *temporary-document-states*) t))

(defun temporary-document-session (frame)
  (getf (gethash frame *temporary-document-states*) :session))

(defun %temporary-document-state (frame)
  (gethash frame *temporary-document-states*))

(defun close-temporary-document (frame)
  "关闭 FRAME 上的临时 document 页，恢复打开前的 session/布局；返回关没关。"
  (let ((state (%temporary-document-state frame)))
    (unless state
      (return-from close-temporary-document nil))
    (remhash frame *temporary-document-states*)
    (let ((pane (getf state :pane))
          (old-session (getf state :old-session))
          (old-tree (getf state :old-tree-document))
          (old-fallback (getf state :old-fallback-buffer))
          (old-line-view (getf state :old-line-view-p))
          (old-original (getf state :old-original-session))
          (old-auto (getf state :old-auto-p))
          (old-old-window (getf state :old-old-window))
          (old-command (getf state :old-command-table))
          (old-pretty (getf state :old-pretty-name))
          (old-focus (getf state :old-focus))
          (old-chat-session (getf state :old-chat-session)))
      (%temporary-window-pop-owner frame)
      (set-chat-visible frame (getf state :old-chat-visible))
      (set-editor-visible frame (getf state :old-editor-visible))
      (when pane
        (eikonal.editor.surface:install-main-document-surface
         frame pane old-session
         :tree-document old-tree :fallback-buffer old-fallback)
        (setf (frame-main-surface-line-view-p frame) old-line-view
              (frame-main-surface-original-session frame) old-original
              (frame-main-surface-auto-p frame) old-auto
              (frame-main-surface-old-window frame) old-old-window))
      (setf (eikonal.clim:frame-command-table frame) old-command
            (eikonal.clim:frame-pretty-name frame) old-pretty)
      (when old-focus
        (eikonal.editor.surface:focus-frame-on frame old-focus))
      (when old-chat-session
        (%chat-call "SHOW-CHAT-SESSION" frame old-chat-session))
      ;; 详情宿主只属于临时页；恢复旧 session 之后再摘，摘完按旧页面重排。
      (detail-pane-detach frame)
      t)))

(defun open-temporary-document (session frame &key command-table title anchor)
  "把 SESSION 作为整页临时 document 装进 FRAME 的主编辑区；返回 SESSION。

与 `OPEN-TEMPORARY-WINDOW` 一样：一次只留一页，打开前关掉旧的；关闭时恢复
打开前的 session、命令表、布局和焦点。COMMAND-TABLE 是这个页面自己的键位表
（dired 用 `dired-table`）。"
  (unless (and session (typep frame 'eikonal))
    (return-from open-temporary-document nil))
  (when (temporary-document-open-p frame)
    (close-temporary-document frame))
  (when (%temporary-window-of-frame frame)
    (close-temporary-window (%temporary-window-of-frame frame) frame))
  (let* ((pane (eikonal.editor.surface:main-surface-current-pane frame))
         (old-session (and pane (eikonal.editor.surface:document-surface-session pane)))
         (state (list :session session
                      :pane pane
                      :old-session old-session
                      :old-tree-document (frame-main-surface-tree-document frame)
                      :old-fallback-buffer (frame-main-surface-fallback-buffer frame)
                      :old-line-view-p (frame-main-surface-line-view-p frame)
                      :old-original-session (frame-main-surface-original-session frame)
                      :old-auto-p (frame-main-surface-auto-p frame)
                      :old-old-window (frame-main-surface-old-window frame)
                      :old-command-table (eikonal.clim:frame-command-table frame)
                      :old-pretty-name (eikonal.clim:frame-pretty-name frame)
                      :old-chat-visible (frame-chat-visible-p frame)
                      :old-editor-visible (frame-editor-visible-p frame)
                      :old-focus (eikonal.editor.surface:focus-target-kind (eikonal.editor.surface:focus-target frame))
                      :old-chat-session (frame-chat-session frame))))
    (setf (gethash frame *temporary-document-states*) state)
    (set-chat-visible frame nil)
    (set-editor-visible frame t)
    (eikonal.editor.surface:install-main-document-surface
     frame (editor-window frame) session
     :tree-document (base:session-document session))
    (setf (eikonal.clim:frame-pretty-name frame)
          (or title (eikonal.clim:frame-pretty-name frame)))
    (eikonal.editor.surface:push-focus-owner frame :temporary :pane (editor-window frame))
    (eikonal.editor.surface:focus-frame-on frame :editor)
    ;; 工作区变了，AI 会话跟着变；chat 列现在藏着，但会话状态必须已经切过去。
    (when anchor
      (%chat-call "SHOW-CHAT-SESSION" frame (eikonal.chat:chat-session-for-anchor anchor)))
    (eikonal.clim:redisplay-frame-pane frame (editor-window frame) :force-p t)
    ;; REDISPLAY 会按 session 的 mode 重新 sync 命令表；页面自己的表必须最后设。
    (when command-table
      (setf (eikonal.clim:frame-command-table frame)
            (eikonal.clim:find-command-table command-table)))
    session))

(defun close-temporary-page (frame)
  "关掉 FRAME 上当前的临时页（document 或 buffer），返回关没关。"
  (cond
    ((temporary-document-open-p frame)
     (close-temporary-document frame))
    ((%temporary-window-of-frame frame)
     (close-temporary-window (%temporary-window-of-frame frame) frame)
     t)
    (t nil)))

;;; owner 栈里只记 KIND，不记对象；弹出时保持与 push 对称。
(defun %temporary-window-pop-owner (frame)
  (eikonal.editor.surface:pop-focus-owner frame :temporary))
