;;; 缓冲区切换：一个缓冲区背后是一个 view（见 gui.lisp 的 ATTACH-VIEW），切缓冲区就是
;;; 把文本窗格的 view 换掉，所以每个缓冲区的光标位置、分析状态、undo 都各留各的。
;;;
;;; 文件名曾经是 TAB-BAR.LISP，因为这里提供过窗口顶部的浏览器式标签栏；标签栏早已去掉
;;; （缓冲区名改由底部 mode line 承担，见 GUI.LISP 的 DISPLAY-INFO），菜单栏也在
;;; 2026-10-22 换成了 AI 状态栏（GUI.LISP 的 (:MENU-BAR NIL)），所以菜单表、菜单刷新与
;;; 0.2 秒的菜单栏初始化定时器一并删除。现在这里只负责切/开/关缓冲区：
;;; C-x b（TAB 补全，见 buffers.lisp）、C-M-N 新建、C-M-W 关闭、C-x C-f / C-M-O 打开。
;;;
;;; frame:buffers 从 (base:views frame) 来，所以「有哪些缓冲区」就是「有哪些 view」；
;;; 反过来，「一个缓冲区一个 view」这条不变量必须守住，否则关缓冲区会关错（见
;;; HIDDEN-VIEW-OF 的注释）。
(cl:in-package #:eikonal.editor.base)

;;; 切缓冲区时右侧聊天面板要跟着换成这个缓冲区的会话（REFRESH-CHAT-PANEL，定义在
;;; CHAT.LISP —— 那个文件在本文件之后加载）。提前把名字告诉编译器，免得编到 SHOW-BUFFER
;;; 时报「这个函数没定义」。
(declaim (ftype (function (t) t) refresh-chat-panel))

;;; frame 真正启用后把聊天面板接到当前标签页的会话上（CHAT.LISP 在本文件之后加载，
;;; 所以文件头有 REFRESH-CHAT-PANEL 的 ftype 声明）。没有这一步，启动时
;;; FRAME-CHAT-SESSION 是 NIL：聊天 info 只剩占位提示，顶栏也没有身份/模型。
(defmethod eikonal.clim:enable-frame :after ((frame eikonal))
  (refresh-chat-panel frame))

;;; ---------------------------------------------------------------------------
;;; 切、开、关
;;; ---------------------------------------------------------------------------

(defun buffer-of-pane (pane)
  "窗格现在显示哪个缓冲区，没有就 NIL。

document surface 窗格的正文在 session 里；buffer backend 时 session 的 document 就是
那块缓冲区，所以它也能回答「这块窗格显示哪个缓冲区」。
"
  (cond
    ((typep pane 'document-surface-pane)
     (let ((document (document-surface-document pane)))
       (and (typep document 'base:buffer) document)))
    ((pane-has-attached-view-p pane)
     (base:buffer (base:analyzer (eikonal.view (eikonal.clim:stream-default-view pane)))))))

(defmethod frame:present-buffer ((frame eikonal))
  "当前**正在编辑的**缓冲区：当前窗格上显示的那个。

ESCLADOS 的默认方法（frame-mixin.lisp）是 `(FIRST (BUFFERS FRAME))` —— 也就是
(BASE:VIEWS FRAME) 里**第一个视图**的缓冲区，和「窗格上正在显示哪个」没有关系。
而切缓冲区只换窗格上的视图，**不动 BASE:VIEWS 的顺序**（SHOW-BUFFER 复用该缓冲区已有的
隐藏视图，而 ATTACH-VIEW 对已经在表里的视图不再 PUSH，见 gui.lisp）：于是默认方法永远
返回同一个缓冲区，画面上就是「切到别的缓冲区，模式行里的名字也不动」。这条 bug 是顶部
标签栏还在时实测出来的（当时的 probe-tab-click.lisp）：一路切过去，窗格从 *scratch* →
iso-a → iso-b → four → …，而模式行一直是 *scratch*。

改成按当前窗格来答，几处就都对了：模式行的名字（DISPLAY-INFO）、关缓冲区关的是哪个
（COM-CLOSE-BUFFER）、切下一个从哪儿数起（COM-NEXT-BUFFER）、以及 M-X Set mode 作用到
哪个缓冲区（COM-SET-MODE）。

当前窗格用 PRESENT-WINDOW —— M-X 的窗口命令（SPLIT-WINDOW / DELETE-OTHER-WINDOWS）
用的也是它，所以三处指的是同一个窗格。布局早期窗格可能还不存在（那时 PRESENT-WINDOW
是 NIL，或者窗格上还没挂视图），就退回默认方法的第一个缓冲区。"
  (or (let ((pane (frame:present-window frame)))
        (and pane (buffer-of-pane pane)))
      (first (frame:buffers frame))))

(defun unique-buffer-name (frame base-name)
  "在 FRAME 的缓冲区里没被占用的名字：BASE-NAME 空着就用它，占了就 BASE-NAME<2>、<3>…

**为什么需要它**：`C-x b` 按名字找缓冲区，两个同名缓冲区会让切换和补全指向含糊；
ESCLADOS 给每个新缓冲区的默认名字都是 "*scratch*"，所以「连开两次 New buffer」本来
就会撞上。加尖括号后缀是 Emacs 的习惯 —— mode line 上一眼也认得出来那是两个不同的
缓冲区 ✓。

FRAME 为 NIL（比如还没建好）时就当没有占用，直接用 BASE-NAME。"
  (let ((taken (and frame
                    (loop for buffer in (frame:buffers frame)
                          for name = (ignore-errors (eikonal.esclados.utils:name buffer))
                          when (stringp name) collect name))))
    (if (not (member base-name taken :test #'string=))
        base-name
        (loop for n from 2
              for candidate = (format nil "~a<~a>" base-name n)
              unless (member candidate taken :test #'string=)
                return candidate))))

(defun make-new-buffer (&optional (frame eikonal.clim:*application-frame*)
                        (base-name "*scratch*"))
  "新建一个空缓冲区，名字在 FRAME 里不重复（见 UNIQUE-BUFFER-NAME）。"
  (let ((buffer (base::make-empty-standard-buffer)))
    (setf (eikonal.esclados.utils:name buffer) (unique-buffer-name frame base-name))
    buffer))

(defun hidden-view-of (buffer frame)
  "（BASE:VIEWS FRAME）里那个**没挂在任何窗格上**的、显示 BUFFER 的 view；没有就 NIL。

挂着的（`window` 非 NIL）不能用：那说明它正显示在某个窗格里，多窗格时那个窗格可能
还在用它（窗口分区就是同一个缓冲区在两个窗格里各有一个 view）。

**为什么需要这个**：SHOW-BUFFER 原来每切一次就造一个新 view 并推给 BASE:VIEWS，而
BASE:VIEWS 就是「缓冲区表」（实际存的是 view）——于是同一个缓冲区攒出好几个 view（旧的只是被 HIDE 掉、
留在表里）。后果是关缓冲区时 `(FIND BUFFER VIEWS)` 可能命中那个**藏着的**重复 view ✗：
缓冲区数不掉 ✗，而窗格挂着的那个 view 被 HIDE 掉 → 窗格还停在**已经关掉的那个**缓冲区上 ✗
（实测：三个缓冲区关掉当前那个，数出来还是三个）。"
  (find-if (lambda (view)
             (and (null (base:window view))
                  (eq (base:buffer (base:analyzer view)) buffer)))
           (base:views frame)))

(defun note-buffer-in-history (buffer history input-buffer)
  "把 BUFFER 记进 HISTORY（最近在前）：去重，顺手摘掉聊天输入框那块缓冲区。

**纯函数**，审计直接验。输入框那块不该进历史 —— 它不是普通缓冲区，`C-x b` 的默认值不能
落到它头上。"
  (cons buffer (remove buffer (remove input-buffer history) :test #'eq)))

(defun note-buffer-shown (buffer frame)
  "SHOW-BUFFER 每显示一次就把 BUFFER 挪到 FRAME 缓冲区历史的最前。"
  (when (and buffer frame)
    (setf (frame-buffer-history frame)
          (note-buffer-in-history buffer (frame-buffer-history frame)
                                  (frame-chat-input-buffer frame)))
    ;; T8d：主窗格没有视图之后，标签表不能只从 VIEW 表推导，这里登记显示过的缓冲区。
    (unless (or (eq buffer (frame-chat-input-buffer frame))
                (member buffer (frame-buffer-order frame) :test #'eq))
      (setf (frame-buffer-order frame)
            (append (frame-buffer-order frame) (list buffer)))))
  buffer)

(defun choose-other-buffer (current buffers history)
  "「另一个缓冲区」：HISTORY（最近在前）里第一个还在 BUFFERS 里、又不是 CURRENT 的；
没有就按缓冲区顺序取 CURRENT 后面那个；再没有就取第一个。

**纯函数**，审计直接验。Emacs 的 other-buffer 是「最近用过的另一块」，我们这张表就是
NOTE-BUFFER-SHOWN 攒的那张；缓冲区顺序只是兜底（历史还没攒起来时）。"
  (or (find-if (lambda (buffer)
                 (and (not (eq buffer current)) (member buffer buffers :test #'eq)))
               history)
      (let ((rest (cdr (member current buffers :test #'eq))))
        (or (first rest) (first buffers)))))

(defun other-buffer (frame)
  "FRAME 里「另一个缓冲区」，只有一个缓冲区时给 NIL（那时没有「另一个」）。

当前那块按**编辑区**算（EDITOR-WINDOW），不吃 PRESENT-WINDOW —— 字交在聊天输入框里时
后者指的是输入框，而 C-x b 是编辑区的事。"
  (let ((buffers (frame:buffers frame)))
    (when (cdr buffers)
      (choose-other-buffer (or (and (editor-window frame)
                                    (buffer-of-pane (editor-window frame)))
                               (first buffers))
                           buffers
                           (frame-buffer-history frame)))))

(defun auto-surface-buffer-p (buffer)
  "是否让 SHOW-BUFFER 默认把 BUFFER 切到 document surface。

有文件的 txt/md 一律；没文件的只有**普通命名**的用户缓冲区（名字不以 * 开头），
帮助、聊天、包列表这些内部缓冲区保持 line view。
"
  (and (document-main-mode-p (base:buffer-mode buffer))
       (or (buffer-file buffer)
           (let ((name (ignore-errors (utils:name buffer))))
             (and (stringp name)
                  (plusp (length name))
                  (not (char= (char name 0) #\*)))))))

(defun show-buffer (buffer &optional (frame eikonal.clim:*application-frame*) (pane nil)
                              &key (refresh t))
  "让 PANE（默认当前窗格）显示 BUFFER，也就是切到这个缓冲区。

ATTACH-VIEW 会把新 view 登记进 (BASE:VIEWS FRAME)，所以「挂过窗格的缓冲区」就是
「能出现在 frame:buffers 里的缓冲区」。每个缓冲区自己的光标和文本在缓冲区里（不由
view 保存），view 只是显示状态，所以这里可以给它换 view。

**优先复用**那个缓冲区自己的、现在没挂在窗格上的 view（HIDDEN-VIEW-OF）：这样
「一个缓冲区一个 view」才成立，frame:buffers 的顺序也才稳定（每次新建再推到最前面的话，
切一次缓冲区那个缓冲区就跳到最前面）。没有可复用的才新建。

注意**不要**动别的窗格的 view：一个缓冲区可以在多个窗格里各有一个 view（窗口分区就是
这样）。以前这里会先把该缓冲区的 view 全摘掉，多窗格时等于把另一个窗格正在显示的那个
view 拆了——那个窗格随即变白（而且它还被从 frame:windows 里摘掉）。"
  ;; **用 EDITOR-WINDOW 而不是 PRESENT-WINDOW**：字交给聊天输入框时，后者指的是输入框
  ;; （见 GUI.LISP），照着它切缓冲区就把编辑器那块缓冲区塞进面板底下那个框里了。
  ;; 再退一步用第一块活着的 text-pane：布局早期 present-window 可能是 NIL。
  (let ((pane (or pane
                  (editor-window frame)
                  (find-if (lambda (w) (typep w 'eikonal.editor.base:text-pane))
                           (frame:windows frame)))))
    (when (null pane)
      (return-from show-buffer nil))
    ;; 当前窗格是 document surface（主编辑区已经 surface 化）时：不换窗格，换 session ——
    ;; 只读缓冲区（帮助/包列表/dired）用只读 session，其余用可编辑 session。
    ;; 已经在 line view 时再 show 同一个缓冲区：留在 line view（auto 关掉之后用户
    ;; 明确要求「就在源码里看」），不要因为一次 show 又切回可编辑。
    (when (and (eikonal.editor.base::frame-main-surface-line-view-p frame)
               (let ((line-session
                       (ignore-errors
                         (eikonal.editor.base:document-surface-session
                          (eikonal.editor.base::frame-main-surface-pane frame)))))
                 (and line-session
                      (eq (eikonal.base:session-document line-session) buffer))))
      (note-buffer-shown buffer frame)
      (return-from show-buffer buffer))
    (when (and (typep pane 'document-surface-pane)
               (eq pane (eikonal.editor.base::main-surface-current-pane frame)))
      (let ((session (eikonal.editor.base::main-surface-show-buffer frame buffer)))
        (when session
          (note-buffer-shown buffer frame)
          (when refresh
            (refresh-chat-panel frame))
          (ignore-errors (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
          (return-from show-buffer buffer))))
    ;; 其他 surface（document 窗口等）还是先回 line view：视图路径只认 text-pane。
    (when (typep pane 'document-surface-pane)
      (return-main-document-surface frame :keep-auto t)
      (setf pane (editor-window frame))
      (when (null pane)
        (return-from show-buffer nil)))
    (unless (eq (buffer-of-pane pane) buffer)
      ;; 一次换掉（:REPLACE），中间不留 +TEXTUAL-VIEW+ 的空档。没有可复用的就按缓冲区
      ;; 的**模式**建（见 MAKE-VIEW-FOR-BUFFER）——模式决定用哪个视图显示。
      (attach-view pane
                   (or (hidden-view-of buffer frame)
                       (make-view-for-buffer buffer))
                   :replace t))
    ;; 「最近用过的另一块」记在这里（`C-x b` 空输入的默认值，见 OTHER-BUFFER）：
    ;; 切缓冲区、C-TAB、打开文件、关缓冲区后的替换走的都是这条路。
    (note-buffer-shown buffer frame)
    ;; 右侧聊天面板跟着换成这个缓冲区的会话（见 chat.lisp）。
    (when refresh
      (refresh-chat-panel frame))
    ;; 走框架自己的重绘路（UPDATE-VIEW）：文本窗格是 :DISPLAY-TIME NIL，
    ;; REDISPLAY-FRAME-PANES 不看它们，而只派发 REPAINT-SHEET 也不会更新分析器——
    ;; 新挂上的 view 的分析器还是空的，于是切过去一片空白。
    ;; 同上：UPDATE-VIEW 要的是 clim-view 本身，不是解出来的语法 view。
    ;; 长 transcript 的 lazy 布局只看可视行；先把旧窗格的滚动位置归零，否则
    ;; UPDATE-VIEW 会为了「现在停在第 2 万行」把前面所有行重量一遍。
    (when refresh
      (when (base:buffer-lazy-layout-p buffer)
        (ignore-errors (eikonal.clim:scroll-extent pane 0 0)))
      (update-view pane (eikonal.clim:stream-default-view pane)))
    ;; Phase F：txt/md 默认走 document surface；line view 回退过（auto 置 NIL）就留在
    ;; line view，直到用户再 C-x C-v。frame 还没 run 时不动（pane/frame 布局未就绪）。
    (when (and (typep frame 'eikonal)
               (frame-main-surface-auto-p frame)
               (eq (ignore-errors (eikonal.clim:frame-state frame)) :enabled)
               (auto-surface-buffer-p buffer))
      (ignore-errors (open-main-document-surface frame)))
    pane))

(defun close-buffer (buffer &optional (frame eikonal.clim:*application-frame*)
                              &key (refresh-replacement t))
  "关掉 BUFFER；关的是当前那个就切到剩下的第一个。

**一个缓冲区可以不止一个 view**：窗口分区（C-M-3 / C-M-2）会给同一块缓冲区在两个窗格里
各造一个 view（见 SPLIT-WINDOW）。原来只 FIND 第一个来摘，另一个还挂在 `BASE:VIEWS` 里
撑着这个缓冲区，于是「关缓冲区」点了没反应（缓冲区还在），而那个 view 的窗格也没人管。这里把它们
都摘掉，每个曾经显示它的窗格再各自换显示别的缓冲区 —— 不换的话窗格会停在一块已经不在
`BASE:VIEWS` 里的缓冲区上：既不是可切换的缓冲区，也编辑不到。

**聊天输入框那个 view 不算「别的可切换缓冲区」**：它也在 `BASE:VIEWS` 里（挂面板时 ATTACH-VIEW
推进去的），可 `FRAME:BUFFERS` 把它滤掉了。判「这是不是最后一个可切换缓冲区」时若把它算作
remaining，最后一个真缓冲区就会被关掉（实测：关完之后缓冲区表空了）；它也不能当替换目标。
所以判据只用能当缓冲区的 view，但改 `BASE:VIEWS` 时仍保留它。"
  (when (eq buffer (frame-chat-input-buffer frame))
    (mini:display-message "那块是聊天输入框，不是普通缓冲区。")
    (return-from close-buffer nil))
  ;; 关掉的那块从「最近用过」里也摘掉：历史里留着已经不在的缓冲区只是让 OTHER-BUFFER
  ;; 多绕一次弯（它本来也会跳过不在的），但早摘早干净。
  (setf (frame-buffer-history frame)
        (remove buffer (frame-buffer-history frame) :test #'eq)
        ;; T8d：显示过的缓冲区表也要摘掉——否则帮助页关掉后
        ;; FIND-HELP-BUFFER 仍能找到它，帮助布局的观察器就不肯还原。
        (frame-buffer-order frame)
        (remove buffer (frame-buffer-order frame) :test #'eq))
  (let* ((views (base:views frame))
         (buffer-of (lambda (view) (base:buffer (base:analyzer view))))
         (input-buffer (frame-chat-input-buffer frame))
         (doomed (remove-if-not (lambda (view) (eq buffer (funcall buffer-of view)))
                                views))
         (kept (remove-if (lambda (view) (eq buffer (funcall buffer-of view)))
                          views))
         ;; 能当缓冲区的那些：把聊天输入框那个 view 排掉。
         (tab-kept (remove-if (lambda (view)
                                (eq input-buffer (funcall buffer-of view)))
                              kept)))
    (unless tab-kept
      (mini:display-message "最后一个缓冲区不能关：先 New buffer 开一个。")
      (return-from close-buffer))
    ;; **先记住窗格，再动手摘**：HIDE-VIEW 会把那个 view 的 window 清掉，而
    ;; FRAME:WINDOWS 只看有 window 的 view。
    (let ((panes (remove nil (mapcar #'base:window doomed)))
          (remaining-buffers (mapcar buffer-of tab-kept)))
      (setf (base:views frame) kept)
      (dolist (view doomed) (ignore-errors (base:hide-view view)))
      ;; 关掉的那些 view 原来占的窗格，各自换成剩下的第一个缓冲区。没有占着窗格的
      ;; （缓冲区本来就没显示）就退回编辑器那一块 —— 用 EDITOR-WINDOW 而不是
      ;; PRESENT-WINDOW：字在聊天输入框里时后者指的是那块输入窗格，拿它当替换目标会
      ;; 把面板底下的输入框换成普通缓冲区。
      (let ((replacement (first remaining-buffers)))
        (dolist (pane (or panes (list (editor-window frame))))
          (when (and pane
                     (typep pane 'eikonal.editor.base:text-pane)
                     (not (eq pane (frame-chat-input frame)))
                     (not (member (buffer-of-pane pane) remaining-buffers :test #'eq)))
            (show-buffer replacement frame pane
                         :refresh refresh-replacement))))
      ;; 缓冲区真的摘掉了才跑关闭钩子：扩展在这里释放挂在它上面的观察者/缓存。
      ;; 钩子报错只报消息 —— 已经关掉的缓冲区不能因此半途复活。
      (handler-case
          (base:run-hook-for-buffer base:buffer-closed-hook buffer
                                    (ignore-errors (buffer-file buffer)))
        (error (condition)
          (mini:display-message "关闭钩子出错：~a" condition))))))

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(eikonal.editor.base:define-command (com-switch-to-buffer :name "Switch buffer"
                                           :command-table eikonal)
    ((buffer 'buffer :prompt "buffer"))
  "切到这个缓冲区（`C-x b` 走的就是它）。"
  (show-buffer buffer))

(eikonal.editor.base:define-command (com-new-buffer :name "New buffer" :command-table eikonal) ()
  "开一个新缓冲区，并切过去。

名字走 MAKE-NEW-BUFFER（不重复）：默认名字都是 \"*scratch*\" 的话，第二个就会和第一个
重名，而菜单表是按名字建条的 —— 重名会让菜单刷新抛 COMMAND-ALREADY-PRESENT（见
UNIQUE-BUFFER-NAME）。"
  (show-buffer (make-new-buffer)))

(eikonal.editor.base:define-command (com-close-buffer :name "Close buffer"
                                       :command-table eikonal) ()
  "关掉当前缓冲区。"
  (close-buffer (frame:current-buffer)))

(eikonal.editor.base:define-command (com-next-buffer :name "Next buffer" :command-table eikonal)
    ((count 'integer :default 1 :prompt "count"))
  "往后（COUNT 个）切缓冲区，绕回开头；COUNT 为负就往前。"
  (let* ((frame eikonal.clim:*application-frame*)
         (buffers (frame:buffers frame))
         (at (or (position (frame:current-buffer) buffers) 0)))
    (when buffers
      (show-buffer (nth (mod (+ at count) (length buffers)) buffers)))))

;;; C-TAB / C-S-TAB 换个缓冲区；C-M-N / C-M-W 开/关（C-T/C-W 已经是转置和 kill-region）
(bind-key 'global-table '(:tab :control) 'com-next-buffer 1)
(bind-key 'global-table '(:tab :control :shift) 'com-next-buffer -1)
(bind-key 'global-table '(#\n :control :meta) 'com-new-buffer)
(bind-key 'global-table '(#\w :control :meta) 'com-close-buffer)
