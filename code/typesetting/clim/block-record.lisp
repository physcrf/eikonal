;;;; 块级 output record（CG1.3 第一片）。
;;;;
;;;; 文档 surface 现在按“段表 + 自绘”重画；这一步先给单个排版块一个 CLIM
;;;; output record：region 来自 layout box 的宽/高/深，replay 时调用现有的
;;;; block painter（PAINT-TYPESET-LAYOUT）。整棵 record 树的接入留给后续片。
(cl:in-package #:eikonal.typesetting.clim)

(defvar *record-block-boxes* t
  "When true, the document surface records block boxes as TYPESET-BLOCK-RECORDs.

CG1.3: the display path uses ADD-TYPESET-BLOCK-RECORD and replays the record
instead of painting the block directly.  NIL restores the old direct painting
for debugging; the history is rebuilt on each redisplay, so records do not
accumulate across frames.
")

(defclass typeset-block-record (clim:standard-displayed-output-record)
  ((layout :initarg :layout
           :reader typeset-block-record-layout
           :documentation "这个块对应的排版盒（BOX 结构）。")
   (painter :initarg :painter
            :initform nil
            :reader typeset-block-record-painter
            :documentation "可选绘制函数 (STREAM LAYOUT X Y)；NIL 用 PAINT-TYPESET-LAYOUT。")
   (unique-id :initarg :unique-id
              :initform nil
              :reader typeset-block-record-unique-id
              :documentation "块的稳定身份（block path）；updating-output 缓存用。")
   (cache-value :initarg :cache-value
                :initform nil
                :reader typeset-block-record-cache-value
                :documentation "决定块是否需要重画的键（revision/epoch/width/fold…）。")
   (paint-block-frames :initarg :paint-block-frames
                       :initform t
                       :reader typeset-block-record-paint-block-frames
                       :documentation "创建时 `*PAINT-BLOCK-FRAMES*` 的快照。record 会在 display 的动态绑定之外 replay；不带着它 replay，聊天窗格里已经自己画了卡片底色的代码块会被通用块框再画一层（用户 2026-12-14 报「代码框里面多一个代码框」）。")
   (content-recorded-p :initform nil
                       :accessor typeset-block-record-content-recorded-p
                       :documentation "绘制输出已经录进 output history 时为真。整页录制时同一块的
文本/框 output record 已经作为兄弟节点录进同一 history，页面重放若再调 painter 就会把整块
画第二遍（标题/表格/代码文字变粗，main_v2 整页重录实测多 ~40% 时间）。"))
  (:documentation "A document block as a CLIM displayed output record.

The record's bounding rectangle comes from the layout box (width,
height+depth); TYPESET-BLOCK-RECORD-REPLAY paints it with the existing block
painter.  No children: block-level records are leaves in this first slice.")
  (:default-initargs :stream nil :ink eikonal.clim:+black+))

(defmethod initialize-instance :after ((record typeset-block-record)
                                       &key layout
                                       &allow-other-keys)
  (when layout
    (multiple-value-bind (x y) (clim:output-record-position record)
      (let* ((width (box-width layout))
             (height (box-height layout))
             (depth (box-depth layout)))
        (setf (clim:rectangle-edges* record)
              (values x y (+ x width) (+ y height depth)))))))

(defun make-typeset-block-record (layout &key (x 0) (y 0) painter unique-id cache-value
                                              (ink eikonal.clim:+black+))
  "Create a TYPESET-BLOCK-RECORD for LAYOUT at (X, Y).

PAINTER, when supplied, is called as (PAINTER STREAM LAYOUT X Y); otherwise the
shared block painter is used.  UNIQUE-ID/CACHE-VALUE are carried for the future
UPDATING-OUTPUT incremental redisplay; the record is a leaf (no children).

INK is the drawing context's ink captured when the record is created.  CLIM's
GS-INK-MIXIN around method replays the record under this ink; leaving it at the
old +black+ default made uncoloured block text (headings, tables, code) darker
than the surrounding prose whenever the document surface used a theme ink.
"
  (make-instance 'typeset-block-record
                 :layout layout
                 :x-position x
                 :y-position y
                 :ink ink
                 :painter painter
                 :unique-id unique-id
                 :cache-value cache-value
                 :paint-block-frames eikonal.typesetting:*paint-block-frames*))

(defun add-typeset-block-record (stream layout &key (x 0) (y 0) painter unique-id cache-value
                                                  (ink eikonal.clim:+black+))
  "Create a block record for LAYOUT and add it to STREAM's output history.

Returns the record.  STREAM must be an output-recording stream; otherwise the
record is created but not added (caller can replay it itself).
"
  (let ((record (make-typeset-block-record layout :x x :y y :painter painter
                                           :unique-id unique-id
                                           :cache-value cache-value
                                           :ink ink)))
    (when (eikonal.clim:output-recording-stream-p stream)
      (eikonal.clim:add-output-record record
                                      (eikonal.clim:stream-output-history stream)))
    record))

(defun %record-region-overlaps-p (record region)
  (multiple-value-bind (x1 y1 x2 y2) (clim:bounding-rectangle* record)
    (multiple-value-bind (rx1 ry1 rx2 ry2) (clim:bounding-rectangle* region)
      (and (< rx1 x2) (> rx2 x1) (< ry1 y2) (> ry2 y1)))))

(defun default-typeset-block-painter (stream layout x y)
  "Paint LAYOUT at (X, Y) with the shared block painter."
  (paint-typeset-layout layout stream :x x :y y))

(defmethod clim:replay-output-record ((record typeset-block-record) stream
                                      &optional region x-offset y-offset)
  (when (or (null region)
            (eq region clim:+everywhere+)
            (%record-region-overlaps-p record region))
    ;; 录制整页时，painter 画出的 text/frame/presentation output record 已经作为
    ;; 这块的兄弟节点录进同一个 history；页面 replay 再调用一次 painter 会把整块
    ;; 画第二遍。只有第一次「边画边录」需要调用 painter，之后由已录的兄弟节点负责。
    (unless (typeset-block-record-content-recorded-p record)
      (multiple-value-bind (x y) (clim:output-record-position record)
        (let ((painter (or (typeset-block-record-painter record)
                           #'default-typeset-block-painter))
              (eikonal.typesetting:*paint-block-frames*
                (typeset-block-record-paint-block-frames record)))
          (funcall painter stream
                   (typeset-block-record-layout record)
                   (+ x (or x-offset 0))
                   (+ y (or y-offset 0)))
          (when (and stream
                     (eikonal.clim:output-recording-stream-p stream)
                     (eikonal.clim:stream-recording-p stream))
            (setf (typeset-block-record-content-recorded-p record) t)))))))

;;; CG1.3：把记录交给 CLIM 的 updating-output 缓存协议。
;;;
;;; 之前 unique-id/cache-value 只是记录自己的槽；updating-output 查的是这两个
;;; 泛函。补上方法后，块记录可以直接放进带 unique-id/cache-value 的缓存树，
;;; 不必在接入时再包一层。
(defmethod eikonal.clim:output-record-unique-id ((record typeset-block-record))
  (typeset-block-record-unique-id record))

(defmethod eikonal.clim:output-record-cache-value ((record typeset-block-record))
  (typeset-block-record-cache-value record))
