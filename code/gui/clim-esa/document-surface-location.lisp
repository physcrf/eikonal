;;; 坐标转换的唯一入口（GB1）。
;;;
;;; 目前统一的是 document surface 的两套坐标：
;;;   * pane 坐标：鼠标/CLIM 给的 x,y，含左/上 12px 留白；
;;;   * layout 坐标：typesetting 的 box/layout 坐标，不含留白，y 已扣滚动。
;;;
;;; 绘制、命中、光标、滚动都只调这里；不再各自写 `(+/- +DOCUMENT-SURFACE-INSET+)`。
;;; 四套坐标的完整 location 协议（line+column / path / internal）后续继续收进来。
(cl:in-package #:eikonal.editor.surface)

(defstruct (surface-location (:constructor %make-surface-location))
  "一个已标明坐标系的点。

KIND 是 :PANE 或 :LAYOUT；X/Y 是该坐标系下的值。构造用 PANE-LOCATION /
LAYOUT-LOCATION，转换用 SURFACE-LOCATION-TO-PANE / -TO-LAYOUT。"
  (kind :pane :read-only t)
  (x 0 :read-only t)
  (y 0 :read-only t))

(defun pane-location (x y)
  "pane 坐标（鼠标/CLIM x,y）。"
  (%make-surface-location :kind :pane :x x :y y))

(defun layout-location (x y)
  "layout 坐标（typesetting box/layout x,y）。"
  (%make-surface-location :kind :layout :x x :y y))

(defun surface-location= (left right)
  "同坐标系、同 x/y 才算相等；跨坐标系先转，不隐式比较。"
  (and (surface-location-p left)
       (surface-location-p right)
       (eq (surface-location-kind left) (surface-location-kind right))
       (= (surface-location-x left) (surface-location-x right))
       (= (surface-location-y left) (surface-location-y right))))

(defun document-surface-measure-px ()
  "阅读面版心宽（像素）；0/NIL 表示不封顶。"
  (let ((em (ui-measure-doc-em)))
    (and (integerp em) (plusp em)
         (max 1 (round (* em (ui-body-font-size)))))))

(defgeneric eikonal.editor.surface:document-surface-measure-cap-p (pane)
  (:documentation
   "PANE 吃不吃 36em 版心（封顶 + 居中）。默认吃：阅读面（document/help）该封顶。

   塞在卡片里的窗格要显式关掉 —— 它们外面已经有 composer 的留白 + 边框，再加一层
   版心偏移，输入起点会被推到卡片中间，光标到不了最前面（用户 2026-12-08 报
   「输入框最前端是一段空格，过不去」）。")
  (:method ((pane t))
    (declare (ignore pane))
    t))

(defun document-surface-prose-p (pane)
  "PANE 是不是比例正文的阅读面（document/help，不是 chat、不是 source）。"
  (and (typep pane 'document-surface-pane)
       (eikonal.editor.surface:document-surface-measure-cap-p pane)
       (eq (document-surface-paragraph-style pane)
           'eikonal.editor.surface:document-surface-default-paragraph-style)
       (let* ((session (document-surface-session pane))
              (profile (and session
                            (eikonal.editor.surface:document-surface-font-profile-name pane session))))
         (eikonal.editor.surface:document-surface-proportional-profile-p profile))))

(defun document-surface-measure-offset (pane)
  "版心封顶后左右平分多出来的宽度；不封顶/非阅读面给 0。"
  (if (and pane (document-surface-prose-p pane))
      (let* ((width (with-noted-errors ()
                      (round (eikonal.clim:bounding-rectangle-width pane))))
             (cap (document-surface-measure-px))
             (left (+ (ui-body-padding) (document-surface-gutter-width pane)))
             (available (and width (- width left (ui-body-padding)))))
        (if (and cap available (> available cap))
            (round (/ (- available cap) 2))
            0))
      0))

(defun document-surface-base-content-origin-x (&optional pane)
  "左留白 + 行号列；不含版心居中偏移。"
  (+ (ui-body-padding)
     (if pane (document-surface-gutter-width pane) 0)))

(defun document-surface-content-origin-x (&optional pane)
  "layout x=0 在 pane 里的 x（左留白 + 行号列 + 版心居中偏移）。

不传 PANE 时只算页边距：聊天 surface 的坐标换算一直是这么调的，它们的行号列是 0。"
  (+ (document-surface-base-content-origin-x pane)
     (if pane (document-surface-measure-offset pane) 0)))

(defun document-surface-content-origin-y (scroll)
  "layout y=0 在 pane 里的 y（上留白减滚动）。"
  (- (ui-body-padding) scroll))

(defun document-surface-pane-x->layout-x (x &optional pane)
  (- x (document-surface-content-origin-x pane)))

(defun document-surface-layout-x->pane-x (x &optional pane)
  (+ x (document-surface-content-origin-x pane)))

(defun document-surface-pane-y->content-y (y scroll)
  "pane y → 扣掉上留白、加上滚动的内容 y。"
  (- y (- (ui-body-padding) scroll)))

(defun document-surface-content-y->pane-y (y scroll)
  (+ y (- (ui-body-padding) scroll)))

(defun document-surface-pane->layout-point (x y scroll &optional pane)
  "pane (X,Y) → (values layout-x content-y)。"
  (values (document-surface-pane-x->layout-x x pane)
          (document-surface-pane-y->content-y y scroll)))

(defun surface-location-to-layout (location scroll)
  "把 LOCATION 转成 layout 坐标；SCROLL 只对 pane 坐标有意义。"
  (ecase (surface-location-kind location)
    (:layout (layout-location (surface-location-x location)
                              (surface-location-y location)))
    (:pane (multiple-value-bind (x y)
               (document-surface-pane->layout-point
                (surface-location-x location)
                (surface-location-y location)
                scroll)
             (layout-location x y)))))

(defun surface-location-to-pane (location scroll)
  "把 LOCATION 转成 pane 坐标。"
  (ecase (surface-location-kind location)
    (:pane (pane-location (surface-location-x location)
                          (surface-location-y location)))
    (:layout (pane-location
              (document-surface-layout-x->pane-x
               (surface-location-x location))
              (document-surface-content-y->pane-y
               (surface-location-y location) scroll)))))

;;; index/offset 或 path/offset → pane 坐标；绘制与命中共用。
(defun document-surface-caret-pixels (pane layout node-index offset
                                      &optional prefer-next-line position)
  "光标像素位置（typeset layout）。

PREFER-NEXT-LINE 见 `LAYOUT-CARET`：软换行边界上把光标画到下一行行首。

空文档没有行，LAYOUT-CARET 给 NIL；这里按窗格字体的 ascent/descent 造一个行高，
否则空缓冲区里根本看不见光标（连点进去都不知道该往哪打字）。"
  (if (or (null layout)
          (zerop (length (eikonal.typesetting:layout-lines layout))))
      (let ((style (with-noted-errors () (eikonal.clim:medium-text-style pane))))
        (values (document-surface-content-origin-x pane)
                0
                (or (and style
                         (with-noted-errors ()
                           (eikonal.clim:text-style-ascent style pane)))
                    0)
                (or (and style
                         (with-noted-errors ()
                           (eikonal.clim:text-style-descent style pane)))
                    0)))
      (let* ((position (or position
                           (let ((caret (and pane (eikonal.editor.surface:document-surface-caret pane))))
                             (and caret
                                  (= node-index
                                     (doc:document-position-index caret))
                                  (= offset
                                     (doc:document-position-offset caret))
                                  caret))))
             (path (and position (doc:document-position-path position)))
             ;; 光标停在行首生成前缀（节号、圆点）里：x 由前缀盒的字符偏移给，
             ;; 文档位置不动（见 `DOCUMENT-SURFACE-CARET-PREFIX`）。只在算的正是
             ;; 当前光标位置时生效，别的调用方（IME、状态行）不受影响。
             (prefix (and pane position
                          (eikonal.editor.surface:document-surface-caret-prefix pane)
                          (let ((caret (eikonal.editor.surface:document-surface-caret pane)))
                            (and caret
                                 (= node-index (doc:document-position-index caret))
                                 (= offset (doc:document-position-offset caret))))
                          (multiple-value-list
                           (eikonal.typesetting:layout-path-line-prefix
                            layout path offset))))
             (nested (and path (> (length path) 1) path))
             (object-gap
               ;; 行内对象**就在这一行、紧挨在光标左边**时让 3px；对象独占一行
               ;; （display 公式）时不让 —— 否则段首那个字的光标会偏离左缘
               ;; （用户 2026-12-09 报「段首的 T，光标落上去的时候有偏差」）。
               (if (and (not nested) (zerop offset) (plusp node-index)
                        (document-surface-object-on-caret-line-p
                         pane))
                   eikonal.editor.surface:+inline-object-caret-gap+
                   0)))
        (cond
          ;; 前缀里的停止位：x = 前缀盒左缘 + 第 K 个字符的偏移。
          ((and prefix (first prefix) (second prefix))
           (destructuring-bind (box line x y ascent descent first-text)
               prefix
             (declare (ignore line first-text))
             (let* ((offsets (eikonal.typesetting:text-box-offsets box))
                    (k (min (max (eikonal.editor.surface:document-surface-caret-prefix pane) 0)
                            (max 0 (1- (length offsets))))))
               (values (document-surface-layout-x->pane-x
                        (+ x (aref offsets k)) pane)
                       y ascent descent))))
          (nested
           (multiple-value-bind (x y ascent descent)
               (eikonal.typesetting:layout-path-caret
                layout nested offset :prefer-next-line prefer-next-line)
             ;; 光标停在**行内对象自己的位置**（`#(17 0)`）上时，左右两侧共用这个位置，
             ;; 只能靠 CARET-OBJECT-SIDE 换 X（用户 2026-12-10：「光标还是只能在 G 的
             ;; 左边」，因为这一支以前完全不看那个标志）。
             (let ((object-rect
                     (and (eq (eikonal.editor.surface:document-surface-caret-object-side pane)
                              :after)
                          (zerop offset)
                          (multiple-value-list
                           (eikonal.typesetting:layout-path-object-rect
                            layout nested)))))
               (if (and object-rect (first object-rect) (second object-rect))
                   (values (document-surface-layout-x->pane-x
                            (+ (first object-rect) (second object-rect)) pane)
                           y ascent descent)
                   (values (and x (document-surface-layout-x->pane-x x pane))
                           y ascent descent)))))
          (t
           (multiple-value-bind (x y ascent descent)
               (eikonal.typesetting:layout-caret
                layout (doc:make-document-position node-index offset)
                :prefer-next-line prefer-next-line)
             ;; 块里行内对象的**另一侧**：文档位置还是偏移 0（对象不占字符），只是把
             ;; 光标画到对象右缘（用户 2026-12-10：「只能在 G 的左边」；按 → 应该能站到
             ;; 右边，退格才删得掉那个对象）。
             (let ((object-right
                     (and x
                          (eq (eikonal.editor.surface:document-surface-caret-object-side pane)
                              :after)
                          (multiple-value-list
                           (document-surface-block-content-object-rect
                            layout node-index)))))
               (if (and object-right (first object-right) (second object-right))
                   (values (document-surface-layout-x->pane-x
                            (+ (first object-right) (second object-right)) pane)
                           y ascent descent)
                   (values (and x (document-surface-layout-x->pane-x
                                   (+ x object-gap) pane))
                           y ascent descent)))))))))
