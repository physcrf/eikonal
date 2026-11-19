;;; 帮助缓冲区、整窗布局、document 视图与主题切换。
;;; 主题渲染见 HELP-TOPICS.LISP。
(cl:in-package #:eikonal.editor.base)

(defun help-show-mode (buffer)
  "C-h m：描述 BUFFER 的主模式与它开着的 minor mode。"
  (let ((mode (and buffer (with-noted-errors ("help-show-mode:7") (base:buffer-mode buffer)))))
    (cond ((null buffer)
           (mini:display-message "没有当前缓冲区。"))
          ((null mode)
           (mini:display-message "这块缓冲区没有 major mode（fundamental 行为）。"))
          (t
           (help-show-topic (list :mode mode buffer))))))

;;; ---------------------------------------------------------------------------
;;; 帮助缓冲区：状态、渲染、导航
;;; ---------------------------------------------------------------------------

(defclass help-buffer (base:text-buffer)
  ((%help-current-topic :initform nil :accessor help-current-topic)
   (%help-back-stack :initform '() :accessor help-back-stack)
   (%help-forward-stack :initform '() :accessor help-forward-stack)
   (%help-link-spans :initform '() :accessor help-link-spans)))

(defun make-help-buffer (frame)
  "造一块新的帮助缓冲区（只读、help-mode）。正文存 text-document。"
  (let ((buffer (base:make-text-buffer-from-string "")))
    (change-class buffer 'help-buffer)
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
读，而 frame 线程的显示/分析器也会调 buffer 的行/项访问器 —— 一行正从 open-line 关成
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
      ;; 帮助页是**另一块**缓冲区：命令边界在当前缓冲区上开着事务时，渲染帮助
      ;; 不能撞跨文档守卫（同打开文件，见 CALL-WITH-BUFFER-READ-EDITS）。
      (call-with-buffer-read-edits
       buffer
       (lambda ()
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
               (let ((start-line (edit:cursor-line-number cursor))
                     (start-column (edit:cursor-column cursor))
                     (text (second chunk)))
                 (insert-characters buffer cursor text)
                 (base:add-decoration
                  buffer start-line start-column
                  (edit:cursor-line-number cursor)
                  (edit:cursor-column cursor)
                  (list :text-style
                        (eikonal.rich-text:content-face-text-style :help-title)
                        :ink
                        (eikonal.rich-text:content-face-ink
                         :help-title nil)))))
              (:error
               (let ((start-line (edit:cursor-line-number cursor))
                     (start-column (edit:cursor-column cursor))
                     (text (second chunk)))
                 (insert-characters buffer cursor text)
                 (base:add-decoration
                  buffer start-line start-column
                  (edit:cursor-line-number cursor)
                  (edit:cursor-column cursor)
                  (list :ink (eikonal.rich-text:content-face-ink
                              :error eikonal.clim:+red+)))))
              (:link
               (let ((start-line (edit:cursor-line-number cursor))
                     (start-column (edit:cursor-column cursor))
                     (label (second chunk))
                     (target (third chunk)))
                 (insert-characters buffer cursor label)
                 (push (make-help-span
                        start-line start-column
                        (edit:cursor-line-number cursor)
                        (edit:cursor-column cursor)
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
        ;; 帮助页换主题时也清掉 surface 上的 mark/选区：否则上一页用 Shift+方向键
        ;; 选中的范围会按旧坐标留到新页上。
        (let* ((pane (with-noted-errors ("help-render-output:145") (document-surface-current-pane)))
               (session (and pane (document-surface-session pane))))
          (when (and session
                     (eq (eikonal.base:session-document session) buffer))
            (document-surface-clear-mark pane)))
        (eikonal.document:document-clear-undo-history buffer)
        ;; 帮助缓冲区不是文件：造完就当作「没有改动」，标签和状态行不再标它。
        (base:note-buffer-saved buffer)
        buffer))))))
(defvar *help-layout-states* (make-hash-table :test #'eq)
  "帮助缓冲区 → 打开前的窗口布局、焦点与返回缓冲区。

值是 (FRAME CHAT-VISIBLE EDITOR-VISIBLE FOCUS FAST RETURN-BUFFER)。
帮助页占满整个窗口；关掉它时按这个恢复原来的聊天/编辑分栏和焦点。FOCUS 是打开前的
焦点种类（:EDITOR / :INPUT / :TRANSCRIPT），**不再存两个布尔** —— 焦点只有一个答案。
RETURN-BUFFER 是打开帮助前编辑区显示的那块缓冲区：q / ESC 关帮助时回到它，而不是
随便挑 `FRAME:BUFFERS` 的第一块（那块常常是空 *scratch*，用户就会看到「空白页」）。")

(defun help-layout-return-buffer (state)
  "布局状态里记录的返回缓冲区；旧状态（没有第六项）给 NIL。"
  (nth 5 state))

(defun help-live-return-buffer (frame state)
  "关帮助时该回到哪块缓冲区：优先用打开前那块，失效时退到任一非帮助缓冲区。

**必须回答一块能显示的缓冲区**：如果帮助是当前唯一一块（开窗时编辑区的空 *scratch*
还没登记进 FRAME:BUFFERS），就造一块新的 —— 否则 `CLOSE-BUFFER` 会把帮助从缓冲区
表里摘掉却拒绝关闭，窗格停在已经脱离 frame 的旧文档上。"
  (let ((recorded (help-layout-return-buffer state)))
    (or (and (typep recorded 'base:buffer)
             (not (typep recorded 'help-buffer))
             (member recorded (frame:buffers frame) :test #'eq)
             recorded)
        (find-if (lambda (buffer)
                   (and (not (typep buffer 'help-buffer))
                        (not (eq buffer (frame-chat-input-buffer frame)))))
                 (frame:buffers frame))
        (make-new-buffer frame))))

(defun help-close-buffer (buffer frame &optional state)
  "关掉帮助 BUFFER，并把显示它的窗格换回 STATE 记录的原缓冲区。"
  (let ((return (help-live-return-buffer frame state)))
    (when return
      ;; 新建的兜底 *scratch* 还不在 FRAME:BUFFERS 里；不登记的话 CLOSE-BUFFER
      ;; 会认为没有替换目标。
      (note-buffer-shown return frame))
    (with-noted-errors ("help-close-buffer:191")
      (close-buffer buffer frame
                    :refresh-replacement nil
                    :replacement return))))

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
  (let* ((editor (editor-window frame))
         (return-buffer (and editor (buffer-of-pane editor)))
         (fast (and (frame-chat-visible-p frame)
                    (not (frame-editor-visible-p frame))
                    (not (frame-help-full-window-p frame)))))
    (unless (gethash buffer *help-layout-states*)
      ;; 返回缓冲区也登记进 FRAME:BUFFERS：开窗时编辑区那块空 *scratch* 还没登记，
      ;; 不登记的话关帮助时 `CLOSE-BUFFER` 找不到替换目标，只能拒绝关闭或留下空窗格。
      (when (and return-buffer (not (eq return-buffer buffer)))
        (note-buffer-shown return-buffer frame))
      (setf (gethash buffer *help-layout-states*)
            (list frame
                  (frame-chat-visible-p frame)
                  (frame-editor-visible-p frame)
                  (focus-target-kind (focus-target frame))
                  fast
                  return-buffer)))
    (if fast
        (progn
          (place-help-full-window frame)
          ;; 焦点交给帮助页（编辑区），聊天输入框/面板都不要抢字。
          (setf (focus-target frame) :editor))
        (progn
          ;; 藏聊天列会把编辑区放到全宽；编辑区本来藏着也一样显出来。
          (set-chat-visible frame nil)
          (set-editor-visible frame t)
          ;; 帮助页现在是唯一可交互的 surface：焦点也必须是它，否则
          ;; CURRENT-DOCUMENT-SESSION / 光标还会指向背后的输入框。
          (setf (focus-target frame) :editor)))
    ))

(defun help-restore-focus (state)
  "只还原聊天焦点标记，不重画。

布局那一步（SET-EDITOR-VISIBLE / SET-CHAT-VISIBLE）本来就会整块重画聊天列，焦点
标记只要在那之前设好，输入框光标就会跟着那一趟画出来。之前这里还调
CHAT-INPUT-START-TYPING / CHAT-TRANSCRIPT-BUFFER-FOCUS 各来一次 REDISPLAY-FRAME-PANES，
q 返回要重画三四遍，所以卡。"
  (destructuring-bind (frame chat-visible editor-visible
                       &optional focus fast return-buffer)
      state
    (declare (ignore chat-visible editor-visible fast return-buffer))
    (when frame
      ;; FOCUS 是打开帮助前的焦点种类；旧数据里没有它时回落到编辑区。
      (setf (focus-target frame) (or focus :editor)))))

(defun help-apply-layout (state)
  "把 (FRAME CHAT-VISIBLE EDITOR-VISIBLE FOCUS FAST) 应用回去。"
  (destructuring-bind (frame chat-visible editor-visible
                       &optional focus fast return-buffer)
      state
    (declare (ignore focus return-buffer))
    (when frame
      (help-restore-focus state)
      (if fast
          ;; 快速路径：聊天列没拆树，只把 sheet 几何恢复；重画一页聊天即可。
          (progn
            (place-help-restore-chat frame)
            (with-noted-errors ("help-apply-layout:267") (refresh-chat-buffer-pane frame))
            (with-noted-errors ("help-apply-layout:268") (chat-input-refresh frame))
            (with-noted-errors ("help-apply-layout:269") (refresh-chat-status frame)))
          (if (not editor-visible)
              (progn
                (unless (eq (frame-editor-visible-p frame) nil)
                  (with-noted-errors ("help-apply-layout:273") (set-editor-visible frame nil :refresh-panes nil)))
                (unless (eq (frame-chat-visible-p frame) chat-visible)
                  (with-noted-errors ("help-apply-layout:275")
                    (set-chat-visible frame chat-visible :refresh-panes nil)))
                (with-noted-errors ("help-apply-layout:276") (refresh-chat-buffer-pane frame))
                (with-noted-errors ("help-apply-layout:277") (chat-input-refresh frame))
                (with-noted-errors ("help-apply-layout:278") (refresh-chat-status frame)))
              (progn
                (unless (eq (frame-editor-visible-p frame) editor-visible)
                  (with-noted-errors ("help-apply-layout:281") (set-editor-visible frame editor-visible)))
                (unless (eq (frame-chat-visible-p frame) chat-visible)
                  (with-noted-errors ("help-apply-layout:283") (set-chat-visible frame chat-visible))))))
      (help-restore-focus state))))

(defun help-leave-layout-for-source (frame)
  "帮助里的源码链接要离开帮助页时，先还原布局，并保证编辑区真的看得见。

如果不还原，0.05 秒后的观察器会把帮助布局收回去：从「只聊天」打开帮助时编辑区本来
是收着的，源码就会开在一块隐藏的窗格里，用户点「定义于」看起来什么都没发生。"
  (let* ((help (find-help-buffer frame))
         (state (and help (gethash help *help-layout-states*))))
    (when state
      (remhash help *help-layout-states*)
      (help-apply-layout state)
      ;; 源码是编辑区的一页，不是聊天页：即使打开帮助前编辑区收着，也要把它放出来。
      (unless (frame-editor-visible-p frame)
        (with-noted-errors ("help-leave-layout-for-source:298") (set-editor-visible frame t)))
      (setf (focus-target frame) :editor)
      t)))

(defclass help-layout-watch-event (eikonal.clim:timer-event) ())

(defun schedule-help-layout-watch (frame)
  "帮助页占满窗口期间挂一个 0.05 秒的观察 timer：帮助一不在编辑区，就还原布局。"
  (with-noted-errors ("schedule-help-layout-watch:306")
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
        (help-apply-layout state)
        ;; 布局先还原，再**真的关掉**帮助缓冲区（Emacs C-x k 语义）。以前快速路径只把
        ;; 帮助页藏在 0 宽编辑区里，缓冲区还在 FRAME:BUFFERS 里：C-x b 仍能看到
        ;; *Help*，下次 C-h 又复用它 —— 用户 2026-11-05 报「按 q/ESC 应该彻底关闭」。
        ;; 先还原再关，画面不会先露出编辑器；CLOSE-BUFFER 的 :REFRESH-REPLACEMENT NIL
        ;; 保证这块已经看不见的窗格换缓冲区时不再重画。替换目标是打开帮助前那块，
        ;; 不是 FRAME:BUFFERS 的第一块（否则会掉到一块空 *scratch*）。
        (help-close-buffer buffer frame state)
        (help-restore-focus state)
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
          (with-noted-errors ("help-show-document-window:376") (eikonal.clim:raise-frame frame))
          (with-noted-errors ("help-show-document-window:377") (document-surface-refresh frame))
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

(defun help-full-window-on-buffer-p (frame buffer)
  "FRAME 的帮助整窗布局是不是已经落在 BUFFER 上。

以布局状态为准，不只看 `FRAME-HELP-FULL-WINDOW-P`：从「聊天 + 编辑区」打开帮助时
走的是 SET-CHAT-VISIBLE / SET-EDITOR-VISIBLE 那条路，它不置这个快速路径专用标志。"
  (and (gethash buffer *help-layout-states*)
       (let ((editor (editor-window frame)))
         (and editor (eq (buffer-of-pane editor) buffer)))))

(defun help-show-topic (topic &key (record t)
                                  (frame eikonal.clim:*application-frame*))
  "把 TOPIC 渲染进帮助缓冲区并显示出来。

RECORD 为真时把上一个主题压进后退栈（并清空前进栈）；后退/前进自己传 NIL。"
  (let* ((buffer (ensure-help-buffer frame))
         (already-full (and (not *help-document-view-p*)
                            (help-full-window-on-buffer-p frame buffer))))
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
          (setf (focus-target frame) :editor)
          (set-editor-visible frame t))
        ;; 默认：帮助页**替换整个窗口**（聊天列收起）。只有**第一次**打开才动布局：
        ;; 沿链接换页时再跑 SET-CHAT-VISIBLE / SET-EDITOR-VISIBLE 会把快速路径的
        ;; 「聊天列几何压成 0」改成真正的拆树，旧布局状态还在，返回时对不上。
        (unless already-full
          (help-enter-full-window frame buffer)))
    (help-present-buffer buffer)
    ;; 观察定时器**要等展示完成之后再挂**：enter-full 里挂的话，50ms 后它会和
    ;; SHOW-BUFFER 换 session 撞上，那一刻帮助缓冲区还没登记进 FRAME:BUFFERS，
    ;; 于是它判定「帮助已关」并把整幅布局还原掉（T8d 的 full 被重置就是这么来的）。
    ;; 已经在帮助页里换主题时不重复挂：原来的观察器还在跑。
    (unless already-full
      (schedule-help-layout-watch frame))
    buffer))

(defmacro with-help-errors ((&key (label "帮助出错")) &body body)
  "命令里兜住错误：从命令逃出去的错误会把窗口冻住（同 OPEN-PATH 的注释）。"
  `(handler-case (progn ,@body)
     (error (condition)
       (eikonal.clim:beep)
       (mini:display-message "~a：~a" ,label condition)
       nil)))

