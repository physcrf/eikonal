;;;; 光标/选区/候选高亮 output record（CG1.3 第二片）。
;;;;
;;;; 第二份显示真相里的光标矩形、选区底色、补全候选高亮都还是直接 draw-rectangle*。
;;;; 这里先给它们一个统一的 displayed-output-record：bbox 是矩形，replay 用同一个
;;;; 填充画笔，ROLE 只做身份（:CARET/:SELECTION/:CANDIDATE），不参与绘制。
;;;; 接入 document surface 的 record 树留给后续片。
(cl:in-package #:eikonal.typesetting.clim)

(defclass typeset-highlight-record (clim:standard-displayed-output-record)
  ((x :initarg :x :reader typeset-highlight-record-x)
   (y :initarg :y :reader typeset-highlight-record-y)
   (width :initarg :width :reader typeset-highlight-record-width)
   (height :initarg :height :reader typeset-highlight-record-height)
   (ink :initarg :ink :initform nil :reader typeset-highlight-record-ink)
   ;; FM1.7.4：非活动光标画空心框，replay 不再一律填充。
   (filled :initarg :filled :initform t :reader typeset-highlight-record-filled)
   (role :initarg :role :initform :caret :reader typeset-highlight-record-role))
  (:documentation "A caret/selection/candidate highlight as a CLIM record.

The bounding rectangle is (X, Y)-(X+WIDTH, Y+HEIGHT); replay fills it with
INK.  ROLE identifies the kind for future updating-output ids.")
  (:default-initargs :stream nil))

(defmethod initialize-instance :after ((record typeset-highlight-record)
                                       &key x y width height
                                       &allow-other-keys)
  (setf (clim:rectangle-edges* record)
        (values x y (+ x width) (+ y height))))

(defmethod clim:replay-output-record ((record typeset-highlight-record)
                                      stream &optional region x-offset y-offset)
  (declare (ignore region))
  (let* ((x (typeset-highlight-record-x record))
         (y (typeset-highlight-record-y record))
         (width (typeset-highlight-record-width record))
         (height (typeset-highlight-record-height record))
         (ink (typeset-highlight-record-ink record))
         (filled (typeset-highlight-record-filled record))
         (dx (or x-offset 0))
         (dy (or y-offset 0)))
    (when (and stream ink (plusp width) (plusp height))
      (clim:draw-rectangle* stream (+ x dx) (+ y dy)
                            (+ x dx width) (+ y dy height)
                            :filled filled :ink ink))))

(defun make-typeset-highlight-record (x y width height &key ink (role :caret) (filled t))
  "Create a highlight record for the rectangle (X, Y, WIDTH, HEIGHT)."
  (make-instance 'typeset-highlight-record
                 :x x :y y :width width :height height :ink ink
                 :role role :filled filled))

(defun add-typeset-highlight-record (stream x y width height &key ink (role :caret) (filled t))
  "Create a highlight record and add it to STREAM's output history.

**只在真的在录制时加记录**：`OUTPUT-RECORDING-STREAM-P` 是**类**判定，光标移动的
局域重画在 `:RECORD NIL` 下跑，它照样是 T；以前每按一次方向键都往 history 里塞一条
高亮记录（重画只是画，不是重新记录输出历史 —— 见 `REPAINT-PANE-RECTS`）。这些多余
记录会被下一次 replay 原样画出来，叠成重影。
"
  (let ((record (make-typeset-highlight-record x y width height
                                               :ink ink :role role :filled filled)))
    (when (and (eikonal.clim:output-recording-stream-p stream)
               (eikonal.clim:stream-recording-p stream))
      (eikonal.clim:add-output-record record
                                      (eikonal.clim:stream-output-history stream)))
    record))

;;; CG1.3：高亮记录也实现 CLIM 缓存协议。候选高亮会随选中行变化，所以
;;; unique-id 带上 role 与几何；cache-value 用 role/ink/尺寸，行内容变了自然失效。
(defmethod eikonal.clim:output-record-unique-id ((record typeset-highlight-record))
  (list (typeset-highlight-record-role record)
        (typeset-highlight-record-x record)
        (typeset-highlight-record-y record)))

(defmethod eikonal.clim:output-record-cache-value ((record typeset-highlight-record))
  (list (typeset-highlight-record-role record)
        (typeset-highlight-record-ink record)
        (typeset-highlight-record-filled record)
        (typeset-highlight-record-width record)
        (typeset-highlight-record-height record)))
