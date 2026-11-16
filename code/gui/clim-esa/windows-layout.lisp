;;; 窗口布局：尺寸、宽度同步、分区 rack 的摆放。
;;; 窗格树的增删见 WINDOWS-TREE.LISP / WINDOWS-OPS.LISP。
(cl:in-package #:eikonal.editor.base)

;;; 上下分界单独一个类，就是为了**认得出它**：只剩一块窗格时要把它摘掉
;;; （见 SIMPLIFY-SINGLE-GROUP），靠类型找比靠「灰的、4 像素高」这种特征靠谱 ✓。
(defclass hseparator-pane (eikonal.clim:application-pane)
  ()
  (:default-initargs
   :background eikonal.clim:+gray+
   :height 4 :max-height 4 :min-height 4
   :display-time nil))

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

(defun sync-chat-transcript-surface-width (frame width)
  "把聊天转录 surface（以及它的 scroller）的宽度要求对齐到 WIDTH。

`make-chat-transcript-surface-pane` 创建时把宽写成固定的 `*window-width*`；编辑区打开
或窗口缩放后聊天列变成 392，但 surface 仍按 1120 排版，内容被外层裁剪槽切掉。
这里同时改 region 和空间要求：`document-surface-pane` 的 COMPOSE-SPACE 拿当前 region
宽当上限，只调 CHANGE-SPACE-REQUIREMENTS 会被旧 region 夹回去。

不处理 0 宽（聊天列收起）：那时保持自然宽，让 0 宽的裁剪槽负责裁剪。"
  (let ((pane (frame-chat-transcript-surface-pane frame)))
    (when (and pane (plusp width))
      (let ((current (with-noted-errors ("sync-chat-transcript-surface-width:current")
                       (round (eikonal.clim:bounding-rectangle-width pane)))))
        (when (and current (eql current width))
          (return-from sync-chat-transcript-surface-width pane)))
      (let* ((height (or (with-noted-errors ("sync-chat-transcript-surface-width:116")
                           (round (eikonal.clim:bounding-rectangle-height pane)))
                         *chat-scroll-height*))
             (region (eikonal.clim:make-rectangle* 0 0 width (max 1 height))))
        (setf (eikonal.clim:sheet-region pane) region)
        (eikonal.clim:change-space-requirements
         pane :width width :min-width width :max-width width)
        (let ((scroller (frame-chat-buffer-scroller frame)))
          (when scroller
            (setf (eikonal.clim:sheet-region scroller) region)
            (eikonal.clim:change-space-requirements
             scroller :width width :min-width width :max-width width)))))))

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
        (when (and chat (plusp chat-width))
          ;; 聊天 transcription surface 是独立窗格，不归 EDITOR 那棵 rack 管；
          ;; 它的宽必须在**这里**跟着 chat 宽度走（见 2026-11-16 GUI 审查 §1.1）。
          (sync-chat-transcript-surface-width frame chat-width)
          (when chat-width-changed
            (setf (frame-chat-content-width frame) chat-width)
            (eikonal.clim:change-space-requirements
             chat :width chat-width :min-width chat-width :max-width chat-width)))
        ;; 编辑区 rack 也要显式给宽：它的孩子（文本窗格）有最小宽，光把 region 设 0
        ;; 挡不住布局按孩子的最小宽重新撑开（实测窄窗口下 rack 又变成 290 宽）。
        (when rack
          (eikonal.clim:change-space-requirements
           rack :width editor-width :min-width editor-width :max-width editor-width)
          ;; **surface 的 region 要先放到目标尺寸**：DOCUMENT-SURFACE-PANE 的
          ;; COMPOSE-SPACE 把「当前 region 的宽」当作 max（防止输出历史把窗格撑大），
          ;; 而布局合并用户宽度时会把显式要求夹进这个 max。编辑区收起时 surface
          ;; 的 region 是 0/占位值，直接开编辑区就会把 rack 的 1039 夹成 100（实测
          ;; C-x e 之后正文按 76 像素折行）。先摆一次 region，COMPOSE-SPACE 报的
          ;; max 才是目标宽度；PLACE-WINDOWS 后面还会按同样尺寸再摆一次。
          (multiple-value-bind (frame-width frame-height)
              (frame-window-dimensions frame)
            (declare (ignore frame-width))
            (let ((row-height (max 0 (- frame-height (* 2 *bottom-bar-height*)))))
              (labels ((seed-surfaces (sheet width height)
                         (dolist (child (ignore-errors
                                         (eikonal.clim:sheet-children sheet)))
                           (if (typep child 'document-surface-pane)
                               (progn
                                 (setf (eikonal.clim:sheet-region child)
                                       (eikonal.clim:make-rectangle* 0 0 width height))
                                 ;; region 变了不会清父级的空间要求缓存；不清的话 rack
                                 ;; 仍按旧的小宽度组合，显式宽度又被夹回去。
                                 (ignore-errors
                                  (eikonal.clim:change-space-requirements child)))
                               (seed-surfaces child width height)))))
                ;; 与 PLACE-WINDOWS 的槽位算法一致：分区后每块分组只拿到自己的那份，
                ;; 不能把所有 surface 都按整幅宽去 seed。
                (if (rack-of-groups-p rack)
                    (let* ((children (eikonal.clim:sheet-children rack))
                           (n (length children))
                           (vertical (eq (rack-direction rack) :vertical)))
                      (loop for child in children
                            do (seed-surfaces
                                child
                                (if vertical editor-width (floor editor-width n))
                                (if vertical (floor row-height n) row-height))))
                    (seed-surfaces rack editor-width row-height))))))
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
  (push-focus-owner frame :help :pane (editor-window frame))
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
  (pop-focus-owner frame :help)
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
