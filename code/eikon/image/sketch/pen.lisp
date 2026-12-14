;;;; Pen：一次绘制用哪支笔（fill/stroke/线宽/端点/虚线）。
;;;;
;;;; 和 sketch 一样用动态变量 `*pen*`；`with-pen' 整体换笔，`with-fill' /
;;;; `with-stroke' / `no-fill' / `no-stroke' 只改一项。形状先画填充再画描边，
;;;; 所以一支笔可以同时有两者。
(cl:in-package #:eikonal.sketch)

(defstruct (pen (:constructor %make-pen (fill stroke weight cap join dashes)))
  "一个画笔：FILL/STROKE 是 CLIM ink（NIL = 不画），WEIGHT 是线宽。"
  (fill nil)
  (stroke clim:+black+)
  (weight 1)
  (cap :round)
  (join :round)
  (dashes nil))

(defun make-pen (&key (fill nil fill-p) (stroke clim:+black+ stroke-p)
                      (weight 1) (cap :round) (join :round) dashes)
  "造一支笔。`(make-pen)' 默认：不填充、1px 黑描边。
FILL/STROKE 传 `:none'/NIL 表示不画。"
  (declare (ignorable fill-p stroke-p))
  (%make-pen (and fill (if (eq fill :none) nil fill))
             (and stroke (if (eq stroke :none) nil stroke))
             weight cap join dashes))

(defvar *pen*)                           ; 见 NIL → make-pen

(defun %current-pen ()
  (or *pen* (setf *pen* (make-pen))))

(defun %line-style (pen)
  (clim:make-line-style :unit :coordinate
                        :thickness (or (pen-weight pen) 1)
                        :cap-shape (pen-cap pen)
                        :joint-shape (pen-join pen)
                        :dashes (pen-dashes pen)))

(defmacro with-pen (pen-design &body body)
  "用 PEN-DESIGN 画 BODY；可以是 PEN 对象，也可以是 `(make-pen ...)' 形式。"
  `(let ((*pen* ,pen-design)) ,@body))

(defmacro with-fill (ink &body body)
  "在 BODY 里把填充色换成 INK。"
  `(let ((*pen* (let ((pen (%current-pen)))
                  (%make-pen (if (eq ,ink :none) nil ,ink)
                             (pen-stroke pen)
                             (pen-weight pen)
                             (pen-cap pen)
                             (pen-join pen)
                             (pen-dashes pen)))))
     ,@body))

(defmacro with-stroke (ink &key (weight nil weight-p) (cap nil cap-p) (join nil join-p) dashes)
  "在 BODY 里把描边色换成 INK；可顺带换线宽/端点/连接。"
  `(let ((*pen* (let ((pen (%current-pen)))
                  (%make-pen (pen-fill pen)
                             (if (eq ,ink :none) nil ,ink)
                             ,(if weight-p weight `(pen-weight pen))
                             ,(if cap-p cap `(pen-cap pen))
                             ,(if join-p join `(pen-join pen))
                             (or ,dashes (pen-dashes pen))))))
     ,@body))

(defmacro no-fill (&body body)
  "BODY 里不画填充。"
  `(let ((*pen* (let ((pen (%current-pen)))
                  (%make-pen nil (pen-stroke pen) (pen-weight pen)
                             (pen-cap pen) (pen-join pen) (pen-dashes pen)))))
     ,@body))

(defmacro no-stroke (&body body)
  "BODY 里不画描边。"
  `(let ((*pen* (let ((pen (%current-pen)))
                  (%make-pen (pen-fill pen) nil (pen-weight pen)
                             (pen-cap pen) (pen-join pen) (pen-dashes pen)))))
     ,@body))

(defvar *fill-pass* nil
  "形状 thunk 现在处于填充那遍（T）还是描边那遍（NIL）。")

(defun %fill-shape (thunk)
  "有填充色就画一遍填充。"
  (let ((fill (pen-fill (%current-pen))))
    (when fill
      (let ((*fill-pass* t))
        (clim:with-drawing-options (*stream* :ink (%ink fill))
          (funcall thunk))))))

(defun %stroke-shape (thunk)
  "有描边就画一遍描边。"
  (let ((pen (%current-pen)))
    (when (pen-stroke pen)
      (let ((*fill-pass* nil))
        (clim:with-drawing-options (*stream*
                                    :ink (%ink (pen-stroke pen))
                                    :line-style (%line-style pen))
          (funcall thunk))))))

(defun %draw-shape (thunk &key (filled t))
  "填充 + 描边各画一遍，并记一次「本帧形状数」。"
  (when filled (%fill-shape thunk))
  (%stroke-shape thunk)
  (incf *shape-count*)
  (%check-frame-budget)
  nil)
