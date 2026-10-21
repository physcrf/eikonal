;;; 缓冲区切换与「Buffers」菜单表：每个缓冲区背后是一个 view（见 gui.lisp 的
;;; ATTACH-VIEW），切缓冲区就是把文本窗格的 view 换掉，所以每个缓冲区的光标位置、
;;; 语法分析状态、undo 都是各留各的。
;;;
;;; 文件名来自它曾经提供的窗口顶部**浏览器式标签栏** —— 那条标签栏已经去掉：缓冲区名
;;; 改由底部 info 那条 mode line 承担（Emacs 惯例，见 GUI.LISP 的 DISPLAY-INFO），
;;; 窗格类与绘制/点击那套（TAB-BAR-PANE / DISPLAY-TAB-BAR / TAB-REGIONS /
;;; HANDLE-EVENT）也一并没有了。切缓冲区现在走 C-x b（TAB 补全，见 buffers.lisp）、
;;; C-M-N 新建、C-M-W 关闭、C-x C-f / C-M-O 打开。
;;;
;;; frame:buffers 从 (base:views frame) 来，所以「有哪些缓冲区」就是「有哪些 view」；
;;; 反过来，「一个缓冲区一个 view」这条不变量必须守住，否则关缓冲区会关错（见
;;; HIDDEN-VIEW-OF 的注释）。
(cl:in-package #:eikonal.editor.base)

;;; 切缓冲区时右侧聊天面板要跟着换成这个缓冲区的会话（REFRESH-CHAT-PANEL，定义在
;;; CHAT.LISP —— 那个文件在本文件之后加载）。提前把名字告诉编译器，免得编到 SHOW-BUFFER
;;; 时报「这个函数没定义」。
(declaim (ftype (function (t) t) refresh-chat-panel))

;;; ---------------------------------------------------------------------------
;;; 「Buffers」菜单表
;;;
;;; 每个缓冲区一项：菜单项不能带命令参数，所以用 :ACTION 项把 buffer 和 frame 闭包
;;; 进去（CLIM 调用它时给 (item stream)，都忽略）。
;;;
;;; **菜单栏**：frame 现在显式 `(:menu-bar buffer-menu)`，所以它从启动就由这张表建条，
;;; 不用 CLIM 默认 T 的 EIKONAL 表（那张表的菜单项是 GENSYM，会画出 G277/G278，而且
;;; 要等第一条命令才长出来）。REFRESH-BUFFER-MENU 仍在 ENABLE-FRAME 与一个一次性事件里
;;; 刷新，只负责把缓冲区子菜单填成当前列表。这张表还单独记了一份「有哪些缓冲区、按名字」
;;; —— 关缓冲区时 `unique-buffer-name` 的不重名约定、以及无窗审计都读它。

;; 「Buffers」子菜单的表：项由 REFRESH-BUFFER-MENU 填（DEFINE-COMMAND-TABLE 不收
;; 文档字符串，参数只能成对出现）。
(eikonal.clim:define-command-table buffers-table)

(eikonal.clim:define-command-table buffer-menu
  :inherit-from (eikonal)
  ;; 不继承 eikonal 那张表的菜单项：它们是内部命令表生成的 GENSYM 名字（实测顶栏会画出
  ;; 「G277」「G278」两个条目），Rebuild 时又清不掉（CLEAR-MENU 只清自己的）。
  :inherit-menu nil
  :menu (("Buffers" :menu buffers-table)
         ("New buffer" :command com-new-buffer)
         ("Close buffer" :command com-close-buffer)))

(defun clear-menu (table)
  "把命令表 TABLE **自己的**菜单项全删掉（不碰继承来的）。

先收集再删：`MAP-OVER-COMMAND-TABLE-MENU-ITEMS` 是边映射边读那张表，在回调里删就等于
改正在遍历的列表 ✗。`:INHERITED NIL` 也是必须的 ✗ —— 默认会把 `INHERIT-FROM` 那些表
里的项一起列出来 ✗，删它们等于删到别的表上 ✗（这两张表都没开 `INHERIT-MENU` ✓，但
别指望这个）。分隔条的名字是 NIL，跳过去 ✓。"
  (let ((names '()))
    (eikonal.clim:map-over-command-table-menu-items
     (lambda (name keystroke item)
       (declare (ignore keystroke item))
       (when name (push name names)))
     table :inherited nil)
    (dolist (name names)
      (eikonal.clim:remove-menu-item-from-command-table table name :errorp nil))))

(defun refresh-buffer-menu (&optional (frame eikonal.clim:*application-frame*))
  "让「Buffers」菜单表反映 FRAME 当前的缓冲区。

每个缓冲区是「Buffers」**子菜单**里的一项。顶部那条标签栏已经不是入口了；菜单栏本身
其实还在（见上面那段说明），这个函数同时把它刷新。`BAR` 那张表的顶层条目也照旧铺着。
这张表还顺带把「有哪些缓冲区、按名字」单独记了一份 —— `unique-buffer-name` 的不重名
约定与无窗审计都读它。

**为什么用 :ACTION 而不是 :COMMAND/:FUNCTION**：菜单栏的叶子条目在**构造时**就把激活
状态写死进槽里 ✗（`make-menu-button-from-menu-item` 里的
`:active (command-enabled command-name frame)` ✓），而 `:COMMAND` 条目查的是
**frame 的命令表** ✗ —— 我们的条目挂在 `buffer-menu` 里 ✗，`command-enabled` 因此返回
NIL ✗，条目**一造出来就是未激活** ✗：画成灰字 ✓、**点击被 CLIM 直接忽略** ✗。
（实测：分发日志显示 press/release 都投给了 `MENU-BUTTON-LEAF-PANE` ✗，而它的
`HANDLE-EVENT` 从不执行 ✗，`GADGET-ACTIVE-P` 量出来是 NIL ✗。）
`:ACTION` 条目则固定 `:active t` ✓，激活时 `(funcall value item nil)` ✓ —— 永远可点 ✓。

改完必须**重建菜单栏** ✓（激活状态是构造时写进槽的 ✗，不重建就还是旧的灰字 ✗）；真给
frame 设了 `(:menu-bar nil)` 之后 `FRAME-MENU-BAR-PANE` 是 NIL，这一步会自己跳过。"
  (when frame
    (let ((bar (eikonal.clim:find-command-table 'buffer-menu))
          (sub (eikonal.clim:find-command-table 'buffers-table)))
      ;; **两个表都整个清空再铺** ✓，不是「只删当前缓冲区那些名字」✗ —— 那样**关掉的**
      ;; 缓冲区名字会永远留在菜单里 ✗（实测：子菜单里积着 `*scratch*` / `three` / `two`
      ;; 三个早就没有的缓冲区 ✗）。
      (clear-menu bar)
      (clear-menu sub)
      ;; 顶栏：固定的三条。「Buffers」是子菜单，`:MENU` 的值给命令表名就行。
      (eikonal.clim:add-menu-item-to-command-table bar "Buffers" :menu 'buffers-table)
      ;; 「New buffer」「Close buffer」原来声明成 :COMMAND ✗ —— 同样是灰的、点不动 ✗，
      ;; 一并换成 :ACTION ✓。对象与聊天那两条也一样（「Open object」要参数，交给命令
      ;; 自己的提示去问）。
      ;; **命令要先用 LET 取出来**：菜单项的 :ACTION 是闭包，`dolist` 的变量在标准里
      ;; 只保证有一个绑定、每轮被更新 —— 闭包直接捕获 `pair` 的话，实现一旦共用绑定，
      ;; 这些菜单项就都会执行最后那一条。
      (dolist (pair '(("New buffer" . com-new-buffer)
                      ("Close buffer" . com-close-buffer)
                      ("Find file" . com-find-file)
                      ("Save buffer" . com-save-buffer)
                      ("Write file" . com-write-file)
                      ("Open object" . com-open-object)
                      ("Write chat message" . com-chat-write)))
        (let ((command (cdr pair)))
          (eikonal.clim:add-menu-item-to-command-table
           bar (car pair) :action
           (lambda (item stream)
             (declare (ignore item stream))
             (eikonal.clim:execute-frame-command frame (list command))))))
      ;; 每个缓冲区一项，进「Buffers」子菜单。
      (dolist (buffer (eikonal.esclados.frame:buffers frame))
        (eikonal.clim:add-menu-item-to-command-table
         sub (eikonal.esclados.utils:name buffer) :action
         (lambda (item stream)
           (declare (ignore item stream))
           (show-buffer buffer frame))))
      ;; 重建菜单栏，让条目换成 :ACTION 的改动生效 ✓。
      ;; **但只在菜单栏已经挂载时** ✗：ADOPT-FRAME 阶段它还没挂上 ✗，
      ;; 那时重建会报「Sheet ... is not grafted」✗ 并把 app 打崩 ✗。
      ;; 启动时的那一次由下面的 ENABLE-FRAME 钩子补上 ✓。
      (let ((bar-pane (ignore-errors (eikonal.clim.internals::frame-menu-bar-pane frame))))
        (when (and bar-pane (eikonal.clim:sheet-grafted-p bar-pane))
          (ignore-errors
            (eikonal.clim.internals::update-menu-bar bar-pane frame 'buffer-menu)))))))

;; frame 真正启用（此时窗格树已挂载 ✓）之后再刷一次菜单栏 ✓ —— 启动时那一次
;; ADOPT-FRAME 里的刷新因为菜单栏未挂载而无法重建 ✗，条目会是旧的 :COMMAND 形态 ✗
;; （灰字、点不动）✗。
(defclass chat-menu-bar-init-event (eikonal.clim:timer-event) ())

(defmethod eikonal.clim:handle-event ((sheet eikonal.clim:sheet)
                                      (event chat-menu-bar-init-event))
  "窗口挂上之后把菜单栏建好。

菜单栏是 HMENU-PANE，ENABLE-FRAME 那一刻还没 GRAFT，REFRESH-BUFFER-MENU 会跳过重建；
于是它要等**第一条命令**才长出来，把聊天正文整体顶一下（用户报的「方向键一动显示就变」
里那条 29 像素的位移）。这里排一个 0.2 秒后的一次性事件，让菜单栏在启动时就位。"
  (declare (ignore event))
  (let ((frame (ignore-errors (eikonal.clim:pane-frame sheet))))
    (when (typep frame 'eikonal)
      (refresh-buffer-menu frame))))

(defmethod eikonal.clim:enable-frame :after ((frame eikonal))
  (refresh-buffer-menu frame)
  ;; 等窗口真正 graft 之后再建一次菜单栏（见 CHAT-MENU-BAR-INIT-EVENT）。
  (ignore-errors
    (eikonal.clim.extensions:schedule-event
     (eikonal.clim:frame-top-level-sheet frame)
     (make-instance 'chat-menu-bar-init-event
                    :sheet (eikonal.clim:frame-top-level-sheet frame))
     0.2))
  ;; 面板接上当前缓冲区的那条会话（见 chat.lisp）。CHAT.LISP 在本文件之后加载，
  ;; 所以上面有一句 DECLAIM 先把名字告诉编译器。
  (refresh-chat-panel frame))

;;; ---------------------------------------------------------------------------
;;; 切、开、关
;;; ---------------------------------------------------------------------------

(defun buffer-of-pane (pane)
  "窗格现在显示哪个缓冲区，没有就 NIL。"
  (when (pane-has-attached-view-p pane)
    (base:buffer (base:analyzer (eikonal.view (eikonal.clim:stream-default-view pane))))))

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

**为什么需要它**：菜单表是按**名字**往 BUFFERS-TABLE 里加条目的，两个同名缓冲区会让
`ADD-MENU-ITEM-TO-COMMAND-TABLE` 抛 `COMMAND-ALREADY-PRESENT` ✗ —— 而这类不属于
EIKONAL.ERROR 的错误从命令里逃出去会把窗口冻住（同一机制见 CLOSE-BUFFER-TAB 的注释）。
ESCLADOS 给每个新缓冲区的默认名字都是 \"*scratch*\"，所以「连开两次 New buffer」本来
就会撞上（实测：REPL 直接掉进调试器，frame 里留下两个 *scratch*）。加尖括号后缀是
Emacs 的习惯 —— mode line 上一眼也认得出来那是两个不同的缓冲区 ✓。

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
BASE:VIEWS 就是「标签表」——于是同一个缓冲区攒出好几个 view（旧的只是被 HIDE 掉、
留在表里）。后果是关标签时 `(FIND BUFFER VIEWS)` 可能命中那个**藏着的**重复 view ✗：
标签数不掉 ✗，而窗格挂着的那个 view 被 HIDE 掉 → 窗格还停在**已经关掉的那个**缓冲区上 ✗
（实测：三个标签关掉当前那个，数出来还是三个）。"
  (find-if (lambda (view)
             (and (null (base:window view))
                  (eq (base:buffer (base:analyzer view)) buffer)))
           (base:views frame)))

(defun note-buffer-in-history (buffer history input-buffer)
  "把 BUFFER 记进 HISTORY（最近在前）：去重，顺手摘掉聊天输入框那块缓冲区。

**纯函数**，审计直接验。输入框那块不该进历史 —— 它不是标签页，`C-x b` 的默认值不能
落到它头上。"
  (cons buffer (remove buffer (remove input-buffer history) :test #'eq)))

(defun note-buffer-shown (buffer frame)
  "SHOW-BUFFER 每显示一次就把 BUFFER 挪到 FRAME 缓冲区历史的最前。"
  (when (and buffer frame)
    (setf (frame-buffer-history frame)
          (note-buffer-in-history buffer (frame-buffer-history frame)
                                  (frame-chat-input-buffer frame))))
  buffer)

(defun choose-other-buffer (current buffers history)
  "「另一个缓冲区」：HISTORY（最近在前）里第一个还在 BUFFERS 里、又不是 CURRENT 的；
没有就按标签顺序取 CURRENT 后面那个；再没有就取第一个。

**纯函数**，审计直接验。Emacs 的 other-buffer 是「最近用过的另一块」，我们这张表就是
NOTE-BUFFER-SHOWN 攒的那张；标签顺序只是兜底（历史还没攒起来时）。"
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

(defun show-buffer (buffer &optional (frame eikonal.clim:*application-frame*) (pane nil))
  "让 PANE（默认当前窗格）显示 BUFFER，也就是切到这个标签。

ATTACH-VIEW 会把新 view 登记进 (BASE:VIEWS FRAME)，所以「挂过窗格的缓冲区」就是
「有标签的缓冲区」。每个缓冲区自己的光标和文本在缓冲区里（不由 view 保存），view 只是
显示状态，所以这里可以给它换 view。

**优先复用**那个缓冲区自己的、现在没挂在窗格上的 view（HIDDEN-VIEW-OF）：这样
「一个缓冲区一个标签」才成立，标签顺序也才稳定（frame:buffers 靠 BASE:VIEWS 的顺序，
每次新建再推到最前面的话，切一次缓冲区那个标签就跳到最前面）。没有可复用的才新建。

注意**不要**动别的窗格的 view：一个缓冲区可以在多个窗格里各有一个 view（窗口分区就是
这样）。以前这里会先把该缓冲区的 view 全摘掉，多窗格时等于把另一个窗格正在显示的那个
view 拆了——那个窗格随即变白（而且它还被从 frame:windows 里摘掉）。"
  ;; PRESENT-WINDOW 在**菜单回调**里可能是 NIL ✗（菜单交互期间 frame 的当前窗格没有
  ;; 定下来），那时就会走到 (SETF STREAM-DEFAULT-VIEW NIL) ✗ 报
  ;; NO-APPLICABLE-METHOD ✗（实测：点菜单栏的 Close buffer 直接把 app 打崩 ✗）。
  ;; 所以再退一步，用 frame 里第一块活着的文本窗格 ✓。
  ;;
  ;; **用 EDITOR-WINDOW 而不是 PRESENT-WINDOW**：字交给聊天输入框时，后者指的是输入框
  ;; （见 GUI.LISP），照着它切缓冲区就把编辑器那块缓冲区塞进面板底下那个框里了。
  (let ((pane (or pane
                  (editor-window frame)
                  (find-if (lambda (w) (typep w 'eikonal.editor.base:text-pane))
                           (frame:windows frame)))))
    (when (null pane)
      (return-from show-buffer nil))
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
    (refresh-buffer-menu frame)
    ;; 右侧聊天面板跟着换成这个缓冲区的会话（见 chat.lisp）。
    (refresh-chat-panel frame)
    ;; 走框架自己的重绘路（UPDATE-VIEW）：文本窗格是 :DISPLAY-TIME NIL，
    ;; REDISPLAY-FRAME-PANES 不看它们，而只派发 REPAINT-SHEET 也不会更新分析器——
    ;; 新挂上的 view 的分析器还是空的，于是切过去一片空白。
    ;; 同上：UPDATE-VIEW 要的是 clim-view 本身，不是解出来的语法 view。
    ;; 长 transcript 的 lazy 布局只看可视行；先把旧窗格的滚动位置归零，否则
    ;; UPDATE-VIEW 会为了「现在停在第 2 万行」把前面所有行重量一遍。
    (when (base:buffer-lazy-layout-p buffer)
      (ignore-errors (eikonal.clim:scroll-extent pane 0 0)))
    (update-view pane (eikonal.clim:stream-default-view pane))
    pane))

(defun close-buffer-tab (buffer &optional (frame eikonal.clim:*application-frame*))
  "关掉 BUFFER 的标签；关的是当前那个就切到剩下的第一个。

**一个缓冲区可以不止一个 view**：窗口分区（C-M-3 / C-M-2）会给同一块缓冲区在两个窗格里
各造一个 view（见 SPLIT-WINDOW）。原来只 FIND 第一个来摘，另一个还挂在 `BASE:VIEWS` 里
撑着标签，于是「关标签」点了没反应（标签还在），而那个 view 的窗格也没人管。这里把它们
都摘掉，每个曾经显示它的窗格再各自换显示别的缓冲区 —— 不换的话窗格会停在一块已经不在
`BASE:VIEWS` 里的缓冲区上：既不是标签，也编辑不到。

**聊天输入框那个 view 不算「别的标签」**：它也在 `BASE:VIEWS` 里（挂面板时 ATTACH-VIEW
推进去的），可 `FRAME:BUFFERS` 把它滤掉了。判「这是不是最后一个标签」时若把它算作
remaining，最后一个真标签就会被关掉（实测：关完之后标签表空了）；它也不能当替换目标。
所以判据只用能当标签的 view，但改 `BASE:VIEWS` 时仍保留它。"
  (when (eq buffer (frame-chat-input-buffer frame))
    (mini:display-message "那块是聊天输入框，不是标签页。")
    (return-from close-buffer-tab nil))
  ;; 关掉的那块从「最近用过」里也摘掉：历史里留着已经不在的缓冲区只是让 OTHER-BUFFER
  ;; 多绕一次弯（它本来也会跳过不在的），但早摘早干净。
  (setf (frame-buffer-history frame)
        (remove buffer (frame-buffer-history frame) :test #'eq))
  (let* ((views (base:views frame))
         (buffer-of (lambda (view) (base:buffer (base:analyzer view))))
         (input-buffer (frame-chat-input-buffer frame))
         (doomed (remove-if-not (lambda (view) (eq buffer (funcall buffer-of view)))
                                views))
         (kept (remove-if (lambda (view) (eq buffer (funcall buffer-of view)))
                          views))
         ;; 能撑标签的那些：把聊天输入框那个 view 排掉。
         (tab-kept (remove-if (lambda (view)
                                (eq input-buffer (funcall buffer-of view)))
                              kept)))
    (unless tab-kept
      (mini:display-message "最后一个缓冲区不能关：先 New buffer 开一个。")
      (return-from close-buffer-tab))
    ;; **先记住窗格，再动手摘**：HIDE-VIEW 会把那个 view 的 window 清掉，而
    ;; FRAME:WINDOWS 只看有 window 的 view。
    (let ((panes (remove nil (mapcar #'base:window doomed)))
          (remaining-buffers (mapcar buffer-of tab-kept)))
      (setf (base:views frame) kept)
      (dolist (view doomed) (ignore-errors (base:hide-view view)))
      (refresh-buffer-menu frame)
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
            (show-buffer replacement frame pane))))
      ;; 缓冲区真的摘掉了才跑关闭钩子：扩展在这里释放挂在它上面的观察者/缓存。
      ;; 钩子报错只报消息 —— 已经关掉的标签不能因此半途复活。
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
  (close-buffer-tab (frame:current-buffer)))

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
