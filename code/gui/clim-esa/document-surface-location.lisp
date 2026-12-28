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

(defgeneric eikonal.editor.surface:document-surface-document-measure-cap-p
    (document)
  (:documentation
   "Whether DOCUMENT wants the prose reading measure (cap + centering).

Most prose surfaces do; paged/layout documents such as `.eikon` can opt out
without giving up a proportional prose font.")
  (:method ((document t))
    (declare (ignore document))
    t))

(defun document-surface-prose-p (pane)
  "PANE 是不是比例正文的阅读面（document/help，不是 chat、不是 source）。"
  (let* ((session (and (typep pane 'document-surface-pane)
                       (document-surface-session pane)))
         (document (and session (base:session-document session)))
         (profile (and session
                       (eikonal.editor.surface:document-surface-font-profile-name
                        pane session))))
    (and (typep pane 'document-surface-pane)
         (eikonal.editor.surface:document-surface-measure-cap-p pane)
         (eikonal.editor.surface:document-surface-document-measure-cap-p
          document)
         (eq (document-surface-paragraph-style pane)
             'eikonal.editor.surface:document-surface-default-paragraph-style)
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

(defgeneric document-surface-body-padding (pane)
  (:documentation
   "PANE 内容区四周的留白（像素）。默认是 UI 的正文留白 UI-BODY-PADDING；
   自带边框的窗格（聊天输入框）覆盖成自己的内边距（用户 2026-12-15：输入框里
   的字离边框距离稍远）。")
  (:method ((pane t))
    (declare (ignore pane))
    (ui-body-padding)))

(defun document-surface-base-content-origin-x (&optional pane)
  "左留白 + 行号列；不含版心居中偏移。"
  (+ (document-surface-body-padding pane)
     (if pane (document-surface-gutter-width pane) 0)))

(defun document-surface-content-origin-x (&optional pane)
  "layout x=0 在 pane 里的 x（左留白 + 行号列 + 版心居中偏移）。

不传 PANE 时只算页边距：聊天 surface 的坐标换算一直是这么调的，它们的行号列是 0。"
  (+ (document-surface-base-content-origin-x pane)
     (if pane (document-surface-measure-offset pane) 0)))

(defun %wrap-title-lines (text measure wrap)
  "贪心按空白把 TEXT 折成不超过 WRAP 的行，返回 ((行 . 宽) ...)。

  MEASURE 量字符串宽；WRAP 不是正数时不折。单词比 WRAP 还宽就让它独占一行。"
  (let ((lines '())
        (current '())
        (current-width 0)
        (wrap-p (and (realp wrap) (plusp wrap))))
    (dolist (segment (loop with start = 0
                           for newline = (position #\Newline text :start start)
                           collect (subseq text start (or newline (length text)))
                           while newline
                           do (setf start (1+ newline))))
      (setf current '() current-width 0)
      (loop for s = 0 then (1+ j)
            for j = (position-if (lambda (c)
                                   (or (char= c #\Space) (char= c #\Tab)))
                                 segment :start s)
            for word = (subseq segment s (or j (length segment)))
            when (plusp (length word))
              do (let ((width (or (funcall measure word) 0))
                       (space (if current (or (funcall measure " ") 0) 0)))
                   (cond ((null current)
                          (setf current (list word) current-width width))
                         ((and wrap-p (<= (+ current-width space width) wrap))
                          (push word current)
                          (setf current-width (+ current-width space width)))
                         (t
                          (push (cons (format nil "~{~a~^ ~}" (nreverse current))
                                      current-width)
                                lines)
                          (setf current (list word) current-width width))))
            while j)
      (when current
        (push (cons (format nil "~{~a~^ ~}" (nreverse current)) current-width)
              lines)))
    (nreverse lines)))

(defun document-surface-title-lines (pane style title wrap)
  "把 TITLE 按 WRAP 折成 ((行 . 宽) ...)；量不出来给 NIL。

  以前标题带只画一行，长标题冲出窗格被裁掉（用户 2026-12-16 报「标题没有换行」）。"
  (when (and pane style (stringp title) (plusp (length title)))
    (let ((measure (lambda (string)
                     (with-noted-errors ()
                       (eikonal.clim:stream-string-width pane string
                                                         :text-style style)))))
      (or (%wrap-title-lines title measure wrap)
          (let ((width (funcall measure title)))
            (list (cons title width)))))))

(defun document-surface-title-band (pane)
  "PANE 顶部只读文档标题带的 (values TITLE STYLE ASCENT DESCENT HEIGHT LINES STEP)。

  标题来自文档协议的 `DOCUMENT-DISPLAY-TITLE`（eikonal 文档读页头 `:title`），
  副标题来自 `DOCUMENT-DISPLAY-SUBTITLE`（`DOCUMENT-DISPLAY-TITLE` 为 NIL 时标题带
  整条不画）；它们都是投影层派生量，不产生文档节点、不参与编辑。LINES 是按版心宽
  折好的 ((行 . 宽) ...)，标题行在前、副标题行在后；HEIGHT = 各行加上标题字形的
  ascent+descent 再加半个 `BODY-PADDING` 作为与正文的间距。缓存键含文档、标题、
  副标题、字体样式键、折行宽和这个间距 token，所以换主题/换字体/改标题/改副标题/
  窗格变宽都会重新量。"
  (let* ((session (and pane (document-surface-session pane)))
         (document (and session (base:session-document session))))
    (when document
      (let ((title (with-noted-errors ()
                     (eikonal.document:document-display-title document)))
            (subtitle (with-noted-errors ()
                        (eikonal.document:document-display-subtitle document))))
        (when (and (stringp title) (plusp (length title)))
          (let* ((wrap (with-noted-errors () (document-surface-wrap-width pane)))
                 (key (list document title subtitle
                            (with-noted-errors ()
                              (document-surface-style-key pane session))
                            (ui-body-padding) wrap)))
            (if (equal key (document-surface-title-band-key pane))
                (values-list (document-surface-title-band-value pane))
                (let* ((base (with-noted-errors ()
                               (eikonal.clim:medium-text-style pane)))
                       (style (or (with-noted-errors ()
                                    (eikonal.theme:face-text-style :heading base))
                                  base))
                       (ascent (or (with-noted-errors ()
                                     (and style
                                          (eikonal.clim:text-style-ascent style pane)))
                                   0))
                       (descent (or (with-noted-errors ()
                                      (and style
                                           (eikonal.clim:text-style-descent style pane)))
                                    0)))
                  (when (<= (+ ascent descent) 0)
                    (let ((fallback (max 1.0 (* 2 (ui-body-padding)))))
                      (setf ascent (round (* 0.75 fallback))
                            descent (round (* 0.25 fallback)))))
                  (let* ((lines (append
                                 (document-surface-title-lines
                                  pane style title wrap)
                                 (document-surface-title-lines
                                  pane style subtitle wrap)))
                         (line-count (max 1 (length lines)))
                         (step (max 1 (round (* 1.2 (+ ascent descent)))))
                         (gap (max 0 (round (* 0.5 (ui-body-padding)))))
                         (value (list title style ascent descent
                                      (+ (* (1- line-count) step)
                                         ascent descent gap)
                                      lines step)))
                    (setf (document-surface-title-band-key pane) key
                          (document-surface-title-band-value pane) value)
                    (values-list value))))))))))

(defun document-surface-title-band-height (pane)
  "PANE 的文档标题带高度；没有标题给 0。"
  (multiple-value-bind (title style ascent descent height)
      (document-surface-title-band pane)
    (declare (ignore title style ascent descent))
    (or height 0)))

(defun document-surface-content-origin-y (scroll &optional pane)
  "layout y=0 在 pane 里的 y（上留白 + 文档标题带减滚动）。"
  (- (+ (document-surface-body-padding pane)
        (if pane (document-surface-title-band-height pane) 0))
     scroll))

(defun document-surface-pane-x->layout-x (x &optional pane)
  (- x (document-surface-content-origin-x pane)))

(defun document-surface-layout-x->pane-x (x &optional pane)
  (+ x (document-surface-content-origin-x pane)))

(defun document-surface-pane-y->content-y (y scroll &optional pane)
  "pane y → 扣掉上留白/标题带、加上滚动的内容 y。"
  (- y (document-surface-content-origin-y scroll pane)))

(defun document-surface-content-y->pane-y (y scroll &optional pane)
  (+ y (document-surface-content-origin-y scroll pane)))

(defun document-surface-pane->layout-point (x y scroll &optional pane)
  "pane (X,Y) → (values layout-x content-y)。"
  (values (document-surface-pane-x->layout-x x pane)
          (document-surface-pane-y->content-y y scroll pane)))

(defun surface-location-to-layout (location scroll &optional pane)
  "把 LOCATION 转成 layout 坐标；SCROLL 只对 pane 坐标有意义。"
  (ecase (surface-location-kind location)
    (:layout (layout-location (surface-location-x location)
                              (surface-location-y location)))
    (:pane (multiple-value-bind (x y)
               (document-surface-pane->layout-point
                (surface-location-x location)
                (surface-location-y location)
                scroll pane)
             (layout-location x y)))))

(defun surface-location-to-pane (location scroll &optional pane)
  "把 LOCATION 转成 pane 坐标。"
  (ecase (surface-location-kind location)
    (:pane (pane-location (surface-location-x location)
                          (surface-location-y location)))
    (:layout (pane-location
              (document-surface-layout-x->pane-x
               (surface-location-x location) pane)
              (document-surface-content-y->pane-y
               (surface-location-y location) scroll pane)))))

;;; index/offset 或 path/offset → pane 坐标；绘制与命中共用。
(defun document-surface-caret-pixels (pane layout node-index offset
                                      &optional prefer-next-line position)
  "光标像素位置（CM3 T2/T3：唯一的 LAYOUT-STOP-GEOMETRY 入口）。

PREFER-NEXT-LINE 是软换行边界上的 affinity（:next 取下一行行首）。前缀停靠位由
`DOCUMENT-SURFACE-CARET-PREFIX` 变成 `(:prefix POSITION K)` 停靠点。空文档没有行，
这里按窗格字体的 ascent/descent 造一个行高，否则空缓冲区里根本看不见光标。"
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
      (let* ((caret (and pane (eikonal.editor.surface:document-surface-caret pane)))
             (position (or position caret))
             (current-p (and caret position
                             (= node-index (doc:document-position-index caret))
                             (= offset (doc:document-position-offset caret))))
             (prefix-index (and current-p
                                (eikonal.editor.surface:document-surface-caret-prefix pane)))
             (stop (if prefix-index
                       (list :prefix position prefix-index)
                       position))
             ;; 侧值：:NEXT（软换行边界取下一行行首）/ :AFTER（行内对象右缘停靠位）。
             ;; 老调用方传 T 时按 :NEXT 解释。
             (affinity (cond ((eq prefer-next-line t) :next)
                             (prefer-next-line prefer-next-line)))
             (object-gap
               (cond
                 (prefix-index 0)
                 ;; 对象右缘停靠位：对象盒右边再让出细缝。
                 ((eq affinity :after)
                  eikonal.editor.surface:+inline-object-caret-gap+)
                 ;; 2026-12-15：紧跟行内对象的同行文本格不再右移 3px。那个位置就是
                 ;; 对象右边界位（对象后的缝隙），右移会把它推进下一个字里盖住字形，
                 ;; 再按一次方向键只挪 1px（用户「光标在行内公式两边表现异常」）。
                 (t 0))))
        (multiple-value-bind (x y ascent descent)
            (eikonal.typesetting:layout-stop-geometry layout stop affinity)
          (when (and x y)
            (values (and x (document-surface-layout-x->pane-x (+ x object-gap) pane))
                    y ascent descent))))))
