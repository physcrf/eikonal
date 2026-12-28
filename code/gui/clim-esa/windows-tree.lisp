;;; 窗格树：聊天列的拆/接、显隐、布局后的重排与重画。
;;; 摆放算法见 WINDOWS-LAYOUT.LISP。
(cl:in-package #:eikonal.editor.base)


(defun chat-layout-rows (frame)
  "聊天列槽、主行、底部 info 行的句柄。

`chat-layout-column` 现在是聊天列外面那个**视口槽**（CHAT-SLOT-PANE）：拆/接树拆的是槽，
槽里面的聊天列（ai-status + 聊天 rack）保持不动。收起后槽没有 parent，所以主行和 info
行的句柄必须在**还挂着的时候**记到 frame 槽里，不能每次现找。"
  (let* ((chat (frame-chat-rack frame))
         (column (or (and chat (eikonal.clim:sheet-parent chat))
                     (frame-chat-layout-column frame)))
         (slot (cond ((typep column 'eikonal.clim:clipping-slot-pane) column)
                     ((and column
                           (typep (eikonal.clim:sheet-parent column) 'eikonal.clim:clipping-slot-pane))
                      (eikonal.clim:sheet-parent column))
                     (t (frame-chat-slot frame))))
         (main (or (and slot (eikonal.clim:sheet-parent slot))
                   (frame-chat-layout-main frame)))
         (chat-info-slot (frame-chat-info-slot frame))
         (info-row (or (and chat-info-slot
                            (eikonal.clim:sheet-parent chat-info-slot))
                       (frame-chat-layout-info-row frame))))
    (when slot
      (setf (frame-chat-slot frame) slot
            (frame-chat-layout-column frame) slot))
    (when main
      (setf (frame-chat-layout-main frame) main))
    (when info-row
      (setf (frame-chat-layout-info-row frame) info-row))
    (values main slot info-row)))

(defun detach-chat-column (frame)
  "把聊天列和左段 info 从 pane 树里摘下来；编辑区因此真的从 x=0 铺满。

不能只把宽度设 0：聊天列的输入卡片/文本窗格有自己的最小宽（实测 403），布局会先给
它留一块，编辑区就停在 x=403。摘下来是唯一能让布局真正把整幅给编辑区的做法。"
  (multiple-value-bind (main column info-row)
      (chat-layout-rows frame)
    (declare (ignore main))
    (let ((column-parent (and column (eikonal.clim:sheet-parent column))))
      (when (and column column-parent)
        (eikonal.clim:sheet-disown-child column-parent column)))
    (dolist (pane (list (frame-chat-info-slot frame) (frame-info-separator frame)))
      (when (and pane info-row (eq (eikonal.clim:sheet-parent pane) info-row))
        (eikonal.clim:sheet-disown-child info-row pane)))))

(defun attach-chat-column (frame)
  "把聊天列和左段 info 按原来的顺序接回主行 / info 行。"
  (multiple-value-bind (main column info-row)
      (chat-layout-rows frame)
    (when (and main column)
      ;; 重新按顺序接：先全摘掉，再接 聊天列 | 分界线 | 编辑区。
      (dolist (child (copy-list (eikonal.clim:sheet-children main)))
        (eikonal.clim:sheet-disown-child main child))
      ;; 这些 pane 可能还挂在别的父级（例如刚分窗后的外层 rack）：adopt 前
      ;; 先摘干净，否则 SHEET-ADOPT-CHILD 会报 SHEET-ALREADY-HAS-PARENT。
      (flet ((adopt (parent child)
               (let ((old (eikonal.clim:sheet-parent child)))
                 (when (and old (not (eq old parent)))
                   (eikonal.clim:sheet-disown-child old child)))
               (eikonal.clim:sheet-adopt-child parent child)))
        (adopt main column)
        (when (frame-panel-separator frame)
          (adopt main (frame-panel-separator frame)))
        ;; 编辑区那一列（装 split rack，dired 摘要也挂它上面）才是一个孩子；直接接
        ;; RACK 会把 EDITOR-COLUMN 丢在外面，那一列从此不再 graft（关闭 dired/临时页
        ;; 后摘要窗格不消失、编辑区从 y=0 开始，就是这个）。
        (let ((editor-column (frame-editor-column frame)))
          (cond (editor-column (adopt main editor-column))
                ((frame-split-rack frame)
                 (adopt main (frame-split-rack frame)))))))
    (when info-row
      (dolist (child (copy-list (eikonal.clim:sheet-children info-row)))
        (eikonal.clim:sheet-disown-child info-row child))
      (dolist (pane (list (frame-chat-info-slot frame)
                          (frame-info-separator frame)
                          (frame-editor-info-slot frame)))
        (when pane
          (let ((old (eikonal.clim:sheet-parent pane)))
            (when (and old (not (eq old info-row)))
              (eikonal.clim:sheet-disown-child old pane)))
          (eikonal.clim:sheet-adopt-child info-row pane))))))

(defun restore-pane-children (sheet children)
  "Make SHEET hold exactly CHILDREN, in that order, re-adopting from any parent."
  (when sheet
    (dolist (child (copy-list (eikonal.clim:sheet-children sheet)))
      (eikonal.clim:sheet-disown-child sheet child))
    (dolist (child children)
      (let ((old (eikonal.clim:sheet-parent child)))
        (when (and old (not (eq old sheet)))
          (eikonal.clim:sheet-disown-child old child)))
      (eikonal.clim:sheet-adopt-child sheet child))))

(defun call-with-chat-layout-rollback (frame function)
  "Run FUNCTION against FRAME's chat column; on error put the pane tree and the
visibility/focus flags back.

ATTACH-CHAT-COLUMN disowns every child of the main row before re-adopting; an
error halfway leaves the editor column outside the tree while the flags say the
chat column is visible.  This snapshot is the smallest state that makes the
operation all-or-nothing (2026-11-30 LR7)."
  (multiple-value-bind (main column info-row)
      (chat-layout-rows frame)
    (declare (ignore column))
    (let ((main-children (and main (copy-list (eikonal.clim:sheet-children main))))
          (info-children (and info-row
                              (copy-list (eikonal.clim:sheet-children info-row))))
          (chat-visible (frame-chat-visible-p frame))
          (editor-visible (frame-editor-visible-p frame))
          (focus (eikonal.editor.surface:focus-target frame)))
      (handler-case (funcall function)
        (error (condition)
          (eikonal.editor.surface:set-chat-visible-flag frame chat-visible)
          (eikonal.editor.surface:set-editor-visible-flag frame editor-visible)
          (eikonal.editor.surface:focus-frame-on frame (eikonal.editor.surface:focus-target-kind focus))
          (with-noted-errors ()
            (when main (restore-pane-children main main-children)))
          (with-noted-errors ()
            (when info-row (restore-pane-children info-row info-children)))
          (relayout-frame frame :refresh-panes nil)
          (error condition))))))

(defun set-chat-visible (frame visible &key (refresh-panes t))
  "显/隐左侧聊天列，返回 VISIBLE。

藏起来时编辑区必须开着（否则整窗一块面板都没有），焦点交回编辑区；聊天输入框/面板的
焦点标记一并清掉。展开时只把宽度还回去，不抢焦点 —— 调用方（M-上 / C-c C-p / Escape）
自己决定要不要进输入框。"
  (call-with-chat-layout-rollback
   frame
   (lambda ()
    (eikonal.editor.surface:set-chat-visible-flag frame visible)
    (if visible
        (attach-chat-column frame)
        (detach-chat-column frame))
    (unless visible
      (eikonal.editor.surface:focus-frame-on frame :editor)
      (unless (frame-editor-visible-p frame)
        (eikonal.editor.surface:set-editor-visible-flag frame t)))
    (relayout-frame frame :refresh-panes refresh-panes)
    (refresh-ai-status-bar frame)
    ;; DL1 D2：surface 显/隐记一条（hover 命中会随布局变化）。
    (when (fboundp 'eikonal.editor.surface:note-input-trace-transition)
      (eikonal.editor.surface:note-input-trace-transition frame :surface
                                   :detail (list :chat-visible visible)))
    (when (fboundp 'refresh-tab-bar)
      (funcall (symbol-function 'refresh-tab-bar) frame))
     visible)))

(defun set-editor-visible (frame visible &key (refresh-panes t))
  "显/隐右侧编辑区，返回 VISIBLE。

藏起来时把聊天面板的宽度要求改成整幅（`*CHAT-PANEL-WIDTH*` -> 实际窗口宽），布局引擎因此
把它那两个 scroll 窗格重排到整幅；编辑区由 PLACE-WINDOWS 挪出窗口。显回来反过来。

**整幅那一档要用实际窗口宽**（不是 `*WINDOW-WIDTH*`）：窗口被缩放之后再按常量写，面板会
又变成 1600 宽（见 SYNC-PANE-WIDTHS）。

**顺带把字交给对的一方**：藏起来时 PRESENT-WINDOW 本来就落到聊天输入框（见 GUI.LISP 的
FRAME:PRESENT-WINDOW），显回来时把「字在聊天里」的两个焦点开关（输入框 / 输出面板）
都清掉，字交回编辑器。

**两个都要清**：只清 CHAT-INPUT-ACTIVE 的话，焦点在输出面板时按 C-x e / C-x b
会得到「编辑区出来了、命令表仍是 CHAT-TRANSCRIPT-TABLE、编辑窗格也不画光标」——
面板那条焦点优先级更高（见 GUI.LISP 的 FIND-APPLICABLE-COMMAND-TABLE 与
CARET-SHOWN-P），于是字继续被面板吞掉。"
  ;; 只剩编辑区时再把它收起来就整窗空白了：这时把聊天列放回来，变成「只聊天」。
  (when (and (not visible) (not (frame-chat-visible-p frame)))
    (eikonal.editor.surface:set-chat-visible-flag frame t)
    (attach-chat-column frame))
  (eikonal.editor.surface:set-editor-visible-flag frame visible)
  (when visible
    (eikonal.editor.surface:focus-frame-on frame :editor))
  (relayout-frame frame :refresh-panes refresh-panes)
  ;; 底栏两段在编辑区开合时宽度会变：显式按新宽度重画一次。只靠布局那趟整帧
  ;; 重画时，info 的增量显示可能还拿着旧宽度，把模型名/路径折到第二行又被
  ;; 固定高度裁掉（用户 2026-11-23 报「状态栏撑高、状态信息看不见」）。
  (refresh-info-panes frame)
  ;; 聊天状态行也要按新宽度重放：它和 info 一样是单行固定高，旧宽度下留下的
  ;; 折行记录会让运行中的「深度求索中…」掉到窗格下沿之外。
  (%chat-call "REFRESH-CHAT-STATUS" frame)
  ;; 顶栏的显示内容也跟着编辑区开合变（展开时只留身份，见 AI-STATUS-BAR.LISP）；
  ;; 布局那一趟已经整帧重画过，这里再显式刷一下，免得增量重画把顶栏漏掉。
  (refresh-ai-status-bar frame)
  ;; DL1 D2：同 SET-CHAT-VISIBLE，surface 开合记一条。
  (when (fboundp 'eikonal.editor.surface:note-input-trace-transition)
    (eikonal.editor.surface:note-input-trace-transition frame :surface
                                 :detail (list :editor-visible visible)))
  (when (fboundp 'refresh-tab-bar)
    (funcall (symbol-function 'refresh-tab-bar) frame))
  visible)

(defun relayout-frame (frame &key (refresh-panes t) (reflow-p t) layout)
  "The single entry for a frame geometry change: size requirements, layout,
placement, and optionally a content refresh.

Callers that need \"the frame is different now\" should use this instead of
spelling SYNC-PANE-WIDTHS + LAYOUT + placement themselves; the order matters
and used to be repeated at every call site (2026-11-30 LR14).

D4: this is now the **only** way to place panes.  `%PLACE-WINDOWS` is a
private step of this function, and `REFLOW-P NIL` is for callers that only
need new size requirements/placement (window drag, help full-window fast
path) and would otherwise pay for a full LAYOUT-FRAME.  `LAYOUT` lets a caller
that already computed the geometry hand it in; nothing else should call the
placement helper directly."
  (let ((layout (or layout (compute-frame-layout frame))))
    (sync-pane-widths frame (frame-layout-width layout) layout)
    (when reflow-p
      (layout-frame-with-current-size frame))
    (%place-windows frame layout)
    (when refresh-panes
      (refresh-pane-contents frame))))

(defun refresh-pane-contents (frame)
  "整帧重画，再逐块重放文本窗格的内容 —— 按它们**新的可视区宽度**重新折行。

文本窗格是 :DISPLAY-TIME NIL，REDISPLAY-FRAME-PANES 会跳过它们（CLIM 的
PANE-NEEDS-REDISPLAY 不看它们）。框架给这类窗格准备的路是 `UPDATE-VIEW`：它按窗格的
**可视区宽度**更新 wrap、把缓冲区的新内容并进分析器、再重放输出记录。所以这里对每块
窗格显式调用它——只调 HANDLE-REPAINT 的话分析器不会更新（度量布局留在旧状态，
重放自然画不出东西）。"
  ;; **顺序要紧**：先让 CLIM 做整帧重画（背景、分界、其它窗格），再逐块重放文本窗格
  ;; 的行——行必须是**最后**画上去的。反过来（先画窗格再整帧重画）的话，整帧那一步会
  ;; 用背景把先画的窗格擦掉，看起来就像「某一块窗格不绘制」（追踪里它明明画了：
  ;; @@@DRAW pane-dx=12 和 pane-dx=812 都在，但 12 那块看不见）。
  (eikonal.clim:redisplay-frame-panes frame :force-p t))
