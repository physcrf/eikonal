;;; 帮助缓冲区、整窗布局、document 视图与主题切换。
;;; 主题渲染见 HELP-TOPICS.LISP。
(cl:in-package #:eikonal.editor.base)

(defun help-show-mode (buffer)
  "C-h m：描述 BUFFER 的主模式与它开着的 minor mode。"
  (let ((mode (and buffer (ignore-errors (base:buffer-mode buffer)))))
    (cond ((null buffer)
           (mini:display-message "没有当前缓冲区。"))
          ((null mode)
           (mini:display-message "这块缓冲区没有 major mode（fundamental 行为）。"))
          (t
           (help-show-topic (list :mode mode buffer))))))

;;; ---------------------------------------------------------------------------
;;; 帮助缓冲区：状态、渲染、导航
;;; ---------------------------------------------------------------------------

(defclass help-buffer (base:standard-buffer)
  ((%help-current-topic :initform nil :accessor help-current-topic)
   (%help-back-stack :initform '() :accessor help-back-stack)
   (%help-forward-stack :initform '() :accessor help-forward-stack)
   (%help-link-spans :initform '() :accessor help-link-spans)))

(defun make-help-buffer (frame)
  "造一块新的帮助缓冲区（只读、help-mode）。"
  (let ((line (make-instance 'eikonal.cluffer.standard-line::closed-line
                             :first-line-p t :last-line-p t))
        (buffer nil))
    (setf buffer (make-instance 'help-buffer :initial-line line))
    (setf (utils:name buffer) (unique-buffer-name frame "*Help*"))
    (set-buffer-mode buffer help-mode nil)
    (base:enable-minor-mode buffer base:read-only-mode)
    buffer))

(defun find-help-buffer (&optional (frame eikonal.clim:*application-frame*))
  "FRAME 里现有的帮助缓冲区；没有给 NIL。"
  (find-if (lambda (buffer) (typep buffer 'help-buffer))
           (frame:buffers frame)))

(defun ensure-help-buffer (&optional (frame eikonal.clim:*application-frame*))
  "找到或造一块帮助缓冲区，并保证它还是只读的。"
  (let ((buffer (or (find-help-buffer frame)
                    (make-help-buffer frame))))
    (unless (base:minor-mode-active-p buffer base:read-only-mode)
      (base:enable-minor-mode buffer base:read-only-mode))
    buffer))

(defvar *help-buffer-lock* (eikonal.clim.sys:make-lock "eikonal help buffer")
  "帮助缓冲区的写锁：渲染与审计/调试读正文时都拿它，免得读到改到一半的行。")

(defun help-buffer-text (&optional (buffer (find-help-buffer)))
  "帮助缓冲区正文的安全读法（拿帮助写锁）；没有缓冲区给 NIL。

**重试是给探针/审计的**：编辑器自己在命令循环线程里读写，不会撞上；审计在另一个线程
读，而 frame 线程的显示/分析器也会调 cluffer 的 `ITEMS` —— 一行正从 open-line 关成
closed-line 的那一瞬，另一个读者可能看到一个半关的行。写锁挡住我们自己，挡不住显示；
所以这里遇到这种瞬态错误就歇一下再读，而不是把探针炸掉。"
  (when buffer
    (loop repeat 40
          for text = (handler-case
                         (eikonal.clim.sys:with-lock-held (*help-buffer-lock*)
                           (base:buffer-text buffer))
                       (error () nil))
          when text
            return text
          do (sleep 0.05))))

(defun help-render-output (buffer output)
  "把 OUTPUT 的 chunks 写进 BUFFER（先清空），再给链接补上装饰。

这里把 `*ALLOW-READ-ONLY-EDIT*` 打开，因为帮助缓冲区自己就是只读的；同时关掉撤销记录
并清空旧历史 —— 帮助内容不是用户编辑，不该让 C-_ 撤出一堆用户没做过的改动作。返回 BUFFER。"
  (eikonal.clim.sys:with-lock-held (*help-buffer-lock*)
    (base:with-undo-suppressed
      (let ((cursor (edit:point buffer))
            (spans '()))
        (let ((base:*allow-read-only-edit* t))
          (erase-buffer-document buffer)
          (base:clear-decorations buffer)
          (dolist (chunk (reverse (help-output-chunks output)))
            (case (first chunk)
              (:text
               (insert-characters buffer cursor (second chunk)))
              (:title
               (let ((start-line (eikonal.cluffer:line-number cursor))
                     (start-column (eikonal.cluffer:cursor-position cursor))
                     (text (second chunk)))
                 (insert-characters buffer cursor text)
                 (base:add-decoration
                  buffer start-line start-column
                  (eikonal.cluffer:line-number cursor)
                  (eikonal.cluffer:cursor-position cursor)
                  (list :text-style
                        (eikonal.rich-text:content-face-text-style :help-title)
                        :ink
                        (eikonal.rich-text:content-face-ink
                         :help-title nil)))))
              (:error
               (let ((start-line (eikonal.cluffer:line-number cursor))
                     (start-column (eikonal.cluffer:cursor-position cursor))
                     (text (second chunk)))
                 (insert-characters buffer cursor text)
                 (base:add-decoration
                  buffer start-line start-column
                  (eikonal.cluffer:line-number cursor)
                  (eikonal.cluffer:cursor-position cursor)
                  (list :ink (eikonal.rich-text:content-face-ink
                              :error eikonal.clim:+red+)))))
              (:link
               (let ((start-line (eikonal.cluffer:line-number cursor))
                     (start-column (eikonal.cluffer:cursor-position cursor))
                     (label (second chunk))
                     (target (third chunk)))
                 (insert-characters buffer cursor label)
                 (push (make-help-span
                        start-line start-column
                        (eikonal.cluffer:line-number cursor)
                        (eikonal.cluffer:cursor-position cursor)
                        (make-help-link target))
                       spans))))))
        (setf (help-link-spans buffer)
              (sort spans (lambda (a b)
                            (or (< (help-span-start-line a)
                                   (help-span-start-line b))
                                (and (= (help-span-start-line a)
                                        (help-span-start-line b))
                                     (< (help-span-start-column a)
                                        (help-span-start-column b)))))))
        (dolist (span (help-link-spans buffer))
          (base:add-decoration buffer
                               (help-span-start-line span)
                               (help-span-start-column span)
                               (help-span-end-line span)
                               (help-span-end-column span)
                               (list :presentation (help-span-link span)
                                     :ink (eikonal.rich-text:content-face-ink
                                           :link eikonal.clim:+blue+))))
        (edit:move-cursor-to-line cursor 0 0)
        (eikonal.document:document-clear-undo-history buffer)
        ;; 帮助缓冲区不是文件：造完就当作「没有改动」，标签和状态行不再标它。
        (base:note-buffer-saved buffer)
        buffer))))
(defvar *help-layout-states* (make-hash-table :test #'eq)
  "帮助缓冲区 → 打开前的窗口布局与焦点。

值是 (FRAME CHAT-VISIBLE EDITOR-VISIBLE CHAT-INPUT-ACTIVE TRANSCRIPT-ACTIVE)。
帮助页占满整个窗口；关掉它时按这个恢复原来的聊天/编辑分栏和焦点。")

(defvar *pending-help-quit* nil
  "q 关帮助时暂存 (FRAME . HELP-BUFFER)，交给 timer 先还原布局再关缓冲区。

如果 q 里直接 CLOSE-BUFFER，它会先把帮助页换成 *scratch* 显示在右侧编辑区，
用户就会先看到编辑面板、0.15 秒后才回到聊天面板。先还原布局（聊天列回来、
编辑区收起），再关已经看不见的帮助缓冲区，画面从帮助页直接回到原来的窗口。")

(defun help-enter-full-window (frame buffer)
  "让帮助 BUFFER 占满当前窗口，记住原布局供关闭时恢复。

**从「只聊天」打开时走快速路径**：不拆聊天列的窗格树，只把它的 sheet 几何压成 0 宽，
编辑区铺满。SET-CHAT-VISIBLE 的拆/接树 + SYNC-PANE-WIDTHS 要 500ms 左右；q 返回时
这些都可以省掉，聊天列的子窗格保持原宽，直接恢复几何再重画一页即可。"
  (let ((fast (and (frame-chat-visible-p frame)
                   (not (frame-editor-visible-p frame))
                   (not (frame-help-full-window-p frame)))))
    (unless (gethash buffer *help-layout-states*)
      (setf (gethash buffer *help-layout-states*)
            (list frame
                  (frame-chat-visible-p frame)
                  (frame-editor-visible-p frame)
                  (frame-chat-input-active frame)
                  (frame-chat-transcript-active frame)
                  fast)))
    (if fast
        (progn
          (place-help-full-window frame)
          ;; 焦点交给帮助页（编辑区），聊天输入框/面板都不要抢字。
          (setf (frame-chat-input-active frame) nil
                (frame-chat-transcript-active frame) nil))
        (progn
          ;; 藏聊天列会把编辑区放到全宽；编辑区本来藏着也一样显出来。
          (set-chat-visible frame nil)
          (set-editor-visible frame t)))
    ))

(defun help-restore-focus (state)
  "只还原聊天焦点标记，不重画。

布局那一步（SET-EDITOR-VISIBLE / SET-CHAT-VISIBLE）本来就会整块重画聊天列，焦点
标记只要在那之前设好，输入框光标就会跟着那一趟画出来。之前这里还调
CHAT-INPUT-FOCUS / CHAT-TRANSCRIPT-BUFFER-FOCUS 各来一次 REDISPLAY-FRAME-PANES，
q 返回要重画三四遍，所以卡。"
  (destructuring-bind (frame chat-visible editor-visible
                       &optional input-active transcript-active fast)
      state
    (declare (ignore chat-visible editor-visible fast))
    (when frame
      (setf (frame-chat-input-active frame) input-active
            (frame-chat-transcript-active frame) transcript-active))))

(defun help-apply-layout (state)
  "把 (FRAME CHAT-VISIBLE EDITOR-VISIBLE INPUT-ACTIVE TRANSCRIPT-ACTIVE FAST) 应用回去。"
  (destructuring-bind (frame chat-visible editor-visible
                       &optional input-active transcript-active fast)
      state
    (declare (ignore input-active transcript-active))
    (when frame
      (help-restore-focus state)
      (if fast
          ;; 快速路径：聊天列没拆树，只把 sheet 几何恢复；重画一页聊天即可。
          (progn
            (place-help-restore-chat frame)
            (ignore-errors (refresh-chat-buffer-pane frame))
            (ignore-errors (chat-input-refresh frame))
            (ignore-errors (refresh-chat-status frame)))
          (if (not editor-visible)
              (progn
                (unless (eq (frame-editor-visible-p frame) nil)
                  (ignore-errors (set-editor-visible frame nil :refresh-panes nil)))
                (unless (eq (frame-chat-visible-p frame) chat-visible)
                  (ignore-errors (set-chat-visible frame chat-visible :refresh-panes nil)))
                (ignore-errors (refresh-chat-buffer-pane frame))
                (ignore-errors (chat-input-refresh frame))
                (ignore-errors (refresh-chat-status frame)))
              (progn
                (unless (eq (frame-editor-visible-p frame) editor-visible)
                  (ignore-errors (set-editor-visible frame editor-visible)))
                (unless (eq (frame-chat-visible-p frame) chat-visible)
                  (ignore-errors (set-chat-visible frame chat-visible))))))
      (help-restore-focus state))))

(defclass help-layout-watch-event (eikonal.clim:timer-event) ())

(defun schedule-help-layout-watch (frame)
  "帮助页占满窗口期间挂一个 0.05 秒的观察 timer：帮助一不在编辑区，就还原布局。"
  (ignore-errors
   (eikonal.clim.extensions:schedule-event
    (eikonal.clim:frame-top-level-sheet frame)
    (make-instance 'help-layout-watch-event
                   :sheet (eikonal.clim:frame-top-level-sheet frame))
    0.05)))

(defun help-watch-layouts ()
  "检查帮助页是否还占着编辑区；关掉了就还原布局。q 请求会先还原再关缓冲区。"
  ;; q 的待办：先把布局还原到打开帮助前，再关帮助缓冲区；顺序反过来会先露出编辑器。
  (when *pending-help-quit*
    (let* ((frame (car *pending-help-quit*))
           (buffer (cdr *pending-help-quit*))
           (state (gethash buffer *help-layout-states*)))
      (when state
        (setf *pending-help-quit* nil)
        (remhash buffer *help-layout-states*)
        (let ((fast (nth 5 state)))
          (help-apply-layout state)
          ;; 快速路径已经把帮助页藏在 0 宽编辑区里；普通路径仍关缓冲区。
          (unless fast
            (ignore-errors (close-buffer buffer frame
                                         :refresh-replacement nil)))
          (help-restore-focus state))
        (return-from help-watch-layouts nil))))
  (let ((open-frame nil)
        (entries '()))
    (maphash (lambda (buffer state)
               (push (cons buffer state) entries))
             *help-layout-states*)
    (dolist (entry entries)
      (let* ((buffer (car entry))
             (state (cdr entry))
             (frame (first state)))
        (if (and frame
                 (eikonal.clim:frame-manager frame)
                 (find-help-buffer frame)
                 (let ((editor (editor-window frame)))
                   (and editor (eq (buffer-of-pane editor) buffer))))
            (setf open-frame frame)
            (progn
              (remhash buffer *help-layout-states*)
              (help-apply-layout state)))))
    (when open-frame
      (schedule-help-layout-watch open-frame))))

(defmethod eikonal.clim:handle-event ((sheet eikonal.clim:sheet)
                                      (event help-layout-watch-event))
  (declare (ignore sheet event))
  (help-watch-layouts))

(defvar *help-document-view-p* nil
  "When true, HELP-SHOW-TOPIC presents the help in a document window.

Default is NIL: help switches the current editor page to the read-only `*Help*`
buffer, so C-h never pops a second window.  The document-window path is kept for
tests and for the explicit `M-x show help as document` command; it is not bound
to a key inside the help page any more.")

(defvar *help-document-window* nil
  "最近打开的帮助 document 窗口；帮助内容变化时复用它。")

(defun help-show-document-window (buffer)
  "Open/reuse a **read-only document session** showing the help BUFFER."
  (let ((frame *help-document-window*))
    (if (and frame
             (member (eikonal.clim:frame-state frame) '(:enabled :shrunk)))
        (progn
          (ignore-errors (eikonal.clim:raise-frame frame))
          (ignore-errors (document-surface-refresh frame))
          frame)
        (setf *help-document-window*
              (open-read-only-document-session
               buffer :title "*Help Document*"
                      :command-table 'help-document-table)))))

(defun help-present-buffer (buffer)
  "Show BUFFER according to *HELP-DOCUMENT-VIEW-P*."
  (if *help-document-view-p*
      (help-show-document-window buffer)
      (show-buffer buffer)))

(defun help-show-topic (topic &key (record t)
                                  (frame eikonal.clim:*application-frame*))
  "把 TOPIC 渲染进帮助缓冲区并显示出来。

RECORD 为真时把上一个主题压进后退栈（并清空前进栈）；后退/前进自己传 NIL。"
  (let ((buffer (ensure-help-buffer frame)))
    (when record
      (let ((current (help-current-topic buffer)))
        (unless (equal current topic)
          (when current
            (push current (help-back-stack buffer)))
          (setf (help-forward-stack buffer) '()))))
    (setf (help-current-topic buffer) topic)
    (help-render-output buffer (help-render-topic topic))
    (if *help-document-view-p*
        ;; 显式的 document 视图仍开独立窗口；当前帧保持右侧编辑区。
        (progn
          (setf (frame-chat-input-active frame) nil
                (frame-chat-transcript-active frame) nil)
          (set-editor-visible frame t))
        ;; 默认：帮助页**替换整个窗口**（聊天列收起）。焦点先别清：HELP-ENTER-FULL-WINDOW
        ;; 要把它记进布局状态，q 之后才能回到原来那个输入框。
        (help-enter-full-window frame buffer))
    (help-present-buffer buffer)
    ;; 观察定时器**要等展示完成之后再挂**：enter-full 里挂的话，50ms 后它会和
    ;; SHOW-BUFFER 换 session 撞上，那一刻帮助缓冲区还没登记进 FRAME:BUFFERS，
    ;; 于是它判定「帮助已关」并把整幅布局还原掉（T8d 的 full 被重置就是这么来的）。
    (schedule-help-layout-watch frame)
    buffer))

(defmacro with-help-errors ((&key (label "帮助出错")) &body body)
  "命令里兜住错误：从命令逃出去的错误会把窗口冻住（同 OPEN-PATH 的注释）。"
  `(handler-case (progn ,@body)
     (error (condition)
       (eikonal.clim:beep)
       (mini:display-message "~a：~a" ,label condition)
       nil)))

