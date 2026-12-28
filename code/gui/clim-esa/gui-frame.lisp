;;; frame 协议：present-window、windows/buffers、编辑器桥。
;;; 几何见 GUI-EVENTS.LISP。
(cl:in-package #:eikonal.editor.base)

(defmethod eikonal.clim.esa.frame:present-window ((frame eikonal))
  "当前窗格：字现在打给谁就是谁。

答案只有一处：`FOCUS-TARGET` 的 PRESENT-PANE（见 FOCUS-TARGET.LISP）。这里的规则
浓缩成一句：聊天列收起来时给编辑区；输入框有焦点、编辑区收着、或编辑区被窗口挤成
0 宽时给输入框；其余给编辑区。

**为什么不用 CLIM 的键盘焦点**（set-keyboard-focus / sheet-with-keyboard-focus）：
这棵树里按键事件是**整个 frame 共享**的一条队列，读它的是命令循环
（`READ-GESTURE`，见 chat.lisp 文件头），事件根本到不了窗格的 HANDLE-EVENT。所以
「谁收字」这件事只能由 FOCUS-TARGET 说了算。

**焦点在输出面板上不在这里体现**：面板没有缓冲区，PRESENT-WINDOW 仍指输入框/编辑区，
面板自己的焦点是 FOCUS-TARGET 的 :TRANSCRIPT（见 FOCUS-TARGET.LISP）。"
  (or (focus-target-present-pane (eikonal.editor.surface:focus-target frame))
      (editor-window frame)))

(defmethod eikonal.editor.surface:document-surface-focus-pane ((frame eikonal))
  "FRAME 里**字现在打给谁**的那块 surface：焦点对象的 PANE（对话区 > 输入框/编辑区）。

和 DOCUMENT-SURFACE-CARET-SHOWN-P 用同一个答案 —— 「光标画在哪儿」和「方向键移动谁」
必须是同一件事。对话区还没激活时 PANE 自然落到 PRESENT-PANE。"
  (let ((pane (focus-target-pane (eikonal.editor.surface:focus-target frame))))
    (and (typep pane 'eikonal.editor.surface:document-surface-pane) pane)))

(defmethod eikonal.clim.esa.frame:windows ((frame eikonal))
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

(defmethod eikonal.clim.esa.frame:buffers ((frame eikonal))
  ;; TB1：普通 buffer 标签按 frame 标签表回答；临时窗口的一次性页面（buffer list /
  ;; chats list 等）仍留在 BUFFER-ORDER 里作为辅助 buffer，不能因为不是标签就从
  ;; frame 的 buffer 视图消失。两者去重后保持首次出现顺序（:FROM-END T 保留第一次）。
  ;;
  ;; **输入框那块要排掉**：它是面板的一部分，不是标签页、没有对象、也不该被存盘。
  ;;
  ;; 当前编辑页缓冲区即使还没进标签表/辅助顺序也要出现：启动时的 *scratch* 就是
  ;; 这样（gui.lisp 造了它，show-buffer 之前表还是空）。不补这一条，
  ;; editor-buffers 返回 NIL，聊天 surface 会误报“没有编辑器桥”。
  (let* ((current (handler-case (%chat-call "EDITOR-PAGE-BUFFER" frame) (error () nil)))
         (tab-buffers (if (fboundp 'frame-tab-buffers)
                          (frame-tab-buffers frame)
                          '()))
         (extra (remove-if (lambda (buffer)
                             (or (member buffer tab-buffers :test #'eq)
                                 (eq buffer (frame-chat-input-buffer frame))))
                           (frame-buffer-order frame)))
         (order (append tab-buffers extra
                        (and current (list current)))))
    (remove-duplicates
     (remove-if (lambda (buffer)
                  (eq buffer (frame-chat-input-buffer frame)))
                order)
     :test #'eq :from-end t)))

(defun editor-buffer-description (buffer frame)
  "One open buffer as the editor bridge describes it (see EIKONAL.CHAT).

:REVISION is DOCUMENT-REVISION: every content edit bumps it, so the agent can
pass it back as EDITOR-EDIT's expect_revision instead of re-reading the text.
"
  (let ((path (with-noted-errors () (buffer-filepath buffer))))
    (list :name (with-noted-errors () (eikonal.clim.esa.utils:name buffer))
          :path (and path (namestring path))
          :modified (with-noted-errors () (base:buffer-modified-p buffer))
          :format (with-noted-errors () (base:buffer-file-format buffer))
          :revision (with-noted-errors ()
                      (doc:document-revision buffer))
          :current (eq buffer (%chat-call "EDITOR-PAGE-BUFFER" frame)))))

(defun editor-buffer-by-designator (designator frame)
  "The open buffer named DESIGNATOR (name first, then file path), or NIL."
  (let ((buffers (remove (frame-chat-input-buffer frame) (eikonal.clim.esa.frame:buffers frame))))
    (or (find designator buffers
              :key (lambda (buffer) (with-noted-errors () (eikonal.clim.esa.utils:name buffer)))
              :test #'equal)
        (find (namestring (uiop:ensure-pathname designator))
              buffers
              :key (lambda (buffer)
                     (let ((path (with-noted-errors () (buffer-filepath buffer))))
                       (and path (namestring path))))
              :test #'equal))))

(defun editor-bridge-for-frame (frame)
  "Build the bridge the chat backend exposes to the model.

Reads use BUFFER-AI-TEXT (an object-bearing buffer is shown as its runnable
document form rather than the printed `#<FORMULA …>`); the one write is EDIT:
EDITOR-EDIT-IN-FRAME runs a revision-checked transaction on the target document.
Both keep buffer/frame state on FRAME's thread.
"
  (eikonal.chat:make-editor-bridge
   :list-buffers (lambda ()
                   (eikonal.editor.platform:editor-call-on-frame
                    frame
                    (lambda ()
                      ;; 缓冲区 + 打开的 tree 页面：模型不能只看见 buffer 列表
                      ;; 而看不见当前编辑的 `.md`/`.eikon` 页面。
                      (append
                       (mapcar (lambda (buffer)
                                 (editor-buffer-description buffer frame))
                               (remove (frame-chat-input-buffer frame)
                                       (eikonal.clim.esa.frame:buffers frame)))
                       (loop for session in (%chat-call "FRAME-PAGE-SESSIONS" frame)
                             for document = (base:session-document session)
                             unless (typep document 'base:buffer)
                               collect (%chat-call "EDITOR-SESSION-DESCRIPTION" session))))))
   :read-buffer (lambda (designator)
                  (eikonal.editor.platform:editor-call-on-frame
                   frame
                   (lambda ()
                     (let ((buffer (editor-buffer-by-designator designator frame)))
                       (cond
                         (buffer
                          (append (editor-buffer-description buffer frame)
                                  (list :text (%chat-call "BUFFER-AI-TEXT" buffer))))
                         (t
                          ;; tree 页面：按路径/当前页找 session，序列化它的正文。
                          (let ((session (%chat-call "EDITOR-PAGE-SESSION-BY-DESIGNATOR"
                                          designator frame)))
                            (when (and session
                                       (not (eq :buffer
                                                (base:session-backend session))))
                              (append (%chat-call "EDITOR-SESSION-DESCRIPTION" session)
                                      (list :text
                                            (or (with-noted-errors ()
                                                  (base:session-serialize session))
                                                "")))))))))))
   :current-buffer (lambda ()
                     (eikonal.editor.platform:editor-call-on-frame
                      frame
                      (lambda ()
                        (let ((buffer (%chat-call "EDITOR-PAGE-BUFFER" frame)))
                          (when buffer
                            (append (editor-buffer-description buffer frame)
                                    (list :text (%chat-call "BUFFER-AI-TEXT" buffer))))))))
   ;; tree 页面不是缓冲区：EDITOR-BUFFERS 只能列缓冲区，模型另从这一格看到
   ;; 「当前编辑页」是谁（见 HARNESS-SURFACE 的提示词与 CHAT-PAGE）。
   :current-page (lambda ()
                   (eikonal.editor.platform:editor-call-on-frame
                    frame
                    (lambda () (%chat-call "EDITOR-PAGE-DESCRIPTION" frame))))
   :edit (lambda (designator revision ops)
           (eikonal.editor.platform:editor-edit-in-frame designator revision ops frame))
   :query (lambda (op args)
            ;; 回合线程不能直接读 frame/buffer：:commands/:buffer/:selection/... 走
            ;; 与 :list-buffers 同一个交接（EDITOR-CALL-ON-FRAME）。:page/:call-command
            ;; 与运行时查询各有自己的路径，别在这里包（见 PLATFORM-FRAME-LOCAL-OPS）。
            (if (eikonal.editor.platform:platform-frame-local-op-p op)
                (eikonal.editor.platform:editor-call-on-frame
                 frame (lambda () (eikonal.editor.platform:platform-query op args frame)))
                (eikonal.editor.platform:platform-query op args frame)))))
