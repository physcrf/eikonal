;;; 窗口分区：在 frame 的布局里手工摆放/重排各文本窗格分组，并实现按行/列方向
;;; 分窗（split-window）、关窗、只留一个等命令。
(cl:in-package #:eikonal.clim.base)

;;; 窗口分区：一个 frame 里放多块文本窗格。
;;;
;;; 布局里那层 HRACK-PANE（装着 gutter + text-pane）是**可变**的：这个文件里的命令
;;; 往它里面加/减孩子。分区用的是「嵌套」——把当前窗格换成一个装着「它 + 新窗格」的
;;; rack，所以左右分和上下分可以任意组合（Emacs 的 C-x 2 / C-x 3 就是这样长出来的）。
;;;
;;; 每个新窗格有自己的 gutter 和自己的 view（同一个缓冲区可以有多个 view，各自记住
;;; 自己的显示状态）。窗格挂上 view 之后 frame:windows 就会把它算进去——那个方法
;;; 是遍历 (BASE:VIEWS FRAME) 里每个 view 的 window 槽，而 ATTACH-VIEW 会设上它。

(defun window-buffer (window)
  "WINDOW（一个文本窗格）现在显示的缓冲区。"
  (let ((view (eikonal.clim:stream-default-view window)))
    (when (typep view 'climacs-clim-view)
      (base:buffer (base:analyzer (climacs-view view))))))

(defun make-window (frame buffer group-class separator)
  "造一块新窗格，返回 (values 分组 窗格)。分组里是分界 + 装着窗格的 scroller。

窗格必须夹在**自己的 scroller** 里（见 GUI.LISP 的 MAKE-SCROLLED-WINDOW）：渲染代码
用 `(eikonal.clim:SHEET-PARENT pane)` 找可视区，而它假定那是个 scroller。

**不 attach view**：ATTACH-VIEW 要问窗格所属的 frame（eikonal.clim:PANE-FRAME），而窗格要接进
frame 的树之后才有 frame——调用者装好树再 attach。"
  (declare (ignore frame buffer))
  (let* ((pane (make-climacs-pane separator))
         (group (eikonal.clim:make-pane group-class)))
    (setf (eikonal.clim:stream-recording-p pane) nil)
    (setf (eikonal.clim:stream-end-of-line-action pane) :allow)
    (eikonal.clim:sheet-adopt-child group separator)
    (eikonal.clim:sheet-adopt-child group (make-scrolled-window pane))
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

(defun make-hseparator-pane ()
  "上下分区时两块之间的那条横线。

gutter 是竖着的（贴着左边的窄条），上下分用它当分界不对——所以单独来一条灰横条。"
  (eikonal.clim:make-pane 'eikonal.clim:application-pane
                  :background eikonal.clim:+gray+
                  :height 4 :max-height 4 :min-height 4
                  :display-time nil))

(defun rack-of-groups-p (sheet)
  "SHEET 是不是「装着一堆分组」的那层分区 rack。

分区 rack 的孩子是分组，分组的孩子是「分界 + 装着窗格的 scroller」——所以递归摆放时要
往下走到分组为止，**不能摆进分组里面**（那里面 gutter 和 scroller 的宽度比例由布局决定，
按等分去摆会把 12 像素的 gutter 抢掉一半）。"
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
旧 rack 内部的分组还是布局引擎摆的（实测：那样会得到两块重叠、都不绘制的窗格 ✗）。"
  (labels ((place (rack width height)
             ;; rack 自己贴着父容器的左上角。
             (setf (eikonal.clim:sheet-region rack)
                   (eikonal.clim:make-rectangle* 0 0 width height))
             (setf (eikonal.clim:sheet-transformation rack)
                   (eikonal.clim:make-translation-transformation 0 0))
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
    (let ((rack (frame-split-rack frame)))
      (when rack
        (place rack *window-width* *window-scroll-height*)))))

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
          (update-view window view))))))

(defun replace-child (parent old new)
  "把 PARENT 里的 OLD 换成 NEW。"
  (eikonal.clim:sheet-disown-child parent old)
  (eikonal.clim:sheet-adopt-child parent new))

(defun collapsible-rack-p (sheet)
  "SHEET 是不是「只剩一个孩子」的那层嵌套 rack——是的话应当把它拆掉。

CLIM 里没有通用的 rack-pane 类，只有 HRACK-PANE / VRACK-PANE。"
  (and (or (typep sheet 'eikonal.clim:hrack-pane) (typep sheet 'eikonal.clim:vrack-pane))
       (= (length (eikonal.clim:sheet-children sheet)) 1)))

(defun split-window (&optional (frame eikonal.clim:*application-frame*)
                       (direction :horizontal)
                       (window (frame:present-window frame)))
  "把当前窗格一分为二：新的一块显示同一个缓冲区，插在旁边（:horizontal）或下面（:vertical）。

现有窗格一律不动，只**添兄弟**：同方向就往现有 rack 里加一个分组；换方向就造一个新的
外层 rack，把整个现有 rack 装进去。（这不是因为「搬动过的窗格不能重绘」——那个结论来自
量错坐标系；真正要紧的是每块文本窗格的父级必须是 scroller，见 MAKE-WINDOW。）"
  (let* ((buffer (or (window-buffer window) (base::make-empty-standard-buffer)))
         (rack (frame-split-rack frame))
         (vertical (eq direction :vertical))
         (group-class (if vertical 'vrack-pane 'hrack-pane)))
    (multiple-value-bind (group pane)
        (make-window frame buffer group-class
                     (if vertical (make-hseparator-pane) (make-gutter-pane)))
      (if (eq (rack-direction rack) direction)
          ;; 同方向：新分组直接成为现有 rack 的兄弟
          (eikonal.clim:sheet-adopt-child rack group)
          ;; 换方向：新的外层 rack 把整个现有 rack 装进去
          (let ((outer (eikonal.clim:make-pane group-class))
                (parent (eikonal.clim:sheet-parent rack)))
            (eikonal.clim:sheet-disown-child parent rack)
            (eikonal.clim:sheet-adopt-child parent outer)
            (eikonal.clim:sheet-adopt-child outer rack)
            (eikonal.clim:sheet-adopt-child outer group)
            (setf (frame-split-rack frame) outer)))
      ;; 接进树之后才 attach view（ATTACH-VIEW 要 (eikonal.clim:PANE-FRAME pane)）
      (attach-view pane (make-instance 'fundamental-syntax:view :buffer buffer))
      (layout-after-change frame)
      (refresh-buffer-menu frame)
      pane)))

(defun window-group-of (frame window)
  "WINDOW 所属的那个分组——分区 rack 的直接孩子里包含 WINDOW 的那一个。

窗格现在夹在自己的 scroller 里（scroller 又和分界一起装在一个分组里），所以要把一块
窗格从布局里拿掉，得拿掉**整个分组**，不能只摘窗格。"
  (let ((rack (frame-split-rack frame)))
    (labels ((contains-p (sheet)
               (or (eq sheet window)
                   (some #'contains-p (ignore-errors (eikonal.clim:sheet-children sheet))))))
      (find-if #'contains-p (eikonal.clim:sheet-children rack)))))

(defun delete-window (&optional (frame eikonal.clim:*application-frame*)
                        (window (frame:present-window frame)))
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
        ;; 拆完只剩一个孩子的嵌套 rack 就没有意义了：把它拆掉，让那个孩子直接
        ;; 接到上一层（否则分区会越关越深）。
        ;;
        ;; **不要折到 split rack 以上**：那之上是 frame 的布局（`:LAYOUTS` 里的
        ;; VERTICALLY 等），把它们折掉会把整个 split rack 摘出树外——之后换方向分区时
        ;; `(SHEET-PARENT RACK)` 就是 NIL，`SHEET-DISOWN-CHILD` 直接报
        ;; NO-PRIMARY-METHOD。实测过。
        (loop for rack = parent then (eikonal.clim:sheet-parent rack)
              while (and rack
                         (not (eq rack (frame-split-rack frame)))
                         (collapsible-rack-p rack))
              do (let ((grand (eikonal.clim:sheet-parent rack))
                       (only (first (eikonal.clim:sheet-children rack))))
                   (when grand
                     ;; 先把这个孩子从 rack 里摘下来：还挂着 parent 就 adopt 会
                     ;; SHEET-ALREADY-HAS-PARENT。
                     (eikonal.clim:sheet-disown-child rack only)
                     (replace-child grand rack only))))
        (layout-after-change frame)
        (refresh-buffer-menu frame)
        (eikonal.clim:redisplay-frame-panes frame :force-p t)))))

(defun delete-other-windows (&optional (frame eikonal.clim:*application-frame*)
                               (window (frame:present-window frame)))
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
