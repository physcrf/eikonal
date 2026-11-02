;;; 可复用的 document surface：节点布局 + 光标 + 选区 + 滚动 + 会话。
;;;
;;; 这是 roadmap Phase B 的基座：窗格接收一个 DOCUMENT-SESSION（document + mode +
;;; backend + view state），不再直接接缓冲区。只读和可编辑是同一个类，差别只在
;;; session 的能力与 frame 用哪张命令表（只读表不绑编辑键）。
;;;
;;; 布局按 document revision / 宽度缓存；滚动只改 draw origin，不重新量版面。
;;; 光标、点击、选区都从 layout-document 的框读，像素 ↔ 节点位置仍由
;;; DOCUMENT-LAYOUT 的两条映射负责。行内对象先经 SESSION-OBJECT-AT 命中，再按
;;; mode 的 :OBJECT.EDIT 能力决定交给 INLINE-OBJECT-CLICK 还是只选中。
(cl:in-package #:eikonal.editor.base)

(defparameter +document-surface-inset+ 12
  "document surface 内容距离左/上边的留白（像素）。")

(defparameter *document-surface-line-break* :greedy
  "surface 的断行策略：:GREEDY（默认）或 :OPTIMAL。")
(defparameter *document-surface-justify-p* nil
  "surface 是否两端对齐（段末行除外）。")
(defparameter *document-surface-cjk-spacing-p* nil
  "surface 是否在 CJK 与拉丁字母/数字之间加间距。")

(defparameter +document-surface-selection-ink+
  (eikonal.clim:make-rgb-color 0.80 0.88 1.00)
  "选区的兜底色；主题有 `region` face 时优先用主题。")

(defstruct (document-layout-box
             (:constructor make-document-layout-box
                 (&key kind node-index (start 0) (end 0) text context object
                       (x 0) (y 0) (width 0) (ascent 0) (descent 0))))
  "命中测试的结果框：:TEXT / :OBJECT / :BLOCK 在世界坐标里的位置。

X/Y 是左上角；ASCENT/DESCENT 相对基线。TEXT 是可见子串，START/END 是
text-run 内偏移；OBJECT 是行内对象；BLOCK 的 ASCENT 是整块高度。"
  (kind :text :read-only t)
  (node-index 0 :type (integer 0 *) :read-only t)
  (start 0 :type (integer 0 *) :read-only t)
  (end 0 :type (integer 0 *) :read-only t)
  (text "" :read-only t)
  (context nil :read-only t)
  (object nil :read-only t)
  (x 0 :read-only t)
  (y 0 :read-only t)
  (width 0 :read-only t)
  (ascent 0 :read-only t)
  (descent 0 :read-only t))

;;; ---------------------------------------------------------------------------
;;; 窗格
;;; ---------------------------------------------------------------------------

(defclass document-surface-pane (eikonal.clim:application-pane)
  ((session :initarg :session :initform nil :accessor document-surface-session)
   ;; 最近一次量出的版面；布局原点固定在内容左上角，滚动只影响绘制原点。
   (layout :initform nil :accessor document-surface-pane-layout)
   (layout-document :initform nil)
   (layout-revision :initform :none)
   (layout-width :initform :none)
   (layout-annotation-count :initform :none)
   (layout-typeset-p :initform nil)
   (layout-line-break :initform :none)
   (layout-justify :initform :none)
   (layout-cjk-spacing :initform :none)
   (typeset-metrics :initform nil)
   (content-height :initform 0 :accessor document-surface-content-height)
   ;; 聊天等专用外观的绘制钩子：正文之前画背景（气泡/卡片/表格框），正文之后画
   ;; 前景（右侧时间/图标）。默认 NIL = 不画，surface 仍是通用文档窗格。
   (background-painter :initform nil :accessor document-surface-background-painter)
   (foreground-painter :initform nil :accessor document-surface-foreground-painter)
   ;; 段落样式（宽度/对齐/间距）；聊天用它把用户消息按主题的 82% 宽右对齐。
   (paragraph-style :initform nil :accessor document-surface-paragraph-style)
   ;; 主题化外观的交互区（代码卡/表格的“复制”按钮）与当前悬停项；默认 NIL。
   (action-regions :initform nil :accessor document-surface-action-regions)
   (hover-action :initform nil :accessor document-surface-hover-action)
   ;; 选区的锚点（Emacs 的 mark）；NIL 表示没有活动选区。
   (mark :initform nil :accessor document-surface-mark)
   ;; 这一屏真正画到的动画行内对象：(OBJECT X1 Y1 X2 Y2 TOKEN)。
   (animation-objects :initform nil :accessor document-surface-animation-objects)
   (animation-pending-p :initform nil :accessor document-surface-animation-pending-p)
   (animation-generation :initform 0 :accessor document-surface-animation-generation))
  (:default-initargs
   :display-time t
   :background eikonal.clim:+white+
   ;; **正文样式必须显式给**：不写就落到 CLIM 的 `:SANS-SERIF :ROMAN :NORMAL`
   ;; （字号表里 :NORMAL = 18），比 eikonal 的 `*DEFAULT-TEXT-STYLE*`（:FIX
   ;; :ROMAN 26）小一大截，字体族也换了。老 `text-pane` 的 default-initargs 里有
   ;; 这一条；surface 取代它之后漏掉了 —— 聊天输入框/对话区/主编辑区一起变小
   ;; （2026-10-31 用户报「聊天框字体比老界面小了很多」）。26 也决定行高，聊天输入
   ;; 卡片的三行高（*CHAT-INPUT-HEIGHT*）本来就是按 26 算的。
   :text-style *default-text-style*
   :width 900
   :height 700)
  (:documentation
   "显示一个 DOCUMENT-SESSION 的窗格：布局、光标、选区、滚动都在这里。

只读会话与可编辑会话共用这个类；`DOCUMENT-SURFACE-EDITABLE-P` 决定命令表，
`SESSION-EDIT` 决定实际能不能写。"))

(defmethod eikonal.clim:compose-space ((pane document-surface-pane)
                                        &key width height)
  "surface 的尺寸跟着 viewport，而不是按输出历史长高（T8d：主窗格也用它）。"
  (multiple-value-bind (current-width current-height)
      (eikonal.clim:bounding-rectangle-size pane)
    (let* ((width (or width
                      (and (realp current-width) (plusp current-width)
                           (< current-width 1000000) current-width)
                      eikonal.editor.base::*editor-pane-width*))
           (height (or height
                       (and (realp current-height) (plusp current-height)
                            (< current-height 1000000) current-height)
                       eikonal.editor.base::*editor-scroll-height*)))
      (eikonal.clim:make-space-requirement
       ;; MIN 给 0：编辑区收起时分组宽就是 0（最小 1 会把 rack 撑成 1 像素，
       ;; 「编辑区 rack 宽 0」这条不变量就破了）。
       :width width :min-width 0 :max-width width
       :height height :min-height 0 :max-height height))))

(defmethod eikonal.clim:resize-sheet ((pane document-surface-pane) width height)
  "surface 的 region 钉在 (0,0)-(WIDTH,HEIGHT)。"
  (setf (eikonal.clim:sheet-region pane)
        (eikonal.clim:make-rectangle* 0 0 width height)))

(defgeneric document-surface-pane-of-frame (frame)
  (:documentation "FRAME 里显示 document 的窗格；非 document frame 返回 NIL。"))

(defmethod document-surface-pane-of-frame ((frame t))
  (declare (ignore frame))
  nil)

(defgeneric document-surface-frame-session (frame)
  (:documentation "FRAME 持有的 session；窗格还没造好时用它选命令表。"))

(defmethod document-surface-frame-session ((frame t))
  (declare (ignore frame))
  nil)

(defgeneric document-surface-focus-pane (frame)
  (:documentation
   "FRAME 里**字现在打给谁**的那块 document surface；不是 surface 就给 NIL。

   默认方法给 NIL；EIKONAL frame 在 GUI.LISP 里补一条（它知道聊天输入框、聊天对话区
   那几块窗格和焦点开关）。命令按**焦点**找窗格，不按「哪块是主窗格」—— 聊天对话区、
   聊天输入框、帮助页都可能拿走按键，而主 surface 这时可能根本看不见。")
  (:method ((frame t))
    (declare (ignore frame))
    nil))

(defun document-surface-current-pane ()
  "当前 frame 里**字现在打给谁**的那块 document surface；没有就 NIL。

以前这里直接返回 frame 的主 surface，于是焦点在聊天对话区时按方向键移动的是编辑区那根
看不见的光标，对话区纹丝不动（用户 2026-11-02 报「光标在聊天框（输入框上面）时无法
移动」）。现在先问焦点，问不到才回落到主 surface。"
  (let ((frame eikonal.clim:*application-frame*))
    (or (and frame (document-surface-focus-pane frame))
        (document-surface-pane-of-frame frame))))

(defmethod base:view-document-session ((pane document-surface-pane))
  "窗格 → 它显示的 session；包（math/link）靠这一条找每窗状态。"
  (document-surface-session pane))

(defun current-document-session ()
  "当前编辑上下文里的 document session；没有就 NIL。

先看当前窗口是不是 document surface；不是（例如焦点在迷你缓冲/聊天输入框）时
回落到 frame 的主 surface。扩展拿它取 view state，不直接碰 frame 内部槽。"
  (let* ((window (ignore-errors (frame:current-window)))
         (view (and window (ignore-errors (eikonal.clim:stream-default-view window))))
         (session (and view (base:view-document-session view))))
    (or session
        (let ((pane (document-surface-current-pane)))
          (and pane (document-surface-session pane))))))

(defun current-view-state ()
  "当前 document session 的 view state；没有 session 就 NIL。"
  (let ((session (current-document-session)))
    (and session (base:session-view-state session))))

(defun document-surface-document (pane)
  (let ((session (document-surface-session pane)))
    (and session (base:session-document session))))

(defun %document-surface-session-editable-p (session)
  (and session
       (not (base:session-read-only-p session))
       (let ((mode (base:session-mode session)))
         (and (base:mode-document-editable-p mode)
              (base:mode-allows-operation-p mode :insert-text)))))

(defun document-surface-editable-p (pane)
  "PANE 的 session 是否真的可以编辑文本。

只读会话即使能力表里还留着 `:TEXT.EDIT` 也返回 NIL；命令表据此选择只读表。"
  (%document-surface-session-editable-p (document-surface-session pane)))

(defun document-surface-wrap-width (pane)
  (let ((width (ignore-errors
                 (round (eikonal.clim:bounding-rectangle-width pane)))))
    (and width
         (> width (* 2 +document-surface-inset+))
         (- width (* 2 +document-surface-inset+)))))

;;; ---------------------------------------------------------------------------
;;; 布局缓存
;;; ---------------------------------------------------------------------------

(defun document-surface-invalidate-layout (pane)
  "丢掉 PANE 的版面缓存；下一次 display / 命中测试重新量。"
  (setf (document-surface-pane-layout pane) nil
        (slot-value pane 'layout-document) nil
        (slot-value pane 'layout-revision) :none
        (slot-value pane 'layout-width) :none
        (slot-value pane 'layout-annotation-count) :none
        (slot-value pane 'layout-typeset-p) nil
        (slot-value pane 'layout-line-break) :none
        (slot-value pane 'layout-justify) :none
        (slot-value pane 'layout-cjk-spacing) :none
        ;; 度量缓存也一起丢：字号/字体/主题变了，旧的 metrics 对象会一直量回旧值。
        (slot-value pane 'typeset-metrics) nil)
  ;; 版面重排/换 session 后旧动画链作废；下一次显示重新登记并排时钟。
  (incf (document-surface-animation-generation pane))
  (setf (document-surface-animation-pending-p pane) nil
        (document-surface-animation-objects pane) nil)
  pane)

(defun document-surface-typeset-metrics (pane)
  (or (slot-value pane 'typeset-metrics)
      (setf (slot-value pane 'typeset-metrics) (make-clim-metrics pane))))

(defun %document-surface-annotation-key (document)
  "版面缓存用的注解指纹：位置变了就得重排（样式按 span 生效）。"
  (mapcar (lambda (annotation)
            (list (eikonal.document:document-position-index
                   (eikonal.document:annotation-start annotation))
                  (eikonal.document:document-position-offset
                   (eikonal.document:annotation-start annotation))
                  (eikonal.document:document-position-index
                   (eikonal.document:annotation-end annotation))
                  (eikonal.document:document-position-offset
                   (eikonal.document:annotation-end annotation))))
          (eikonal.document:document-annotations document)))

(defun document-surface-layout (pane)
  "PANE 的版面；document 身份 / revision / 宽度 / 注解指纹没变就复用上一次的。

版面量在内容原点（x = inset, y = 0）；滚动只改绘制原点，所以滚动一格不会重新排版。
document 身份也必须进缓存键：流式刷新会换一个 revision 仍为 0 的新 document，
只看 revision 会命中旧几何；注解决定样式，span 位置变了也要重排。
"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session))))
    (when document
      (let* ((revision (eikonal.document:document-revision document))
             (width (document-surface-wrap-width pane))
             (annotation-key (%document-surface-annotation-key document)))
        (if (and (document-surface-pane-layout pane)
                 (eq document (slot-value pane 'layout-document))
                 (eql revision (slot-value pane 'layout-revision))
                 (equal width (slot-value pane 'layout-width))
                 (equal annotation-key
                        (slot-value pane 'layout-annotation-count))
                 (eql *document-surface-line-break*
                      (slot-value pane 'layout-line-break))
                 (eql *document-surface-justify-p*
                      (slot-value pane 'layout-justify))
                 (eql *document-surface-cjk-spacing-p*
                      (slot-value pane 'layout-cjk-spacing)))
            (document-surface-pane-layout pane)
            (let ((layout
                    (eikonal.typesetting:typeset-document
                     document
                     (document-surface-typeset-metrics pane)
                     :width (or width 800)
                     :line-break *document-surface-line-break*
                     :justify *document-surface-justify-p*
                     :cjk-spacing *document-surface-cjk-spacing-p*
                     :paragraph-style (document-surface-paragraph-style pane))))
              (setf (document-surface-pane-layout pane) layout
                    (slot-value pane 'layout-document) document
                    (slot-value pane 'layout-revision) revision
                    (slot-value pane 'layout-width) width
                    (slot-value pane 'layout-typeset-p) t
                    (slot-value pane 'layout-annotation-count) annotation-key
                    (slot-value pane 'layout-line-break)
                    *document-surface-line-break*
                    (slot-value pane 'layout-justify)
                    *document-surface-justify-p*
                    (slot-value pane 'layout-cjk-spacing)
                    *document-surface-cjk-spacing-p*)
              layout))))))

(defun document-surface-content-height-for (layout)
  (+ (eikonal.typesetting:layout-height layout)
     (* 2 +document-surface-inset+)))

;;; ---------------------------------------------------------------------------
;;; 光标与选区
;;; ---------------------------------------------------------------------------

(defun document-surface-caret (pane)
  "PANE 的光标，折成规范位置；空文档给 (0,0)。

**INDEX == 节点数是合法位置**（文档末尾）：BUFFER-DOCUMENT-POSITION 把「行尾」折成
下一个节点的下标，整篇末尾就是 `(count, 0)`。以前这里把下标夹到 `(1- count)`，于是
`abc` 的光标从 `(1,0)` 变成 `(0,0)` —— 下一个字插到 a 前面，打字得到 `ba`；光标也
一直画在最后一个字上（2026-10-31 实测）。这里负数/越界夹回范围内，文档末尾折成
最后一个节点上能画出来的位置（见下面的 COND）。"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (state (and session (base:session-view-state session))))
    (when (and document state)
      (let* ((count (eikonal.document:document-node-count document))
             (caret (base:view-state-caret state))
             (index (min (max 0 (eikonal.document:document-position-index caret))
                         count))
             (offset (max 0 (eikonal.document:document-position-offset caret))))
        (cond
          ((zerop count)
           (eikonal.document:make-document-position 0 0))
          ;; 文档末尾（下标 = 节点数）：末节点是文字就折成「那个文字节点的末尾」，
          ;; 这样光标画在最后一个字**后面**，下一个字也接在后面（不是折回开头）。
          ;; 末节点是换行/对象时保留 (count,0) —— 那正是「换行之后」的位置，
          ;; 折回上一个节点会把新行打成上一行的结尾。
          ((>= index count)
           (let* ((last (1- count))
                  (node (eikonal.document:document-node-at document last)))
             (if (eq (eikonal.document:node-kind node) :text)
                 (eikonal.document:make-document-position
                  last (length (eikonal.document:node-text node)))
                 (eikonal.document:make-document-position count 0))))
          (t
           (let ((node (eikonal.document:document-node-at document index)))
             (if (eq (eikonal.document:node-kind node) :text)
                 (eikonal.document:make-document-position
                  index (min offset (length (eikonal.document:node-text node))))
                 (eikonal.document:make-document-position index 0)))))))))

(defun document-surface-caret-pixels (pane layout node-index offset)
  "光标像素位置（typeset layout）。

空文档没有行，LAYOUT-CARET 给 NIL；这里按窗格字体的 ascent/descent 造一个行高，
否则空缓冲区里根本看不见光标（连点进去都不知道该往哪打字）。"
  (if (or (null layout)
          (zerop (length (eikonal.typesetting:layout-lines layout))))
      (let ((style (ignore-errors (eikonal.clim:medium-text-style pane))))
        (values +document-surface-inset+
                0
                (or (and style
                         (ignore-errors
                           (eikonal.clim:text-style-ascent style pane)))
                    0)
                (or (and style
                         (ignore-errors
                           (eikonal.clim:text-style-descent style pane)))
                    0)))
      (multiple-value-bind (x y ascent descent)
          (eikonal.typesetting:layout-caret
           layout (eikonal.document:make-document-position node-index offset))
        (values (and x (+ x +document-surface-inset+)) y ascent descent))))

(defun %document-surface-ordered-range (first second)
  (if (eikonal.document:position<= first second)
      (eikonal.document:make-document-range first second)
      (eikonal.document:make-document-range second first)))

(defun document-surface-selection (pane)
  (let ((session (document-surface-session pane)))
    (and session (base:view-state-selection (base:session-view-state session)))))

(defun document-surface-set-selection (pane range)
  "直接设置选区；调用方负责 range 合法。"
  (let ((session (document-surface-session pane)))
    (when session
      (base:ensure-document-operation session :select)
      (setf (base:view-state-selection (base:session-view-state session)) range)
      range)))

(defun %document-surface-sync-buffer-point (session position)
  "document 是 buffer 时，把它的 cluffer point 挪到 POSITION 的纯文本偏移处。

光标在 surface 上只有 view state；模式行的行号、`C-g` 的选区取消、isearch 审计读的
`CURSOR-POSITION` 都还在 cluffer 的 point 上，两边不同步就会出现「搜索跳过去了但
行号/光标没动」。"
  (let ((document (and session (eikonal.base:session-document session))))
    (when (typep document 'base:standard-buffer)
      (let* ((flat (document-surface-flat-position document position))
             (text (eikonal.document:document-plain-text document))
             (line 0)
             (column 0))
        (loop for index below (min flat (length text))
              do (if (char= (char text index) #\Newline)
                     (progn (incf line) (setf column 0))
                     (incf column)))
        (ignore-errors
          (eikonal.text.editing:move-cursor-to-line
           (eikonal.text.editing:point document) line column))))))

(defun document-surface-set-caret (pane position)
  "移动光标；有 mark 时把选区更新为 mark..POSITION，否则清掉选区。"
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session))))
    (when state
      (setf (base:view-state-caret state) position)
      (%document-surface-sync-buffer-point session position)
      (let ((mark (document-surface-mark pane)))
        (setf (base:view-state-selection state)
              (and mark (%document-surface-ordered-range mark position)))))
    position))

(defun document-surface-set-mark (pane)
  "把选区锚点放到当前光标；返回 mark。"
  (let ((session (document-surface-session pane)))
    (when session
      (base:ensure-document-operation session :select)
      (let ((mark (document-surface-caret pane)))
        (setf (document-surface-mark pane) mark
              (base:view-state-selection (base:session-view-state session)) nil)
        mark))))

(defun document-surface-clear-mark (pane)
  (let ((session (document-surface-session pane)))
    (setf (document-surface-mark pane) nil)
    (when session
      (setf (base:view-state-selection (base:session-view-state session)) nil))
    pane))

(defun document-surface-select-object (pane index)
  "只选中 INDEX 处的节点（不进入对象编辑）。"
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session)))
         (start (eikonal.document:make-document-position index 0))
         (end (eikonal.document:make-document-position (1+ index) 0)))
    (when state
      (base:ensure-document-operation session :select)
      (setf (base:view-state-caret state) start
            (base:view-state-selection state)
            (eikonal.document:make-document-range start end)
            (document-surface-mark pane) nil))
    start))

(defun %document-surface-normalize-position (document position)
  "选区端点折成 fragment 合法的节点边界（行尾 = 下一节点 0）。"
  (let ((index (eikonal.document:document-position-index position))
        (offset (eikonal.document:document-position-offset position)))
    (let ((node (and (< index (eikonal.document:document-node-count document))
                     (eikonal.document:document-node-at document index))))
      (cond
        ((and node (eq (eikonal.document:node-kind node) :text))
         (if (>= offset (length (eikonal.document:node-text node)))
             (eikonal.document:make-document-position (1+ index) 0)
             (eikonal.document:make-document-position index offset)))
        ((and node (plusp offset))
         (eikonal.document:make-document-position index 0))
        (t position)))))

(defun %document-surface-normalize-range (document range)
  (let* ((start (%document-surface-normalize-position
                 document (eikonal.document:document-range-start range)))
         (end (%document-surface-normalize-position
               document (eikonal.document:document-range-end range))))
    (if (eikonal.document:position<= start end)
        (eikonal.document:make-document-range start end)
        (eikonal.document:make-document-range end start))))

(defun document-surface-copy (pane)
  "把当前选区复制成 document fragment 并放入 kill ring；没有选区给 NIL。

只读 session 也能复制：`:COPY` 不是编辑操作，`ENSURE-DOCUMENT-OPERATION` 对它不看
可编辑门。
"
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session)))
         (range (and state (base:view-state-selection state))))
    (when (and session range (not (eikonal.document:range-empty-p range)))
      (base:ensure-document-operation session :copy)
      (let* ((document (base:session-document session))
             (fragment (eikonal.document:document-fragment
                        document
                        (%document-surface-normalize-range document range))))
        (base:kill-ring-push fragment)
        fragment))))

;;; ---------------------------------------------------------------------------
;;; 滚动
;;; ---------------------------------------------------------------------------

(defun document-surface-scroll-limit (pane)
  (let* ((layout (document-surface-layout pane))
         (content-height (and layout
                              (document-surface-content-height-for layout)))
         (pane-height (or (ignore-errors
                            (round (eikonal.clim:bounding-rectangle-height
                                    pane)))
                          0)))
    (max 0 (- (or content-height 0) pane-height))))

(defun document-surface-scroll-to (pane position)
  "把内容滚到绝对像素 POSITION，并重画；返回值是夹紧后的滚动量。"
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session))))
    (when state
      (let ((new (max 0 (min (document-surface-scroll-limit pane) position))))
        (setf (base:view-state-scroll state) new)
        (document-surface-refresh pane)
        ;; 重画会按当时的窗格高度再夹一次；返回真正生效的值，而不是夹之前的猜测。
        (base:view-state-scroll state)))))

(defun document-surface-scroll (pane delta)
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session))))
    (when state
      (document-surface-scroll-to
       pane (+ (base:view-state-scroll state) delta)))))

(defun document-surface-ensure-caret-visible (pane)
  "光标跑出可视区时滚动到它；返回新的滚动量。"
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session)))
         (layout (document-surface-layout pane)))
    (when (and state layout)
      (let* ((caret (document-surface-caret pane))
             (index (eikonal.document:document-position-index caret))
             (offset (eikonal.document:document-position-offset caret))
             (pane-height (or (ignore-errors
                                (round (eikonal.clim:bounding-rectangle-height
                                        pane)))
                              0))
             (scroll (base:view-state-scroll state))
             (draw-y (- +document-surface-inset+ scroll)))
        (multiple-value-bind (x y ascent descent)
            (document-surface-caret-pixels pane layout index offset)
          (declare (ignore x descent))
          (when (and y (plusp pane-height))
            (let ((top (+ y draw-y))
                  (bottom (+ y draw-y ascent)))
              (cond ((< top +document-surface-inset+)
                     (setf (base:view-state-scroll state)
                           (max 0 (- scroll
                                     (- +document-surface-inset+ top)))))
                    ((> bottom (- pane-height +document-surface-inset+))
                     (setf (base:view-state-scroll state)
                           (min (document-surface-scroll-limit pane)
                                (+ scroll
                                   (- bottom
                                      (- pane-height
                                         +document-surface-inset+))))))))))
        (base:view-state-scroll state)))))

;;; ---------------------------------------------------------------------------
;;; 绘制
;;; ---------------------------------------------------------------------------

(defun document-surface-selection-ink ()
  (or (ignore-errors (theme:face-ink :region :background nil))
      +document-surface-selection-ink+))

(defun %document-surface-text-width (pane text context)
  (nth-value 0 (text-render-metrics
                text pane (render-context-text-style context))))

(defun document-surface-draw-selection (pane layout draw-y)
  "在 (X, Y) 之前把选区的底色画在文字下面。"
  (let* ((session (document-surface-session pane))
         (range (and session
                     (base:view-state-selection
                      (base:session-view-state session)))))
    (when (and range (not (eikonal.document:range-empty-p range)))
      (let ((ink (document-surface-selection-ink)))
        (dolist (rect (eikonal.typesetting:layout-selection-rects layout range))
          (destructuring-bind (x y width height) rect
            (eikonal.clim:draw-rectangle* pane
                                          (+ x +document-surface-inset+)
                                          (+ y draw-y)
                                          (+ x +document-surface-inset+ width)
                                          (+ y draw-y height)
                                          :filled t :ink ink)))))))

(defun %document-surface-text-editing (pane)
  "输入法正在组合的 (values TEXT CARET)；没有就 NIL。"
  (ignore-errors
    (let ((port (eikonal.clim:port pane)))
      (when port
        (eikonal.clim:text-editing-state port pane)))))

(defun document-surface-caret-ink ()
  "光标块的颜色：主题 `cursor' face 的**背景**（白底上那个蓝），取不到才用旧常量。

不要用 `:foreground'：那是反白文字的白，画在白底上等于没有光标。"
  (or (ignore-errors (theme:face-ink :cursor :background nil))
      (eikonal.clim:make-rgb-color 0.28 0.47 1.00)))

(defun document-surface-caret-text-ink ()
  "光标块里那个反白字的颜色（主题 `cursor' face 的前景）。"
  (or (ignore-errors (theme:face-ink :cursor :foreground nil))
      eikonal.clim:+white+))

(defun document-surface-caret-block-insets (ascent descent)
  "光标块从行盒上下各让进多少像素：上 10%、下 5%。

与其线宽和字高匹配，字号/UI 缩放一变也不会显得顶着行边（与旧编辑区光标的取法一致）。"
  (let ((height (+ ascent descent)))
    (values (round (* height 0.10))
            (round (* height 0.05)))))

(defun document-surface-caret-cell (layout node-index offset)
  "光标所在格的 (values WIDTH CHARACTER STYLE)；行尾/对象上没有字符时给 NIL。

WIDTH 是格宽（不是固定 2px），CHARACTER 是光标下那个要反白的字符，STYLE 是它的
text style。OFFSET 正好落在两个盒的边界时取**右边**那个（Emacs 的方块光标画在
point 之后那个字上）。"
  (let ((range (ignore-errors
                 (eikonal.typesetting:layout-line-range-for-node layout node-index))))
    (when range
      (loop for line-index from (car range) below (cdr range)
            for line = (aref (eikonal.typesetting:layout-lines layout) line-index)
            do (loop for box in (eikonal.typesetting:line-box-boxes line)
                     when (and (eikonal.typesetting:text-box-p box)
                               (= (eikonal.typesetting:text-box-node-index box)
                                  node-index)
                               (<= (eikonal.typesetting:text-box-start box) offset)
                               (< offset (eikonal.typesetting:text-box-end box)))
                       do (let* ((start (eikonal.typesetting:text-box-start box))
                                 (string (eikonal.typesetting:text-box-string box))
                                 (relative (- offset start))
                                 (offsets (eikonal.typesetting:text-box-offsets box))
                                 (length (length string)))
                            (when (< relative length)
                              (return-from document-surface-caret-cell
                                (values (- (aref offsets (1+ relative))
                                           (aref offsets relative))
                                        (char string relative)
                                        (eikonal.typesetting:text-box-style box)))))))))
  nil)

(defun %document-surface-draw-composition
    (pane x baseline ascent descent text caret)
  "在光标处画 preedit：整串加下划线，IME 光标画成 2px 竖条。"
  (let* ((caret (min (max 0 (or caret 0)) (length text)))
         (text-width (ignore-errors
                       (eikonal.clim:stream-string-width pane text))))
    (eikonal.clim:draw-text* pane text x baseline)
    (when text-width
      (eikonal.clim:draw-line* pane x (- (+ baseline descent) 1)
                               (+ x text-width) (- (+ baseline descent) 1)
                               :ink (or (ignore-errors
                                          (theme:face-ink :link :foreground nil))
                                        eikonal.clim:+blue+)))
    (let ((caret-x (+ x (if (plusp caret)
                            (or (ignore-errors
                                  (eikonal.clim:stream-string-width
                                   pane (subseq text 0 caret)))
                                0)
                            0))))
      (eikonal.clim:draw-rectangle* pane caret-x (- baseline ascent)
                                    (+ caret-x 2) (+ baseline descent)
                                    :filled t
                                    :ink (document-surface-caret-ink)))))

(defun %document-surface-note-caret-position (pane x y width height)
  "告诉 port 光标位置，给输入法放候选窗；失败不影响重画。"
  (ignore-errors
    (let ((port (eikonal.clim:port pane)))
      (when port
        (eikonal.clim:note-text-input-position port pane x y width height)))))

(defun document-surface-caret-shown-p (pane)
  "PANE 上该不该画光标：与 GUI 的 CARET-SHOWN-P 同一套焦点规则。

**surface 必须自己问**：显示函数以前无条件画光标，于是聊天对话区/输入框/编辑区会同时
亮好几根（实测聊天面板左上角有一块孤零零的蓝方块）。聊天输出面板激活时，光标属于
**对话区那块 surface**（旧分页视图里由 CHAT.LISP 画，迁移后没有别人替它画了）。"
  (let ((frame (ignore-errors (eikonal.clim:pane-frame pane))))
    (or (not (typep frame 'eikonal))
        (cond
          ((frame-chat-transcript-active frame)
           (eq pane (frame-chat-transcript-surface-pane frame)))
          (t (eq pane (frame:present-window frame)))))))

(defun document-surface-draw-caret (pane layout draw-y)
  "画光标；输入法正在输入时画 preedit，并告诉 port 候选框该贴在哪。

可用状态下的光标是**实心方块 + 反白字**（主题 `cursor' face 的背景/前景），不是
2px 竖条：这块 surface 现在同时是主编区、聊天输入框和对话区，用户一直用的是方块
光标；主题 face 也是按「背景=光标块」定义的。"
  (let ((caret (document-surface-caret pane)))
    (when caret
      (let ((index (eikonal.document:document-position-index caret))
            (offset (eikonal.document:document-position-offset caret)))
        (multiple-value-bind (x y ascent descent)
            (document-surface-caret-pixels pane layout index offset)
          (when (and x y)
            (let* ((top (+ y draw-y))
                   (height (+ ascent descent))
                   (space-width (ignore-errors
                                  (eikonal.clim:stream-character-width pane #\Space))))
              (multiple-value-bind (composition composition-caret)
                  (%document-surface-text-editing pane)
                (if (and composition (plusp (length composition)))
                    (%document-surface-draw-composition
                     pane x (+ top ascent) ascent descent
                     composition composition-caret)
                    (multiple-value-bind (cell-width character style)
                        (document-surface-caret-cell layout index offset)
                      (let ((width (or (and cell-width
                                            (plusp cell-width)
                                            cell-width)
                                       (and space-width
                                            (plusp space-width)
                                            space-width)
                                       2)))
                        (multiple-value-bind (top-inset bottom-inset)
                            (document-surface-caret-block-insets
                             ascent descent)
                          (eikonal.clim:draw-rectangle*
                           pane x (+ top top-inset)
                           (+ x width) (- (+ top height) bottom-inset)
                           :filled t
                           :ink (document-surface-caret-ink))
                          (when character
                            (eikonal.clim:with-drawing-options
                                (pane :ink (document-surface-caret-text-ink)
                                      :text-style (or style
                                                      (ignore-errors
                                                        (eikonal.clim:medium-text-style
                                                         pane))))
                              (eikonal.clim:draw-text*
                               pane (string character)
                               x (+ top ascent))))))))
                ;; **每次画光标都上报 IME 位置，不能只在组合中上报**：SDL2 的
                ;; :TEXTEDITING 事件只带文本、不带 sheet，NOTE-TEXT-EDITING 要靠
                ;; NOTE-TEXT-INPUT-POSITION 事先记下的 text-input-sheet 认领这块
                ;; 窗格。只在组合中上报是鸡生蛋：第一次组合时 sheet 还是 NIL，
                ;; 事件没有归属，preedit 不画、候选窗也没位置，只能落在窗口左上角
                ;; （用户 2026-11-01 报的）。光标一画就把位置交给 port，组合事件
                ;; 到达时 sheet 已经认好，候选窗也跟着光标走。
                (%document-surface-note-caret-position
                 pane x top (or space-width 2) height)))))))))

(defun document-surface-display (frame pane)
  "display function：量版面、画选区与内容、画光标。"
  (declare (ignore frame))
  ;; 窗格的 session 可能在 frame 已经 run 起来之后才由 frame 填进来（pane 在
  ;; make-application-frame 之后、adopt 之前还不存在）；这里兜一次底。
  (unless (document-surface-session pane)
    (let ((session (document-surface-frame-session
                    (ignore-errors (eikonal.clim:pane-frame pane)))))
      (when session
        (setf (document-surface-session pane) session))))
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (layout (and session (document-surface-layout pane))))
    (when (and document layout)
      (let* ((session-state (base:session-view-state session))
             (content-height (document-surface-content-height-for layout))
             (pane-height (or (ignore-errors
                                (round (eikonal.clim:bounding-rectangle-height
                                        pane)))
                              0))
             (limit (max 0 (- content-height pane-height)))
             (scroll (max 0 (min (base:view-state-scroll session-state) limit))))
        (setf (base:view-state-scroll session-state) scroll
              (document-surface-content-height pane) content-height)
        (let ((draw-y (- +document-surface-inset+ scroll)))
          ;; 背景层：聊天气泡/代码卡/表格框画在正文下面。
          (let ((painter (document-surface-background-painter pane)))
            (when painter
              (ignore-errors
               (funcall painter pane layout draw-y scroll pane-height))))
          (document-surface-draw-selection pane layout draw-y)
          (let ((animated '()))
            (paint-typeset-layout
             layout pane
             :x +document-surface-inset+
             :y draw-y
             :clip-y0 scroll
             :clip-y1 (+ scroll pane-height)
             :object-sink
             (lambda (object x1 y1 x2 y2)
               (when (animated-inline-object-p object)
                 (push (list object x1 y1 x2 y2
                             (animated-inline-object-frame-token object))
                       animated))))
            (setf (document-surface-animation-objects pane) (nreverse animated)))
          ;; 前景层：右侧时间、过程行图标这类不参与排版的装饰。
          (let ((painter (document-surface-foreground-painter pane)))
            (when painter
              (ignore-errors
               (funcall painter pane layout draw-y scroll pane-height))))
          (when (document-surface-caret-shown-p pane)
            (document-surface-draw-caret pane layout draw-y))
          (schedule-inline-animation-tick pane))))))

;;; ---------------------------------------------------------------------------
;;; 动画时钟
;;; ---------------------------------------------------------------------------
;;;
;;; 只重放「动画图片那块矩形」，不重排版面、不重画整页。显示函数结束时登记这一屏
;;; 画到的动画对象，然后按最近的下一帧时间在 top-level sheet 上排一拍；tick 里比较
;;; 帧 token，变了才重画那块。和聊天状态栏鲸鱼的 20fps 做法同源。

(defparameter +inline-animation-tick-interval+ 0.05
  "动画定时器再密也不超过 20fps；长延时帧也按最多 50ms 重新检查一次。")

(defclass inline-animation-tick-event (eikonal.clim:timer-event)
  ((pane :initarg :pane :reader inline-animation-tick-pane)
   (generation :initarg :generation :reader inline-animation-tick-generation)))

(defun %inline-animation-next-delays (entries)
  (remove nil
          (mapcar (lambda (entry)
                    (ignore-errors
                      (animated-inline-object-next-delay (first entry))))
                  entries)))

(defun schedule-inline-animation-tick (pane)
  "给 PANE 上还活着的动画排下一拍；没有动画/已有事件就不排。"
  (when (and pane
             (not (document-surface-animation-pending-p pane))
             (eikonal.clim:sheet-grafted-p pane))
    (let* ((entries (document-surface-animation-objects pane))
           (delays (%inline-animation-next-delays entries))
           (delay (and delays
                       (max 0.01
                            (min +inline-animation-tick-interval+
                                 (reduce #'min delays))))))
      (when delay
        (let ((frame (ignore-errors (eikonal.clim:pane-frame pane))))
          (when frame
            (let ((top-level (ignore-errors
                               (eikonal.clim:frame-top-level-sheet frame))))
              (when top-level
                (setf (document-surface-animation-pending-p pane) t)
                (handler-case
                    (eikonal.clim.extensions:schedule-event
                     top-level
                     (make-instance 'inline-animation-tick-event
                                    :sheet top-level
                                    :pane pane
                                    :generation
                                    (document-surface-animation-generation pane))
                     delay)
                  (error ()
                    (setf (document-surface-animation-pending-p pane) nil)))))))))))

(defmethod eikonal.clim:handle-event
    ((sheet eikonal.clim:sheet) (event inline-animation-tick-event))
  (declare (ignore sheet))
  (let* ((pane (inline-animation-tick-pane event))
         (frame (and pane (ignore-errors (eikonal.clim:pane-frame pane)))))
    (when (and pane frame
               (eikonal.clim:sheet-grafted-p pane)
               (eql (inline-animation-tick-generation event)
                    (document-surface-animation-generation pane))
               (member (eikonal.clim:frame-state frame) '(:enabled :shrunk)))
      (setf (document-surface-animation-pending-p pane) nil)
      (let ((changed '()))
        (dolist (entry (document-surface-animation-objects pane))
          (destructuring-bind (object x1 y1 x2 y2 token) entry
            (let ((current (ignore-errors
                             (animated-inline-object-frame-token object))))
              (unless (eql current token)
                (push (eikonal.clim:make-rectangle* x1 y1 x2 y2) changed)))))
        (when changed
          (apply #'document-surface-repaint-rect pane changed)))
      (schedule-inline-animation-tick pane))))

(defun document-surface-set-session (pane session &key caret scroll)
  "把 PANE 换成显示 SESSION，返回 SESSION。

行视图（line view）、主编辑区、聊天面板可以**共用同一块 surface 窗格**：Esc / C-x C-v
换的只是 session，不用换窗格、不碰 scroller。换完丢版面缓存（宽度/文档都变了），
按需恢复光标与滚动，再重画。"
  (let ((state (and session (base:session-view-state session))))
    (setf (document-surface-session pane) session)
    (document-surface-invalidate-layout pane)
    (when state
      (when caret (setf (base:view-state-caret state) caret))
      (when scroll (setf (base:view-state-scroll state) scroll)))
    (let ((frame (ignore-errors (eikonal.clim:pane-frame pane))))
      (ignore-errors (document-surface-sync-command-table frame))
      (document-surface-refresh pane))
    session))

(defun document-surface-refresh (target)
  "重画 TARGET：一块 surface 就画它自己，一个 frame 就画那个 frame 的主 surface。

以前只认 frame，于是「在对话区里移动光标」这类命令重画的是**主 surface**：模型里光标
走了，屏幕上那块光标还在原处，看上去就是「光标不动」（用户 2026-11-02 报「光标在聊天框
（输入框上面）时无法移动」）。谁被改了，就重画谁。"
  (let* ((pane (if (typep target 'document-surface-pane)
                   target
                   (and target (document-surface-pane-of-frame target))))
         (frame (if (typep target 'document-surface-pane)
                    (ignore-errors (eikonal.clim:pane-frame target))
                    target)))
    (when (and pane frame)
      (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))

;;; ---------------------------------------------------------------------------
;;; 命中与点击
;;; ---------------------------------------------------------------------------

(defun %typeset-box-at (layout x y)
  "LAYOUT 坐标下的盒 (values box line)；没有 NIL。"
  (let ((line (eikonal.typesetting:layout-line-at-y layout y)))
    (when line
      (dolist (box (eikonal.typesetting:line-box-boxes line))
        (when (and (<= (eikonal.typesetting:box-x box) x)
                   (< x (+ (eikonal.typesetting:box-x box)
                           (eikonal.typesetting:box-width box))))
          (return-from %typeset-box-at (values box line)))))
    nil))

(defun %typeset-link-at (document layout x y)
  (multiple-value-bind (box line) (%typeset-box-at layout x y)
    (declare (ignore line))
    (when box
      (cond
        ((eikonal.typesetting:text-box-p box)
         (let* ((index (eikonal.typesetting:text-box-node-index box))
                (node (and (< index (eikonal.document:document-node-count document))
                           (eikonal.document:document-node-at document index))))
           (and node (getf (eikonal.document:node-attributes node) :link))))
        ((typep box 'typeset-object-box)
         (let ((object (typeset-object-box-object box)))
           (and (eq (eikonal.document:document-object-kind object) :link)
                (eikonal.document:document-object-link-target object))))
        (t nil)))))

(defun document-surface-position-at-pixel (pane layout x y)
  (declare (ignore pane))
  (eikonal.typesetting:layout-position-at
   layout (- x +document-surface-inset+) y))

(defun document-surface-object-box-at-pixel (layout x y &optional document)
  "LAYOUT 坐标 (X, Y) 下的对象框；返回 (values box object node-index)。"
  (when document
    (loop for line across (eikonal.typesetting:layout-lines layout)
          for line-y = (eikonal.typesetting:line-box-y line)
          do (dolist (box (eikonal.typesetting:line-box-boxes line))
               (when (typep box 'typeset-object-box)
                 (let ((box-x (+ +document-surface-inset+
                                (eikonal.typesetting:box-x box))))
                   (when (and (<= box-x x)
                              (< x (+ box-x
                                      (eikonal.typesetting:box-width box)))
                              (<= line-y y)
                              (< y (+ line-y
                                      (eikonal.typesetting:box-height box)
                                      (eikonal.typesetting:box-depth box))))
                     (let* ((object (typeset-object-box-object box))
                            (box-index (eikonal.typesetting:box-node-index box))
                            (index (if (>= box-index 0)
                                       box-index
                                       (or (position
                                            object
                                            (eikonal.document:document-nodes document)
                                            :key (lambda (node)
                                                   (and (eq (eikonal.document:node-kind node)
                                                            :inline-object)
                                                        (eikonal.document:node-object node)))
                                            :test #'eq)
                                           0))))
                       (return-from document-surface-object-box-at-pixel
                         (values (make-document-layout-box
                                  :kind :object :node-index index
                                  :object object :x box-x :y line-y
                                  :width (eikonal.typesetting:box-width box)
                                  :ascent (eikonal.typesetting:box-height box)
                                  :descent (eikonal.typesetting:box-depth box))
                                 object index)))))))))
  nil)

(defun document-surface-link-at (pane x y)
  "PANE 上 (X, Y) 的链接目标；没有给 NIL。"
  (let* ((session (document-surface-session pane))
         (layout (and session (document-surface-layout pane)))
         (state (and session (base:session-view-state session))))
    (when (and layout state)
      (let ((content-y (- y (- +document-surface-inset+
                               (base:view-state-scroll state)))))
        (%typeset-link-at (base:session-document session) layout
                          (- x +document-surface-inset+) content-y)))))

(defun document-surface-object-editable-p (pane node)
  "对象 NODE 是否可以在 PANE 里进入编辑（mode 同时允许 object.edit 与节点能力）。"
  (let ((session (document-surface-session pane)))
    (and session
         (let ((mode (base:session-mode session)))
           (and (base:mode-document-editable-p mode)
                (base:mode-allows-operation-p mode :edit-object :node node))))))

(defun document-surface-click (pane x y &key shift)
  "处理 PANE 上 (X, Y) 的左键点击，返回是否消费。

对象在文本之前命中：先 SESSION-OBJECT-AT，再按 :OBJECT.EDIT 能力决定进对象编辑器
（INLINE-OBJECT-CLICK）还是只选中；点文字仍是普通光标。SHIFT 时从 mark 拉选区。
"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (layout (and session (document-surface-layout pane)))
         (state (and session (base:session-view-state session))))
    (when (and document layout state)
      (let* ((scroll (base:view-state-scroll state))
             (draw-y (- +document-surface-inset+ scroll))
             (content-y (- y draw-y)))
        ;; 只读视图点链接直接打开；可编辑视图仍放光标/选对象，打开走 C-c C-o。
        (when (base:session-read-only-p session)
          (let ((link (document-surface-link-at pane x y)))
            (when link
              (open-link link)
              (document-surface-refresh pane)
              (return-from document-surface-click t))))
        (multiple-value-bind (box object index)
            (document-surface-object-box-at-pixel layout x content-y document)
          (declare (ignore object))
          (if box
              (progn
                (when (and shift (not (document-surface-mark pane)))
                  (setf (document-surface-mark pane)
                        (base:view-state-caret state)))
                (if shift
                    (document-surface-set-caret
                     pane (eikonal.document:make-document-position index 0))
                    (progn
                      (setf (document-surface-mark pane) nil)
                      (document-surface-select-object pane index)
                      (let ((node (eikonal.document:document-node-at
                                   document index)))
                        (when (and (document-surface-object-editable-p pane node)
                                   (base:session-object-at
                                    session
                                    (eikonal.document:make-document-position
                                     index 0)))
                          (ignore-errors
                           (inline-object-click
                            (eikonal.document:node-object node)
                            pane nil nil
                            (- x (document-layout-box-x box))
                            (- content-y (document-layout-box-y box))))))))
                (document-surface-refresh pane)
                t)
              (multiple-value-bind (index offset)
                  (document-surface-position-at-pixel pane layout x content-y)
                (when index
                  (when (and shift (not (document-surface-mark pane)))
                    (setf (document-surface-mark pane)
                          (base:view-state-caret state)))
                  (unless shift
                    (setf (document-surface-mark pane) nil))
                  (document-surface-set-caret
                   pane (eikonal.document:make-document-position index offset))
                  (document-surface-refresh pane)
                  t))))))))

;;; ---------------------------------------------------------------------------
;;; 光标移动
;;; ---------------------------------------------------------------------------

(defun %document-surface-move-left (document index offset)
  "光标左移一步；跨节点时落到前一个 run 的末尾。"
  (let* ((nodes (eikonal.document:document-nodes document))
         (node (nth index nodes)))
    (cond
      ((and node (eq (eikonal.document:node-kind node) :text) (plusp offset))
       (values index (1- offset)))
      ((plusp index)
       (let ((previous (nth (1- index) nodes)))
         (values (1- index)
                 (if (and previous
                          (eq (eikonal.document:node-kind previous) :text))
                     (length (eikonal.document:node-text previous))
                     0))))
      (t (values index offset)))))

(defun %document-surface-move-up (document index offset)
  "光标上移一个节点（聊天里就是上一条消息）；已经在开头就停住。"
  (declare (ignore offset))
  (if (plusp index)
      (values (1- index) 0)
      (values index 0)))

(defun %document-surface-move-down (document index offset)
  "光标下移一个节点；已经在末尾就停住。"
  (declare (ignore offset))
  (let ((count (eikonal.document:document-node-count document)))
    (if (< (1+ index) count)
        (values (1+ index) 0)
        (values index offset))))

(defun %document-surface-move-right (document index offset)
  "光标右移一步；跨节点时落到下一个节点的开头。"
  (let* ((nodes (eikonal.document:document-nodes document))
         (node (nth index nodes)))
    (cond
      ((and node (eq (eikonal.document:node-kind node) :text)
            (< offset (length (eikonal.document:node-text node))))
       (values index (1+ offset)))
      ((< (1+ index) (length nodes))
       (values (1+ index) 0))
      (t (values index offset)))))

(defun %document-surface-move-display-row (pane direction)
  "光标上下移一个**显示行**（软换行之后的视觉行），尽量保持横向位置。

和编辑区那条 DISPLAY-ROW-NEIGHBOR（BASE/MOTION-TABLE.LISP）是同一套几何：先问版面光标
在哪一行的哪个像素，往上一像素（上一行）或下一行的行高（下一行），再问那个像素落在哪个
(index, offset)。

以前这里按**节点**上下移：一条消息的正文是一串 run，按一下只挪几个字、常常还停在同一
显示行上，看上去就是「方向键不管用」（用户 2026-11-02 报「光标在聊天框（输入框上面）
时无法移动」）。目标行比当前行短时贴到它的行尾，不因为 x 越界就原地不动。"
  (let* ((layout (document-surface-layout pane))
         (caret (document-surface-caret pane)))
    (when (and layout caret)
      (let ((index (eikonal.document:document-position-index caret))
            (offset (eikonal.document:document-position-offset caret)))
        (multiple-value-bind (x y ascent descent)
            (eikonal.typesetting:layout-caret
             layout (eikonal.document:make-document-position index offset))
          (when y
            (let* ((target-y (ecase direction
                               (:down (+ y ascent descent))
                               (:up (1- y))))
                   (line (eikonal.typesetting:layout-line-at-y layout target-y)))
              (when line
                ;; 目标行比当前行短：把 X 夹到那一行的宽度里，别因为越界就原地不动。
                (let* ((width (eikonal.typesetting:box-width line))
                       (x (min x (max 0 (1- width)))))
                  (multiple-value-bind (new-index new-offset)
                      (eikonal.typesetting:layout-position-at layout x target-y)
                    (and new-index (values new-index new-offset))))))))))))

(defun document-surface-caret-rect (pane)
  "光标块在窗格坐标里的矩形（四周留 2 像素余量）；算不出来给 NIL。"
  (let* ((layout (document-surface-layout pane))
         (caret (and layout (document-surface-caret pane)))
         (session (and caret (document-surface-session pane)))
         (state (and session (base:session-view-state session))))
    (when (and layout caret state)
      (multiple-value-bind (x y ascent descent)
          (eikonal.typesetting:layout-caret layout caret)
        (when (and x y)
          (let* ((scroll (base:view-state-scroll state))
                 (draw-y (- +document-surface-inset+ scroll))
                 (top (+ y draw-y))
                 ;; 宽度和 DRAW-CARET 用同一份：字符格宽优先（汉字两格），取不到才退回
                 ;; 一个空格宽；算小了会留下半块旧光标。
                 (width (or (multiple-value-bind (cell-width character style)
                                (document-surface-caret-cell
                                 layout
                                 (eikonal.document:document-position-index caret)
                                 (eikonal.document:document-position-offset caret))
                              (declare (ignore character style))
                              (and cell-width (plusp cell-width) cell-width))
                            (ignore-errors
                              (eikonal.clim:stream-character-width pane #\Space))
                            8))
                 (height (+ ascent descent)))
            (eikonal.clim:make-bounding-rectangle (- x 2) (- top 2)
                                                 (+ x width 2) (+ top height 2))))))))

(defun repaint-pane-rects (pane display-function &rest rects)
  "只重画 RECTS 覆盖的那几块（PANE 坐标）；NIL 跳过。

不走 REPAINT-SHEET / DISPATCH-REPAINT：那条路对**普通 pane** 在这棵树上不通
（`repaint-sheet` 的 :around 要求 sheet 自己带镜像，pane 只有顶层有；实测重画 0 次）。
这里自己做：把介质裁剪到这个小区域，跑一遍显示函数，端口就只上传这一块。
光标移动因此从「整块 5~16ms」降到「两块小矩形 ~1ms」。

显示函数在 `:record nil` 下跑：重画是**画**，不是重新记录输出历史；否则每移动一次
光标、每播一帧动画都会往输出历史里再塞一份 presentation，越积越多。"
  (let ((region (reduce (lambda (a b) (if a (eikonal.clim:region-union a b) b))
                        (remove nil rects))))
    (when region
      (let ((medium (ignore-errors (eikonal.clim:sheet-medium pane))))
        (when medium
          (eikonal.clim:with-sheet-medium (medium pane)
            (let ((old-clip (eikonal.clim:medium-clipping-region medium)))
              (unwind-protect
                   (progn
                     (setf (eikonal.clim:medium-clipping-region medium) region)
                     (flet ((draw ()
                              (eikonal.clim:with-output-buffered (pane)
                                (funcall display-function
                                         (eikonal.clim:pane-frame pane)
                                         pane))))
                       (if (eikonal.clim:output-recording-stream-p pane)
                           (eikonal.clim:with-output-recording-options
                               (pane :record nil :draw t)
                             (draw))
                           (draw))))
                (setf (eikonal.clim:medium-clipping-region medium) old-clip)))))))))

(defun document-surface-repaint-rect (pane &rest rects)
  "只重画 RECTS 覆盖的那几块（PANE 坐标）；NIL 跳过。见 REPAINT-PANE-RECTS。"
  (apply #'repaint-pane-rects pane #'document-surface-display rects))

(defun document-surface-move-caret (pane direction)
  "按 DIRECTION（:LEFT / :RIGHT / :UP / :DOWN）移动光标；有 mark 时同步选区。

上下走**显示行**（见 %DOCUMENT-SURFACE-MOVE-DISPLAY-ROW），左右走字符；没有版面的
时候上下退回按节点移动。"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (caret (document-surface-caret pane)))
    (when (and document caret)
      (let ((index (eikonal.document:document-position-index caret))
            (offset (eikonal.document:document-position-offset caret)))
        (multiple-value-bind (new-index new-offset)
            ;; **不能写成 (or (…多值…) (ecase …))**：OR 只保留第一个值（其余变 NIL），
            ;; 于是 make-document-position 收到 NIL 偏移，整条命令直接报错、光标不动。
            (if (member direction '(:up :down))
                (multiple-value-bind (row-index row-offset)
                    (%document-surface-move-display-row pane direction)
                  (if row-index
                      (values row-index row-offset)
                      (ecase direction
                        (:up (%document-surface-move-up document index offset))
                        (:down (%document-surface-move-down document index offset)))))
                (ecase direction
                  (:left (%document-surface-move-left document index offset))
                  (:right (%document-surface-move-right document index offset))))
          (let* ((session-state (base:session-view-state session))
                 (old-rect (document-surface-caret-rect pane))
                 (old-scroll (base:view-state-scroll session-state)))
            (document-surface-set-caret
             pane (eikonal.document:make-document-position new-index new-offset))
            (document-surface-ensure-caret-visible pane)
            ;; 滚动没变时只重画新旧两块光标（整块重画一次 5~16ms，按键就卡）；
            ;; 滚动变了（翻页跟着走）才整块重画。
            (if (and old-rect (= old-scroll (base:view-state-scroll session-state)))
                (document-surface-repaint-rect
                 pane old-rect (document-surface-caret-rect pane))
                (document-surface-refresh pane)))
          (values new-index new-offset))))))

;;; ---------------------------------------------------------------------------
;;; 命令表：只读表只有查看/移动/选区/复制；编辑键在 DOCUMENT-EDITOR 表里
;;; ---------------------------------------------------------------------------

(eikonal.clim:define-command-table document-surface-table
  ;; 全局表挂在**这一层**：下面的表（document-editor、chat-surface-table 等）常写
  ;; `(document-surface-table global-table)`，而这套 CLIM 的 :INHERIT-FROM 实际只认
  ;; 第一个设计符——把 global 串进链里，前缀键（C-x、C-c …）才找得到。
  :inherit-from (global-table))

(defun document-surface-open-link-at-point (&optional (pane (document-surface-current-pane)))
  "打开 PANE 光标处的链接/对象；没有 pane 或没有链接给 NIL。"
  (let* ((session (and pane (document-surface-session pane)))
         (document (and session (base:session-document session)))
         (caret (and session (base:view-state-caret (base:session-view-state session)))))
    (when (and document caret)
      (let ((link (link-value-at-position document caret)))
        (if link
            (progn (open-link link) t)
            (progn (mini:display-message "光标处没有链接。") nil))))))

(define-internal-command (com-document-surface-open-link
                          :name "Open link at point"
                          :command-table document-surface-table)
    ()
  "打开光标处的链接/对象。"
  (document-surface-open-link-at-point))

(bind-key 'document-surface-table '((#\c :control) (#\o :control))
          'com-document-surface-open-link)

(defun document-surface-command-table-designator (pane)
  (if (document-surface-editable-p pane)
      'document-editor
      'document-surface-table))

(defun %document-surface-command-table-designator-for-session (session)
  (if (%document-surface-session-editable-p session)
      'document-editor
      'document-surface-table))

(defun document-surface-sync-command-table (frame)
  "按 SESSION 的能力给 FRAME 选命令表：可编辑用 document-editor，否则只读表。

窗格还没造出来（make-application-frame 之后、adopt 之前）时用 frame 自己的
session，不要求 pane 已经存在。只在 frame run 之前调用：已经 graft 的 frame 换表
会触发菜单栏重建，离屏 frame 没有 port 时会报 NO-APPLICABLE-METHOD。"
  (when frame
    (let* ((pane (document-surface-pane-of-frame frame))
           (session (or (and pane (document-surface-session pane))
                        (document-surface-frame-session frame))))
      (when session
        (setf (eikonal.clim:frame-command-table frame)
              (or (ignore-errors
                    (document-editor-command-table-override frame))
                  (%document-surface-command-table-designator-for-session
                   session))))))
  frame)


(define-internal-command (com-document-surface-quit
                          :name "Quit document surface"
                          :command-table document-surface-table)
    ()
  (eikonal.clim:frame-exit eikonal.clim:*application-frame*))

(define-internal-command (com-document-surface-scroll-down
                          :name "Scroll document down"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-scroll pane 32))))

(define-internal-command (com-document-surface-scroll-up
                          :name "Scroll document up"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-scroll pane -32))))

(define-internal-command (com-document-surface-page-down
                          :name "Scroll document page down"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-scroll pane 480))))

(define-internal-command (com-document-surface-page-up
                          :name "Scroll document page up"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-scroll pane -480))))

(define-internal-command (com-document-surface-scroll-top
                          :name "Scroll document to top"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-scroll-to pane 0))))

(define-internal-command (com-document-surface-scroll-bottom
                          :name "Scroll document to bottom"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-scroll-to pane most-positive-fixnum))))

(define-internal-command (com-document-surface-up
                          :name "Document caret up"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-move-caret pane :up))))

(define-internal-command (com-document-surface-down
                          :name "Document caret down"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-move-caret pane :down))))

(define-internal-command (com-document-surface-left
                          :name "Document caret left"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-move-caret pane :left))))

(define-internal-command (com-document-surface-right
                          :name "Document caret right"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-move-caret pane :right))))

(define-internal-command (com-document-surface-set-mark
                          :name "Set document selection mark"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane
      (document-surface-set-mark pane)
      (mini:display-message "选区锚点已设置"))))

(define-internal-command (com-document-surface-clear-mark
                          :name "Clear document selection"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane
      (document-surface-clear-mark pane)
      (document-surface-refresh pane))))

;;; ---------------------------------------------------------------------------
;;; 逐行/逐词/逐段的移动（只读 surface 与聊天面板共用）
;;; ---------------------------------------------------------------------------
;;;
;;; 移动按 document 的**纯文本**算：LINE-BREAK 节点的纯文本就是换行符，所以行/词/段的
;;; 判定与 Emacs 一致，也不用为每种节点树写一套。位置 <-> 扁平偏移是 O(节点数) 的一次
;;; 扫描，只在按键时发生。

(defun document-surface-flat-position (document position)
  "POSITION（节点下标 + 偏移）在整篇纯文本里的字符偏移。"
  (loop for index below (eikonal.document:document-position-index position)
        sum (length (eikonal.document:node-plain-text
                     (eikonal.document:document-node-at document index)))
          into offset
        finally (return (+ offset (eikonal.document:document-position-offset position)))))

(defun document-surface-position-from-flat (document offset)
  "字符偏移 OFFSET 对应的 document 位置（越界给末尾）。

整篇末尾落成**最后一个文本节点的末尾**，不是 `DOCUMENT-END-POSITION`
（`(node-count . 0)`）：后者过 `DOCUMENT-SURFACE-CARET` 的夹取会折回 `(0 . 0)`，
单节点文档（文本输入）的 C-e 就跑回行首了。"
  (let* ((count (eikonal.document:document-node-count document))
         (flat offset)
         (index 0)
         (result nil))
    (loop while (< index count)
          do (let* ((node (eikonal.document:document-node-at document index))
                    (length (length (eikonal.document:node-plain-text node))))
               (if (< flat length)
                   (progn (setf result (eikonal.document:make-document-position
                                        index flat)
                                index count))
                   (progn (decf flat length)
                          (incf index)))))
    (or result
        (let ((last (and (plusp count)
                         (eikonal.document:document-node-at document (1- count)))))
          (if (and last (eq (eikonal.document:node-kind last) :text))
              (eikonal.document:make-document-position
               (1- count) (length (eikonal.document:node-text last)))
              (eikonal.document:document-end-position document))))))

(defun %document-surface-word-char-p (character)
  (and character (or (alphanumericp character) (char= character #\_))))

(defun document-surface-line-start-offset (text offset)
  "行首：上一换行之后。"
  (let ((newline (position #\Newline text :end (min offset (length text)) :from-end t)))
    (if newline (1+ newline) 0)))

(defun document-surface-line-end-offset (text offset)
  "行尾：下一换行之前。"
  (or (position #\Newline text :start (min offset (length text)))
      (length text)))

(defun document-surface-word-offset (text offset direction)
  "按词移动的字符偏移（DIRECTION 是 :FORWARD / :BACKWARD）。"
  (let ((length (length text)))
    (ecase direction
      (:forward
       (let ((index (min offset length)))
         ;; 在词里先走到词尾；不在词里先跳过非词字符。
         (when (and (< index length) (%document-surface-word-char-p (char text index)))
           (loop while (and (< index length)
                            (%document-surface-word-char-p (char text index)))
                 do (incf index))
           (return-from document-surface-word-offset index))
         (loop while (and (< index length)
                          (not (%document-surface-word-char-p (char text index))))
               do (incf index))
         (loop while (and (< index length)
                          (%document-surface-word-char-p (char text index)))
               do (incf index))
         index))
      (:backward
       (let ((index (min offset length)))
         (when (and (plusp index)
                    (not (%document-surface-word-char-p (char text (1- index)))))
           (loop while (and (plusp index)
                            (not (%document-surface-word-char-p (char text (1- index)))))
                 do (decf index)))
         (loop while (and (plusp index)
                          (%document-surface-word-char-p (char text (1- index))))
               do (decf index))
         index)))))

(defun document-surface-paragraph-offset (text offset direction)
  "按段移动的字符偏移：段 = 空行隔开；DIRECTION 是 :FORWARD / :BACKWARD。"
  (ecase direction
    (:forward
     (let ((blank (search (format nil "~%~%") text :start2 (min offset (length text)))))
       (if blank (+ blank 2) (length text))))
    (:backward
     ;; 段首 = 0 与每个空行之后。取严格在当前偏移之前的那一个 —— 站在段首再按 C-上
     ;; 要回到**上一段**的段首，而不是原地不动。
     (let ((starts (list 0))
           (cursor 0)
           (separator (format nil "~%~%")))
       (loop for position = (search separator text :start2 cursor)
             while position
             do (push (+ position 2) starts)
                (setf cursor (+ position 2)))
       (or (loop for start in starts
                 when (< start (min offset (length text)))
                   maximize start)
           0)))))

(defun document-surface-apply-motion (pane position)
  "把 PANE 的光标移到 POSITION（有 mark 时扩展选区），返回新位置。"
  (document-surface-set-caret pane position)
  (document-surface-ensure-caret-visible pane)
  (document-surface-refresh pane)
  position)

(defun document-surface-motion-context (pane)
  "移动要用的 (values document text 扁平偏移)；缺东西给 NIL。"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (caret (and session (document-surface-caret pane))))
    (when (and document caret)
      (values document
              (eikonal.document:document-plain-text document)
              (document-surface-flat-position document caret)))))

(defun document-surface-line-edge (pane edge)
  "C-a / C-e：行首（:START）/ 行尾（:END）。"
  (multiple-value-bind (document text offset) (document-surface-motion-context pane)
    (when document
      (document-surface-apply-motion
       pane (document-surface-position-from-flat
             document
             (if (eq edge :start)
                 (document-surface-line-start-offset text offset)
                 (document-surface-line-end-offset text offset)))))))

(defun document-surface-move-by-word (pane direction)
  "C-左 / C-右：按词移动。"
  (multiple-value-bind (document text offset) (document-surface-motion-context pane)
    (when document
      (document-surface-apply-motion
       pane (document-surface-position-from-flat
             document (document-surface-word-offset text offset direction))))))

(defun document-surface-move-by-paragraph (pane direction)
  "C-上 / C-下：按段移动。"
  (multiple-value-bind (document text offset) (document-surface-motion-context pane)
    (when document
      (document-surface-apply-motion
       pane (document-surface-position-from-flat
             document (document-surface-paragraph-offset text offset direction))))))

(defun document-surface-select-all (pane)
  "把整篇 document 选上：mark 在开头，caret 在末尾；返回选区。"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session))))
    (when document
      (base:ensure-document-operation session :select)
      (let ((start (eikonal.document:make-document-position 0 0))
            (end (eikonal.document:document-end-position document)))
        (setf (document-surface-mark pane) start)
        (document-surface-set-caret pane end)
        (document-surface-selection pane)))))

(defun document-surface-node-range (pane)
  "光标所在**节点**的范围（没有 document/光标时 NIL）。

surface 上一条消息是一个 block 节点；聊天面板因此可以「复制这一条消息」 —— 旧窗格
的 C-c C-w 在无选区时复制当前行，surface 的对应物就是这么一条。"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (caret (and session (document-surface-caret pane))))
    (when (and document caret)
      (let* ((count (eikonal.document:document-node-count document))
             (index (min (eikonal.document:document-position-index caret)
                         (max 0 (1- count))))
             (node (and (plusp count)
                        (eikonal.document:document-node-at document index))))
        (when node
          (eikonal.document:make-document-range
           (eikonal.document:make-document-position index 0)
           (eikonal.document:make-document-position
            index (length (or (eikonal.document:node-plain-text node) "")))))))))

(defgeneric document-surface-unit-range (pane)
  (:documentation
   "复制「当前单位」的范围：默认是光标所在节点。

聊天 surface 特化它 —— 摊平投影里一个字符算一个节点，但用户要的「一条」是一条消息。")
  (:method ((pane document-surface-pane))
    (document-surface-node-range pane)))

(defun document-surface-copy-selection-or-node (pane)
  "有选区复制选区；没有就复制光标所在的节点（聊天里是整条消息）。"
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session))))
    (when session
      (let ((range (and state (base:view-state-selection state))))
        (when (or (null range) (eikonal.document:range-empty-p range))
          (setf range (document-surface-unit-range pane))
          (when range
            (document-surface-set-selection pane range)))
        (when range
          (document-surface-copy pane))))))

(define-internal-command (com-document-surface-select-all
                          :name "Select the whole document"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (if (and pane (document-surface-select-all pane))
        (progn
          (document-surface-refresh pane)
          (mini:display-message "已全选"))
        (mini:display-message "没有 document"))))

(define-internal-command (com-document-surface-copy-selection-or-node
                          :name "Copy selection or the node at point"
                          :command-table document-surface-table)
    ()
  (let* ((pane (document-surface-current-pane))
         (fragment (and pane (document-surface-copy-selection-or-node pane))))
    (if fragment
        (mini:display-message "已复制 ~d 个字符到 kill ring"
                              (length (eikonal.document:document-fragment-plain-text
                                       fragment)))
        (mini:display-message "没有可选的内容"))))

(define-internal-command (com-document-surface-copy
                          :name "Copy document selection"
                          :command-table document-surface-table)
    ()
  (let* ((pane (document-surface-current-pane))
         (fragment (and pane (document-surface-copy pane))))
    (if fragment
        (mini:display-message "已复制 ~d 个字符到 kill ring"
                              (length (eikonal.document:document-fragment-plain-text
                                       fragment)))
        (mini:display-message "没有选区"))))

(bind-key 'document-surface-table '(:escape) 'com-document-surface-quit)
(bind-key 'document-surface-table '(#\n) 'com-document-surface-scroll-down)
(bind-key 'document-surface-table '(#\p) 'com-document-surface-scroll-up)
(bind-key 'document-surface-table '(:next) 'com-document-surface-page-down)
(bind-key 'document-surface-table '(:prior) 'com-document-surface-page-up)
(bind-key 'document-surface-table '(#\v :control) 'com-document-surface-page-down)
(bind-key 'document-surface-table '(#\v :meta) 'com-document-surface-page-up)
(bind-key 'document-surface-table '(#\Space) 'com-document-surface-page-down)
(bind-key 'document-surface-table '(#\Backspace) 'com-document-surface-page-up)
(bind-key 'document-surface-table '(:home) 'com-document-surface-scroll-top)
(bind-key 'document-surface-table '(:end) 'com-document-surface-scroll-bottom)
(bind-key 'document-surface-table '(:up) 'com-document-surface-up)
(bind-key 'document-surface-table '(:down) 'com-document-surface-down)
(bind-key 'document-surface-table '(:left) 'com-document-surface-left)
(bind-key 'document-surface-table '(:right) 'com-document-surface-right)
(define-internal-command (com-document-surface-line-start
                          :name "Move to line start"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-line-edge pane :start))))

(define-internal-command (com-document-surface-line-end
                          :name "Move to line end"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-line-edge pane :end))))

(define-internal-command (com-document-surface-forward-word
                          :name "Move forward by word"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-move-by-word pane :forward))))

(define-internal-command (com-document-surface-backward-word
                          :name "Move backward by word"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-move-by-word pane :backward))))

(define-internal-command (com-document-surface-forward-paragraph
                          :name "Move forward by paragraph"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-move-by-paragraph pane :forward))))

(define-internal-command (com-document-surface-backward-paragraph
                          :name "Move backward by paragraph"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-move-by-paragraph pane :backward))))

(bind-key 'document-surface-table '(#\a :control) 'com-document-surface-line-start)
(bind-key 'document-surface-table '(#\e :control) 'com-document-surface-line-end)
(bind-key 'document-surface-table '(:left :control) 'com-document-surface-backward-word)
(bind-key 'document-surface-table '(:right :control) 'com-document-surface-forward-word)
(bind-key 'document-surface-table '(:up :control) 'com-document-surface-backward-paragraph)
(bind-key 'document-surface-table '(:down :control) 'com-document-surface-forward-paragraph)

(bind-key 'document-surface-table '(#\Space :control)
          'com-document-surface-set-mark)
(bind-key 'document-surface-table '(#\w :meta) 'com-document-surface-copy)
;; 与编辑区的 C-x h / C-c C-w 对齐：全选，以及「有选区复制选区、没有就复制当前节点」。
(bind-key 'document-surface-table '((#\x :control) (#\h :control))
          'com-document-surface-select-all)
(bind-key 'document-surface-table '((#\c :control) (#\w :control))
          'com-document-surface-copy-selection-or-node)
(bind-key 'document-surface-table '(#\g :control)
          'com-document-surface-clear-mark)

;;; ---------------------------------------------------------------------------
;;; 指针
;;; ---------------------------------------------------------------------------

(defmethod eikonal.clim:handle-event
    ((pane document-surface-pane)
     (event eikonal.clim.extensions:pointer-scroll-event))
  (let ((button (eikonal.clim:pointer-event-button event))
        (delta (cond
                 ((= button eikonal.clim:+pointer-wheel-up+) 45)
                 ((= button eikonal.clim:+pointer-wheel-down+) -45)
                 (t 0))))
    (when (/= delta 0)
      (document-surface-scroll pane delta))
    t))

(defmethod eikonal.clim:handle-event
    ((pane document-surface-pane)
     (event eikonal.clim:pointer-button-press-event))
  (let ((shift (logtest (eikonal.clim:event-modifier-state event)
                        eikonal.clim.internals::+shift-key+)))
    (document-surface-click pane
                            (eikonal.clim:pointer-event-x event)
                            (eikonal.clim:pointer-event-y event)
                            :shift shift)))
