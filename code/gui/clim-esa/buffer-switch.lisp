;;; 缓冲区切换：一个缓冲区背后是一份 session/view state；切缓冲区就是换主窗格的
;;; session，所以每个缓冲区的光标、模式、undo 各留各的（T8d 起没有语法 view 层）。
;;;
;;; 菜单栏在 2026-10-22 换成了 AI 状态栏（GUI.LISP 的 (:MENU-BAR NIL)），所以菜单表、
;;; 菜单刷新与 0.2 秒的菜单栏初始化定时器一并删除。这里只负责打开/切页/关闭的底层
;;; 入口；用户命令是 C-x b（标签切换，见 buffers.lisp）、C-M-N 新建标签、C-M-W 关闭标签、
;;; C-x C-f / C-M-O 打开。TB1 的标签模型与可视标签条分别在 TABS.LISP / TAB-BAR.LISP。
;;;
;;; eikonal.clim.esa.frame:buffers 现在主要按 FRAME-TABS 的 buffer 投影回答，并在后面
;;; 接上不是标签的辅助 buffer；不再有「一个缓冲区一个 view」的全局视图表。
(cl:in-package #:eikonal.editor.base)

;;; 切缓冲区时右侧聊天面板要跟着换成这个缓冲区的会话（REFRESH-CHAT-PANEL，定义在
;;; CHAT.LISP —— 那个文件在本文件之后加载）。提前把名字告诉编译器，免得编到 SHOW-BUFFER
;;; 时报「这个函数没定义」。


;;; frame 真正启用后：接聊天面板、排 AI 状态栏的下一拍、启动自动保存。
;;;
;;; **只能有一个 `:after` 方法**：CLOS 里 qualifier + specializer 相同的 `defmethod`
;;; 是**替换**，不是追加。以前 buffer-switch / ai-status-bar / autosave 各写了一个
;;; `(:after ((frame eikonal)))`，最后加载的（autosave）把前两个覆盖掉，启动时
;;; FRAME-CHAT-SESSION 一直是 NIL —— 聊天面板没有会话，自然没有历史、也发不出去。
;;; 三个动作现在收在这一个方法里（CHAT/STATUS 的函数在本文件之后加载，所以文件头有
;;; ftype 声明）。
(defmethod eikonal.clim:enable-frame :after ((frame eikonal))
  (%chat-call "REFRESH-CHAT-PANEL" frame)
  (with-noted-errors () (schedule-ai-status-tick frame))
  (with-noted-errors () (autosave-enable frame))
  ;; 盘上被外部改写的打开中页面自动重读（定义在 document-editor-commands.lisp）。
  (with-noted-errors () (eikonal.editor.surface:schedule-document-watch-tick frame)))

;;; ---------------------------------------------------------------------------
;;; 切、开、关
;;; ---------------------------------------------------------------------------

(defun buffer-of-pane (pane)
  "窗格现在显示哪个缓冲区，没有就 NIL。

document surface 窗格的正文在 session 里；buffer backend 时 session 的 document 就是
那块缓冲区，所以它也能回答「这块窗格显示哪个缓冲区」。
"
  (cond
    ((typep pane 'eikonal.editor.surface:document-surface-pane)
     (let ((document (eikonal.editor.surface:document-surface-document pane)))
       (and (typep document 'base:buffer) document)))
    (t nil)))

(defmethod eikonal.clim.esa.frame:present-buffer ((frame eikonal))
  "当前**正在编辑的**缓冲区：当前窗格上显示的那个。

ESCLADOS 的默认方法（frame-mixin.lisp）是 `(FIRST (BUFFERS FRAME))`，和「窗格上正在
显示哪个」没有关系。T8d 之前切缓冲区只换窗格上的视图，而那张 view 表的顺序不动，于是
默认方法永远返回同一个缓冲区，画面上就是「切到别的缓冲区，模式行里的名字也不动」。
这条 bug 是顶部标签栏还在时实测出来的（当时的 probe-tab-click.lisp）：一路切过去，
窗格从 *scratch* → iso-a → iso-b → four → …，而模式行一直是 *scratch*。

改成按当前窗格来答，几处就都对了：模式行的名字（DISPLAY-INFO）、关标签关的是哪个、
切下一个标签从哪儿数起，以及 M-X Set mode 作用到哪个缓冲区（COM-SET-MODE）。

当前窗格用 PRESENT-WINDOW —— M-X 的窗口命令（SPLIT-WINDOW / DELETE-OTHER-WINDOWS）
用的也是它，所以三处指的是同一个窗格。布局早期窗格可能还没建好（那时 PRESENT-WINDOW
是 NIL），就退回默认方法的第一个缓冲区。"
  (or (let ((pane (eikonal.clim.esa.frame:present-window frame)))
        (and pane (buffer-of-pane pane)))
      (first (eikonal.clim.esa.frame:buffers frame))))

(defun unique-buffer-name (frame base-name)
  "在 FRAME 的缓冲区里没被占用的名字：BASE-NAME 空着就用它，占了就 BASE-NAME<2>、<3>…

**为什么需要它**：`C-x b` 按名字找标签，两个同名页面会让切换和补全指向含糊；
ESCLADOS 给每个新页面的默认名字都是 "*scratch*"，所以「连开两次 New tab」本来
就会撞上。加尖括号后缀是 Emacs 的习惯 —— mode line 上一眼也认得出来那是两个不同的
缓冲区 ✓。

FRAME 为 NIL（比如还没建好）时就当没有占用，直接用 BASE-NAME。"
  (let ((taken (and frame
                    (loop for buffer in (eikonal.clim.esa.frame:buffers frame)
                          for name = (with-noted-errors () (eikonal.clim.esa.utils:name buffer))
                          when (stringp name) collect name))))
    (if (not (member base-name taken :test #'string=))
        base-name
        (loop for n from 2
              for candidate = (format nil "~a<~a>" base-name n)
              unless (member candidate taken :test #'string=)
                return candidate))))

(defun make-new-buffer (&optional (frame eikonal.clim:*application-frame*)
                        (base-name "*scratch*"))
  "新建一个空缓冲区，名字在 FRAME 里不重复（见 UNIQUE-BUFFER-NAME）。

默认 scratch 是 **eikon 格式**（`MAKE-SCRATCH-BUFFER` 把外部表示记成 `:DOCUMENT`）：
盘上还没有后缀可问，但内容就是 document 节点树，存成 `.eikon` 时对象原样带走。
**模式跟着格式走**（`DEFAULT-SCRATCH-MODE`）：eikon 包在就是 `eikon-mode`，否则
`text-mode` —— 写进 `BUFFER-MODE`，info 行与 session 读到的是同一个。
"
  (let ((buffer (base:make-scratch-buffer :mode (default-scratch-mode))))
    (setf (eikonal.clim.esa.utils:name buffer) (unique-buffer-name frame base-name))
    buffer))

(defun note-buffer-shown (buffer frame)
  "SHOW-BUFFER 每显示一次就记标签历史，并把不是标签的辅助 buffer 记进顺序表。"
  (when (and buffer frame)
    ;; TB1：正常 buffer 页面由标签表记顺序；BUFFER-ORDER 只留不是标签的辅助
    ;; buffer（临时清单、聊天投影等），不再是第二份标签顺序表。
    (unless (or (eq buffer (frame-chat-input-buffer frame))
                (and (fboundp 'tab-for-page)
                     (funcall (symbol-function 'tab-for-page) buffer frame))
                (member buffer (frame-buffer-order frame) :test #'eq))
      (setf (frame-buffer-order frame)
            (append (frame-buffer-order frame) (list buffer)))))
  ;; TB1：页面切换同时进标签历史；临时页没有标签，NOTE-TAB-FOR-PAGE 自己跳过。
  (when (and buffer frame (fboundp 'note-tab-for-page))
    (funcall (symbol-function 'note-tab-for-page) buffer frame))
  buffer)

(defun auto-surface-buffer-p (buffer)
  "是否让 SHOW-BUFFER 默认把 BUFFER 切到 document surface。

有文件的 txt/md 一律；没文件的只有**普通命名**的用户缓冲区（名字不以 * 开头），
帮助、聊天、包列表这些内部缓冲区保持 line view。
"
  (and (eikonal.editor.surface:document-main-mode-p (base:buffer-mode buffer))
       (or (buffer-file buffer)
           (let ((name (with-noted-errors () (eikonal.clim.esa.utils:name buffer))))
             (and (stringp name)
                  (plusp (length name))
                  (not (char= (char name 0) #\*)))))))

(defun show-buffer (buffer &optional (frame eikonal.clim:*application-frame*) (pane nil)
                              (refresh t))
  "让 PANE（默认 EDITOR-WINDOW）显示 BUFFER，也就是切到这个缓冲区。

主编辑区是一块 document surface（T8d），所以切缓冲区就是给这块窗格换 session：
只读缓冲区（帮助/包列表/dired）用只读 session，其余用可编辑 session。光标/选区在
session 的 view-state 里，正文仍在缓冲区；不再有 per-buffer 的 view 对象。

已经在 line view 且正显示 BUFFER 时留在 line view（用户明确要求看源码，不因为一次
SHOW 又切回 surface）。其他 document 窗格先回 line view 再换 session。

最近用过的标签由 NOTE-BUFFER-SHOWN 记进 TAB-HISTORY；正常 buffer 标签的顺序由
FRAME-TABS 决定，FRAME-BUFFER-ORDER 只留不是标签的辅助 buffer。"
  ;; **用 EDITOR-WINDOW 而不是 PRESENT-WINDOW**：字交给聊天输入框时，后者指的是输入框
  ;; （见 GUI.LISP），照着它切缓冲区就把编辑器那块缓冲区塞进面板底下那个框里了。
  ;; 布局早期 PRESENT-WINDOW 可能是 NIL，EDITOR-WINDOW 是更稳的入口。
  (let ((pane (or pane (editor-window frame))))
    (when (null pane)
      (return-from show-buffer nil))
    ;; 离开当前页面前的窗格视图快照。临时页/辅助页没有标签，记快照时自己是 NIL。
    (when (fboundp 'remember-tab-view)
      (funcall (symbol-function 'remember-tab-view) frame pane))
    ;; 当前窗格是 document surface（主编辑区已经 surface 化）时：不换窗格，换 session ——
    ;; 只读缓冲区（帮助/包列表/dired）用只读 session，其余用可编辑 session。
    ;; 已经在 line view 时再 show 同一个缓冲区：留在 line view（auto 关掉之后用户
    ;; 明确要求「就在源码里看」），不要因为一次 show 又切回可编辑。
    (when (and (frame-main-surface-line-view-p frame)
               (let ((line-session
                       (with-noted-errors ()
                         (eikonal.editor.base:document-surface-session
                          (frame-main-surface-pane frame)))))
                 (and line-session
                      (eq (base:session-document line-session) buffer))))
      (note-buffer-shown buffer frame)
      (return-from show-buffer buffer))
    (when (and (typep pane 'eikonal.editor.surface:document-surface-pane)
               (eq pane (eikonal.editor.surface:main-surface-current-pane frame)))
      (let ((session (eikonal.editor.surface:main-surface-show-buffer frame buffer)))
        (when session
          (when (fboundp 'restore-tab-view-in-pane)
            (funcall (symbol-function 'restore-tab-view-in-pane) frame pane))
          (note-buffer-shown buffer frame)
          (when refresh
            (%chat-call "REFRESH-CHAT-PANEL" frame))
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
          (when (fboundp 'refresh-tab-bar)
            (funcall (symbol-function 'refresh-tab-bar) frame))
          (return-from show-buffer buffer))))
    ;; 其他 surface（document 窗口等）先回 line view：那层只读 session 是逃生口。
    (when (typep pane 'eikonal.editor.surface:document-surface-pane)
      (eikonal.editor.surface:return-main-document-surface frame t)
      (setf pane (editor-window frame))
      (when (null pane)
        (return-from show-buffer nil)))
    ;; T8d-3：文本窗格 + 语法视图这一层已删除；剩下的窗格都应该是 surface。
    (unless (typep pane 'eikonal.editor.surface:document-surface-pane)
      (display-message "这块窗格不能显示缓冲区（只支持 document surface）")
      (return-from show-buffer nil))
    ;; 旧辅助 MRU 记在这里；标签的最近使用另由 NOTE-BUFFER-SHOWN 写 TAB-HISTORY。
    ;; 切标签、打开文件、关标签后的替换都继续经过这个显示入口。
    (note-buffer-shown buffer frame)
    ;; 右侧聊天面板跟着换成这个缓冲区的会话（见 chat.lisp）。
    (when refresh
      (%chat-call "REFRESH-CHAT-PANEL" frame))
    (when refresh
      (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
    ;; Phase F：txt/md 默认走 document surface；line view 回退过（auto 置 NIL）就留在
    ;; line view，直到用户再 C-x C-v。frame 还没 run 时不动（pane/frame 布局未就绪）。
    (when (and (typep frame 'eikonal)
               (frame-main-surface-auto-p frame)
               (eq (with-noted-errors () (eikonal.clim:frame-state frame)) :enabled)
               (auto-surface-buffer-p buffer))
      (with-noted-errors () (eikonal.editor.surface:open-main-document-surface frame)))
    (when (fboundp 'refresh-tab-bar)
      (funcall (symbol-function 'refresh-tab-bar) frame))
    pane))



(defvar *confirm-kill-modified-buffer* t
  "关缓冲区/退 frame 前，modified 的缓冲区要不要先问一句。审计可绑 NIL 旁路。")

(defvar *kill-modified-buffer-answerer* nil
  "测试注入：收 BUFFER，返回 :SAVE / :DISCARD / :CANCEL（NIL 等同 CANCEL）。
默认 NIL 时弹 CLIM 菜单。")

(defun ask-kill-modified-buffer (buffer frame)
  "问一个 modified 缓冲区怎么处理；返回 :SAVE / :DISCARD / :CANCEL。"
  (or (and *kill-modified-buffer-answerer*
           (funcall *kill-modified-buffer-answerer* buffer))
      (eikonal.clim:menu-choose
       '(("Save" :value :save)
         ("Discard" :value :discard)
         ("Cancel" :value :cancel))
       :associated-window (and frame
                               (eikonal.clim:frame-top-level-sheet frame))
       :label (format nil "~a has unsaved changes"
                      (or (with-noted-errors () (eikonal.clim.esa.utils:name buffer)) "buffer"))
       :default-item :cancel)
      :cancel))

(defun confirm-kill-modified-buffer (buffer frame)
  "关 BUFFER 前的确认；返回 T 表示可以继续关，NIL 表示取消。

只读/未修改的缓冲区不问。:SAVE 走 SAVE-BUFFER-FILE；它返回 NIL（例如另存取消）
也当取消关闭，避免「以为存了其实没存」。"
  (cond
    ((or (not *confirm-kill-modified-buffer*)
         (base:buffer-read-only-p buffer)
         (not (with-noted-errors () (base:buffer-modified-p buffer))))
     t)
    (t
     (case (ask-kill-modified-buffer buffer frame)
       (:save (not (null (save-buffer-file buffer frame))))
       (:discard t)
       (t nil)))))

(defun close-buffer (buffer &optional (frame eikonal.clim:*application-frame*)
                              (refresh-replacement t) replacement (confirm nil))
  "关掉 BUFFER；显示它的窗格换到 REPLACEMENT，否则切到剩下的第一个。

REPLACEMENT 指定替换缓冲区（帮助页关掉时用它回到打开帮助前那一页）；只有它仍在
FRAME 的缓冲区表里才采用，否则退回剩下的第一个。

缓冲区表来自 FRAME:BUFFERS（TB1 的标签 buffer 投影 + 非标签辅助 buffer）。每个正在
显示 BUFFER 的 document surface 窗格都换成替换缓冲区；不换的话窗格会停在一块已经被
摘掉的缓冲区上，既切不到也编辑不到。

**聊天输入框那块不算「可切换缓冲区」**：它在 FRAME:BUFFERS 里被滤掉，也不能当替换
目标；判「是不是最后一个可切换缓冲区」时把它算作 remaining，最后一个真缓冲区就会被
关掉（实测：关完之后缓冲区表空了）。

**先确认有替换目标再摘缓冲区**：以前先 REMOVE 历史/顺序再检查 remaining，最后一块
关不掉时已经把自己从 FRAME:BUFFERS 摘掉了，窗格却还显示它 —— 后续 FIND-HELP-BUFFER
找不到、重画就成空白页。现在检查失败时什么都不改。

**CONFIRM 是用户关闭动作才打开的**：`C-M-W` 传 T；包/帮助/菜单在提交完自己的修改后
关缓冲区是程序化收尾，不该弹 Save/Discard/Cancel（2026-11-14 ebib UI 审计因此挂住）。"
  (when (eq buffer (frame-chat-input-buffer frame))
    (display-message "那块是聊天输入框，不是普通缓冲区。")
    (return-from close-buffer nil))
  ;; TB1：能对上标签的 buffer 走统一的标签关闭（同时清标签表、视图快照，必要时
  ;; 用替换页接替）。只有临时窗口自己那块一次性缓冲区仍走下面的旧关闭路径。
  (when (and (typep frame 'eikonal)
             (fboundp 'tab-for-page)
             (fboundp 'close-tab-entry))
    (let ((tab (funcall (symbol-function 'tab-for-page) buffer frame)))
      (when tab
        (return-from close-buffer
          (funcall (symbol-function 'close-tab-entry)
                   tab frame
                   :confirm confirm
                   :replacement-page replacement)))))
  (let* ((input-buffer (frame-chat-input-buffer frame))
         (remaining-buffers
           (remove-if (lambda (b) (or (eq b buffer) (eq b input-buffer)))
                      (eikonal.clim.esa.frame:buffers frame)))
         (replacement-buffer
           (or (and (typep replacement 'base:buffer)
                    (not (eq replacement buffer))
                    (member replacement remaining-buffers :test #'eq)
                    replacement)
               (first remaining-buffers))))
    (unless replacement-buffer
      (display-message "最后一个缓冲区不能关：先 New tab 开一个。")
      (return-from close-buffer))
    (when (and confirm
               (not (confirm-kill-modified-buffer buffer frame)))
      (return-from close-buffer nil))
    ;; 有替换目标才把被关的缓冲区从辅助顺序里摘掉——否则帮助页关掉后
    ;; FIND-HELP-BUFFER 仍能找到它，帮助布局的观察器就不肯还原。
    (setf (frame-buffer-order frame)
          (remove buffer (frame-buffer-order frame) :test #'eq))
    ;; 显示着被关缓冲区的窗格，各自换成替换缓冲区。
    (dolist (pane (eikonal.clim.esa.frame:windows frame))
      (when (and (typep pane 'eikonal.editor.surface:document-surface-pane)
                 (not (eq pane (frame-chat-input frame)))
                 (eq (buffer-of-pane pane) buffer))
        (show-buffer replacement-buffer frame pane
                     refresh-replacement)))
    ;; 缓冲区真的摘掉了才跑关闭钩子：扩展在这里释放挂在它上面的观察者/缓存。
    ;; 钩子报错只报消息 —— 已经关掉的缓冲区不能因此半途复活。
    (handler-case
        (base:run-hook-for-buffer base:buffer-closed-hook buffer
                                  (with-noted-errors () (buffer-file buffer)))
      (error (condition)
        (display-message "关闭钩子出错：~a" condition)))))

;;; C-x ←/→：焦点在聊天（输入框/对话区）时切对话，在编辑区时切缓冲区。
;;; Emacs 的 C-x <left>/<right> 是 previous/next-buffer；这里把它扩成「切当前这一侧
;;; 的标签」——聊天侧切会话，编辑侧切标签，不用记两套键。
(eikonal.editor.base:define-internal-command (com-cycle-tab
                                              :name "Cycle tab or conversation"
                                              :command-table global-table)
    ((direction 'integer :default 1))
  "C-x ←/→：按当前焦点切对话或缓冲区。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'eikonal)
      (if (eq (eikonal.editor.surface:focus-target-kind (eikonal.editor.surface:focus-target frame)) :editor)
          ;; TABS.LISP 在本文件之后装载；运行时才调用。
          (funcall (symbol-function 'tab-step) direction)
          ;; CYCLE-CHAT-SESSION 在 EIKONAL.EDITOR.CHAT（本文件先加载）；按名找。
          (%chat-call "CYCLE-CHAT-SESSION" direction)))))

(bind-key 'global-table '((#\x :control) (:left)) 'com-cycle-tab -1)
(bind-key 'global-table '((#\x :control) (:right)) 'com-cycle-tab 1)
