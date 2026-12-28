;;; CHOOSER-CARD.LISP --- GM2.1: 共用的「从列表里选」卡片壳。
;;;
;;; 视觉金标是 2026-12-15 的提问选择框（chat/questions-ask.lisp）：圆角卡片、
;;; 20px 序号徽标/复选框、标签 + 说明两行、推荐/当前 chip、底部键盘提示。
;;; 这里只放**条目模型、几何与绘制**；焦点、按键、事务和宿主生命周期仍归
;;; 调用方（问题框的 eikonal.focus picker、ask-pane 同类 overlay host）。
;;;
;;; 条目是 plist：
;;;   (:label "Lisp master" :value :lisp-master
;;;    :description "Eikonal 开发：先读约定，再直接查/改/跑"
;;;    :current-p t :disabled-p nil :badge nil :chip nil :recommended nil
;;;    :chosen-p nil :kind :option :display-label nil)
;;;
;;; 画出来的几何是稳定的：宿主用 CHOOSER-ITEM-ROW-HEIGHT / CHOOSER-ITEMS-HEIGHT
;;; 造 picker，用 CHOOSER-CARD-HEIGHT 预留卡片高度，再拿同一份 SCROLL 调
;;; DRAW-CHOOSER-CARD；行 y 偏移和点击命中都来自同一组函数。

