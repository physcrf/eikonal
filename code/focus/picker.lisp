;;; picker.lisp --- FM1.2 列表 navigable / cursor / picker 投影 / async session。
;;; 设计理由见 documentation/focus-model.md；文中的 FM/UC/DE/EL 等前缀是历史任务标识，不用于定位设计理由。
;;;
;;; 这一层是纯值 + 一个 view 子类：没有 CLIM，也没有窗口。问题框（FM1.2 GUI 片）
;;; 和 M-x（FM1.4）共用这里的 list cursor 与投影；各自只提供 widget/激活语义。
;;;
;;; 约定：
;;;   * 列表的**源**是 LIST-NAVIGABLE；FILTER 之后 cursor 在**派生**的 filtered
;;;     navigable 上移动，position 是过滤后的序号，ROW 的 :SOURCE-INDEX 指回源。
;;;   * picker 的滚动用像素，row-height 可以是常数或函数（可变行高）。
;;;   * 每键移动只产生 cursor-delta；过滤/开关才重建投影。

(cl:in-package #:eikonal.focus)

;;; ---------------------------------------------------------------------------
;;; 1. 行与列表 navigable
;;; ---------------------------------------------------------------------------

(defstruct (list-row (:copier nil)
                     (:constructor make-list-row
                         (&key label kind id source-index disabled-p)))
  "候选/选项/条目的一行。KIND 由容器定义（:option/:custom/:cancel/:item/...）。"
  (label "" :read-only t)
  (kind :item :read-only t)
  (id nil :read-only t)
  (source-index 0 :read-only t)
  (disabled-p nil :read-only t))

(defclass list-navigable ()
  ((rows :initarg :rows :reader list-navigable-rows)
   (revision :initform 0 :accessor list-navigable-revision)
   (wrap-p :initarg :wrap-p :initform nil :accessor list-navigable-wrap-p))
  (:documentation
   "一组行 + revision。WRAP-P 为真时 NEXT/PREV 在两端环绕（问题框行为）；
否则到头 NIL（M-x/普通列表行为）。"))

(defun list-navigable-p (object)
  (typep object 'list-navigable))

(defun make-list-navigable (&key rows labels wrap-p)
  "ROWS 是 list-row 向量；LABELS 是字符串列表的便捷入口。"
  (make-instance 'list-navigable
                 :rows (or rows
                           (coerce (loop for label in labels
                                         for index from 0
                                         collect (make-list-row :label label
                                                                :source-index index))
                                   'vector))
                 :wrap-p wrap-p))

(defmethod navigable-next ((navigable list-navigable) position (unit (eql :item)))
  (let* ((rows (list-navigable-rows navigable))
         (count (length rows))
         (next (and (integerp position) (1+ position))))
    (cond ((null next) nil)
          ((< next count) next)
          ((list-navigable-wrap-p navigable) 0)
          (t nil))))

(defmethod navigable-prev ((navigable list-navigable) position (unit (eql :item)))
  (let* ((rows (list-navigable-rows navigable))
         (count (length rows))
         (prev (and (integerp position) (1- position))))
    (cond ((null prev) nil)
          ((>= prev 0) prev)
          ((list-navigable-wrap-p navigable) (1- count))
          (t nil))))

(defmethod navigable-item-at ((navigable list-navigable) position)
  (and (integerp position)
       (<= 0 position)
       (< position (length (list-navigable-rows navigable)))
       (aref (list-navigable-rows navigable) position)))

(defmethod navigable-capabilities ((navigable list-navigable))
  (declare (ignore navigable))
  '(:item))

(defmethod navigable-revision ((navigable list-navigable))
  (list-navigable-revision navigable))

(defmethod position= ((navigable list-navigable) first second)
  (declare (ignore navigable))
  (eql first second))

(defun list-row-at (navigable position)
  (navigable-item-at navigable position))

;;; ---------------------------------------------------------------------------
;;; 2. list cursor：移动/激活/数字直选
;;; ---------------------------------------------------------------------------

(defmethod cursor-activate ((cursor list-cursor))
  "返回 action thunk；提交后执行时给出 (list :index i :kind k :label l …)。"
  (let* ((location (cursor-location cursor))
         (navigable (and location (location-navigable location)))
         (position (and location (location-position location)))
         (row (and navigable (navigable-item-at navigable position))))
    (lambda ()
      (and row
           (list :index position
                 :source-index (list-row-source-index row)
                 :kind (list-row-kind row)
                 :label (list-row-label row)
                 :id (list-row-id row)
                 :disabled-p (list-row-disabled-p row))))))

(defmethod cursor-cancel ((cursor list-cursor))
  cursor)

(defun list-cursor-activate-at (cursor index)
  "数字直选：把 cursor 落到 INDEX 再取 activate action；禁用/越界给 NIL。"
  (let ((location (cursor-location cursor)))
    (when location
      (let* ((navigable (location-navigable location))
             (count (length (list-navigable-rows navigable))))
        (when (and (integerp index) (<= 0 index) (< index count))
          (setf (cursor-location cursor)
                (make-location :navigable navigable :position index
                               :revision (navigable-revision navigable)))
          (let ((row (navigable-item-at navigable index)))
            (unless (list-row-disabled-p row)
              (cursor-activate cursor))))))))

;;; ---------------------------------------------------------------------------
;;; 3. picker 投影：过滤、虚拟化、可变行高、滚动锚点、placement/flip
;;; ---------------------------------------------------------------------------

(defclass picker-model (view)
  ((source :initarg :source :reader picker-model-source)
   (navigable :initform nil :accessor picker-model-navigable)
   (cursor :initarg :cursor :reader picker-model-cursor)
   (query :initform "" :accessor picker-model-query)
   (cache-revision :initform 0 :accessor picker-model-cache-revision)
   (row-height :initarg :row-height :initform 22 :accessor picker-model-row-height)
   (viewport-height :initarg :viewport-height :initform 550
                    :accessor picker-model-viewport-height)
   (width :initarg :width :initform 320 :accessor picker-model-width)
   (scroll :initform 0 :accessor picker-model-scroll)
   (prefix-heights :initform nil :accessor picker-model-prefix-heights)
   (async :initarg :async :initform nil :accessor picker-model-async)
   (provider-error :initform nil :accessor picker-model-provider-error))
  (:documentation
   "把 LIST-NAVIGABLE 过滤成派生 navigable，并给出虚拟化几何。
VIEW-LOCATION-GEOMETRY / 命中都只排可见行；前缀高度缓存按 CACHE-REVISION 失效。"))

(defun picker-model-p (object)
  (typep object 'picker-model))

(defun make-picker-model (&key source cursor (row-height 22) (viewport-height 550)
                               (width 320) async)
  (let ((model (make-instance 'picker-model
                              :source source
                              :cursor cursor
                              :row-height row-height
                              :viewport-height viewport-height
                              :width width
                              :async async)))
    (picker-refilter model)
    model))

(defun %row-matches-p (row query)
  (or (zerop (length query))
      (search query (list-row-label row) :test #'char-equal)))

(defun picker-rows (model)
  "过滤后的行向量（不是源行）。"
  (list-navigable-rows (picker-model-navigable model)))

(defun picker-row-count (model)
  (length (picker-rows model)))

(defun picker-row-at (model index)
  (and (integerp index)
       (navigable-item-at (picker-model-navigable model) index)))

(defun picker-row-at-cursor (model)
  (and (cursor-location (picker-model-cursor model))
       (location-position (cursor-location (picker-model-cursor model)))
       (picker-row-at model (location-position (cursor-location (picker-model-cursor model))))))

(defun %picker-current-id (model)
  "cursor 当前行在**它自己的** navigable 上的 :ID；refilter 前 navigable 可能还是
源/上一版，不能读 PICKER-MODEL-NAVIGABLE。"
  (let* ((cursor (picker-model-cursor model))
         (location (cursor-location cursor))
         (navigable (and location (location-navigable location)))
         (position (and location (location-position location)))
         (row (and navigable (navigable-item-at navigable position))))
    (and row (list-row-id row))))

(defun picker-refilter (model)
  "按 QUERY 重建派生 navigable；尽量保住 cursor 的行（按 :ID），否则夹到 0。"
  (let* ((source (picker-model-source model))
         (rows (list-navigable-rows source))
         (query (picker-model-query model))
         (old-id (%picker-current-id model))
         (kept (coerce (loop for index below (length rows)
                             for row = (aref rows index)
                             when (%row-matches-p row query)
                               collect row)
                       'vector))
         (navigable (make-instance 'list-navigable
                                   :rows kept
                                   :wrap-p (list-navigable-wrap-p source)))
         (cursor (picker-model-cursor model)))
    (setf (picker-model-navigable model) navigable
          (picker-model-prefix-heights model) nil)
    (incf (picker-model-cache-revision model))
    (if (zerop (length kept))
        (setf (cursor-location cursor)
              (make-location :navigable navigable :position nil
                             :revision (navigable-revision navigable)))
        (let ((new-index
                (or (and old-id
                         (loop for index below (length kept)
                               when (equal old-id (list-row-id (aref kept index)))
                                 return index))
                    0)))
          (setf (cursor-location cursor)
                (make-location :navigable navigable :position new-index
                               :revision (navigable-revision navigable)))))
    model))

(defun picker-set-query (model query)
  (setf (picker-model-query model) (or query ""))
  (picker-refilter model))

(defun picker-set-source (model source)
  "替换 MODEL 的未过滤 SOURCE，并按当前 QUERY 重新过滤。

给 prompt/session 适配用：source 可以随过滤结果重建，picker 仍负责游标/滚动。
"
  (setf (slot-value model 'source) source)
  (picker-refilter model)
  model)

(defun picker-type-ahead (model character)
  "把 CHARACTER 接到 query 后并重过滤（type-ahead 不是 cursor 状态）。"
  (picker-set-query model (concatenate 'string (picker-model-query model)
                                       (string character))))

(defun picker-type-ahead-backspace (model)
  (let ((query (picker-model-query model)))
    (when (plusp (length query))
      (picker-set-query model (subseq query 0 (1- (length query))))))
  model)

(defun picker-type-ahead-reset (model)
  (picker-set-query model "")
  model)

(defun picker-empty-p (model)
  (zerop (picker-row-count model)))

;;; --- 行高/前缀缓存 -------------------------------------------------------

(defun picker-index-row-height (model index)
  (let ((height (picker-model-row-height model)))
    (if (functionp height)
        (funcall height (or (picker-row-at model index)
                            (make-list-row :label "")))
        height)))

(defun %picker-rebuild-prefix-heights (model)
  (let* ((count (picker-row-count model))
         (prefix (make-array (1+ count) :initial-element 0)))
    (loop for index below count
          do (setf (aref prefix (1+ index))
                   (+ (aref prefix index)
                      (picker-index-row-height model index))))
    (setf (picker-model-prefix-heights model) prefix)))

(defun picker-prefix-heights (model)
  (unless (picker-model-prefix-heights model)
    (%picker-rebuild-prefix-heights model))
  (picker-model-prefix-heights model))

(defun picker-row-offset (model index)
  "第 INDEX 行在内容坐标里的 y（不含 scroll）。"
  (let* ((prefix (picker-prefix-heights model))
         (count (picker-row-count model)))
    (and (integerp index) (<= 0 index) (<= index count)
         (aref prefix index))))

(defun picker-total-height (model)
  (let ((prefix (picker-prefix-heights model)))
    (aref prefix (1- (length prefix)))))

(defun picker-row-rect (model index)
  (let ((y (+ (- (picker-row-offset model index)
                 (picker-model-scroll model)))))
    (make-rect 0 y (picker-model-width model)
               (picker-index-row-height model index))))

;;; --- 虚拟化与滚动 --------------------------------------------------------

(defun picker-row-at-y (model y)
  "内容坐标 Y（已加 scroll 前的屏幕 y）落在哪一行；越界 NIL。"
  (let* ((content-y (+ y (picker-model-scroll model)))
         (count (picker-row-count model))
         (prefix (picker-prefix-heights model)))
    (when (and (<= 0 content-y) (< content-y (aref prefix count)))
      (loop for index below count
            when (< content-y (aref prefix (1+ index)))
              return index))))

(defun %picker-first-row-at-or-after (model offset)
  "前缀高度上二分：第一个 bottom > OFFSET 的行号；没有给 NIL。"
  (let* ((count (picker-row-count model))
         (prefix (picker-prefix-heights model))
         (low 0)
         (high count))
    (loop while (< low high)
          for middle = (floor (+ low high) 2)
          if (<= (aref prefix (1+ middle)) offset)
            do (setf low (1+ middle))
          else
            do (setf high middle))
    (and (< low count) low)))

(defun picker-visible-row-indices (model)
  "只排可见行（虚拟化）：scroll..scroll+viewport 之间的行号。"
  (let* ((count (picker-row-count model))
         (scroll (picker-model-scroll model))
         (bottom (+ scroll (picker-model-viewport-height model)))
         (prefix (picker-prefix-heights model))
         (first (%picker-first-row-at-or-after model scroll)))
    (when first
      (loop for index from first below count
            while (< (aref prefix index) bottom)
            collect index))))

(defun %picker-clamp-scroll (model)
  (let* ((max (max 0 (- (picker-total-height model)
                        (picker-model-viewport-height model))))
         (scroll (min max (max 0 (picker-model-scroll model)))))
    (setf (picker-model-scroll model) scroll)
    scroll))

(defun picker-scroll-by (model delta)
  (let ((before (picker-model-scroll model)))
    (incf (picker-model-scroll model) delta)
    (%picker-clamp-scroll model)
    (- (picker-model-scroll model) before)))

(defun picker-ensure-visible (model index)
  "把 INDEX 行滚进视口；返回实际滚动量（锚点由调用方决定，这里保持顶部对齐）。"
  (let* ((top (picker-row-offset model index))
         (height (picker-index-row-height model index))
         (bottom (+ top height))
         (scroll (picker-model-scroll model))
         (viewport (picker-model-viewport-height model))
         (new-scroll
           (cond ((< top scroll) top)
                 ((> bottom (+ scroll viewport)) (max 0 (- bottom viewport)))
                 (t scroll))))
    (if (= new-scroll scroll)
        0
        (let ((before scroll))
          (setf (picker-model-scroll model) new-scroll)
          (%picker-clamp-scroll model)
          (- (picker-model-scroll model) before)))))

(defun picker-ensure-cursor-visible (model)
  (let* ((location (cursor-location (picker-model-cursor model)))
         (index (and location (location-position location))))
    (if index
        (picker-ensure-visible model index)
        (progn (setf (picker-model-scroll model) 0) 0))))

;;; --- placement / flip ----------------------------------------------------

(defun picker-placement (model anchor-x anchor-y anchor-width anchor-height
                         screen-width screen-height)
  "按 caret 位置放弹层；下方放不下就翻到上方，x 夹在屏幕内。
返回 plist：( :x :y :width :height :side )，side 是 :below / :above。"
  (let* ((width (min (picker-model-width model) screen-width))
         (desired (min (picker-model-viewport-height model)
                       (picker-total-height model)))
         (below-space (- screen-height (+ anchor-y anchor-height)))
         (above-space anchor-y)
         (side (if (or (>= below-space desired) (>= below-space above-space))
                   :below
                   :above))
         (height (min desired (max 0 (if (eq side :below) below-space above-space))))
         (y (if (eq side :below)
                (+ anchor-y anchor-height)
                (- anchor-y height)))
         (x (min (max 0 anchor-x) (max 0 (- screen-width width)))))
    (list :x x :y (max 0 y) :width width :height height :side side)))

;;; --- 命中与 view 协议 ----------------------------------------------------

(defmethod view-location-geometry ((view picker-model) location)
  (let ((index (location-position location)))
    (when (integerp index)
      (list (make-geometry-rect
             :rect (picker-row-rect view index)
             :space :content
             :clip (make-rect 0 0 (picker-model-width view)
                              (picker-model-viewport-height view))
             :role (let ((cursor (picker-model-cursor view)))
                     (if (and (member index (cursor-marks cursor)) t)
                         :mark
                         :selection)))))))

(defmethod view-cursor-at-point ((view picker-model) x y space)
  (declare (ignore space))
  (when (and (<= 0 x (picker-model-width view)))
    (let ((index (picker-row-at-y view y)))
      (when index
        (make-location :navigable (picker-model-navigable view)
                       :position index
                       :revision (navigable-revision (picker-model-navigable view)))))))

(defmethod view-rect->cursor ((view picker-model) geometry-rect)
  (let ((rect (geometry-rect-rect geometry-rect)))
    (view-cursor-at-point view (rect-x rect) (rect-y rect)
                          (geometry-rect-space geometry-rect))))

(defmethod view-ensure-visible ((view picker-model) cursor)
  (let* ((location (cursor-location cursor))
         (index (and location (location-position location)))
         (delta (and index (picker-ensure-visible view index))))
    (when (and delta (plusp (abs delta)))
      (list :delta delta :anchor :selection))))

(defmethod view-scroll ((view picker-model) cursor delta space)
  (declare (ignore cursor space))
  (picker-scroll-by view delta))

(defmethod view-preferred-cell ((view picker-model) cursor hint)
  (declare (ignore view cursor))
  hint)

;;; ---------------------------------------------------------------------------
;;; 4. 文本宽度 / 截断（CJK 宽字符与 RTL 的投影责任）
;;; ---------------------------------------------------------------------------
;;;
;;; 这里只算**显示列宽**：CJK/全角算 2，组合字符/零宽算 0，其余 1。
;;; 真正的 bidi 由绘制后端/字体排版负责；picker 只保证不把一个字符截成半个、
;;; 并且截断时补省略号。

(defun char-display-width (character)
  (let ((code (char-code character)))
    (cond ((or (<= #x0300 code #x036F)       ; combining marks
               (= code #x200B))              ; zero-width space
           0)
          ((or (<= #x1100 code #x115F)       ; Hangul Jamo
               (<= #x2E80 code #xA4CF)       ; CJK
               (<= #xAC00 code #xD7A3)       ; Hangul syllables
               (<= #xF900 code #xFAFF)       ; CJK compatibility
               (<= #xFF01 code #xFF60)       ; fullwidth forms
               (<= #x1F300 code #x1FAFF))    ; emoji
           2)
          (t 1))))

(defun string-display-width (string)
  (loop for character across string
        sum (char-display-width character)))

(defun truncate-row-label (label columns &key (ellipsis "…"))
  "按显示列宽截断 LABEL 到 COLUMNS；超宽时留出省略号的宽度。"
  (let* ((ellipsis-width (string-display-width ellipsis))
         (limit (max 0 (- columns (if (> (string-display-width label) columns)
                                      ellipsis-width
                                      0)))))
    (if (<= (string-display-width label) columns)
        label
        (let ((width 0)
              (end 0))
          (loop for character across label
                for index from 0
                for char-width = (char-display-width character)
                while (<= (+ width char-width) limit)
                do (incf width char-width)
                   (setf end (1+ index)))
          (concatenate 'string (subseq label 0 end) ellipsis)))))

;;; ---------------------------------------------------------------------------
;;; 5. 异步会话：pending / timeout / cancel / generation
;;; ---------------------------------------------------------------------------
;;;
;;; 问题框、M-x provider、补全、isearch 共用这套状态。关闭/超时/Esc/点外面/frame
;;; 关闭同时发生时，先到者改 state，后来者看到非 :pending 就放弃（不写新 binding）。

(defclass async-session ()
  ((state :initform :idle :accessor async-session-state) ; :idle/:pending/:done/:cancelled/:timed-out
   (generation :initform 0 :accessor async-session-generation)
   (deadline :initform nil :accessor async-session-deadline)
   (result :initform nil :accessor async-session-result)
   (error :initform nil :accessor async-session-error))
  (:documentation "异步请求生命周期；RESULT/ERROR 只在 :done 时可信。"))

(defun async-session-p (object)
  (typep object 'async-session))

(defun async-session-begin (session &key (timeout-seconds 3600)
                                       (now (get-universal-time)))
  (incf (async-session-generation session))
  (setf (async-session-state session) :pending
        (async-session-deadline session) (+ now timeout-seconds)
        (async-session-result session) nil
        (async-session-error session) nil)
  (async-session-generation session))

(defun async-session-pending-p (session)
  (eq (async-session-state session) :pending))

(defun async-session-timeout-p (session &key (now (get-universal-time)))
  (and (async-session-pending-p session)
       (async-session-deadline session)
       (> now (async-session-deadline session))))

(defun async-session-cancel (session)
  (when (async-session-pending-p session)
    (setf (async-session-state session) :cancelled))
  (async-session-state session))

(defun async-session-timeout (session)
  (when (async-session-pending-p session)
    (setf (async-session-state session) :timed-out))
  (async-session-state session))

(defun async-session-settle (session result &key error)
  "请求成功/失败落定；已经 cancel/timeout/settle 的会话不再被改写。"
  (when (async-session-pending-p session)
    (setf (async-session-state session) :done
          (async-session-result session) result
          (async-session-error session) error))
  (async-session-state session))

(defun async-session-accept-result (session generation result
                                    &key (now (get-universal-time)))
  "异步回调入口：generation 不匹配或已超时/取消时返回 :stale，不写结果。"
  (cond ((/= generation (async-session-generation session)) :stale)
        ((async-session-timeout-p session :now now)
         (async-session-timeout session)
         :timed-out)
        ((not (async-session-pending-p session)) :stale)
        (t (async-session-settle session result)
           :accepted)))
