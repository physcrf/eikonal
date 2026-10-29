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

(defparameter *document-surface-typeset-p* t
  "T5b 默认打开：surface（含可编辑主编辑区）走 eikonal.typesetting；NIL 保留旧
   `layout-document` 回退路径一个发布周期。")

(defparameter +document-surface-selection-ink+
  (eikonal.clim:make-rgb-color 0.80 0.88 1.00)
  "选区的兜底色；主题有 `region` face 时优先用主题。")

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
   (typeset-metrics :initform nil)
   (content-height :initform 0 :accessor document-surface-content-height)
   ;; 选区的锚点（Emacs 的 mark）；NIL 表示没有活动选区。
   (mark :initform nil :accessor document-surface-mark))
  (:default-initargs
   :display-time t
   :background eikonal.clim:+white+
   :width 900
   :height 700)
  (:documentation
   "显示一个 DOCUMENT-SESSION 的窗格：布局、光标、选区、滚动都在这里。

只读会话与可编辑会话共用这个类；`DOCUMENT-SURFACE-EDITABLE-P` 决定命令表，
`SESSION-EDIT` 决定实际能不能写。"))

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

(defun document-surface-current-pane ()
  "当前 frame 的 document surface 窗格；没有就 NIL。"
  (document-surface-pane-of-frame eikonal.clim:*application-frame*))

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
        (slot-value pane 'layout-typeset-p) nil)
  pane)

(defun document-surface-typeset-p (pane)
  "PANE 现在是否走 typeset；NIL 时回退旧 layout。"
  (declare (ignore pane))
  *document-surface-typeset-p*)

(defun document-surface-typeset-metrics (pane)
  (or (slot-value pane 'typeset-metrics)
      (setf (slot-value pane 'typeset-metrics) (make-clim-metrics pane))))

(defun document-surface-layout (pane)
  "PANE 的版面；document 身份 / revision / 宽度 / 注解数没变就复用上一次的。

版面量在内容原点（x = inset, y = 0）；滚动只改绘制原点，所以滚动一格不会重新排版。
document 身份也必须进缓存键：流式刷新会换一个 revision 仍为 0 的新 document，
只看 revision 会命中旧几何。注解数同理：装饰变了但 revision 没动的后端不能拿旧框。
"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session))))
    (when document
      (let* ((revision (eikonal.document:document-revision document))
             (width (document-surface-wrap-width pane))
             (typeset-p (document-surface-typeset-p pane))
             (annotation-count
               (unless typeset-p
                 (length (eikonal.document:document-annotations document)))))
        (if (and (document-surface-pane-layout pane)
                 (eq document (slot-value pane 'layout-document))
                 (eql revision (slot-value pane 'layout-revision))
                 (equal width (slot-value pane 'layout-width))
                 (eql typeset-p (slot-value pane 'layout-typeset-p))
                 (or typeset-p
                     (eql annotation-count
                          (slot-value pane 'layout-annotation-count))))
            (document-surface-pane-layout pane)
            (let ((layout
                    (if typeset-p
                        (eikonal.typesetting:typeset-document
                         document
                         (document-surface-typeset-metrics pane)
                         :width (or width 800))
                        (layout-document
                         document pane
                         :x +document-surface-inset+
                         :y 0
                         :width width))))
              (setf (document-surface-pane-layout pane) layout
                    (slot-value pane 'layout-document) document
                    (slot-value pane 'layout-revision) revision
                    (slot-value pane 'layout-width) width
                    (slot-value pane 'layout-typeset-p) typeset-p
                    (slot-value pane 'layout-annotation-count) annotation-count)
              layout))))))

(defun document-surface-content-height-for (layout)
  (+ (if (eikonal.typesetting:layout-p layout)
         (eikonal.typesetting:layout-height layout)
         (document-layout-height layout))
     (* 2 +document-surface-inset+)))

;;; ---------------------------------------------------------------------------
;;; 光标与选区
;;; ---------------------------------------------------------------------------

(defun document-surface-caret (pane)
  "PANE 的光标，夹到文档内并折成规范位置；空文档给 (0,0)。"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (state (and session (base:session-view-state session))))
    (when (and document state)
      (let* ((count (eikonal.document:document-node-count document))
             (caret (base:view-state-caret state))
             (index (min (max 0 (eikonal.document:document-position-index caret))
                         (max 0 (1- count))))
             (node (and (plusp count)
                        (eikonal.document:document-node-at document index)))
             (offset (eikonal.document:document-position-offset caret)))
        (if (and node (eq (eikonal.document:node-kind node) :text))
            (eikonal.document:make-document-position
             index (min (max 0 offset)
                        (length (eikonal.document:node-text node))))
            (eikonal.document:make-document-position index 0))))))

(defun document-surface-caret-pixels (pane layout node-index offset)
  "光标像素位置；旧 layout 与 typeset layout 各走自己的查询。"
  (if (eikonal.typesetting:layout-p layout)
      (multiple-value-bind (x y ascent descent)
          (eikonal.typesetting:layout-caret
           layout (eikonal.document:make-document-position node-index offset))
        (values (and x (+ x +document-surface-inset+)) y ascent descent))
      (document-layout-position-pixels layout node-index offset pane)))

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

(defun document-surface-set-caret (pane position)
  "移动光标；有 mark 时把选区更新为 mark..POSITION，否则清掉选区。"
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session))))
    (when state
      (setf (base:view-state-caret state) position)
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
        (document-surface-refresh (eikonal.clim:pane-frame pane))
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
      (when (eikonal.typesetting:layout-p layout)
        (let ((ink (document-surface-selection-ink)))
          (dolist (rect (eikonal.typesetting:layout-selection-rects layout range))
            (destructuring-bind (x y width height) rect
              (eikonal.clim:draw-rectangle* pane
                                           (+ x +document-surface-inset+)
                                           (+ y draw-y)
                                           (+ x +document-surface-inset+ width)
                                           (+ y draw-y height)
                                           :filled t :ink ink))))
        (return-from document-surface-draw-selection nil))
      (let* ((start (eikonal.document:document-range-start range))
             (end (eikonal.document:document-range-end range))
             (start-index (eikonal.document:document-position-index start))
             (start-offset (eikonal.document:document-position-offset start))
             (end-index (eikonal.document:document-position-index end))
             (end-offset (eikonal.document:document-position-offset end))
             (ink (document-surface-selection-ink)))
        (dolist (box (document-layout-boxes layout))
          (let* ((index (document-layout-box-node-index box))
                 (box-x (document-layout-box-x box))
                 (box-y (+ (document-layout-box-y box) draw-y))
                 (height (+ (document-layout-box-ascent box)
                            (document-layout-box-descent box)))
                 (covered-p (and (<= start-index index)
                                 (> end-index index))))
            (when covered-p
              (case (document-layout-box-kind box)
                (:text
                 (let* ((box-start (document-layout-box-start box))
                        (box-end (document-layout-box-end box))
                        (from (if (= index start-index)
                                  (max box-start start-offset)
                                  box-start))
                        (to (if (= index end-index)
                                (min box-end end-offset)
                                box-end)))
                   (when (< from to)
                     (let* ((context (document-layout-box-context box))
                            (text (document-layout-box-text box))
                            (left (subseq text 0 (- from box-start)))
                            (right (subseq text 0 (- to box-start)))
                            (x1 (+ box-x
                                   (%document-surface-text-width
                                    pane left context)))
                            (x2 (+ box-x
                                   (%document-surface-text-width
                                    pane right context))))
                       (eikonal.clim:draw-rectangle* pane x1 box-y x2 (+ box-y height)
                                                    :filled t :ink ink)))))
                (t
                 (eikonal.clim:draw-rectangle*
                  pane box-x box-y
                  (+ box-x (document-layout-box-width box))
                  (+ box-y height)
                  :filled t :ink ink))))))))))

(defun document-surface-draw-caret (pane layout draw-y)
  "画光标；输入法正在输入时画 preedit，并告诉 port 候选框该贴在哪。"
  (let ((caret (document-surface-caret pane)))
    (when caret
      (let ((index (eikonal.document:document-position-index caret))
            (offset (eikonal.document:document-position-offset caret)))
        (multiple-value-bind (x y ascent descent)
            (document-surface-caret-pixels pane layout index offset)
          (when (and x y)
            (let ((top (+ y draw-y))
                  (width (ignore-errors
                           (eikonal.clim:stream-character-width pane #\Space))))
              (multiple-value-bind (composition composition-caret)
                  (eikonal.editor.fundamental-view::pane-text-editing pane)
                (if (and composition (plusp (length composition)))
                    (eikonal.editor.fundamental-view::draw-text-editing
                     pane x (+ top ascent) ascent descent
                     composition (or composition-caret 0))
                    (eikonal.clim:draw-rectangle*
                     pane x top (+ x 2) (+ top ascent descent)
                     :filled t
                     :ink (or (ignore-errors
                                (theme:face-ink :cursor :foreground nil))
                              eikonal.clim:+black+)))
                ;; IME 的候选窗跟着光标：只在正在组合时上报，避免无谓地碰 port。
                (when (and composition (plusp (length composition)))
                  (eikonal.editor.fundamental-view::note-caret-position
                   pane x top (or width 2) (+ ascent descent)))))))))))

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
        (let ((draw-y (- +document-surface-inset+ scroll))
              (wrap-width (document-surface-wrap-width pane)))
          (document-surface-draw-selection pane layout draw-y)
          (if (eikonal.typesetting:layout-p layout)
              (paint-typeset-layout layout pane
                                   :x +document-surface-inset+
                                   :y draw-y)
              (draw-document document pane
                             :x +document-surface-inset+
                             :y draw-y
                             :width wrap-width))
          (document-surface-draw-caret pane layout draw-y))))))

(defun document-surface-refresh (frame)
  (let ((pane (and frame (document-surface-pane-of-frame frame))))
    (when pane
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
  (if (eikonal.typesetting:layout-p layout)
      (eikonal.typesetting:layout-position-at
       layout (- x +document-surface-inset+) y)
      (document-layout-position-at-pixel layout x y pane)))

(defun document-surface-object-box-at-pixel (layout x y &optional document)
  "LAYOUT 坐标 (X, Y) 下的对象框；返回 (values box object node-index)。"
  (when (eikonal.typesetting:layout-p layout)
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
                              (index (or (position
                                          object
                                          (eikonal.document:document-nodes document)
                                          :key (lambda (node)
                                                 (and (eq (eikonal.document:node-kind node)
                                                          :inline-object)
                                                      (eikonal.document:node-object node)))
                                          :test #'eq)
                                         0)))
                         (return-from document-surface-object-box-at-pixel
                           (values (make-document-layout-box
                                    :kind :object :node-index index
                                    :object object :x box-x :y line-y
                                    :width (eikonal.typesetting:box-width box)
                                    :ascent (eikonal.typesetting:box-height box)
                                    :descent (eikonal.typesetting:box-depth box))
                                   object index)))))))))
    (return-from document-surface-object-box-at-pixel nil))
  (let ((box (find-if
              (lambda (box)
                (and (eq (document-layout-box-kind box) :object)
                     (<= (document-layout-box-x box) x)
                     (< x (+ (document-layout-box-x box)
                             (document-layout-box-width box)))
                     (<= (document-layout-box-y box) y)
                     (< y (+ (document-layout-box-y box)
                             (document-layout-box-ascent box)
                             (document-layout-box-descent box)))))
              (document-layout-boxes layout))))
    (when box
      (values box
              (document-layout-box-object box)
              (document-layout-box-node-index box)))))

(defun document-surface-link-at (pane x y)
  "PANE 上 (X, Y) 的链接目标；没有给 NIL。"
  (let* ((session (document-surface-session pane))
         (layout (and session (document-surface-layout pane)))
         (state (and session (base:session-view-state session))))
    (when (and layout state)
      (let ((content-y (- y (- +document-surface-inset+
                               (base:view-state-scroll state)))))
        (if (eikonal.typesetting:layout-p layout)
            (%typeset-link-at (base:session-document session) layout
                              (- x +document-surface-inset+) content-y)
            (document-layout-link-at layout x content-y))))))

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
              (document-surface-refresh (eikonal.clim:pane-frame pane))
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
                (document-surface-refresh (eikonal.clim:pane-frame pane))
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
                  (document-surface-refresh (eikonal.clim:pane-frame pane))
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

(defun document-surface-move-caret (pane direction)
  "按 DIRECTION（:LEFT / :RIGHT）移动光标；有 mark 时同步选区。"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (caret (document-surface-caret pane)))
    (when (and document caret)
      (let ((index (eikonal.document:document-position-index caret))
            (offset (eikonal.document:document-position-offset caret)))
        (multiple-value-bind (new-index new-offset)
            (ecase direction
              (:left (%document-surface-move-left document index offset))
              (:right (%document-surface-move-right document index offset))
              (:up (%document-surface-move-up document index offset))
              (:down (%document-surface-move-down document index offset)))
          (document-surface-set-caret
           pane (eikonal.document:make-document-position new-index new-offset))
          (document-surface-ensure-caret-visible pane)
          (document-surface-refresh (eikonal.clim:pane-frame pane))
          (values new-index new-offset))))))

;;; ---------------------------------------------------------------------------
;;; 命令表：只读表只有查看/移动/选区/复制；编辑键在 DOCUMENT-EDITOR 表里
;;; ---------------------------------------------------------------------------

(eikonal.clim:define-command-table document-surface-table
  :inherit-from nil)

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
      (document-surface-refresh (eikonal.clim:*application-frame*)))))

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
(bind-key 'document-surface-table '(#\Space :control)
          'com-document-surface-set-mark)
(bind-key 'document-surface-table '(#\w :meta) 'com-document-surface-copy)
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
