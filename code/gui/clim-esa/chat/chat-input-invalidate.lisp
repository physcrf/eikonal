;;; 输入框的失效接口：:LINE / :TEXT / :FOCUS。
;;;
;;; 从 CHAT-INPUT.LISP 拆出：那个文件已顶到文件大小 ratchet（1004 行），而失效/重绘
;;; 是一项独立的契约，调用方只说「哪一种变化」，绘制顺序留在这里（CH1-C）。
(cl:in-package #:eikonal.editor.chat)

(defun chat-input-invalidate (frame &key (mode :line) old-caret-pane)
  "输入框的**唯一失效接口**：按「改了一行 / 整块换文本 / 只换焦点」选重绘范围。

- `:LINE`：只重画输入框（打字、退格、光标移动）。
- `:TEXT`：整块换过文本（发送清空、回填历史、多行粘贴），先丢布局缓存再整块重画。
- `:FOCUS`：只换焦点，重画旧/新光标窗格与模式行（`OLD-CARET-PANE` 是切换前的窗格）。

以前这三种情形散成 `CHAT-INPUT-AFTER-EDIT` / `CHAT-INPUT-REFRESH-FULL` / 各调用点自己
的 `REDISPLAY-FRAME-PANES`；现在调用方只说「哪一种变化」，绘制顺序留在这一个函数里。"
  (ecase mode
    (:line
     (eikonal.editor.chat:chat-input-after-edit frame))
    (:text
     (let ((pane (frame-chat-input frame)))
       (when (and pane
                  (eikonal.editor.surface:document-surface-session pane)
                  ;; 聊天列收着/还没 graft 时不要重画：MEDIUM-TEXT-STYLE 会报
                  ;; “Sheet ... is not grafted”，而这条路径（SHOW-BUFFER →
                  ;; REFRESH-CHAT-PANEL）在 `eikonal FILE` 的纯编辑窗口里天天走。
                  (eikonal.clim:sheet-grafted-p pane))
         ;; 清空后整块重画：增量重画只认变短的行，旧行尾的光标方块可能留在原处。
         ;; 必须走 DOCUMENT-SURFACE-REFRESH（REDISPLAY-FRAME-PANE），不能用
         ;; DISPATCH-REPAINT —— 后者在这棵树上只对镜像 sheet 生效。
         (eikonal.editor.surface:document-surface-invalidate-layout pane)
         (eikonal.editor.surface:document-surface-refresh pane))))
    (:focus
     (eikonal.editor.surface:refresh-focus-panes
      frame old-caret-pane
      (focus-target-caret-pane (eikonal.editor.surface:focus-target frame)))))
  frame)

(defun chat-input-refresh (frame)
  "把输入框重画一次（光标与刚打的字要立刻看得见）。"
  (chat-input-invalidate frame :mode :line))

(defun chat-input-refresh-full (frame)
  "把输入框整块擦掉重画（整段换过文本时才用；见 CHAT-INPUT-INVALIDATE）。"
  (chat-input-invalidate frame :mode :text))

