;;; 窗口分区：在 frame 的布局里手工摆放/重排各文本窗格分组，并实现按行/列方向
;;; 分窗（split-window）、关窗、只留一个等命令。
(cl:in-package #:eikonal.editor.base)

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
  "WINDOW（文本窗格或 document surface）现在显示的缓冲区。"
  (if (typep window 'document-surface-pane)
      (buffer-of-pane window)
      (let ((view (eikonal.clim:stream-default-view window)))
        (when (typep view 'eikonal.clim.view)
          (base:buffer (base:analyzer (eikonal.view view)))))))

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
         (pane (make-eikonal-pane gutter)))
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
  "按 FRAME 当前尺寸重排一次，**不碰窗口大小**。

CLIM 的 LAYOUT-FRAME 是 (frame &optional width height)：要么都不给（按 frame 自己的
大小），要么两个都给。

**不要再用「先按 (1+ 宽) 排一次、再按原宽排一次」那一手**：CLIM 的 `%LAYOUT-SHEET`
在尺寸没变时走的是 `ALLOCATE-SPACE`，而这棵树里 box/rack 的 allocate-space 会
逐级 `LAYOUT-CHILD`（见 CLIM 的 PANES/COMPOSITION.LISP），同尺寸也会真重排。
旧注释说的「尺寸一样就直接返回、布局引擎不跑」在当前 fork 上不成立 —— 实测把
宽度 +1 再改回来，每次都真的触发两条 `SDL_SetWindowSize`（1600→1601→1600），
平铺窗口管理器还会跟着回弹。"
  (multiple-value-bind (width height) (frame-window-dimensions frame)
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

(defun frame-window-dimensions (frame)
  "FRAME 顶层 sheet 现在的 (宽 高)。

窗口被窗口管理器缩放后，布局要按**实际**窗口尺寸重算 —— `*WINDOW-WIDTH*` /
`*WINDOW-HEIGHT*` 那几个常量只在开窗那一瞬间是对的。"
  (let ((sheet (eikonal.clim:frame-top-level-sheet frame)))
    (if (and sheet (eikonal.clim:sheet-grafted-p sheet))
        (values (round (eikonal.clim:bounding-rectangle-width sheet))
                (round (eikonal.clim:bounding-rectangle-height sheet)))
        (values *window-width* *window-height*))))

(defun sync-pane-widths (frame width)
  "按窗口宽 WIDTH 重设聊天列、编辑区、分界线和底部两段 info 的尺寸要求。

面板由 frame 布局里那个 HORIZONTALLY 摆（PLACE-WINDOWS 只管编辑区那棵 split rack），而
HORIZONTALLY 是按各孩子的 min/max 分宽的 —— 面板的宽写死成 `*WINDOW-WIDTH*`（编辑区藏
起来时）之后，窗口一缩小它仍是 1600 宽，右边那块文本区也跟着停在旧位置。整棵树的最小宽
又是从这里往上算的，于是**顶层 sheet 的宽度也被钳在 1600**（实测缩到 1100 之后面板仍报
1600x704）。所以缩放时要把各块的宽（width / min-width / max-width 三处）按实际窗口宽
重设一遍 —— 这一记 CHANGE-SPACE-REQUIREMENTS 会逐级往上清掉各层的尺寸缓存，并触发一次
按**当前**尺寸的布局。

宽度本身由 WINDOW-COLUMN-WIDTHS 算（和 PLACE-WINDOWS、PRESENT-WINDOW 同一份），
窗口窄到放不下两块时编辑区宽 0、聊天列最多整幅，不会再算出负宽度。

聊天列藏起来时（EDITOR 里按 Escape）宽度是 0；编辑区随之铺满整幅，分界线和左段 info
也一起收成 0。编辑区藏起来时反过来：聊天列整幅、编辑区 0。"
  (let ((chat-visible (frame-chat-visible-p frame))
        (editor-visible (frame-editor-visible-p frame)))
    (multiple-value-bind (chat-width separator-width editor-width)
        (window-column-widths width chat-visible editor-visible
                              (frame-help-full-window-p frame))
      (let* ((chat-width-changed
               (and (plusp chat-width)
                    (not (eql chat-width (frame-chat-content-width frame)))))
             (chat-info-height (if chat-visible *bottom-bar-height* 0))
             (editor-info-height (if editor-visible *bottom-bar-height* 0))
             (info-separator-height (if (and chat-visible editor-visible)
                                        *bottom-bar-height*
                                        0))
             (chat (frame-chat-rack frame))
             (ai-status (frame-ai-status-bar frame))
             (slot (frame-chat-slot frame))
             (rack (frame-split-rack frame))
             (separator (frame-panel-separator frame))
             (chat-info (frame-chat-info frame))
             (chat-info-slot (frame-chat-info-slot frame))
             (editor-info (frame-editor-info frame))
             (editor-info-slot (frame-editor-info-slot frame))
             (info-separator (frame-info-separator frame)))
        ;; 槽的宽度就是布局里聊天列占的地方；0 宽时它裁剪里面的聊天列。
        (when slot
          (eikonal.clim:change-space-requirements
           slot :width chat-width :min-width chat-width :max-width chat-width))
        ;; 聊天 rack / ai-status 只在**宽度真的变了**时改：同宽也调
        ;; CHANGE-SPACE-REQUIREMENTS 会清掉缓存，白做一次组合/重排。
        ;; 0 宽时保持自然宽，槽 0 宽裁剪（见 CLIPPING-SLOT-PANE）。
        (when (and chat chat-width-changed)
          (setf (frame-chat-content-width frame) chat-width)
          (eikonal.clim:change-space-requirements
           chat :width chat-width :min-width chat-width :max-width chat-width))
        ;; 编辑区 rack 也要显式给宽：它的孩子（文本窗格）有最小宽，光把 region 设 0
        ;; 挡不住布局按孩子的最小宽重新撑开（实测窄窗口下 rack 又变成 290 宽）。
        (when rack
          (eikonal.clim:change-space-requirements
           rack :width editor-width :min-width editor-width :max-width editor-width))
        (when (and ai-status chat-width-changed)
          (eikonal.clim:change-space-requirements
           ai-status :width chat-width :min-width chat-width :max-width chat-width))
        (when chat-info
          (eikonal.clim:change-space-requirements
           chat-info :width chat-width :min-width chat-width :max-width chat-width
           :height chat-info-height :min-height chat-info-height
           :max-height chat-info-height))
        (when chat-info-slot
          (eikonal.clim:change-space-requirements
           chat-info-slot :width chat-width :min-width chat-width
           :max-width chat-width))
        (when info-separator
          (eikonal.clim:change-space-requirements
           info-separator :width separator-width :min-width separator-width
           :max-width separator-width
           :height info-separator-height :min-height info-separator-height
           :max-height info-separator-height))
        (when editor-info
          (eikonal.clim:change-space-requirements
           editor-info :width editor-width :min-width editor-width
           :max-width editor-width
           :height editor-info-height :min-height editor-info-height
           :max-height editor-info-height))
        (when editor-info-slot
          (eikonal.clim:change-space-requirements
           editor-info-slot :width editor-width :min-width editor-width
           :max-width editor-width))
        (when separator
          (multiple-value-bind (frame-width frame-height)
              (frame-window-dimensions frame)
            (declare (ignore frame-width))
            (let ((separator-height
                    (max 0 (- frame-height (* 2 *bottom-bar-height*)))))
              (eikonal.clim:change-space-requirements
               separator :width separator-width :min-width separator-width
               :max-width separator-width
               :height separator-height :min-height separator-height
               :max-height separator-height))))))))

;;; ---------------------------------------------------------------------------
;;; 缩放去抖
;;; ---------------------------------------------------------------------------
;;;
;;; 拖窗口边缘时每动一个像素就发一条 :size-changed，而它触发的那次重画才是贵的：
;;; REFRESH-PANE-CONTENTS 调 REDISPLAY-FRAME-PANES :force-p t，聊天面板的显示函数又把
;;; 整段对话重建一遍（288 条消息实测 286ms，见 CHAT.LISP 的 DISPLAY-CHAT-TRANSCRIPT）。
;;; 于是拖动时一个像素要花几百毫秒，命令循环根本追不上。
;;;
;;; 做法：**便宜的那半同步做**（窗口与窗格跟着拖动走），重画推迟到尺寸稳定
;;; +WINDOW-RESIZE-DEBOUNCE-DELAY+ 秒之后。每条事件把代数加一、并排一个带着当代数的
;;; 定时器；代数已经过期的定时器直接丢掉，于是只有最后一个真正重画。

(defparameter +window-resize-debounce-delay+ 0.15
  "尺寸稳定多少秒之后才做推迟的那次重画。")

(defvar *window-resize-generation* (make-hash-table :test #'eq)
  "窗口 → 最近一条 :size-changed 的代数。见 ON-WINDOW-RESIZE。")

(defclass resize-debounce-event (eikonal.clim:timer-event)
  ()
  (:documentation "One-shot timer event that performs the deferred resize redraw."))

(defun on-window-resize (frame)
  "窗口被窗口管理器缩放：按新尺寸重设面板宽，再重画各窗格（见 SYNC-PANE-WIDTHS /
REFRESH-PANE-CONTENTS）。

**不走 LAYOUT-AFTER-CHANGE 那一套**：那条路会整帧重排（LAYOUT-FRAME +
PLACE-WINDOWS）再把各文本窗格重放一遍；拖动窗口时每个像素一条配置事件，追不上。
这里尺寸变了只做便宜的 SYNC-PANE-WIDTHS（它本身就会引起一次按**当前尺寸**的
ALLOCATE-SPACE），昂贵的 REFRESH-PANE-CONTENTS 交给去抖定时器。

尺寸没变就不动：窗口管理器拖动窗口时每条像素都送一个配置事件（:MOVED / :SIZE-CHANGED），
每次重排 + 重放文本会明显拖慢拖动。尺寸变了也只做便宜的 SYNC-PANE-WIDTHS，昂贵的
REFRESH-PANE-CONTENTS 交给 +WINDOW-RESIZE-DEBOUNCE-DELAY+ 之后的定时器（见上面的说明）。"
  (multiple-value-bind (width height) (frame-window-dimensions frame)
    (unless (equal (list width height) (frame-window-size frame))
      (setf (frame-window-size frame) (list width height))
      (sync-pane-widths frame width)
      (let ((sheet (eikonal.clim:frame-top-level-sheet frame)))
        (if sheet
            (let ((generation (incf (gethash frame *window-resize-generation* 0))))
              (unless (ignore-errors
                        (eikonal.clim.extensions:schedule-event
                         sheet
                         (make-instance 'resize-debounce-event
                                        :sheet sheet :qualifier generation)
                         +window-resize-debounce-delay+)
                        t)
                (refresh-pane-contents frame)))
            (refresh-pane-contents frame))))))

(defun place-help-info-rows (frame chat-width editor-width separator-width)
  "按帮助整窗模式摆底部 info 行（聊天 info / 分隔 / 编辑 info 的**槽**）。"
  (let ((height *bottom-bar-height*))
    (when (frame-chat-info-slot frame)
      (setf (eikonal.clim:sheet-region (frame-chat-info-slot frame))
            (eikonal.clim:make-rectangle* 0 0 chat-width height)
            (eikonal.clim:sheet-transformation (frame-chat-info-slot frame))
            (eikonal.clim:make-translation-transformation 0 0)))
    (when (frame-info-separator frame)
      (setf (eikonal.clim:sheet-region (frame-info-separator frame))
            (eikonal.clim:make-rectangle* 0 0 separator-width height)
            (eikonal.clim:sheet-transformation (frame-info-separator frame))
            (eikonal.clim:make-translation-transformation chat-width 0)))
    (when (frame-editor-info-slot frame)
      (setf (eikonal.clim:sheet-region (frame-editor-info-slot frame))
            (eikonal.clim:make-rectangle* 0 0 editor-width height)
            (eikonal.clim:sheet-transformation (frame-editor-info-slot frame))
            (eikonal.clim:make-translation-transformation
             (+ chat-width separator-width) 0)))))

(defun place-help-full-window (frame)
  "帮助页整窗：聊天列槽压成 0 宽（child 保持自然宽、被裁剪），编辑区铺满。

**不 DISOWN 聊天列**：拆/接树 + 重排要 ~400ms（用户 2026-10-25 报的 q 卡顿）。
这里靠 CHAT-SLOT-PANE：槽 0 宽、里面的聊天列保持原宽，q 时只把槽改回原宽，
不用重排正文。"
  (setf (frame-help-full-window-p frame) t
        (frame-editor-visible-p frame) t
        (frame-chat-visible-p frame) t)
  (multiple-value-bind (width height) (frame-window-dimensions frame)
    (declare (ignore height))
    ;; sync 会按 help 模式把槽设 0、编辑区整幅（space requirement 先对齐）。
    (sync-pane-widths frame width)
    (place-windows frame)
    (place-help-info-rows frame 0 width 0)))

(defun place-help-restore-chat (frame)
  "帮助页关掉：槽改回整幅、编辑区 0；聊天正文不重排。"
  (setf (frame-help-full-window-p frame) nil
        (frame-editor-visible-p frame) nil
        (frame-chat-visible-p frame) t)
  (multiple-value-bind (width height) (frame-window-dimensions frame)
    (declare (ignore height))
    (sync-pane-widths frame width)
    (place-windows frame)
    (place-help-info-rows frame width 0 0)))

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
分组就全叠在父的原点上。现在只有最外层那次调用设位置（顶部不再有标签栏，Y 给 0；
X 空出左边的聊天面板）。"
  (labels ((place (rack width height)
             ;; 只设 rack 自己的大小；位置留给它的父按槽位摆。
             (setf (eikonal.clim:sheet-region rack)
                   (eikonal.clim:make-rectangle* 0 0 width height))
             ;; 分组里直接装着 surface（T8d：不再套 scroller）时，CLIM 不会替它定尺寸，
             ;; 这里按分组的大小把它铺满。
             (unless (rack-of-groups-p rack)
               (dolist (child (eikonal.clim:sheet-children rack))
                 (when (typep child 'document-surface-pane)
                   (setf (eikonal.clim:sheet-region child)
                         (eikonal.clim:make-rectangle* 0 0 width height)
                         (eikonal.clim:sheet-transformation child)
                         (eikonal.clim:make-translation-transformation 0 0)))))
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
    (multiple-value-bind (window-width window-height) (frame-window-dimensions frame)
      (let ((rack (frame-split-rack frame))
            (visible (frame-editor-visible-p frame))
            (chat-visible (frame-chat-visible-p frame))
            (help-full (frame-help-full-window-p frame)))
        (when (and rack help-full)
          (let ((scroll-height (- window-height (* 2 *bottom-bar-height*))))
            ;; 聊天列槽压 0；里面的聊天列保持自然宽（CHAT-SLOT-PANE 的 allocate）。
            (let ((slot (frame-chat-slot frame)))
              (when slot
                (setf (eikonal.clim:sheet-region slot)
                      (eikonal.clim:make-rectangle* 0 0 0 scroll-height)
                      (eikonal.clim:sheet-transformation slot)
                      (eikonal.clim:make-translation-transformation 0 0))))
            (when (frame-panel-separator frame)
              (setf (eikonal.clim:sheet-region (frame-panel-separator frame))
                    (eikonal.clim:make-rectangle* 0 0 0 scroll-height)
                    (eikonal.clim:sheet-transformation (frame-panel-separator frame))
                    (eikonal.clim:make-translation-transformation 0 0)))
            (setf (eikonal.clim:sheet-transformation rack)
                  (eikonal.clim:make-translation-transformation 0 0))
            (place rack window-width scroll-height)
            (place-help-info-rows frame 0 window-width 0)))
        (when (and rack (not help-full))
          ;; **Y 就是 0**：顶部那条标签栏已经去掉，:LAYOUTS 里 VERTICALLY 的第一个孩子
          ;; 就是这一行（聊天面板 | 文本区），它的上缘贴着窗口上缘，没有需要空出的横条。
          ;;
          ;; **X 要右移一个聊天面板的宽**：面板在左（见 GUI.LISP 的 :LAYOUTS，是为了让
          ;; 这里也只摆文本这一块）。钉在 x=0 的话文本区会落到面板底下 —— 面板盖住每一行
          ;; 的开头，而宽度又按整窗算，右边还会多出一截画在窗口外面。
          ;;
          ;; **编辑区藏起来时**（EDITOR-VISIBLE-P 为 NIL，开窗默认）：把它挪到窗口右缘
          ;; 之外、宽度给 0。聊天面板那一侧 SET-EDITOR-VISIBLE 已把宽度要求改成整幅，布局
          ;; 引擎会把它铺满；编辑区只是不画出来 —— 它的窗格仍在 sheet 树里，所以
          ;; FIND-PANE-NAMED / 重画都找得到它。
          ;;
          ;; **尺寸按实际窗口算，不用常量**：窗口被缩放之后 *WINDOW-WIDTH* /
          ;; *WINDOW-SCROLL-HEIGHT* 都是旧值（见 FRAME-WINDOW-DIMENSIONS）。
          ;; 宽度和 SYNC-PANE-WIDTHS / PRESENT-WINDOW 共用同一份（WINDOW-COLUMN-WIDTHS）：
          ;; 窗口窄到放不下两块时编辑区宽 0，rack 贴着窗口右缘，不会伸出窗口。
          (multiple-value-bind (chat-width separator-width editor-width)
              (window-column-widths window-width chat-visible visible)
            ;; 编辑区从窗口顶开始：AI 状态栏只在左边聊天列里，不占编辑区头顶。
            (let ((scroll-height (- window-height (* 2 *bottom-bar-height*))))
              (let ((separator (frame-panel-separator frame)))
                (when separator
                  (setf (eikonal.clim:sheet-region separator)
                        (eikonal.clim:make-rectangle* 0 0 separator-width scroll-height)
                        (eikonal.clim:sheet-transformation separator)
                        (eikonal.clim:make-translation-transformation
                         chat-width 0))))
              (setf (eikonal.clim:sheet-transformation rack)
                    (eikonal.clim:make-translation-transformation
                     (+ chat-width separator-width) 0))
              (place rack editor-width scroll-height))))))))

(defun chat-layout-rows (frame)
  "聊天列槽、主行、底部 info 行的句柄。

`chat-layout-column` 现在是聊天列外面那个**视口槽**（CHAT-SLOT-PANE）：拆/接树拆的是槽，
槽里面的聊天列（ai-status + 聊天 rack）保持不动。收起后槽没有 parent，所以主行和 info
行的句柄必须在**还挂着的时候**记到 frame 槽里，不能每次现找。"
  (let* ((chat (frame-chat-rack frame))
         (column (or (and chat (eikonal.clim:sheet-parent chat))
                     (frame-chat-layout-column frame)))
         (slot (cond ((typep column 'clipping-slot-pane) column)
                     ((and column
                           (typep (eikonal.clim:sheet-parent column) 'clipping-slot-pane))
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
      (eikonal.clim:sheet-adopt-child main column)
      (when (frame-panel-separator frame)
        (eikonal.clim:sheet-adopt-child main (frame-panel-separator frame)))
      (when (frame-split-rack frame)
        (eikonal.clim:sheet-adopt-child main (frame-split-rack frame))))
    (when info-row
      (dolist (child (copy-list (eikonal.clim:sheet-children info-row)))
        (eikonal.clim:sheet-disown-child info-row child))
      (dolist (pane (list (frame-chat-info-slot frame)
                          (frame-info-separator frame)
                          (frame-editor-info-slot frame)))
        (when pane
          (eikonal.clim:sheet-adopt-child info-row pane))))))

(defun set-chat-visible (frame visible &key (refresh-panes t))
  "显/隐左侧聊天列，返回 VISIBLE。

藏起来时编辑区必须开着（否则整窗一块面板都没有），焦点交回编辑区；聊天输入框/面板的
焦点标记一并清掉。展开时只把宽度还回去，不抢焦点 —— 调用方（M-上 / C-c C-p / Escape）
自己决定要不要进输入框。"
  (setf (frame-chat-visible-p frame) visible)
  (if visible
      (attach-chat-column frame)
      (detach-chat-column frame))
  (unless visible
    (setf (frame-chat-input-active frame) nil
          (frame-chat-transcript-active frame) nil)
    (unless (frame-editor-visible-p frame)
      (setf (frame-editor-visible-p frame) t)))
  (multiple-value-bind (width) (frame-window-dimensions frame)
    (sync-pane-widths frame width))
  (layout-after-change frame :refresh-panes refresh-panes)
  (refresh-ai-status-bar frame)
  visible)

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
    (setf (frame-chat-visible-p frame) t)
    (attach-chat-column frame))
  (setf (frame-editor-visible-p frame) visible)
  (multiple-value-bind (width) (frame-window-dimensions frame)
    (sync-pane-widths frame width))
  (when visible
    (setf (frame-chat-input-active frame) nil
          (frame-chat-transcript-active frame) nil))
  (layout-after-change frame :refresh-panes refresh-panes)
  ;; 顶栏的显示内容也跟着编辑区开合变（展开时只留身份，见 AI-STATUS-BAR.LISP）；
  ;; 布局那一趟已经整帧重画过，这里再显式刷一下，免得增量重画把顶栏漏掉。
  (refresh-ai-status-bar frame)
  visible)

(defun layout-after-change (frame &key (refresh-panes t))
  "改完窗格树之后：重排，再手工摆一次，然后重画各窗格内容（见 REFRESH-PANE-CONTENTS）。

切聊天面板那一块时只需要重排/摆位，随后由调用方显式刷新目标窗格；把
REFRESH-PANE-CONTENTS 也跑一遍会把整帧的文本窗格重新分析一遍，1.3 秒起步。
"
  (layout-frame-with-current-size frame)
  (place-windows frame)
  (when refresh-panes
    (refresh-pane-contents frame)))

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
  (eikonal.clim:redisplay-frame-panes frame :force-p t)
  (dolist (window (frame:windows frame))
    ;; UPDATE-VIEW 的方法特化在 **eikonal 的 clim-view** 上（本文件包里那个
    ;; `fundamental-view`），不是语法 view。以前这里多解了一层
    ;; `(eikonal.view view)` ✗ —— 于是没有适用方法 ✗：在脚手架里被 IGNORE-ERRORS
    ;; 吞掉（所以一直没发现 ✗），而官方启动直接崩在启动阶段 ✗，留下一个**僵尸窗口**
    ;; （画面还在、但没有客户端处理输入 ✗）——「键鼠完全没反应」就是这么来的 ✗。
    (ignore-errors
      (let ((view (eikonal.clim:stream-default-view window)))
        (when (typep view 'eikonal.clim.view)
          (update-view window view)))))
  ;; 聊天输入框那块窗格**不在 FRAME:WINDOWS 里**（见 GUI.LISP 的说明），所以上面那一圈
  ;; 走不到它，这里单独来一遍：分区、收合之后每块窗格的宽度都变了，不重排的话它会留着
  ;; 按旧宽度折的行。
  (let ((input (frame-chat-input frame)))
    (when (and input (eikonal.clim:sheet-grafted-p input))
      (ignore-errors
        (let ((view (eikonal.clim:stream-default-view input)))
          (when (typep view 'eikonal.clim.view)
            (update-view input view)))))))

(defmethod eikonal.clim:handle-event ((sheet eikonal.clim:sheet)
                                      (event resize-debounce-event))
  "Perform the deferred redraw of the last :size-changed tick.

The timer is one-shot; a later resize bumps *WINDOW-RESIZE-GENERATION*, so a
timer carrying an older generation is stale and is ignored.  The event is
delivered on the command loop, which is where drawing is allowed to happen."
  (let ((frame (ignore-errors (eikonal.clim:pane-frame sheet))))
    (when (and frame
               (typep frame 'eikonal)
               (eq sheet (eikonal.clim:frame-top-level-sheet frame))
               (eql (eikonal.clim.extensions:timer-event-qualifier event)
                    (gethash frame *window-resize-generation* 0)))
      (refresh-pane-contents frame))))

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

(defun clone-document-session-view (session)
  "同一 document 的新 session，复制当前 view state；分窗各窗独立光标/滚动。"
  (let ((new (base:make-document-session
              (base:session-document session)
              :mode (base:session-mode session)
              :backend (base:session-backend session)
              :read-only (base:session-read-only-p session)))
        (old-state (base:session-view-state session)))
    (setf (base:view-state-caret (base:session-view-state new))
          (base:view-state-caret old-state)
          (base:view-state-selection (base:session-view-state new))
          (base:view-state-selection old-state)
          (base:view-state-scroll (base:session-view-state new))
          (base:view-state-scroll old-state))
    new))

(defun split-surface-window (frame window direction)
  "把 surface 窗格分成两块，新块复用同一 session（共享光标/滚动）。"
  (let* ((old-session (document-surface-session window))
         (document (and old-session (base:session-document old-session)))
         (buffer (and (typep document 'base:buffer) document)))
    (unless (or buffer (typep document 'base:tree-document))
      (mini:display-message "这块 surface 没有可复制的 document")
      (return-from split-surface-window nil))
    (let ((rack (frame-split-rack frame))
          (vertical (eq direction :vertical)))
      (multiple-value-bind (group pane)
          (let ((eikonal.clim:*application-frame* frame))
            (make-window frame buffer vertical))
        (declare (ignore pane))
        (let* ((text (labels ((find-text (sheet)
                                       (or (and (typep sheet 'text-pane) sheet)
                                           (some #'find-text
                                                 (ignore-errors
                                                   (eikonal.clim:sheet-children
                                                    sheet))))))
                       (find-text group)))
               (scroller (and text (eikonal.clim:sheet-parent text)))
               (session old-session))
          (unless (and text scroller session)
            (mini:display-message "没法在这块 surface 上分窗")
            (return-from split-surface-window nil))
          (let ((surface (let ((eikonal.clim:*application-frame* frame))
                           (eikonal.clim:make-pane
                            'document-surface-pane
                            :display-function 'document-surface-display))))
            (setf (document-surface-session surface)
                  (clone-document-session-view session))
            (replace-scroller-child scroller text surface)
            ;; 和普通分窗一样把分组接到 rack。
            (if (eq (rack-direction rack) direction)
                (eikonal.clim:sheet-adopt-child rack group)
                (let ((outer (eikonal.clim:make-pane
                              (if vertical 'vrack-pane 'hrack-pane)))
                      (parent (eikonal.clim:sheet-parent rack)))
                  (replace-child parent rack outer)
                  (eikonal.clim:sheet-adopt-child outer rack)
                  (eikonal.clim:sheet-adopt-child outer group)
                  (setf (frame-split-rack frame) outer)))
            (push surface (frame-main-surface-extra-panes frame))
            (layout-after-change frame)
            (eikonal.clim:redisplay-frame-pane frame surface :force-p t)
            surface))))))

(defun split-window-in-frame (&optional (frame eikonal.clim:*application-frame*)
                       (direction :horizontal)
                       ;; EDITOR-WINDOW，不是 PRESENT-WINDOW：字交给聊天输入框时后者指的
                       ;; 是输入框，照着它分就把面板底下那个框分成两块了（见 GUI.LISP）。
                       (window (editor-window frame)))
  "把当前窗格一分为二：新的一块显示同一个缓冲区，插在旁边（:horizontal）或下面（:vertical）。

现有窗格一律不动，只**添兄弟**：同方向就往现有 rack 里加一个分组；换方向就造一个新的
外层 rack，把整个现有 rack 装进去。（这不是因为「搬动过的窗格不能重绘」——那个结论来自
量错坐标系；真正要紧的是每块文本窗格的父级必须是 scroller，见 MAKE-WINDOW。）"
  (when (typep window 'document-surface-pane)
    (return-from split-window-in-frame
      (split-surface-window frame window direction)))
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

(defun delete-window-in-frame (&optional (frame eikonal.clim:*application-frame*)
                        (window (editor-window frame)))
  "关掉 WINDOW；只剩一块时不动。"
  (let ((windows (frame:windows frame)))
    (when (and (> (length windows) 1) (member window windows))
      ;; 分窗出来的 surface 没有 view，不能走下面的 VIEW 清理路径。
      (when (typep window 'document-surface-pane)
        (cond
          ((member window (frame-main-surface-extra-panes frame))
           (let* ((group (window-group-of frame window))
                  (parent (and group (eikonal.clim:sheet-parent group))))
             (when parent
               (eikonal.clim:sheet-disown-child parent group)
               (tidy-after-removal parent frame)
               (setf (frame-main-surface-extra-panes frame)
                     (remove window (frame-main-surface-extra-panes frame)
                             :test #'eq))
               (layout-after-change frame)
               (eikonal.clim:redisplay-frame-panes frame :force-p t))))
          (t
           (mini:display-message "主 surface 窗格请先回 line view（C-c C-r）")))
        (return-from delete-window-in-frame window))
      (let* ((group (window-group-of frame window))
             (parent (eikonal.clim:sheet-parent group))
             (view (eikonal.view (eikonal.clim:stream-default-view window))))
        (eikonal.clim:sheet-disown-child parent group)
        (ignore-errors (base:hide-view view))
        (setf (base:views frame)
              (remove view (base:views frame) :test #'eq))
        ;; 收拾摘完之后留下的空壳与单孩子层（见 TIDY-AFTER-REMOVAL）。
        (tidy-after-removal parent frame)
        (layout-after-change frame)
        (eikonal.clim:redisplay-frame-panes frame :force-p t)))))

(defun delete-other-surface-windows (frame window)
  "在 surface 分窗里只留 WINDOW；若 WINDOW 是额外窗格，把它提升为主 surface。"
  (let ((primary (frame-main-surface-pane frame))
        (view (frame-main-surface-view frame)))
    (unless (eq window primary)
      (setf (frame-main-surface-pane frame) window
            (frame-main-surface-session frame)
            (document-surface-session window))
      ;; 主 surface 现在没有语法视图（T8d）；有视图时才记窗口。
      (when view
        (setf (base:window view) window))
      (let ((group (ignore-errors (window-group-of frame primary))))
        (when group
          (let ((parent (eikonal.clim:sheet-parent group)))
            (when parent
              (ignore-errors
                (eikonal.clim:sheet-disown-child parent group))))))
      (setf (frame-main-surface-extra-panes frame)
            (remove window (frame-main-surface-extra-panes frame) :test #'eq)))
    ;; 要摘的是**除 WINDOW 之外的所有窗格**：只按 extra-panes 摘的话，旧主 surface
    ;; 在被提升之后可能既不在 extra 里、又还挂在分栏树上（实测 C-M-1 后仍是两块）。
    (let ((removed (remove window (copy-list (frame:windows frame)) :test #'eq)))
      ;; 挂在被摘窗格上的语法视图也要摘掉：WINDOWS 会从 VIEW 表里把它们再列出来
      ;; （实测 C-M-1 之后仍能看到旧主 surface）。
      (setf (base:views frame)
            (remove-if (lambda (view)
                         (member (ignore-errors (base:window view))
                                 removed :test #'eq))
                       (base:views frame))))
    (dolist (other (remove window (copy-list (frame:windows frame)) :test #'eq))
      (let ((group (ignore-errors (window-group-of frame other))))
        (when group
          (let ((parent (eikonal.clim:sheet-parent group)))
            (when parent
              (ignore-errors
                (eikonal.clim:sheet-disown-child parent group)))))))
    (setf (frame-main-surface-extra-panes frame) nil)
    (ignore-errors (layout-after-change frame))
    (eikonal.clim:redisplay-frame-panes frame :force-p t)
    window))

(defun delete-other-windows-in-frame (&optional (frame eikonal.clim:*application-frame*)
                               (window (editor-window frame)))
  "只留 WINDOW，别的都关掉。"
  (if (and (frame-main-surface-pane frame)
           (typep window 'document-surface-pane))
      (delete-other-surface-windows frame window)
      (progn
        (dolist (other (frame:windows frame))
          (unless (eq other window)
            (delete-window-in-frame frame other)))
        window)))

;;; ---------------------------------------------------------------------------
;;; 命令与按键
;;; ---------------------------------------------------------------------------

(eikonal.editor.base:define-internal-command (com-split-window :name "Split window" :command-table eikonal)
    ((direction 'keyword :default :horizontal :prompt "direction"))
  "把当前窗格一分为二（:horizontal 并排，:vertical 上下）。"
  (split-window-in-frame eikonal.clim:*application-frame* direction))

(eikonal.editor.base:define-internal-command (com-delete-window :name "Delete window" :command-table eikonal) ()
  "关掉当前窗格（只剩一块时不动）。"
  (delete-window-in-frame eikonal.clim:*application-frame*))

(eikonal.editor.base:define-internal-command (com-delete-other-windows :name "Delete other windows"
                                               :command-table eikonal) ()
  "只留当前窗格。"
  (delete-other-windows-in-frame eikonal.clim:*application-frame*))

(eikonal.editor.base:define-user-command (split-window :name "Split window" :command-table eikonal)
    ((direction 'keyword :default :horizontal :prompt "direction"))
  "用户入口：把当前窗格一分为二（C-M-3 并排 / C-M-2 上下）。"
  (com-split-window direction))

(eikonal.editor.base:define-user-command (delete-window :name "Delete window" :command-table eikonal) ()
  "用户入口：关掉当前窗格（C-M-0）。"
  (com-delete-window))

(eikonal.editor.base:define-user-command (delete-other-windows :name "Delete other windows"
                                               :command-table eikonal) ()
  "用户入口：只留当前窗格（C-M-1）。"
  (com-delete-other-windows))

;;; C-M-2 上下分、C-M-3 左右分、C-M-0 关掉、C-M-1 只留一个（数字键那套是字号，
;;; 这里是 Meta 组合，不冲突）。
(bind-key 'global-table '(#\2 :control :meta) 'split-window :direction :vertical)
(bind-key 'global-table '(#\3 :control :meta) 'split-window :direction :horizontal)
(bind-key 'global-table '(#\0 :control :meta) 'delete-window)
(bind-key 'global-table '(#\1 :control :meta) 'delete-other-windows)

;;; C-x e：开/关右侧编辑区。**开窗默认是关**（只留聊天面板，见 FRAME 的 EDITOR-VISIBLE-P
;;; 与 SET-EDITOR-VISIBLE）。C-x 一族是文件那几条（C-x C-f / C-x C-s / C-x C-w /
;;; C-x C-x），C-x e 空着。
(eikonal.editor.base:define-internal-command (com-toggle-editor :name "Toggle the editor area"
                                        :command-table global-table) ()
  "开/关右侧编辑区：关掉时聊天面板铺满整幅（开窗默认就是关）。"
  (let* ((frame eikonal.clim:*application-frame*)
         (visible (not (frame-editor-visible-p frame))))
    (set-editor-visible frame visible)
    (mini:display-message
     "~a"
     (cond ((not visible) "编辑区：关（C-x e 再开）")
           ;; 窗口窄到编辑区只剩 0 宽：焦点会落回聊天输入框（见
           ;; EDITOR-AREA-VISIBLE-P），这里明说一句，免得看起来像按键没反应。
           ((editor-area-visible-p frame) "编辑区：开")
           (t "编辑区：放不下——先拉宽窗口")))))

(eikonal.editor.base:define-user-command (toggle-editor :name "Toggle the editor area"
                                               :command-table eikonal.editor.base::global-table) ()
  "用户入口：开/关右侧编辑区（C-x e）。"
  (com-toggle-editor))

(tbl:set-key 'toggle-editor 'global-table '((#\x :control) (#\e)))

;;; ---------------------------------------------------------------------------
;;; 窗口缩放
;;; ---------------------------------------------------------------------------

(defmethod eikonal.clim:handle-event :after
    ((sheet eikonal.clim:sheet) (event eikonal.clim:window-configuration-event))
  "窗口被窗口管理器缩放：按新尺寸重排内部各块（见 ON-WINDOW-RESIZE）。

**特化在最一般的 SHEET 上、再用「是不是这个 frame 的顶层 sheet」过滤**：顶层那一类
（TOP-LEVEL-SHEET-PANE）没有从 eikonal.clim 导出。顶层 sheet 的区域由这条事件更早的
方法设成新尺寸（见 COMPOSITION.LISP 的 HANDLE-EVENT），所以过滤通过之后读到的就是新宽高。

**为什么不是特化在顶层那一类上**：那样还得在 eikonal 侧引一堆没导出的符号；这里只需要
两个已导出的（HANDLE-EVENT、WINDOW-CONFIGURATION-EVENT、SHEET、PANE-FRAME）。

这一步跑在**命令循环线程**上（事件队列由命令循环里 minibuffer 的 STREAM-INPUT-WAIT 读，
见 dev/repl/eikonal-init.lisp），所以在里面重排/重画是安全的，与分区命令那条路一致。"
  (let ((frame (ignore-errors (eikonal.clim:pane-frame sheet))))
    (when (and frame
               (typep frame 'eikonal)
               (eq sheet (eikonal.clim:frame-top-level-sheet frame)))
      (on-window-resize frame))))