(cl:in-package #:eikonal.editor.base)

(defconstant +chooser-card-row-height+ 34)
(defconstant +chooser-card-padding+ 14)
(defconstant +chooser-card-margin+ 16)
(defconstant +chooser-card-header-height+ 34
  "标题区高度：eyebrow（小字）+ title（粗体）同行，垂直居中。")
(defconstant +chooser-card-footer-height+ 28
  "底部键盘提示区高度。")
(defconstant +chooser-card-button-height+ 22
  "页脚按钮高度；页脚 28 高，按钮上下各让 3 像素。")
(defconstant +chooser-card-button-gap+ 8
  "页脚按钮之间的间隔。")
(defconstant +chooser-card-button-pad-x+ 12
  "页脚按钮文字左右各留的像素。")
(defconstant +chooser-card-breadcrumb-height+ 22
  "层级选择框在标题区下方的面包屑行高度；单层卡片不占这行。")
(defconstant +chooser-card-radius+ 12
  "选择框卡片的圆角半径。")
(defconstant +chooser-card-shadow+ 3
  "浮层伪阴影向右下偏移的像素数；也用于扩大重画矩形。")
(defconstant +chooser-card-badge-size+ 20
  "序号徽标/复选框的方形边长。")
(defconstant +chooser-card-description-row-height+ 48
  "带说明的条目行高（标签一行 + 说明一行）。")
(defconstant +chooser-card-description-top+ 4)
(defconstant +chooser-card-description-label-height+ 24)
(defconstant +chooser-card-description-height+ 18)

;;; ---------------------------------------------------------------------------
;;; 条目访问器（plist 是公开模型；缺字段给稳定默认值）
;;; ---------------------------------------------------------------------------

(defun chooser-item-label (item)
  "显示用标签：优先 :DISPLAY-LABEL，其次 :LABEL。"
  (or (getf item :display-label) (getf item :label) ""))

(defun chooser-item-value (item)
  (getf item :value))

(defun chooser-item-description (item)
  (getf item :description))

(defun chooser-item-kind (item)
  "缺省 :OPTION；:CONFIRM/:CANCEL/:CUSTOM 由具体宿主使用。"
  (or (getf item :kind) :option))

(defun chooser-item-current-p (item)
  (not (null (getf item :current-p))))

(defun chooser-item-disabled-p (item)
  (not (null (getf item :disabled-p))))

(defun chooser-item-recommended-p (item)
  (not (null (getf item :recommended))))

(defun chooser-item-badge (item)
  (getf item :badge))

(defun chooser-item-chip (item)
  (getf item :chip))

(defun chooser-item-chosen-p (item)
  (not (null (getf item :chosen-p))))

(defun chooser-item-description-p (item)
  (let ((description (chooser-item-description item)))
    (and description (plusp (length description)))))

(defun chooser-item-children (item)
  "条目作为分支时的静态子条目；NIL 或空表都表示叶子。"
  (getf item :children))

(defun chooser-item-branch-p (item)
  "非空 :CHILDREN 的条目是分支。"
  (let ((children (chooser-item-children item)))
    (and (listp children) (not (null children)))))

(defun chooser-item-row-height (item)
  (if (chooser-item-description-p item)
      +chooser-card-description-row-height+
      +chooser-card-row-height+))

(defun chooser-items-height (items)
  "ITEMS 全展开时的高度（picker 的 viewport/总高都从这里取）。"
  (loop for item in items sum (chooser-item-row-height item)))

(defun chooser-card-content-height (items &key viewport-height)
  "行区实际占的高度；空列表保留一行放「没有匹配项」。"
  (let ((total (chooser-items-height items)))
    (cond ((null items) +chooser-card-row-height+)
          (viewport-height (min total viewport-height))
          (t total))))

(defun chooser-card-height (items &key viewport-height breadcrumb-p)
  "卡片本体（不含阴影）的高度。"
  (+ (* 2 +chooser-card-padding+)
     +chooser-card-header-height+
     (if breadcrumb-p +chooser-card-breadcrumb-height+ 0)
     (chooser-card-content-height items :viewport-height viewport-height)
     +chooser-card-footer-height+))

(defun chooser-card-damage-rect (rect &optional stream)
  "卡片本体 RECT 加上右下伪阴影后要重画的矩形；夹到 STREAM（若给）可视区。"
  (multiple-value-bind (x1 y1 x2 y2)
      (eikonal.clim:bounding-rectangle* rect)
    (let* ((left (- x1 +chooser-card-shadow+))
           (top (- y1 +chooser-card-shadow+))
           (right (+ x2 +chooser-card-shadow+))
           (bottom (+ y2 +chooser-card-shadow+)))
      (when stream
        (multiple-value-bind (pane-left pane-top pane-right pane-bottom)
            (eikonal.clim:bounding-rectangle* stream)
          (setf left (max left pane-left)
                top (max top pane-top)
                right (min right pane-right)
                bottom (min bottom pane-bottom))))
      (eikonal.clim:make-bounding-rectangle left top right bottom))))

;;; ---------------------------------------------------------------------------
;;; 绘制基础（与提问框同一套主题语义色和字号比例）
;;; ---------------------------------------------------------------------------

(defun chooser-card-ink (face attribute fallback)
  "取主题 FACE 的 ATTRIBUTE 颜色；主题/face 不可用时用 FALLBACK。"
  (or (with-noted-errors () (eikonal.theme:face-ink face attribute nil))
      fallback))

(defun chooser-card-window-inactive-p (stream)
  "STREAM 所属的 OS 窗口是否已经失焦。"
  ; swallow-ok: focus color is display-only; unknown focus state falls back to active colors
  (let ((frame (ignore-errors (eikonal.clim:pane-frame stream))))
    (and (typep frame 'eikonal)
         (eq (eikonal.focus:frame-focus-state frame) :inactive))))

(defun chooser-card-selected-background (stream)
  "选择框当前项的底色；窗口失焦时用灰色。"
  (let ((inactive-p (chooser-card-window-inactive-p stream)))
    (chooser-card-ink
     (if inactive-p :selection-inactive :choice-selected)
     :background
     (eikonal.clim:make-gray-color (if inactive-p 0.91 0.94)))))

(defun chooser-card-selected-border (stream)
  "选择框当前项的描边；窗口失焦时用灰色。"
  (let ((inactive-p (chooser-card-window-inactive-p stream)))
    (chooser-card-ink
     (if inactive-p :selection-inactive :choice-selected-border)
     :foreground
     (eikonal.clim:make-gray-color (if inactive-p 0.78 0.70)))))

(defun chooser-card-style (scale &optional (face :roman))
  "界面文字：比例 UI 族、字号按 *UI-FONT-SIZE* 缩放。"
  (eikonal.clim:make-text-style
   :ui face (max 8 (round (* scale *ui-font-size*)))))

(defun chooser-card-string-width (stream string style)
  (or (with-noted-errors ()
        (eikonal.clim:stream-string-width stream string :text-style style))
      0))

(defun chooser-card-baseline (stream style top height)
  "在 TOP/HEIGHT 的盒子里垂直居中 STYLE 文本的基线。"
  (let ((ascent (or (with-noted-errors ()
                      (eikonal.clim:text-style-ascent style stream))
                    0))
        (descent (or (with-noted-errors ()
                       (eikonal.clim:text-style-descent style stream))
                     0)))
    (+ top (max 0 (/ (- height (+ ascent descent)) 2)) ascent)))

(defun chooser-card-fit-text (stream text style max-width)
  "按像素宽度截断 TEXT（CJK 也按真实宽度），放不下时末尾加 …。"
  (let ((text (or text ""))
        (max-width (max 0 max-width)))
    (if (or (zerop (length text))
            (<= (chooser-card-string-width stream text style) max-width))
        text
        (let ((ellipsis "…")
              (ellipsis-width (chooser-card-string-width stream "…" style)))
          (loop with limit = (max 0 (- max-width ellipsis-width))
                with end = 0
                while (< end (length text))
                for candidate = (subseq text 0 (1+ end))
                while (<= (chooser-card-string-width stream candidate style) limit)
                do (incf end)
                finally (return
                         (if (zerop end)
                             ""
                             (concatenate 'string
                                          (subseq text 0 end) ellipsis))))))))

(defun chooser-card-fill-rounded (stream x1 y1 x2 y2 radius ink)
  (when (and (plusp (- x2 x1)) (plusp (- y2 y1)))
    (eikonal.clim.extensions:draw-rounded-rectangle*
     stream x1 y1 x2 y2
     :radius (max 0 (min radius (floor (min (- x2 x1) (- y2 y1)) 2)))
     :filled t :ink ink)))

(defun chooser-card-stroke-rounded (stream x1 y1 x2 y2 radius ink)
  (when (and (plusp (- x2 x1)) (plusp (- y2 y1)))
    (eikonal.clim.extensions:draw-rounded-rectangle*
     stream x1 y1 x2 y2
     :radius (max 0 (min radius (floor (min (- x2 x1) (- y2 y1)) 2)))
     :filled nil :line-thickness 1 :ink ink)))

(defun chooser-card-footer-button-rects (stream rect buttons)
  "页脚按钮的几何（右对齐）。返回 plist 列表，每项带
:ID :LABEL :PRIMARY-P :X1 :Y1 :X2 :Y2；坐标系与 RECT 相同。

BUTTONS 是 plist 列表，按从左到右排列；:ID 标识动作，:LABEL 是按钮文字，
:PRIMARY-P 为真用强调色填充。绘制（DRAW-CHOOSER-CARD）与点击命中共用这一份，
所以按钮永远画在哪、就能点在哪。"
  (let* ((x (eikonal.clim:bounding-rectangle-min-x rect))
         (y (eikonal.clim:bounding-rectangle-min-y rect))
         (width (eikonal.clim:bounding-rectangle-width rect))
         (height (eikonal.clim:bounding-rectangle-height rect))
         (right (+ x width))
         (bottom (+ y height))
         (style (chooser-card-style 0.80 :bold))
         (footer-top (- bottom +chooser-card-padding+
                        +chooser-card-footer-height+))
         (y1 (+ footer-top
                 (floor (- +chooser-card-footer-height+
                           +chooser-card-button-height+)
                        2)))
         (y2 (+ y1 +chooser-card-button-height+))
         (cursor (- right +chooser-card-padding+))
         (rects '()))
    (dolist (button (reverse buttons))
      (let* ((label (or (getf button :label) ""))
             (text-width (chooser-card-string-width stream label style))
             (button-width (+ text-width (* 2 +chooser-card-button-pad-x+)))
             (x1 (- cursor button-width)))
        (push (list :id (getf button :id)
                    :label label
                    :primary-p (not (null (getf button :primary-p)))
                    :x1 x1 :y1 y1 :x2 cursor :y2 y2)
              rects)
        (setf cursor (- x1 +chooser-card-button-gap+))))
    (nreverse rects)))

(defun chooser-item-chips (item)
  "条目右侧的 chip 文案，顺序：自定义 chip、当前、推荐。"
  (let ((chips '()))
    (when (and (chooser-item-chip item) (stringp (chooser-item-chip item)))
      (push (chooser-item-chip item) chips))
    (when (chooser-item-current-p item)
      (push "当前" chips))
    (when (chooser-item-recommended-p item)
      (push "推荐" chips))
    (nreverse chips)))

(defun chooser-card-fit-breadcrumb (stream labels style max-width)
  "把路径标签拼成面包屑；放不下时从尾部保留，前面加省略号。"
  (let* ((labels (remove-if-not (lambda (label)
                                  (and (stringp label)
                                       (plusp (length label))))
                                labels))
         (joined (format nil "~{~a~^ › ~}" labels)))
    (if (or (null labels)
            (<= (chooser-card-string-width stream joined style) max-width))
        joined
        (let* ((sep " › ")
               (ellipsis "…")
               (sep-width (chooser-card-string-width stream sep style))
               (ellipsis-width (chooser-card-string-width stream ellipsis style))
               (budget (max 0 (- max-width ellipsis-width sep-width)))
               (kept nil)
               (width 0))
          (dolist (label (reverse labels))
            (let* ((label-width (chooser-card-string-width stream label style))
                   (addition (+ label-width (if kept sep-width 0))))
              (if (and (or kept (null kept))
                       (or (null kept)
                           (<= (+ width addition) budget)))
                  (progn
                    (push label kept)
                    (incf width addition))
                  (return))))
          (if kept
              (chooser-card-fit-text
               stream
               (concatenate 'string ellipsis sep
                            (format nil "~{~a~^ › ~}" kept))
               style max-width)
              ellipsis)))))

(defun chooser-card-default-hint (multi-select &key filter branch-p can-return-p)
  (cond
    ((not (or branch-p can-return-p))
     (cond
       ((and multi-select filter)
        "↑/↓ 选择   空格 勾选   输入筛选   Enter 确认   Esc 取消")
       (multi-select
        "↑/↓ 选择   空格 勾选   Enter 确认   Esc 取消")
       (filter
        "↑/↓ 选择   输入筛选   Enter 确认   Esc 取消")
       (t
        "↑/↓ 选择   Enter 确认   Esc 取消")))
    (t
     (let ((parts (list "↑/↓ 选择")))
       (when (and multi-select (not branch-p))
         (setf parts (append parts (list "空格 勾选"))))
       (when filter
         (setf parts (append parts (list "输入筛选"))))
       (setf parts (append parts (list (if branch-p "Enter 进入" "Enter 确认"))))
       (when can-return-p
         (setf parts (append parts (list "← 返回"))))
       (setf parts (append parts (list "Esc 取消")))
       (format nil "~{~a~^   ~}" parts)))))

;;; ---------------------------------------------------------------------------
;;; 几何：行位置/可见范围（宿主做滚动与点击时用同一份）
;;; ---------------------------------------------------------------------------

(defun chooser-items-row-offset (items index)
  "INDEX 之前的行高之和。"
  (loop for item in (subseq items 0 (min index (length items)))
        sum (chooser-item-row-height item)))

(defun chooser-card-row-rect (x y width items index &key (scroll 0))
  "在卡片原点 (X,Y)、宽 WIDTH 的坐标里，第 INDEX 行（含滚动）的矩形。

X/Y 是卡片本体左上角；滚动量是行区的像素偏移。"
  (let* ((top (+ y +chooser-card-padding+ +chooser-card-header-height+
                 (- (chooser-items-row-offset items index) scroll)))
         (height (chooser-item-row-height (nth index items)))
         (left (+ x +chooser-card-padding+))
         (right (- (+ x width) +chooser-card-padding+)))
    (eikonal.clim:make-bounding-rectangle left top right (+ top height))))

(defun chooser-card-row-at-y (items y &key (scroll 0))
  "Y 是相对行区顶部的像素；回答命中条目下标或 NIL。"
  (let* ((local (+ y scroll))
         (offset 0))
    (loop for item in items
          for index from 0
          for height = (chooser-item-row-height item)
          when (and (<= offset local) (< local (+ offset height)))
            return index
          do (incf offset height))))

(defun chooser-card-visible-range (items scroll viewport-height)
  "返回 (values START END)：与 [SCROLL, SCROLL+VIEWPORT) 相交的条目半开区间。"
  (let* ((scroll (or scroll 0))
         (limit (+ scroll (or viewport-height 0)))
         (start nil)
         (offset 0))
    (loop for item in items
          for index from 0
          for height = (chooser-item-row-height item)
          for row-top = offset
          for row-bottom = (+ offset height)
          do (when (and (null start) (> row-bottom scroll))
               (setf start index))
             (when (and start (>= row-top limit))
               (return-from chooser-card-visible-range (values start index)))
             (incf offset height))
    (values (or start (length items)) (length items))))

(defun chooser-card-ensure-visible (items selection scroll viewport-height)
  "把 SCROLL 调整到让 SELECTION 完全可见（只在需要时动），返回新 scroll。"
  (if (or (null selection) (<= selection 0))
      0
      (let* ((top (chooser-items-row-offset items selection))
             (height (chooser-item-row-height (nth selection items)))
             (bottom (+ top height))
             (viewport (or viewport-height (chooser-items-height items)))
             (scroll (or scroll 0)))
        (cond
          ((< top scroll) top)
          ((> bottom (+ scroll viewport)) (max 0 (- bottom viewport)))
          (t scroll)))))

;;; ---------------------------------------------------------------------------
;;; 绘制
;;; ---------------------------------------------------------------------------

(defun draw-chooser-card (stream rect items
                          &key selection marks (scroll 0) viewport-height
                            eyebrow title multi-select hint filter empty-message
                            (number-badges-p t) breadcrumb branch-p can-return-p
                            footer-buttons)
  "把共用选择卡画到 STREAM 的 RECT（卡片本体，不含阴影）。

ITEMS 是条目 plist 列表；SELECTION 是当前高亮行下标；MARKS 是多选勾选下标；
SCROLL 是行区像素偏移。BREADCRUMB 是路径标签列表，只应给层级选择框；
BRANCH-P/CAN-RETURN-P 只影响底部提示。绘制不读焦点管理器、不改状态（选中项
由宿主决定）；但 OS 窗口失焦时选中底色切成灰色。FOOTER-BUTTONS 非空时在页脚
右侧画可点按钮（见 CHOOSER-CARD-FOOTER-BUTTON-RECTS），底部的键盘提示会为它们
让出宽度。返回 (values X Y WIDTH HEIGHT BUTTON-RECTS)。"
  (let* ((content-height (chooser-card-content-height
                          items :viewport-height viewport-height))
         (breadcrumb-height (if breadcrumb
                                +chooser-card-breadcrumb-height+
                                0))
         (bounds-height (if (and rect (not (null rect)))
                            (eikonal.clim:bounding-rectangle-height rect)
                            (chooser-card-height items
                                                 :viewport-height viewport-height
                                                 :breadcrumb-p (not (null breadcrumb)))))
         (declared-height (+ (* 2 +chooser-card-padding+)
                             +chooser-card-header-height+
                             breadcrumb-height
                             content-height
                             +chooser-card-footer-height+))
         (height (max bounds-height declared-height))
         (x (eikonal.clim:bounding-rectangle-min-x rect))
         (y (eikonal.clim:bounding-rectangle-min-y rect))
         (width (eikonal.clim:bounding-rectangle-width rect))
         (right (+ x width))
         (bottom (+ y height))
         (content-top (+ y +chooser-card-padding+ +chooser-card-header-height+
                         breadcrumb-height))
         (card-bg (chooser-card-ink :choice-card :background
                                    eikonal.clim:+white+))
         (card-border (chooser-card-ink :choice-card-border :foreground
                                        (eikonal.clim:make-gray-color 0.88)))
         (selected-bg (chooser-card-selected-background stream))
         (selected-border (chooser-card-selected-border stream))
         (badge-bg (chooser-card-ink :choice-badge :background
                                     (eikonal.clim:make-gray-color 0.95)))
         (badge-fg (chooser-card-ink :choice-badge-fg :foreground
                                     (eikonal.clim:make-gray-color 0.35)))
         (chip-bg (chooser-card-ink :choice-chip :background
                                    (eikonal.clim:make-gray-color 0.93)))
         (chip-fg (chooser-card-ink :choice-chip-fg :foreground
                                    eikonal.clim:+blue+))
         (accent (chooser-card-ink :accent :foreground eikonal.clim:+blue+))
         (title-ink (chooser-card-ink :default :foreground
                                      eikonal.clim:+black+))
         (muted-ink (chooser-card-ink :shadow :foreground
                                      (eikonal.clim:make-gray-color 0.45)))
         (title-style (chooser-card-style 1.15 :bold))
         (label-style (chooser-card-style 1.0))
         (description-style (chooser-card-style 0.80))
         (small-style (chooser-card-style 0.80 :bold)))
    ;; 浮层：右下 3px 的预混合伪阴影，再画卡片本体和 1px 圆角细边。
    (when (> width (+ +chooser-card-radius+ 8))
      (chooser-card-fill-rounded
       stream (+ x 2) (+ y 3) (+ right 3) (+ bottom 3)
       +chooser-card-radius+
       (chooser-card-ink :overlay-shadow :background
                         (eikonal.clim:make-gray-color 0.90))))
    (chooser-card-fill-rounded stream x y right bottom
                               +chooser-card-radius+ card-bg)
    (chooser-card-stroke-rounded stream x y right bottom
                                 +chooser-card-radius+ card-border)
    ;; 行区：只画可见行；选中 pill、徽标/复选框、标签、说明和 chip。
    ;; 标题/面包屑故意放在行区之后（见下方），滚动时首行高出 content-top
    ;; 也不会盖住标题带。
    (let ((viewport (+ content-height 0)))
      (eikonal.clim:with-drawing-clip
          (stream (eikonal.clim:make-bounding-rectangle
                   (+ x 4) content-top right (+ content-top content-height)))
        (let ((row-start content-top))
          (if (null items)
              (let ((hint-style (chooser-card-style 0.85))
                    (baseline (chooser-card-baseline
                               stream (chooser-card-style 0.85)
                               (+ row-start +chooser-card-description-top+)
                               +chooser-card-row-height+)))
                (eikonal.clim:draw-text*
                 stream (or empty-message "没有匹配项")
                 (+ x +chooser-card-padding+ +chooser-card-badge-size+ 10)
                 baseline :text-style hint-style :ink muted-ink))
              (loop for item in items
                    for index from 0
                    for row-height = (chooser-item-row-height item)
                    for row-top = (+ row-start
                                     (chooser-items-row-offset items index)
                                     (- scroll))
                    for row-bottom = (+ row-top row-height)
                    for visible = (and (> row-bottom content-top)
                                       (< row-top (+ content-top content-height)))
                    when visible
                      do (let* ((description (chooser-item-description item))
                                (has-description (chooser-item-description-p item))
                                (disabled (chooser-item-disabled-p item))
                                (selected (eql index selection))
                                (label-top (+ row-top
                                              (if has-description
                                                  +chooser-card-description-top+
                                                  0)))
                                (label-height (if has-description
                                                  +chooser-card-description-label-height+
                                                  row-height))
                                (baseline (chooser-card-baseline
                                           stream label-style label-top label-height))
                                (kind (chooser-item-kind item))
                                (marked (and multi-select
                                             (or (member index marks)
                                                 (chooser-item-chosen-p item))))
                                (chips (chooser-item-chips item))
                                (chip-style (chooser-card-style 0.75 :bold))
                                (chip-widths (loop for chip in chips
                                                   collect (+ (chooser-card-string-width
                                                               stream chip chip-style)
                                                              8)))
                                (chip-width (reduce #'+ chip-widths :initial-value 0))
                                (chip-space (if chips (+ chip-width (* 8 (length chips))) 0)))
                           (when selected
                             (chooser-card-fill-rounded
                              stream (+ x 6) (+ row-top 2) (- right 6) (- row-bottom 2)
                              8 selected-bg)
                             (chooser-card-stroke-rounded
                              stream (+ x 6) (+ row-top 2) (- right 6) (- row-bottom 2)
                              8 selected-border))
                           (let* ((content-x (+ x +chooser-card-padding+))
                                  (badge-x content-x)
                                  (badge-y (+ label-top
                                              (/ (- label-height +chooser-card-badge-size+) 2)))
                                  (label-x (+ content-x +chooser-card-badge-size+ 10)))
                             (if (and multi-select (eq kind :option))
                                 (let* ((box 16)
                                        (bx (+ badge-x
                                               (/ (- +chooser-card-badge-size+ box) 2)))
                                        (by (+ label-top (/ (- label-height box) 2))))
                                   (chooser-card-fill-rounded
                                    stream bx by (+ bx box) (+ by box) 4
                                    (if marked accent card-bg))
                                   (chooser-card-stroke-rounded
                                    stream bx by (+ bx box) (+ by box) 4
                                    (if marked accent badge-fg))
                                   (when marked
                                     (eikonal.editor.base:draw-ui-icon
                                      stream :check (+ bx 2) (+ by 2) (- box 4)
                                      :ink card-bg)))
                                 (let* ((custom (chooser-item-badge item))
                                        (glyph (cond ((and (stringp custom)
                                                           (plusp (length custom)))
                                                      custom)
                                                     (number-badges-p
                                                      (format nil "~d" (1+ index)))
                                                     (t nil)))
                                        (badge-style (chooser-card-style 0.78 :bold))
                                        (glyph-width (and glyph
                                                          (chooser-card-string-width
                                                           stream glyph badge-style)))
                                        (glyph-baseline (and glyph
                                                             (chooser-card-baseline
                                                              stream badge-style badge-y
                                                              +chooser-card-badge-size+))))
                                   (when glyph
                                     (chooser-card-fill-rounded
                                      stream badge-x badge-y
                                      (+ badge-x +chooser-card-badge-size+)
                                      (+ badge-y +chooser-card-badge-size+) 4 badge-bg)
                                     (eikonal.clim:draw-text*
                                      stream glyph
                                      (+ badge-x
                                         (max 0 (round (- +chooser-card-badge-size+
                                                          glyph-width)
                                                       2)))
                                      glyph-baseline :text-style badge-style :ink badge-fg))))
                             (let* ((row-right (- right +chooser-card-padding+))
                                    (label (chooser-card-fit-text
                                            stream (chooser-item-label item)
                                            label-style
                                            (- row-right label-x chip-space)))
                                    (label-width (chooser-card-string-width
                                                  stream label label-style)))
                               (eikonal.clim:draw-text*
                                stream label label-x baseline
                                :text-style label-style
                                :ink (if disabled muted-ink title-ink))
                               (when has-description
                                 (eikonal.clim:draw-text*
                                  stream (chooser-card-fit-text
                                          stream description description-style
                                          (max 0 (- row-right label-x)))
                                  label-x
                                  (chooser-card-baseline
                                   stream description-style
                                   (+ row-top +chooser-card-description-top+
                                      +chooser-card-description-label-height+)
                                   +chooser-card-description-height+)
                                  :text-style description-style :ink muted-ink))
                               (let ((chip-x (+ label-x label-width 8)))
                                 (loop for chip in chips
                                       for chip-width in chip-widths
                                       do (when (<= (+ chip-x chip-width) row-right)
                                            (let* ((chip-height 16)
                                                   (chip-y (+ label-top
                                                              (round (- label-height chip-height) 2))))
                                              (chooser-card-fill-rounded
                                               stream chip-x chip-y
                                               (+ chip-x chip-width)
                                               (+ chip-y chip-height) 4 chip-bg)
                                              (eikonal.clim:draw-text*
                                               stream chip (+ chip-x 4)
                                               (chooser-card-baseline
                                                stream chip-style chip-y chip-height)
                                               :text-style chip-style :ink chip-fg))
                                            (incf chip-x (+ chip-width 8)))))))))))))
    ;; 行区滚动时首行顶边高于 content-top：先用卡片底色重铺标题带（含顶部圆角），
    ;; 再画标题/面包屑，这样行区不会压到标题（不依赖绘制裁剪是否生效）。
    (when (and items (plusp scroll))
      (chooser-card-fill-rounded
       stream x y right (+ content-top +chooser-card-radius+)
       +chooser-card-radius+ card-bg)
      (chooser-card-stroke-rounded stream x y right bottom
                                   +chooser-card-radius+ card-border))
    ;; 标题区：eyebrow（小字、次要墨色）+ title（粗体）同行；筛选串贴右。
    (let* ((eyebrow (and eyebrow (plusp (length eyebrow)) eyebrow))
           (title (or title ""))
           (filter-text (and filter (plusp (length filter))
                             (format nil "筛选：~a" filter)))
           (header-x (+ x +chooser-card-padding+))
           (header-top (+ y +chooser-card-padding+))
           (baseline (chooser-card-baseline
                      stream title-style header-top
                      +chooser-card-header-height+))
           (right-limit (- right +chooser-card-padding+))
           (filter-width (and filter-text
                              (+ (chooser-card-string-width
                                  stream filter-text small-style)
                                 8))))
      (when filter-text
        (let ((filter-x (max header-x
                             (- right-limit
                                (chooser-card-string-width
                                 stream filter-text small-style)))))
          (eikonal.clim:draw-text* stream filter-text filter-x baseline
                                   :text-style small-style :ink muted-ink)
          (setf right-limit (- filter-x 8))))
      (when eyebrow
        (eikonal.clim:draw-text* stream eyebrow header-x baseline
                                 :text-style small-style :ink muted-ink)
        (setf header-x (+ header-x
                          (chooser-card-string-width stream eyebrow small-style)
                          8)))
      (let ((title (chooser-card-fit-text
                    stream title title-style
                    (max 0 (- right-limit header-x)))))
        (eikonal.clim:draw-text* stream title header-x baseline
                                 :text-style title-style :ink title-ink)))
    ;; 层级路径：只读面包屑，不参与命中；过宽时保留当前尾段。
    (when (and breadcrumb (plusp breadcrumb-height))
      (let* ((style (chooser-card-style 0.78))
             (bc-x (+ x +chooser-card-padding+))
             (bc-top (+ y +chooser-card-padding+ +chooser-card-header-height+))
             (bc-baseline (chooser-card-baseline stream style bc-top
                                                 breadcrumb-height)))
        (eikonal.clim:draw-text*
         stream (chooser-card-fit-breadcrumb
                 stream breadcrumb style
                 (max 0 (- right +chooser-card-padding+ bc-x)))
         bc-x bc-baseline :text-style style :ink muted-ink)))
    ;; 行区往下溢出到页脚带时同样用卡片底色盖住（同标题带，不依赖绘制裁剪）。
    (when (and items
               (> (- (chooser-items-height items) scroll)
                  content-height))
      (let ((row-bottom (+ content-top content-height)))
        (when (> bottom row-bottom)
          (chooser-card-fill-rounded
           stream x row-bottom right bottom +chooser-card-radius+ card-bg)
          (chooser-card-stroke-rounded stream x y right bottom
                                       +chooser-card-radius+ card-border))))
    ;; 底部提示与可选按钮。按钮占据页脚右侧，提示文字让出它们的位置。
    (let* ((hint (or hint (chooser-card-default-hint
                           multi-select :filter filter
                           :branch-p branch-p :can-return-p can-return-p)))
           (hint-style (chooser-card-style 0.78))
           (hint-x (+ x +chooser-card-padding+))
           (hint-top (- bottom +chooser-card-padding+
                        +chooser-card-footer-height+))
           (buttons (and footer-buttons
                         (chooser-card-footer-button-rects
                          stream rect footer-buttons)))
           (buttons-left (and buttons
                              (reduce #'min buttons
                                      :key (lambda (button)
                                             (getf button :x1)))))
           (hint-width (max 0 (if buttons-left
                                  (- buttons-left hint-x 8)
                                  (- right +chooser-card-padding+ hint-x))))
           (baseline (chooser-card-baseline
                      stream hint-style hint-top
                      +chooser-card-footer-height+)))
      (eikonal.clim:draw-text*
       stream (chooser-card-fit-text
               stream hint hint-style hint-width)
       hint-x baseline :text-style hint-style :ink muted-ink)
      (let ((button-style (chooser-card-style 0.80 :bold)))
        (dolist (button buttons)
          (let* ((x1 (getf button :x1))
                 (y1 (getf button :y1))
                 (x2 (getf button :x2))
                 (y2 (getf button :y2))
                 (label (getf button :label))
                 (primary (getf button :primary-p))
                 (label-width (chooser-card-string-width
                               stream label button-style))
                 (baseline (chooser-card-baseline
                            stream button-style y1 (- y2 y1))))
            (chooser-card-fill-rounded
             stream x1 y1 x2 y2 6
             (if primary accent card-bg))
            (chooser-card-stroke-rounded
             stream x1 y1 x2 y2 6
             (if primary accent selected-border))
            (eikonal.clim:draw-text*
             stream (chooser-card-fit-text
                     stream label button-style (max 0 (- (- x2 x1) 8)))
             (+ x1 (max 4 (round (- (- x2 x1) label-width) 2)))
             baseline
             :text-style button-style
             :ink (if primary card-bg title-ink)))))
      (values x y width height buttons))))
