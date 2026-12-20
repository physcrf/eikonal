;;;; 变换：sketch 的 with-translation / with-rotation / with-scaling 映射到
;;;; CLIM 的 medium transformation 栈。
;;;;
;;;; 角度用**度**（sketch 的例子写 `(with-rotation (45) ...)`）；需要弧度时
;;;; 用 `:radians t`。原点参数是对象局部坐标。
(cl:in-package #:eikonal.sketch)

(defparameter +degrees-per-radian+ (/ 180.0 pi))

(defun %angle-in-radians (angle radians-p)
  (if radians-p angle (/ angle +degrees-per-radian+)))

(defmacro with-translation ((x y) &body body)
  "把局部坐标平移 (X, Y)。"
  `(clim:with-translation (*stream* ,x ,y) ,@body))

(defmacro with-rotation ((angle &key origin (radians nil)) &body body)
  "绕 ORIGIN（默认局部原点）旋转 ANGLE 度；`:RADIANS T' 时 ANGLE 是弧度。"
  `(clim:with-drawing-options
       (*stream*
        :transformation
        (clim:make-rotation-transformation*
         (%angle-in-radians ,angle ,radians)
         (first ,origin)
         (second ,origin)))
     ,@body))

(defmacro with-scaling ((sx &optional (sy nil sy-p) origin) &body body)
  "缩放局部坐标；只给 SX 时等比。"
  `(let ((sx-value ,sx))
     (clim:with-drawing-options
         (*stream*
          :transformation
          (clim:make-scaling-transformation*
           sx-value
           ,(if sy-p sy 'sx-value)
           (first ,origin)
           (second ,origin)))
       ,@body)))

(defmacro with-transformation ((transformation) &body body)
  "直接套一个 CLIM transformation。"
  `(clim:with-drawing-options (*stream* :transformation ,transformation)
     ,@body))

(defvar *matrix-stack* '()
  "PUSH-MATRIX 的栈；render 每帧绑成 NIL，防止 demo 漏 POP 后越积越多。")

(defun push-matrix ()
  "把当前变换压栈。"
  (push (clim:medium-transformation *stream*) *matrix-stack*)
  (values))

(defun pop-matrix ()
  "恢复到上一次 PUSH-MATRIX 的变换；栈空时恢复单位变换。"
  (setf (clim:medium-transformation *stream*)
        (if *matrix-stack*
            (pop *matrix-stack*)
            clim:+identity-transformation+))
  (values))

(defvar *text-style* nil
  "当前文字样式；render 每帧绑定（默认 nil = 设备的默认样式）。")

(defmacro with-font ((&key (text-style nil text-style-p)
                           (size nil size-p)
                           (family nil family-p)
                           (face nil face-p))
                     &body body)
  "在 BODY 里换字体。TEXT-STYLE 直接给 CLIM text-style；SIZE/FAMILY/FACE
由当前样式合并。"
  (let ((base (gensym "BASE")))
    `(let* ((,base (%current-text-style))
            (*text-style*
              (cond
                (,text-style-p ,text-style)
                ((or ,size-p ,family-p ,face-p)
                 (clim:make-text-style
                  (or (and ,family-p ,family)
                      (clim:text-style-family ,base))
                  (or (and ,face-p ,face)
                      (clim:text-style-face ,base))
                  (or (and ,size-p ,size)
                      (clim:text-style-size ,base))))
                (t ,base))))
       ,@body)))

(defun %current-text-style ()
  "正在用的文字样式：*TEXT-STYLE* 优先，否则设备的默认样式。"
  (or *text-style*
      ; swallow-ok: sketch 文本样式探测回落；矩阵数据不受影响
      (ignore-errors (clim:medium-text-style *stream*))
      (clim:make-text-style :sans-serif :roman :normal)))
