;;; 窗口布局：尺寸、宽度同步、分区 rack 的摆放。
;;; 窗格树的增删见 WINDOWS-TREE.LISP / WINDOWS-OPS.LISP。
(cl:in-package #:eikonal.editor.base)

;; 拖动分界线时要把底栏 / 聊天状态行按新宽度刷一次；这两个函数在后面的系统里
;; （GUI.LISP 已加载，CHAT.LISP 还没），先说一声免得编译时当成没定义。
(declaim (ftype (function (t) t) refresh-info-panes refresh-chat-status))
(declaim (ftype (function (t) t) dired-info-height-for))
(declaim (ftype (function (t) t) frame-dired-info-pane))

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
       (let ((children (with-noted-errors () (eikonal.clim:sheet-children sheet))))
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
      (let ((current (with-noted-errors ()
                       (round (eikonal.clim:bounding-rectangle-width pane)))))
        (when (and current (eql current width))
          (return-from sync-chat-transcript-surface-width pane)))
      (let* ((height (or (with-noted-errors ()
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
                              (frame-help-full-window-p frame)
                              (frame-chat-column-width* frame))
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
             (info-separator (frame-info-separator frame))
             (breadcrumb (frame-breadcrumb frame))
             (dired-info (frame-dired-info-pane frame))
             (editor-column (frame-editor-column frame)))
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
            (let* ((scroll-height (max 0 (- frame-height (* 2 *bottom-bar-height*))))
                   (dired-info-height
                     (if (and editor-visible dired-info)
                         (dired-info-height-for scroll-height)
                         0))
                   (row-height (max 0 (- scroll-height
                                        (if editor-visible +breadcrumb-height+ 0)
                                        dired-info-height))))
              (labels ((seed-surfaces (sheet width height)
                         (dolist (child (with-noted-errors ()
                                         (eikonal.clim:sheet-children sheet)))
                           (if (typep child 'document-surface-pane)
                               (progn
                                 (setf (eikonal.clim:sheet-region child)
                                       (eikonal.clim:make-rectangle* 0 0 width height))
                                 ;; region 变了不会清父级的空间要求缓存；不清的话 rack
                                 ;; 仍按旧的小宽度组合，显式宽度又被夹回去。
                                 (with-noted-errors ()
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
        (when editor-column
          (multiple-value-bind (frame-width frame-height)
              (frame-window-dimensions frame)
            (declare (ignore frame-width))
            (let ((scroll-height
                    (max 0 (- frame-height (* 2 *bottom-bar-height*)))))
              (eikonal.clim:change-space-requirements
               editor-column :width editor-width :min-width 0
               :max-width (max 0 editor-width)
               :height scroll-height :min-height 0
               :max-height scroll-height))))
        (when breadcrumb
          ;; 编辑区收起/帮助整窗时宽高都 0：面包屑跟着消失，不占布局。
          (let ((crumb-width (if editor-visible editor-width 0))
                (crumb-height (if editor-visible +breadcrumb-height+ 0)))
            (eikonal.clim:change-space-requirements
             breadcrumb :width crumb-width :min-width 0
             :max-width (max 0 crumb-width)
             :height crumb-height :min-height 0 :max-height crumb-height)))
        (when dired-info
          ;; dired 临时页下半那块的摘要窗格：只在临时页存在时参与布局。
          (multiple-value-bind (frame-width frame-height)
              (frame-window-dimensions frame)
            (declare (ignore frame-width))
            (let* ((scroll-height (max 0 (- frame-height (* 2 *bottom-bar-height*))))
                   (info-height (if editor-visible
                                    (dired-info-height-for scroll-height)
                                    0))
                   (info-width (if editor-visible editor-width 0)))
              (eikonal.clim:change-space-requirements
               dired-info :width info-width :min-width 0
               :max-width (max 0 info-width)
               :height info-height :min-height 0 :max-height info-height))))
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
            (when (frame-breadcrumb frame)
              (setf (eikonal.clim:sheet-region (frame-breadcrumb frame))
                    (eikonal.clim:make-rectangle* 0 0 0 0)
                    (eikonal.clim:sheet-transformation (frame-breadcrumb frame))
                    (eikonal.clim:make-translation-transformation 0 0)))
            (when (frame-dired-info-pane frame)
              (setf (eikonal.clim:sheet-region (frame-dired-info-pane frame))
                    (eikonal.clim:make-rectangle* 0 0 0 0)
                    (eikonal.clim:sheet-transformation (frame-dired-info-pane frame))
                    (eikonal.clim:make-translation-transformation 0 0)))
            (when (frame-editor-column frame)
              (setf (eikonal.clim:sheet-region (frame-editor-column frame))
                    (eikonal.clim:make-rectangle* 0 0 window-width scroll-height)
                    (eikonal.clim:sheet-transformation (frame-editor-column frame))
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
              (window-column-widths window-width chat-visible visible
                                    nil (frame-chat-column-width* frame))
            (declare (ignorable chat-width))
            ;; 编辑区从窗口顶开始：AI 状态栏只在左边聊天列里，不占编辑区头顶。
            ;; 编辑区那一段顶上还有面包屑：rack 下移 crumb-height，高度相应减少。
            (let* ((scroll-height (- window-height (* 2 *bottom-bar-height*)))
                   (crumb-height (if visible +breadcrumb-height+ 0))
                   (info-height (if (and visible (frame-dired-info-pane frame))
                                    (dired-info-height-for scroll-height)
                                    0))
                   (editor-height (max 0 (- scroll-height crumb-height)))
                   (list-height (max 0 (- editor-height info-height))))
              (let ((separator (frame-panel-separator frame)))
                (when separator
                  (setf (eikonal.clim:sheet-region separator)
                        (eikonal.clim:make-rectangle* 0 0 separator-width scroll-height)
                        (eikonal.clim:sheet-transformation separator)
                        (eikonal.clim:make-translation-transformation
                         chat-width 0))))
              (let ((column (frame-editor-column frame)))
                (when column
                  (setf (eikonal.clim:sheet-region column)
                        (eikonal.clim:make-rectangle* 0 0 (max 0 editor-width)
                                                      scroll-height)
                        (eikonal.clim:sheet-transformation column)
                        (eikonal.clim:make-translation-transformation
                         (+ chat-width separator-width) 0))))
              (let ((crumb (frame-breadcrumb frame)))
                (when crumb
                  (setf (eikonal.clim:sheet-region crumb)
                        (eikonal.clim:make-rectangle* 0 0 (max 0 editor-width)
                                                      crumb-height)
                        (eikonal.clim:sheet-transformation crumb)
                        (eikonal.clim:make-translation-transformation 0 0))))
              (setf (eikonal.clim:sheet-transformation rack)
                    (eikonal.clim:make-translation-transformation
                     0 crumb-height))
              (place rack editor-width list-height)
              (let ((info (frame-dired-info-pane frame)))
                (when info
                  (setf (eikonal.clim:sheet-region info)
                        (eikonal.clim:make-rectangle* 0 0 (max 0 editor-width)
                                                      info-height)
                        (eikonal.clim:sheet-transformation info)
                        (eikonal.clim:make-translation-transformation
                         0 (+ crumb-height list-height))))))))))))

;;; ---------------------------------------------------------------------------
;;; 分界线：拖动它调整聊天列 / 编辑区的宽度
;;; ---------------------------------------------------------------------------
;;;
;;; 以前这条线是 1 px 的灰条，只负责分开两块面板，鼠标按不住。现在它是一条 6 px 的
;;; 抓取槽（视觉上仍是槽中间 1 px 的竖线）：按住左右拖，聊天列跟着变宽变窄，编辑区
;;; 拿走剩下的宽度。底栏那一段也是同一个类（角色 :BAR），所以上下两条线对齐。
;;;
;;; 鼠标离开抓取槽之后还能收到 motion：CLIM 会把 motion 复制给「按下的 sheet」
;;; （见 SILEX 的 DISTRIBUTE-EVENT），不必自己 GRAB-POINTER。

(defclass panel-separator-pane (eikonal.clim:application-pane)
  ((role :initarg :role :initform :page :reader panel-separator-role
         :documentation ":PAGE 主分隔（面板之间）或 :BAR 底栏那一段。两处的底色不同。")
   (hover-p :initform nil :accessor panel-separator-hover-p)
   (drag-start-abs-x :initform nil :accessor panel-separator-drag-start-abs-x)
   (drag-start-width :initform nil :accessor panel-separator-drag-start-width)
   (pending-width :initform nil :accessor panel-separator-pending-width)
   (resize-scheduled-p :initform nil :accessor panel-separator-resize-scheduled-p))
  (:default-initargs
   :background eikonal.clim:+white+
   ;; SDL2 把 :ARROW-WE 映射成左右箭头（见 backends/sdl2/utilities.lisp）。
   :pointer-cursor :arrow-we)
  (:documentation
   "聊天列与编辑区之间的可拖动分界线（宽 +PANEL-SEPARATOR-WIDTH+，视觉是居中 1 px 线）。"))

(defun panel-separator-dragging-p (pane)
  (and (panel-separator-drag-start-abs-x pane) t))

(defun panel-separator-background (pane)
  "抓取槽的底色：主分隔跟页面底色，底栏那一段跟状态栏底色（主题换了也跟着换）。"
  (ecase (panel-separator-role pane)
    (:page (or (with-noted-errors () (eikonal.clim:pane-background pane))
               eikonal.clim:+white+))
    (:bar (or (with-noted-errors () (eikonal.theme:face-background-ink :mode-line nil))
              eikonal.clim:+gray85+))))

(defun panel-separator-line-ink (pane)
  "槽中间那条竖线的墨色：平时淡灰，悬停加深，拖动时用强调色。"
  (cond
    ((panel-separator-dragging-p pane)
     (or (with-noted-errors () (eikonal.theme:face-ink :link :foreground nil))
         eikonal.clim:+blue+))
    ((panel-separator-hover-p pane)
     (eikonal.clim:make-gray-color 0.45))
    ((eq (panel-separator-role pane) :bar)
     (or (with-noted-errors () (eikonal.theme:face-ink :mode-line-inactive :foreground nil))
         (eikonal.clim:make-gray-color 0.62)))
    (t
     (eikonal.clim:make-gray-color 0.78))))

(defmethod eikonal.clim:handle-repaint ((pane panel-separator-pane) region)
  "先铺底色，再画槽中间那一像素竖线。"
  (declare (ignore region))
  (let* ((width (or (with-noted-errors ()
                      (round (eikonal.clim:bounding-rectangle-width pane)))
                    0))
         (height (or (with-noted-errors ()
                       (round (eikonal.clim:bounding-rectangle-height pane)))
                     0)))
    (when (and (plusp width) (plusp height))
      (eikonal.clim:draw-rectangle* pane 0 0 width height
                                    :filled t
                                    :ink (panel-separator-background pane))
      (let ((x (floor width 2)))
        (eikonal.clim:draw-line* pane x 0 x height
                                 :ink (panel-separator-line-ink pane)
                                 :line-thickness 1)))))

(defun panel-separator-pointer-x (pane event)
  "指针在**窗口坐标**里的 x。

分隔条自己会左右移动，用窗格内的局部 x 拖起来会自己追自己；按下时记的也是同一个
绝对坐标，所以先把窗格的当前平移加回去。"
  (let ((local (eikonal.clim:pointer-event-x event)))
    (multiple-value-bind (origin-x)
        (eikonal.clim:transform-position
         (eikonal.clim:sheet-native-transformation pane) 0 0)
      (+ local (round (or origin-x 0))))))

(defun clamp-chat-column-width (frame width)
  "把想要的聊天列宽夹到「两栏都还有地方」的范围里。"
  (let* ((window-width (or (nth-value 0 (frame-window-dimensions frame))
                           *window-width*))
         (min-chat (min +chat-column-min-width+ window-width))
         (min-editor (min +editor-column-min-width+ window-width))
         (max-chat (max min-chat
                        (- window-width +panel-separator-width+ min-editor))))
    (max min-chat (min max-chat (round width)))))

(defun current-chat-column-width (frame)
  "聊天列现在实际多宽（像素）；还没排过版就用用户选择 / 默认值。"
  (or (let ((slot (frame-chat-slot frame)))
        (when (and slot (eikonal.clim:sheet-grafted-p slot))
          (let ((width (with-noted-errors ()
                         (round (eikonal.clim:bounding-rectangle-width slot)))))
            (and width (plusp width) width))))
      (and (frame-chat-content-width frame)
           (plusp (frame-chat-content-width frame))
           (frame-chat-content-width frame))
      (frame-chat-column-width* frame)))

(defun resize-chat-column (frame width)
  "把聊天列设成 WIDTH 并立刻重排；返回夹紧后的宽度。

拖动中的 motion 只记目标宽度、由 PANEL-SEPARATOR-RESIZE-EVENT 合并后调到这里（一次
重排要 80–150 ms）；松开时同步调一次落定。SYNC 改各块的尺寸要求，LAYOUT 让
HORIZONTALLY 容器按新宽度分位置，PLACE-WINDOWS 修正在这棵树上不听话的分组摆放，最后
强制重画把挪动过的像素擦掉、文本窗格按新宽度重排。"
  (let* ((width (clamp-chat-column-width frame width))
         (changed (not (eql width (frame-chat-column-width frame)))))
    (when changed
      (setf (frame-chat-column-width frame) width
            ;; 退出时 FLUSH-WINDOW-POSITION 把这一份写进 config.lisp。
            *chat-column-width* width))
    (multiple-value-bind (window-width)
        (frame-window-dimensions frame)
      (sync-pane-widths frame window-width)
      (layout-frame-with-current-size frame)
      (place-windows frame)
      ;; 底栏两段与聊天状态行高度固定：旧宽度下的折行会被裁掉，显式刷一次。
      (refresh-info-panes frame)
      (refresh-chat-status frame)
      ;; **必须 FORCE**：不然 CLIM 只是把旧的输出记录重放一遍 —— 窗格宽度变了，画面
      ;; 却还是按旧宽度排的那一版（文字到边界就裁掉、不折行）。强制重画才会重新跑
      ;; DISPLAY-FUNCTION、按新宽度重排版面。
      (eikonal.clim:redisplay-frame-panes frame :force-p t))
    width))

(defmethod eikonal.clim:handle-event
    ((pane panel-separator-pane) (event eikonal.clim:pointer-button-press-event))
  (let ((button (with-noted-errors () (eikonal.clim:pointer-event-button event))))
    (when (or (null button)
              (= button eikonal.clim:+pointer-left-button+))
      (setf (panel-separator-drag-start-abs-x pane)
            (panel-separator-pointer-x pane event)
            (panel-separator-drag-start-width pane)
            (current-chat-column-width (eikonal.clim:pane-frame pane))
            ;; 上一次在窗口外松开时可能留下待处理的宽度：新一次按下先清掉。
            (panel-separator-pending-width pane) nil)
      (with-noted-errors ()
        (eikonal.clim:redisplay-frame-pane
         (eikonal.clim:pane-frame pane) pane :force-p t)))
    t))

(defmethod eikonal.clim:handle-event
    ((pane panel-separator-pane) (event eikonal.clim:pointer-motion-event))
  "按住时按绝对 x 的位移改聊天列宽，并限到约 60 Hz。

CLIM 会把 motion 复制给按下的 sheet（见 SILEX 的 DISTRIBUTE-EVENT），所以指针跑到
邻窗格里也照收；绝对 x 由 PANEL-SEPARATOR-POINTER-X 把窗格自己的位移加回去。"
  (let* ((frame (with-noted-errors () (eikonal.clim:pane-frame pane)))
         (start-x (panel-separator-drag-start-abs-x pane))
         (start-width (panel-separator-drag-start-width pane)))
    (when (and frame start-x start-width)
      ;; 一次重排要 80–150 ms（长文档：文本按新宽度重排 + 重画），所以不能每个 motion
      ;; 都同步做 —— 事件队列会越拖越长。这里只记「想要多宽」，最多每 80 ms 排一次
      ;; 重排事件；期间连发的 motion 合并成一次（见 PANEL-SEPARATOR-RESIZE-EVENT）。
      (setf (panel-separator-pending-width pane)
            (+ start-width (- (panel-separator-pointer-x pane event) start-x)))
      (panel-separator-schedule-resize pane)
      t)))

(defmethod eikonal.clim:handle-event
    ((pane panel-separator-pane) (event eikonal.clim:pointer-enter-event))
  (unless (panel-separator-hover-p pane)
    (setf (panel-separator-hover-p pane) t)
    (with-noted-errors ()
      (eikonal.clim:redisplay-frame-pane
       (eikonal.clim:pane-frame pane) pane :force-p t)))
  t)

(defmethod eikonal.clim:handle-event
    ((pane panel-separator-pane) (event eikonal.clim:pointer-exit-event))
  (when (panel-separator-hover-p pane)
    (setf (panel-separator-hover-p pane) nil)
    (with-noted-errors ()
      (eikonal.clim:redisplay-frame-pane
       (eikonal.clim:pane-frame pane) pane :force-p t)))
  t)

(defmethod eikonal.clim:handle-event
    ((pane panel-separator-pane) (event eikonal.clim:pointer-button-release-event))
  (let* ((frame (with-noted-errors () (eikonal.clim:pane-frame pane)))
         (start-x (panel-separator-drag-start-abs-x pane))
         (start-width (panel-separator-drag-start-width pane)))
    (when (and frame start-x start-width)
      ;; 最后一帧按**松开时的位置**落定（排队的重排事件可能晚到，直接同步做一次）。
      (setf (panel-separator-pending-width pane) nil)
      (resize-chat-column
       frame (+ start-width (- (panel-separator-pointer-x pane event) start-x)))
      (setf (panel-separator-drag-start-abs-x pane) nil
            (panel-separator-drag-start-width pane) nil)
      (with-noted-errors ()
        (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))
    t))


;;; ---------------------------------------------------------------------------
;;; 合并后的重排事件
;;; ---------------------------------------------------------------------------
;;;
;;; 拖动时每个 motion 都重排一次会让事件队列越积越长（长文档一次 80–150 ms）。
;;; 这里只记最新宽度，最多每 80 ms 排一个定时事件；期间连发的 motion 合并成一次。

(defclass panel-separator-resize-event (eikonal.clim:timer-event)
  ()
  (:documentation "One-shot timer event that applies the latest pending split width."))

(defparameter +panel-separator-resize-delay+ 0.08
  "拖动分界线时两次重排之间至少隔多少秒。")

(defun panel-separator-schedule-resize (pane)
  (unless (panel-separator-resize-scheduled-p pane)
    (let ((frame (with-noted-errors () (eikonal.clim:pane-frame pane))))
      (when frame
        (setf (panel-separator-resize-scheduled-p pane) t)
        (let ((top (eikonal.clim:frame-top-level-sheet frame)))
          (when top
            (with-noted-errors ()
              (eikonal.clim.extensions:schedule-event
               top
               (make-instance 'panel-separator-resize-event :sheet top)
               +panel-separator-resize-delay+))))))))

(defmethod eikonal.clim:handle-event
    ((sheet eikonal.clim:sheet) (event panel-separator-resize-event))
  "定时器到点：用当前 pending 宽度重排一次。

同 RESIZE-DEBOUNCE-EVENT：特化在最一般的 SHEET 上、按「是不是这帧的顶层 sheet」过滤；
事件在命令循环线程上处理，重排/重画都在这里做是安全的。"
  (let ((frame (with-noted-errors () (eikonal.clim:pane-frame sheet))))
    (when (and (typep frame 'eikonal)
               (eq sheet (eikonal.clim:frame-top-level-sheet frame)))
      (let ((pane (frame-panel-separator frame)))
        (when pane
          (setf (panel-separator-resize-scheduled-p pane) nil)
          (let ((width (panel-separator-pending-width pane)))
            (when (and width (panel-separator-dragging-p pane))
              (resize-chat-column frame width))))))))
