;;; 滚动/框架事件、光标可见性、编辑区几何。
;;; frame 定义见 GUI.LISP。
(cl:in-package #:eikonal.editor.base)

(defmethod eikonal.clim:note-sheet-transformation-changed :after
    ((pane hrack-pane))
  ;; FRAME:CURRENT-WINDOW 在布局早期可能是 NIL（frame 还没就绪，或者刚分区完窗格树
  ;; 正在重排）。原来这里直接往下传，MOVE-CURSOR-TO-VIEWPORT 会报
  ;; 「PRESENT-WINDOW NIL」—— 那个错误**把整次布局打断**，于是有一部分分组根本没被
  ;; 摆放（实测：第一块窗格的分组停在 y=29，而 rack 在 y=66，差了整整一个 modeline
  ;; 的高度，它画出来的行就压在 modeline 底下）。
  (let ((window (frame:current-window)))
    (when window
      (move-cursor-to-viewport window))))

(defmethod eikonal.clim:adopt-frame :after (frame-manager (frame eikonal))
  (declare (ignore frame-manager))
  ;; 记成「最近接管的窗口」：模型向人提问时（见 QUESTIONS.LISP）按会话找不到窗口就回落
  ;; 到它。
  (note-chat-frame frame)
  ;; T8d：主窗格是 document surface，**不是输出流**。帧的标准输出要单独有一块真的
  ;; 流窗格（提示/消息的输出目标），否则 CLIM 会拿 surface 当输出窗格去录/重放，
  ;; 在 (SETF GRAPHICS-STATE) 上撞 NIL。这块窗格不挂进布局，只做输出目标。
  (unless (eikonal.clim:frame-standard-output frame)
    (setf (eikonal.clim:frame-standard-output frame)
          (eikonal.clim:make-pane 'eikonal.clim:application-pane
                                  :width 1 :height 1)))
  ;; **先把宽度要求按初始状态对齐**（编辑区默认收着）：不然 split rack 还带着
  ;; MAKE-PANE 时给的 *EDITOR-PANE-WIDTH* / 孩子最小宽，布局会把它撑到 309 宽放在
  ;; 窗口右缘外，整棵树的最小宽也跟着变大（帮助整窗时尤其明显）。
  (sync-pane-widths frame *window-width*)
  ;; 按**目标**尺寸排一次，再手工摆一次（见 WINDOWS.LISP 的 PLACE-WINDOWS：
  ;; 这个 frame 上的布局引擎摆放不一致，不能只靠它）。
  (eikonal.clim:layout-frame frame *window-width* *window-height*)
  (layout-after-change frame)
  ;; 初始化文件里可能已经 (load-theme ...)；EIKONAL_THEME 也要在开窗前读。把当前主题
  ;; 落到刚布好的窗格上，深色主题从第一帧起就是深底。
  (ignore-errors (apply-theme-to-frame frame))
  (let ((pane (ignore-errors (eikonal.clim:find-pane-named frame 'stuff))))
    (when (and (typep pane 'document-surface-pane)
               (not (frame-main-surface-pane frame)))
      (setf (frame-main-surface-pane frame) pane
            (frame-main-surface-session frame)
            (document-surface-session pane))))
  ;; T8d-3：语法视图层已删；窗格不再需要登记 view（标签表来自 FRAME-BUFFER-ORDER）。
  frame)

(defun caret-shown-p (pane)
  "PANE 上该不该画光标：**字打给谁就画在谁那儿**（谁收字由 PRESENT-WINDOW 说了算，
见上面那条方法）。

光标是「字会打到这里」的那个记号，而一个缓冲区的 point 属于缓冲区，凡是显示它的窗格
都会照着它画一个。这对编辑区的分窗是对的（同一个缓冲区、同一个位置），对聊天输入框
就不对了 —— 它是一块真文本窗格，自己的 point 会亮起第二个光标，而编辑区那个还在，
两个光标同时亮着，看不出字到底会打到哪里（实测就是这样，用户也报了「两个窗口都有
光标」）。所以只留当前窗格那一块：分区出来的其它窗格是**被动视图**（这棵树里
PRESENT-WINDOW 认的是第一块，切标签也只换它），它们本来就不收字。

**焦点在输出面板上时，文本窗格一个光标也不画**：面板自己那根光标由 CHAT.LISP 画
（见 CHAT-TRANSCRIPT-BUFFER-DRAW-CARET）。输入框/编辑区这时只是「上一次的焦点」，再亮一个
块光标就等于说「字还会打到这里」，与面板上那根冲突。"
  (let ((frame (eikonal.clim:pane-frame pane)))
    (or (not (typep frame 'eikonal))
        ;; surface 自己画光标（DOCUMENT-SURFACE-DISPLAY）；这里只要回答「这块窗格现在
        ;; 该不该有光标」，surface 与文本窗格同一套焦点规则。
        (and (not (frame-chat-transcript-active frame))
             (eq pane (frame:present-window frame))))))

(defun editor-window (frame)
  "编辑器那一块当前窗格。

**与 PRESENT-WINDOW 分开**：字交给聊天输入框之后，PRESENT-WINDOW 指的是输入框（打字要
打到那儿），而「当前页面」「当前标签页」「往哪块分区」说的都是**编辑区** —— 它们都该看
这个。窗口分区出来的多块窗格里，「当前那一块」这棵树原本认的就是第一块（见 BUFFER-SWITCH.LISP
的 FRAME:PRESENT-BUFFER 那段说明）。"
  (first (frame:windows frame)))

(defun window-column-widths (width chat-visible editor-visible &optional help-full)
  "窗口宽 WIDTH 时，左聊天列 / 中分界线 / 右编辑区各应占多宽。

**纯函数，三个调用方共用**：SYNC-PANE-WIDTHS 按它设 space requirement，
PLACE-WINDOWS 按它摆 region，PRESENT-WINDOW 按它判断编辑区是不是**真的**还有地方。
以前三处各算一遍，窗口缩到 500 时 `(- width 560 1)` 是 -61，直接传给 CLIM，最后得到
「聊天列仍 560 宽、编辑区从 x=561 起伸出窗口」的怪状态。

宽度先夹到 >= 0；编辑区藏起来时聊天列整幅，聊天列藏起来时编辑区整幅。"
  (let* ((separator (if (and chat-visible editor-visible (not help-full))
                        +panel-separator-width+
                        0))
         (chat (cond ((or (not chat-visible) help-full) 0)
                     ((not editor-visible) width)
                     (t (min *chat-panel-width*
                             (max 0 (- width separator))))))
         (editor (if editor-visible
                     (max 0 (- width chat separator))
                     0)))
    (values chat separator editor)))

(defun editor-area-visible-p (frame)
  "编辑区这一侧**真的**还有宽度可分吗（EDITOR-VISIBLE-P 只是“想显示”）。

窗口窄到编辑区只剩 0 宽时，焦点必须落回聊天输入框：否则字会打进一块看不见的窗格，
屏幕上什么也不动。窗口拉宽之后这里自然又为真，编辑区不用重新开关。"
  (let* ((sheet (eikonal.clim:frame-top-level-sheet frame))
         (width (if (and sheet (eikonal.clim:sheet-grafted-p sheet))
                    (round (eikonal.clim:bounding-rectangle-width sheet))
                    *window-width*)))
    (multiple-value-bind (chat separator editor)
        (window-column-widths width
                              (frame-chat-visible-p frame)
                              (frame-editor-visible-p frame)
                              (frame-help-full-window-p frame))
      (declare (ignore chat separator))
      (plusp editor))))

