;;; 窗口分区：在 frame 的布局里手工摆放/重排各文本窗格分组，并实现按行/列方向
;;; 分窗（split-window）、关窗、只留一个等命令。
(cl:in-package #:eikonal.clim.base)

;;; 窗口分区：一个 frame 里放多块文本窗格。
;;;
;;; 布局里那层 rack（`FRAME-SPLIT-RACK`，装着各「分组」）是**可变**的：这个文件里的命令
;;; 往它里面加/减孩子。分区用的是「嵌套」——把当前窗格换成一个装着「它 + 新窗格」的
;;; rack，所以左右分和上下分可以任意组合（Emacs 的 C-x 2 / C-x 3 就是这样长出来的）。
;;;
;;; 一个「分组」= 分界 + 窗格自己的左 gutter + 装着窗格的 scroller（见 MAKE-WINDOW）。
;;; 每块窗格有自己的 gutter 和自己的 view（同一个缓冲区可以有多个 view，各自记住自己
;;; 的显示状态）。窗格挂上 view 之后 frame:windows 就会把它算进去——那个方法是遍历
;;; (BASE:VIEWS FRAME) 里每个 view 的 window 槽，而 ATTACH-VIEW 会设上它。
;;;
;;; **一个不变量：换掉一个孩子时要保住它在父里的位置**（REPLACE-CHILD）。父是
;;; frame 的 `VERTICALLY` 时，孩子顺序就是各块的 y ✗ —— 顺序错了整块文本区会跑到
;;; info / minibuffer 下面去（实测 rel y=150 而不是 54）。

(defun window-buffer (window)
  "WINDOW（一个文本窗格）现在显示的缓冲区。"
  (let ((view (eikonal.clim:stream-default-view window)))
    (when (typep view 'climacs-clim-view)
      (base:buffer (base:analyzer (climacs-view view))))))

(defun make-window (frame buffer vertical)
  "造一块新窗格，返回 (values 分组 窗格)。VERTICAL 为真就是上下分出来的那一块。

分组里是「分界 + 窗格自己的左 gutter + 装着窗格的 scroller」：

- **左右分**：分组横排，gutter 在最左、scroller 在右。那块 gutter 顺便就是两块之间的
  竖分界，不用另加一条。
- **上下分**：分组竖排，上面一条 4 像素的灰横线当分界，下面再横排「gutter + scroller」。
  分界不能拿 gutter 顶替（它是竖着的窄条 ✗），所以单独来一条横线。

**上下分也必须带左 gutter** ✓：这一支原来只有「横分界 + scroller」✗，于是下面那块文本的
左边缘落在 **x=0**、宽度还多 14 像素 ✗（上面那块在 x=12），两块对不齐 ✗。

窗格必须夹在**自己的 scroller** 里（见 GUI.LISP 的 MAKE-SCROLLED-WINDOW）：渲染代码
用 `(eikonal.clim:SHEET-PARENT pane)` 找可视区，而它假定那是个 scroller。

**不 attach view**：ATTACH-VIEW 要问窗格所属的 frame（eikonal.clim:PANE-FRAME），而窗格要接进
frame 的树之后才有 frame——调用者装好树再 attach。"
  (declare (ignore frame buffer))
  (let* ((gutter (make-gutter-pane))
         (separator (if vertical (make-hseparator-pane) gutter))
         (group (eikonal.clim:make-pane (if vertical 'vrack-pane 'hrack-pane)))
         (pane (make-climacs-pane gutter)))
    (setf (eikonal.clim:stream-recording-p pane) nil)
    (setf (eikonal.clim:stream-end-of-line-action pane) :allow)
    (if vertical
        (let ((row (eikonal.clim:make-pane 'hrack-pane)))
          (eikonal.clim:sheet-adopt-child row gutter)
          (eikonal.clim:sheet-adopt-child row (make-scrolled-window pane))
          (eikonal.clim:sheet-adopt-child group separator)
          (eikonal.clim:sheet-adopt-child group row))
        (progn
          (eikonal.clim:sheet-adopt-child group gutter)
          (eikonal.clim:sheet-adopt-child group (make-scrolled-window pane))))
    (values group pane)))

(defun rack-direction (rack)
  "RACK 是横着排还是竖着排。"
  (if (typep rack 'eikonal.clim:vrack-pane) :vertical :horizontal))

(defun layout-frame-with-current-size (frame)
  "重新布局 FRAME。

CLIM 的 LAYOUT-FRAME 是 (frame &optional width height)：要么都不给（按 frame 自己的
大小），要么两个都给。

**尺寸必须和上一次不同，否则 McCLIM 认为没有变化**——它在有尺寸时会先把 frame 的大小
设成给定值，发现一样就直接返回，布局引擎于是不跑。所以这里先给一个不同的尺寸逼它真排
一次，再用真实尺寸排一次。"
  (let* ((sheet (eikonal.clim:frame-top-level-sheet frame))
         (width (eikonal.clim:bounding-rectangle-width sheet))
         (height (eikonal.clim:bounding-rectangle-height sheet)))
    (eikonal.clim:layout-frame frame (1+ width) height)
    (eikonal.clim:layout-frame frame width height)))

;;; 上下分界单独一个类，就是为了**认得出它**：只剩一块窗格时要把它摘掉
;;; （见 SIMPLIFY-SINGLE-GROUP），靠类型找比靠「灰的、4 像素高」这种特征靠谱 ✓。
(defclass hseparator-pane (eikonal.clim:application-pane)
  ()
  (:default-initargs
   :background eikonal.clim:+gray+
   :height 4 :max-height 4 :min-height 4
   :display-time nil))

(defun make-hseparator-pane ()
  "上下分区时两块之间的那条横线。

gutter 是竖着的（贴着左边的窄条），上下分用它当分界不对——所以单独来一条灰横条。"
  (eikonal.clim:make-pane 'hseparator-pane))

(defun simplify-single-group (parent group)
  "把 PARENT 里那个**独自待着**的 GROUP 收拾成「里面那一横排」。

两件事：

1. **摘掉上下分界**。它是「两块之间」的东西（见 MAKE-WINDOW），GROUP 独自待着时没有
   意义，留着会让文本区从它下面开始——实测收成一块之后 `(12 87 1576 1159)`，本该
   `(12 83 1576 1163)` ✗（y 多 4 像素、高少 4 像素，那 4 像素就是它）。
2. **折掉 GROUP 自己**，让它里面的那一横排直接接到 PARENT。不折的话会留下一层只有一格的
   vrack，而它「孩子全是 rack」，`RACK-OF-GROUPS-P` 会把它判成「装着分组的 rack」✗ ——
   `WINDOW-GROUP-OF` 于是认错层 ✗。

本来就是「gutter + scroller」两个孩子的分组（左右分那种）不动 ✓。"
  (let ((separator (find-if (lambda (sheet) (typep sheet 'hseparator-pane))
                            (eikonal.clim:sheet-children group))))
    (when separator
      (eikonal.clim:sheet-disown-child group separator))
    (let ((left (eikonal.clim:sheet-children group)))
      (when (= (length left) 1)
        (let ((only (first left)))
          ;; 先摘下来：还挂着 parent 就 adopt 会 SHEET-ALREADY-HAS-PARENT。
          (eikonal.clim:sheet-disown-child group only)
          (replace-child parent group only))))))

(defun tidy-after-removal (parent frame)
  "从一个刚被摘掉分组的 rack（PARENT）往上收拾，直到 FRAME 的 split rack 为止。

**为什么要往上走**：换方向分区时会把**整个旧 rack** 当成新外层 rack 的一个孩子（见
SPLIT-WINDOW），于是树里留着一层「旧 rack」的壳。删掉它里面唯一的分组之后这层壳就**空了**
✗，而它卡在中间会让「只剩一块」的判断落不到该收拾的那一层上——实测上下分之后收成一块，
文本区停在 y=87（那条 4 像素的分界还在）✗。

三件事：
  * 空掉的 rack 整层摘掉 ✓；
  * 只剩一个孩子的 rack 折掉 ✓（否则分区越关越深）；
  * 最后，split rack 若只剩一个**分组**，把那个分组也收拾一下
    （摘分界 + 折成那一横排，见 SIMPLIFY-SINGLE-GROUP）✓。

到「还有多个孩子」的那一层就停：它们之间的分界还需要 ✓。"
  (loop with rack = parent
        for grand = (eikonal.clim:sheet-parent rack)
        while (and rack (not (eq rack (frame-split-rack frame))))
        do (let ((kids (eikonal.clim:sheet-children rack)))
             (cond ((null kids)
                    (eikonal.clim:sheet-disown-child grand rack)
                    (setf rack grand))
                   ((null (cdr kids))
                    (let ((only (first kids)))
                      (eikonal.clim:sheet-disown-child rack only)
                      (replace-child grand rack only))
                    (setf rack grand))
                   (t (setf rack nil)))))
  (let ((kids (eikonal.clim:sheet-children (frame-split-rack frame))))
    (when (= (length kids) 1)
      (simplify-single-group (frame-split-rack frame) (first kids)))))

(defun rack-of-groups-p (sheet)
  "SHEET 是不是「装着一堆分组」的那层分区 rack。

判据是「孩子**全是 rack**」：分区 rack 的孩子是分组（分组是 rack ✓），而分组的孩子里
有 scroller / gutter / 分界，不全是 rack ✓。换方向分区会长出嵌套——外层 rack 的孩子里
既有分组、也有装着分组的内层 rack ✓，两者都满足这个判据 ✓。

递归摆放时要往下走到分组为止，**不能摆进分组里面**（那里面 gutter 和 scroller 的宽度
比例由布局决定，按等分去摆会把 12 像素的 gutter 抢掉一半）。"
  (and (or (typep sheet 'eikonal.clim:hrack-pane) (typep sheet 'eikonal.clim:vrack-pane))
       (let ((children (ignore-errors (eikonal.clim:sheet-children sheet))))
         (and children
              (every (lambda (child)
                       (or (typep child 'eikonal.clim:hrack-pane)
                           (typep child 'eikonal.clim:vrack-pane)))
                     children)))))

(defun place-windows (frame)
  "手工把各窗格分组摆成等分，**嵌套的也递归摆**。

**为什么需要这个**：这个 frame 上的布局引擎摆放不一致——同一个 rack 里，后加进去的分组
位置是对的，而先在里面/随后重排过的那个会停在默认位置（实测：两块分别落在 y=29 和
y=66，或者 y=29 和 y=102，差一个 modeline 的高度，于是有一块的行被 modeline 盖住）。
查过 `vertically`/`vrack` 的顺序（宏展开是正常的 `:contents (list a b)`）、查过 info pane
（类极简、不自己定位）、两个 `PRESENT-WINDOW NIL` 的入口也都修了 ✗，仍然如此 ✗。
所以这里不再依赖它：按方向算等分矩形，直接设每个分组的 region 与 sheet 变换——重放用的
就是绝对变换，设对了就画对了。

递归是必需的：换方向分区时会把**整个旧 rack** 当作新外层 rack 的一个孩子 ✗，只摆外层的话
旧 rack 内部的分组还是布局引擎摆的（实测：那样会得到两块重叠、都不绘制的窗格 ✗）。

**位置由调用者设，PLACE 只设大小**：一个 sheet 的变换是**相对父容器**的，所以「第 i 个
槽位」这件事只有父那一层知道。原来 PLACE 自己也把变换设成 (0 Y-OFFSET)，于是递归进孩子
时正好把父刚按槽位算好的那个偏移**覆盖掉** ✗（循环里那句 setf 白写了）——嵌套 rack 的
分组就全叠在父的原点上。现在只有最外层那次调用设位置（Y 空出标签栏，X 空出左边的
聊天面板）。"
  (labels ((place (rack width height)
             ;; 只设 rack 自己的大小；位置留给它的父按槽位摆。
             (setf (eikonal.clim:sheet-region rack)
                   (eikonal.clim:make-rectangle* 0 0 width height))
             (when (rack-of-groups-p rack)
               (let* ((children (eikonal.clim:sheet-children rack))
                      (n (length children))
                      (vertical (eq (rack-direction rack) :vertical)))
                 (loop for child in children
                       for i from 0
                       do (let ((w (if vertical width (floor width n)))
                                (h (if vertical (floor height n) height)))
                            (setf (eikonal.clim:sheet-region child)
                                  (eikonal.clim:make-rectangle* 0 0 w h))
                            (setf (eikonal.clim:sheet-transformation child)
                                  (eikonal.clim:make-translation-transformation
                                   (if vertical 0 (* i w))
                                   (if vertical (* i h) 0)))
                            (place child w h)))))))
    (let ((rack (frame-split-rack frame))
          (visible (frame-editor-visible-p frame)))
      (when rack
        ;; **Y 要下移一个标签栏的高度**：rack 的父级是 :LAYOUTS 里那个 VERTICALLY，
        ;; 它的第一个孩子是标签栏（占 y=0..*TAB-BAR-HEIGHT*）。不偏移的话这里会把
        ;; rack 钉在 (0, 0)，正好压在标签栏底下。
        ;;
        ;; **X 要右移一个聊天面板的宽**：面板在左（见 GUI.LISP 的 :LAYOUTS，是为了让
        ;; 这里也只摆文本这一块）。钉在 x=0 的话文本区会落到面板底下 —— 面板盖住每一行
        ;; 的开头，而宽度又按整窗算，右边还会多出一截画在窗口外面。
        ;;
        ;; **编辑区藏起来时**（EDITOR-VISIBLE-P 为 NIL，开窗默认）：把它挪到窗口右缘
        ;; 之外、宽度给 0。聊天面板那一侧 SET-EDITOR-VISIBLE 已把宽度要求改成整幅，布局
        ;; 引擎会把它铺满；编辑区只是不画出来 —— 它的窗格仍在 sheet 树里，所以
        ;; FIND-PANE-NAMED / 重画都找得到它。
        (setf (eikonal.clim:sheet-transformation rack)
              (eikonal.clim:make-translation-transformation
               (if visible *chat-panel-width* *window-width*)
               *tab-bar-height*))
        (place rack (if visible *editor-pane-width* 0) *window-scroll-height*)))))

(defun set-editor-visible (frame visible)
  "显/隐右侧编辑区，返回 VISIBLE。

藏起来时把聊天面板的宽度要求改成整幅（`*CHAT-PANEL-WIDTH*` -> `*WINDOW-WIDTH*`），布局
引擎因此把它那两个 scroll 窗格重排到整幅；编辑区由 PLACE-WINDOWS 挪出窗口。显回来反过来。

**顺带把字交给对的一方**：藏起来时 PRESENT-WINDOW 本来就落到聊天输入框（见 GUI.LISP 的
FRAME:PRESENT-WINDOW），显回来时把「字在输入框里」那个开关清掉，字交回编辑器。"
  (setf (frame-editor-visible-p frame) visible)
  (let ((chat (frame-chat-rack frame)))
    (when chat
      (let ((width (if visible *chat-panel-width* *window-width*)))
        (eikonal.clim:change-space-requirements
         chat :width width :min-width width :max-width width))))
  (when visible
    (setf (frame-chat-input-active frame) nil))
  (layout-after-change frame)
  visible)

(defun layout-after-change (frame)
  "改完窗格树之后：重排，再手工摆一次，然后逐个窗格走框架自己的重绘路径。

文本窗格是 :DISPLAY-TIME NIL，REDISPLAY-FRAME-PANES 会跳过它们（McCLIM 的
PANE-NEEDS-REDISPLAY 不看它们）。框架给这类窗格准备的路是 `UPDATE-VIEW`：它按窗格的
**可视区宽度**更新 wrap、把缓冲区的新内容并进分析器、再重放输出记录。所以这里对每块
窗格显式调用它——只调 HANDLE-REPAINT 的话分析器不会更新（度量布局留在旧状态，
重放自然画不出东西）。"
  (layout-frame-with-current-size frame)
  (place-windows frame)
  ;; **顺序要紧**：先让 McCLIM 做整帧重画（背景、分界、其它窗格），再逐块重放文本窗格
  ;; 的行——行必须是**最后**画上去的。反过来（先画窗格再整帧重画）的话，整帧那一步会
  ;; 用背景把先画的窗格擦掉，看起来就像「某一块窗格不绘制」（追踪里它明明画了：
  ;; @@@DRAW pane-dx=12 和 pane-dx=812 都在，但 12 那块看不见）。
  (eikonal.clim:redisplay-frame-panes frame :force-p t)
  (dolist (window (frame:windows frame))
    ;; UPDATE-VIEW 的方法特化在 **climacs 的 clim-view** 上（本文件包里那个
    ;; `fundamental-view`），不是语法 view。以前这里多解了一层
    ;; `(climacs-view view)` ✗ —— 于是没有适用方法 ✗：在脚手架里被 IGNORE-ERRORS
    ;; 吞掉（所以一直没发现 ✗），而官方启动直接崩在启动阶段 ✗，留下一个**僵尸窗口**
    ;; （画面还在、但没有客户端处理输入 ✗）——「键鼠完全没反应」就是这么来的 ✗。
    (ignore-errors
      (let ((view (eikonal.clim:stream-default-view window)))
        (when (typep view 'climacs-clim-view)
          (update-view window view)))))
  ;; 聊天输入框那块窗格**不在 FRAME:WINDOWS 里**（见 GUI.LISP 的说明），所以上面那一圈
  ;; 走不到它，这里单独来一遍：分区、收合之后每块窗格的宽度都变了，不重排的话它会留着
  ;; 按旧宽度折的行。
  (let ((input (frame-chat-input frame)))
    (when (and input (eikonal.clim:sheet-grafted-p input))
      (ignore-errors
        (let ((view (eikonal.clim:stream-default-view input)))
          (when (typep view 'climacs-clim-view)
            (update-view input view)))))))

(defun replace-child (parent old new)
  "把 PARENT 里的 OLD 换成 NEW，**位置不变**。

**位置为什么要紧**：`SHEET-ADOPT-CHILD` 把新孩子放到孩子列表的一端，而 `VERTICALLY`
那类 box 布局是**按孩子顺序**摆的（frame 的 `:LAYOUTS` 就是 VRACK：顺序一变，每块的
y 跟着变）。原来这里是「摘掉 OLD、再 adopt NEW」✗ —— 换方向分区时新造的外层 rack 于是
排到了**最后** ✗，整块文本区被摆到 info / minibuffer **下面**（实测 rel y=150 而不是 54，
正好多出 96 像素 ✗，下面那块还盖住了 info ✗）。收成一块之后同样错 ✗（实测
`(0 183 1588 1159)`，本该 `(12 83 1576 1163)`）。所以换完要用 `REORDER-SHEETS` 把
顺序摆回去 ✓。

`SUBSTITUTE` 用的是 `EQL` 同一性，和 `SHEET-CHILDREN` 里的对象是同一批 ✓。"
  (let ((order (substitute new old (eikonal.clim:sheet-children parent))))
    (eikonal.clim:sheet-disown-child parent old)
    (eikonal.clim:sheet-adopt-child parent new)
    (eikonal.clim:reorder-sheets parent order)))

(defun split-window (&optional (frame eikonal.clim:*application-frame*)
                       (direction :horizontal)
                       ;; EDITOR-WINDOW，不是 PRESENT-WINDOW：字交给聊天输入框时后者指的
                       ;; 是输入框，照着它分就把面板底下那个框分成两块了（见 GUI.LISP）。
                       (window (editor-window frame)))
  "把当前窗格一分为二：新的一块显示同一个缓冲区，插在旁边（:horizontal）或下面（:vertical）。

现有窗格一律不动，只**添兄弟**：同方向就往现有 rack 里加一个分组；换方向就造一个新的
外层 rack，把整个现有 rack 装进去。（这不是因为「搬动过的窗格不能重绘」——那个结论来自
量错坐标系；真正要紧的是每块文本窗格的父级必须是 scroller，见 MAKE-WINDOW。）"
  (let* ((buffer (or (window-buffer window) (make-new-buffer frame)))
         (rack (frame-split-rack frame))
         (vertical (eq direction :vertical)))
    (multiple-value-bind (group pane)
        (make-window frame buffer vertical)
      (if (eq (rack-direction rack) direction)
          ;; 同方向：新分组直接成为现有 rack 的兄弟
          (eikonal.clim:sheet-adopt-child rack group)
          ;; 换方向：新的外层 rack 把整个现有 rack 装进去。**必须用 REPLACE-CHILD** ✓：
          ;; 直接 disown + adopt 会把外层 rack 排到父的孩子列表末尾 ✗，于是整块文本区
          ;; 被摆到 info / minibuffer 下面（见 REPLACE-CHILD 的注释）。
          (let ((outer (eikonal.clim:make-pane (if vertical 'vrack-pane 'hrack-pane)))
                (parent (eikonal.clim:sheet-parent rack)))
            (replace-child parent rack outer)
            (eikonal.clim:sheet-adopt-child outer rack)
            (eikonal.clim:sheet-adopt-child outer group)
            (setf (frame-split-rack frame) outer)))
      ;; 接进树之后才 attach view（ATTACH-VIEW 要 (eikonal.clim:PANE-FRAME pane)）
      ;; 新窗格显示的是当前那个缓冲区，视图也按它的模式建（见 MAKE-VIEW-FOR-BUFFER）
      (attach-view pane (make-view-for-buffer buffer))
      (layout-after-change frame)
      (refresh-buffer-menu frame)
      pane)))

(defun window-group-of (frame window)
  "WINDOW 所属的那个**分组**。

窗格夹在自己的 scroller 里（scroller 又和分界一起装在一个分组里），所以要把一块窗格
从布局里拿掉，得拿掉**整个分组**，不能只摘窗格。

**要一路往下走到分组那一层** ✓：分区是嵌套的，split rack 的直接孩子可能不是分组，而是
一层「装着分组的 rack」（换方向分区时就是这样长出来的）。只找「直接孩子里包含 WINDOW
的那一个」✗ 会命中那层 rack ✗ —— 于是 `DELETE-WINDOW` 把**整层 rack 连同里面的其它
窗格**一起摘掉 ✗（实测混合分区下关一块：树里只剩一块窗格，而 frame 还认到两块 ——
那些视图的 `window` 槽指着已经不在树里的窗格 ✗，下一次关窗就报 `(SHEET-PARENT NIL)` ✗）。

判据用 `RACK-OF-GROUPS-P`：孩子**全是 rack** 的就是那层 rack，继续往下；分组的孩子里
有 scroller / gutter / 分界，不全是 rack，就是它 ✓。"
  (let ((rack (frame-split-rack frame)))
    (labels ((contains-p (sheet)
               (or (eq sheet window)
                   (some #'contains-p (ignore-errors (eikonal.clim:sheet-children sheet))))))
      (let ((kid (find-if #'contains-p (eikonal.clim:sheet-children rack))))
        (loop while (and kid (rack-of-groups-p kid))
              do (setf kid (find-if #'contains-p (eikonal.clim:sheet-children kid))))
        kid))))

(defun delete-window (&optional (frame eikonal.clim:*application-frame*)
                        (window (editor-window frame)))
  "关掉 WINDOW；只剩一块时不动。"
  (let ((windows (frame:windows frame)))
    (when (and (> (length windows) 1) (member window windows))
      (let* ((group (window-group-of frame window))
             (parent (eikonal.clim:sheet-parent group))
             (view (climacs-view (eikonal.clim:stream-default-view window))))
        (eikonal.clim:sheet-disown-child parent group)
        (ignore-errors (base:hide-view view))
        (setf (base:views frame)
              (remove view (base:views frame) :test #'eq))
        ;; 收拾摘完之后留下的空壳与单孩子层（见 TIDY-AFTER-REMOVAL）。
        (tidy-after-removal parent frame)
        (layout-after-change frame)
        (refresh-buffer-menu frame)
        (eikonal.clim:redisplay-frame-panes frame :force-p t)))))

(defun delete-other-windows (&optional (frame eikonal.clim:*application-frame*)
                               (window (editor-window frame)))
  "只留 WINDOW，别的都关掉。"
  (dolist (other (frame:windows frame))
    (unless (eq other window)
      (delete-window frame other)))
  window)

;;; ---------------------------------------------------------------------------
;;; 命令与按键
;;; ---------------------------------------------------------------------------

(eikonal.clim:define-command (com-split-window :name "Split window" :command-table climacs)
    ((direction 'keyword :default :horizontal :prompt "direction"))
  "把当前窗格一分为二（:horizontal 并排，:vertical 上下）。"
  (split-window eikonal.clim:*application-frame* direction))

(eikonal.clim:define-command (com-delete-window :name "Delete window" :command-table climacs) ()
  "关掉当前窗格（只剩一块时不动）。"
  (delete-window eikonal.clim:*application-frame*))

(eikonal.clim:define-command (com-delete-other-windows :name "Delete other windows"
                                               :command-table climacs) ()
  "只留当前窗格。"
  (delete-other-windows eikonal.clim:*application-frame*))

;;; C-M-2 上下分、C-M-3 左右分、C-M-0 关掉、C-M-1 只留一个（数字键那套是字号，
;;; 这里是 Meta 组合，不冲突）。
(bind-key 'global-table '(#\2 :control :meta) 'com-split-window :direction :vertical)
(bind-key 'global-table '(#\3 :control :meta) 'com-split-window :direction :horizontal)
(bind-key 'global-table '(#\0 :control :meta) 'com-delete-window)
(bind-key 'global-table '(#\1 :control :meta) 'com-delete-other-windows)

;;; C-x e：开/关右侧编辑区。**开窗默认是关**（只留聊天面板，见 FRAME 的 EDITOR-VISIBLE-P
;;; 与 SET-EDITOR-VISIBLE）。C-x 一族是文件那几条（C-x C-f / C-x C-s / C-x C-w /
;;; C-x C-x），C-x e 空着。
(eikonal.clim:define-command (com-toggle-editor :name "Toggle the editor area"
                                        :command-table global-table) ()
  "开/关右侧编辑区：关掉时聊天面板铺满整幅（开窗默认就是关）。"
  (let ((frame eikonal.clim:*application-frame*))
    (set-editor-visible frame (not (frame-editor-visible-p frame)))
    (mini:display-message "~a" (if (frame-editor-visible-p frame)
                                   "编辑区：开"
                                   "编辑区：关（C-x e 再开）"))))

(tbl:set-key 'com-toggle-editor 'global-table '((#\x :control) (#\e)))
