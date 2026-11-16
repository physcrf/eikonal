;;; 临时窗口：占满整页、一次性、关闭即销毁内容。
;;;
;;; 这套 CLIM 没有 resize / maximize 帧的 API（SDL2 后端只处理 `:MAXIMIZED` **事件**，
;;; 没有「把这个 frame 最大化」的请求），另开一个顶层 frame 只能拿端口的默认尺寸，
;;; 占不满整页。所以「临时窗口」在这里是**主窗口里的整页视图**：聊天列收成 0 宽、
;;; 编辑区铺满，焦点交给它；关闭时先还原打开前的布局，再销毁它自己的缓冲区。
;;;
;;; 用户 2026-11-16 定的口径：`list-chats` 开的就是这种窗口（关闭即销毁）；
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

(defun temporary-window-enter (buffer frame)
  "让 BUFFER 占满整页并把焦点交给它；记下打开前的布局与替换缓冲区。"
  (unless (temporary-window-open-p buffer)
    (let ((window (with-noted-errors ("temporary-window-enter:editor-window")
                    (editor-window frame))))
      (setf (gethash buffer *temporary-window-states*)
            (list frame
                  (frame-chat-visible-p frame)
                  (frame-editor-visible-p frame)
                  (with-noted-errors ("temporary-window-enter:focus")
                    (focus-target-kind (focus-target frame)))
                  (and window (buffer-of-pane window))))))
  (push-focus-owner frame :temporary :pane (editor-window frame))
  (set-chat-visible frame nil)
  (set-editor-visible frame t)
  ;; 焦点必须交给临时窗口：否则方向键和 q 都落在聊天输入框上（光标不动、q 关错缓冲区）。
  (setf (focus-target frame) :editor)
  buffer)

(defun open-temporary-window (buffer &optional (frame eikonal.clim:*application-frame*))
  "把 BUFFER 开成一块**临时窗口**（占满整页、一次性）；返回 BUFFER（失败给 NIL）。

一次只允许一个：已经开着别的临时窗口时，先把那个**关掉**（它会还原布局并销毁自己
的缓冲区），再开这一个。"
  (unless (and buffer (typep frame 'eikonal))
    (return-from open-temporary-window nil))
  (let ((existing (%temporary-window-of-frame frame)))
    (when (and existing (not (eq existing buffer)))
      (close-temporary-window existing frame)))
  (temporary-window-enter buffer frame)
  (show-buffer buffer frame)
  (setf (focus-target frame) :editor)
  buffer)

(defun close-temporary-window (buffer &optional (frame eikonal.clim:*application-frame*))
  "关掉 BUFFER 这块临时窗口：**先还原打开前的布局，再销毁缓冲区**；返回 BUFFER。

顺序不能反：先 `CLOSE-BUFFER` 会把编辑区换成别的缓冲区，用户先看到编辑区、等布局
还原才回到聊天列（帮助页踩过同一个坑，见 `*PENDING-HELP-QUIT*`）。

不是临时窗口的缓冲区不会被销毁：这里不负责普通的 `C-x k`。
"
  (let ((state (gethash buffer *temporary-window-states*)))
    (unless state
      (return-from close-temporary-window nil))
    (remhash buffer *temporary-window-states*)
    (destructuring-bind (frame chat-visible editor-visible focus replacement) state
      (declare (ignore focus))
      (pop-focus-owner frame :temporary)
      (set-chat-visible frame chat-visible)
      (set-editor-visible frame editor-visible)
      ;; **临时窗口的缓冲区必须销毁**：CLOSE-BUFFER 在「没有别的缓冲区」时会拒绝
      ;; （"最后一个缓冲区不能关"），于是从「只聊天」打开的清单按 Esc 会把布局还原、
      ;; 却把那页留在编辑窗格里（用户 2026-11-16 报）。没有可换回去的缓冲区就现造一块
      ;; scratch 当替换目标 —— 替换目标只是那块窗格的落脚点，销毁的仍是临时窗口这一页。
      (let* ((remaining (remove buffer (frame:buffers frame) :test #'eq))
             (target (or (and replacement
                              (member replacement remaining :test #'eq)
                              replacement)
                         (first remaining)
                         ;; 新造的 scratch 要**先登记**：CLOSE-BUFFER 只认已登记的
                         ;; 缓冲区当替换目标，没登记的会被当成「没有替换目标」拒绝关。
                         (note-buffer-shown (make-new-buffer frame) frame))))
        (close-buffer buffer frame
                      :refresh-replacement nil
                      :replacement target))
      ;; 焦点放回打开前那一块（聊天列回来时可能是输入框/对话区）。
      (with-noted-errors ("close-temporary-window:focus")
        (setf (focus-target frame) (or focus :editor))))
    buffer))

;;; 缓冲区被**别的**路径关掉（`C-x k`、扩展自己 `CLOSE-BUFFER`）时把登记清掉：
;;; 不然 `*TEMPORARY-WINDOW-STATES*` 会留一条指向死缓冲区的记录，下一次
;;; `%TEMPORARY-WINDOW-OF-FRAME` 还会去「关」它。
(defun %temporary-window-forget-closed-buffer (buffer &optional file)
  (declare (ignore file))
  (let ((state (gethash buffer *temporary-window-states*)))
    (when state (pop-focus-owner (first state) :temporary)))
  (remhash buffer *temporary-window-states*)
  nil)

(base:add-hook base:buffer-closed-hook #'%temporary-window-forget-closed-buffer)
