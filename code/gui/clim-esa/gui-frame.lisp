;;; frame 协议：present-window、windows/buffers、编辑器桥。
;;; 几何见 GUI-EVENTS.LISP。
(cl:in-package #:eikonal.editor.base)

(defmethod frame:present-window ((frame eikonal))
  "当前窗格：字现在打给谁就是谁。

平时是第一块编辑窗格（ESCLADOS 的老行为）；**人把字交给聊天输入框之后**就是那块输入
窗格（见 chat.lisp 的 CHAT-INPUT-FOCUS）—— 这一跳就是「直接输入」的全部机关：编辑器
的命令都作用于当前窗格，于是插入、退格、移动、多行一条都不用为输入框另写。

**为什么不用 CLIM 的键盘焦点**（set-keyboard-focus / sheet-with-keyboard-focus）：
这棵树里按键事件是**整个 frame 共享**的一条队列，读它的是命令循环
（`READ-GESTURE`，见 chat.lisp 文件头），事件根本到不了窗格的 HANDLE-EVENT。所以
「谁收字」这件事只能由这里这个变量说了算。

**编辑区藏起来时**（EDITOR-VISIBLE-P 为 NIL，开窗默认，见 WINDOWS.LISP 的 SET-EDITOR-VISIBLE）
字没有别处可去：直接给聊天输入框 —— 否则会打进那块看不见的编辑区，屏幕上什么也不动。
**编辑区被窗口宽度挤成 0 宽时同理**（EDITOR-AREA-VISIBLE-P 为 NIL）。

**焦点在输出面板上不在这里体现**：面板没有缓冲区，PRESENT-WINDOW 仍指输入框/编辑区，
面板自己的焦点是 FRAME-CHAT-TRANSCRIPT-ACTIVE（见上面的槽与 CHAT.LISP）。"
  (cond ((not (frame-chat-visible-p frame))
         (editor-window frame))
        ((and (frame-chat-input-active frame) (frame-chat-input frame))
         (frame-chat-input frame))
        ((and (not (frame-editor-visible-p frame)) (frame-chat-input frame))
         (frame-chat-input frame))
        ;; **编辑区“想显示”但宽度是 0**（窗口比聊天列还窄）：不能把字送进看不见的
        ;; 窗格。焦点先落回输入框；窗口拉宽后 EDITOR-AREA-VISIBLE-P 自然恢复，字又
        ;; 回到编辑区（见 WINDOW-COLUMN-WIDTHS）。
        ((and (frame-editor-visible-p frame)
              (not (editor-area-visible-p frame))
              (frame-chat-input frame))
         (frame-chat-input frame))
        (t (editor-window frame))))

(defmethod document-surface-focus-pane ((frame eikonal))
  "FRAME 里字现在打给谁的那块 surface：聊天对话区 > PRESENT-WINDOW（输入框/编辑区）。

和 DOCUMENT-SURFACE-CARET-SHOWN-P 用同一套焦点规则 —— 「光标画在哪儿」和「方向键移动
谁」必须是同一个答案。对话区没有 surface（还没激活）时自然落到 PRESENT-WINDOW。"
  (let ((window (ignore-errors (frame:present-window frame))))
    (or (and (frame-chat-transcript-active frame)
             (frame-chat-transcript-surface-pane frame))
        (and (typep window 'document-surface-pane) window))))

(defmethod frame:windows ((frame eikonal))
  ;; T8d 之后没有语法 view 表：主窗格 + 分区出来的额外 surface 窗格就是全部。
  ;;
  ;; **输入框那块窗格要排掉**：它是面板的一部分，不是一块编辑窗口 —— 留在里面的话
  ;; C-M-1 / C-M-2 会去关它、分它。
  (remove-duplicates
   (append
    (let ((main (frame-main-surface-pane frame)))
      (if main (list main) '()))
    (frame-main-surface-extra-panes frame))
   :test #'eq))

(defmethod frame:buffers ((frame eikonal))
  ;; :FROM-END T 保留**第一次**出现，标签顺序因此是稳定的——默认保留最后一次，
  ;; 于是每切一次缓冲区，那个标签就跳到最前面（浏览器不这样）。
  ;;
  ;; **输入框那块要排掉**：它是面板的一部分，不是标签页、没有对象、也不该被存盘。
  (remove-duplicates
   (remove-if (lambda (buffer)
                (eq buffer (frame-chat-input-buffer frame)))
              (frame-buffer-order frame))
   :test #'eq :from-end t))

(defun editor-buffer-description (buffer frame)
  "One open buffer as the editor bridge describes it (see EIKONAL.CHAT).

:REVISION is DOCUMENT-REVISION: every content edit bumps it, so the agent can
pass it back as EDITOR-EDIT's expect_revision instead of re-reading the text.
"
  (let ((path (ignore-errors (buf:filepath buffer))))
    (list :name (ignore-errors (utils:name buffer))
          :path (and path (namestring path))
          :modified (ignore-errors (base:buffer-modified-p buffer))
          :format (ignore-errors (base:buffer-file-format buffer))
          :revision (ignore-errors
                      (eikonal.document:document-revision buffer))
          :current (eq buffer (editor-page-buffer frame)))))

(defun editor-buffer-by-designator (designator frame)
  "The open buffer named DESIGNATOR (name first, then file path), or NIL."
  (let ((buffers (remove (frame-chat-input-buffer frame) (frame:buffers frame))))
    (or (find designator buffers
              :key (lambda (buffer) (ignore-errors (utils:name buffer)))
              :test #'equal)
        (find (namestring (uiop:ensure-pathname designator))
              buffers
              :key (lambda (buffer)
                     (let ((path (ignore-errors (buf:filepath buffer))))
                       (and path (namestring path))))
              :test #'equal))))

(defun editor-bridge-for-frame (frame)
  "Build the bridge the chat backend exposes to the model.

Reads use BUFFER-AI-TEXT (an object-bearing buffer is shown as its runnable
document form rather than the printed `#<FORMULA …>`); the one write is EDIT:
EDITOR-EDIT-IN-FRAME runs a revision-checked transaction on the target document.
Both keep Cluffer/frame state on FRAME's thread.
"
  (eikonal.chat:make-editor-bridge
   :list-buffers (lambda ()
                   (editor-call-on-frame
                    frame
                    (lambda ()
                      (mapcar (lambda (buffer)
                                (editor-buffer-description buffer frame))
                              (remove (frame-chat-input-buffer frame)
                                      (frame:buffers frame))))))
   :read-buffer (lambda (designator)
                  (editor-call-on-frame
                   frame
                   (lambda ()
                     (let ((buffer (editor-buffer-by-designator designator frame)))
                       (when buffer
                         (append (editor-buffer-description buffer frame)
                                 (list :text (buffer-ai-text buffer))))))))
   :current-buffer (lambda ()
                     (editor-call-on-frame
                      frame
                      (lambda ()
                        (let ((buffer (editor-page-buffer frame)))
                          (when buffer
                            (append (editor-buffer-description buffer frame)
                                    (list :text (buffer-ai-text buffer))))))))
   :replace-text (lambda (designator old new)
                   (editor-replace-text-in-frame designator old new frame))
   :edit (lambda (designator revision ops)
           (editor-edit-in-frame designator revision ops frame))
   :query (lambda (op args)
            ;; 回合线程不能直接读 frame/Cluffer：:commands/:buffer/:selection/... 走
            ;; 与 :list-buffers 同一个交接（EDITOR-CALL-ON-FRAME）。:page/:call-command
            ;; 与运行时查询各有自己的路径，别在这里包（见 PLATFORM-FRAME-LOCAL-OPS）。
            (if (platform-frame-local-op-p op)
                (editor-call-on-frame
                 frame (lambda () (platform-query op args frame)))
                (platform-query op args frame)))))

