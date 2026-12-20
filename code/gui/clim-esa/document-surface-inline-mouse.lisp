;;; 行内对象的鼠标：按下/移动/松开/hover 到对象自己。
;;;
;;; SK1.3。默认对象（图片、公式、链接）不实现 `INLINE-OBJECT-MOUSE-P'，于是这里
;;; 一个分支都不会进，点击仍然走普通光标/选区。只有自己声明收鼠标的对象（sketch
;;; 演示）会拿到事件；捕获期间指针离开对象盒也继续送坐标，拖到盒外再松开也成立。
(cl:in-package #:eikonal.editor.surface)

(defparameter +inline-mouse-hover-repaint-seconds+ 0.02
  "hover 重画对象矩形的最小间隔（50fps）；更密的鼠标移动只更新状态，不每拍重画。")

(defun document-surface-object-layout-rect (pane object)
  "OBJECT 在版面坐标里的 (values x y width height)，找不到给 NIL。"
  (let* ((layout (document-surface-layout pane))
         (session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (path (and document
                    ; swallow-ok: 内联对象鼠标路径探测回落；正文不受影响
                    (ignore-errors (doc:document-object-path document object)))))
    (when (and layout path)
      (multiple-value-bind (x width y ascent descent)
          (eikonal.typesetting:layout-path-object-rect layout path)
        (when (and x width y)
          (values x y width (+ (or ascent 0) (or descent 0))))))))

(defun document-surface-object-local-point (pane x y)
  "窗格像素 (X, Y) → 捕获对象局部坐标 (values LOCAL-X LOCAL-Y LAYOUT-X CONTENT-Y)。

原点优先按当前版面重算（版面重排/滚动后仍然对）；版面里找不到这个对象
（滚出视口、正在重排）就用按下时记的原点。"
  (let* ((state (and (document-surface-session pane)
                     (base:session-view-state (document-surface-session pane))))
         (scroll (or (and state (base:view-state-scroll state)) 0))
         (layout-x (document-surface-pane-x->layout-x x pane))
         (content-y (document-surface-pane-y->content-y y scroll pane))
         (object (document-surface-pointer-capture-object pane))
         (rect-x nil)
         (rect-y nil))
    (when object
      (multiple-value-bind (rx rwidth ry rheight)
          (document-surface-object-layout-rect pane object)
        (declare (ignore rwidth rheight))
        (setf rect-x rx rect-y ry)
        (when (and rx ry)
          (setf (document-surface-pointer-capture-x pane) rx
                (document-surface-pointer-capture-y pane) ry))))
    (when (or (null rect-x) (null rect-y))
      (setf rect-x (or (document-surface-pointer-capture-x pane) 0)
            rect-y (or (document-surface-pointer-capture-y pane) 0)))
    (values (- layout-x rect-x) (- content-y rect-y)
            layout-x content-y)))

(defun document-surface-object-capture-p (pane)
  "PANe 上是否有行内对象捕获着指针。"
  (not (null (document-surface-pointer-capture-object pane))))

(defun document-surface-start-inline-mouse (pane object position
                                            layout-x content-y box-x box-y)
  "在 OBJECT 上按下：记捕获、把光标放到对象上、发 DOWN。返回 T。"
  (setf (document-surface-pointer-capture-object pane) object
        (document-surface-pointer-capture-position pane) position
        (document-surface-pointer-capture-x pane) box-x
        (document-surface-pointer-capture-y pane) box-y
        (document-surface-mark pane) nil)
  ;; 光标放到对象上：键盘焦点（SK1.4）靠「光标是否还在对象上」判断。
  (document-surface-set-caret pane position)
  (with-noted-errors ()
    (inline-object-mouse-down object pane
                              (- layout-x box-x) (- content-y box-y)
                              :left))
  (document-surface-repaint-inline-object pane object)
  t)

(defun document-surface-finish-inline-mouse (pane x y)
  "松开捕获的鼠标；返回 T（事件已消费）。"
  (let ((object (document-surface-pointer-capture-object pane)))
    (when object
      (multiple-value-bind (local-x local-y)
          (document-surface-object-local-point pane x y)
        (with-noted-errors ()
          (inline-object-mouse-up object pane local-x local-y :left)))
      (setf (document-surface-pointer-capture-object pane) nil
            (document-surface-pointer-capture-position pane) nil
            (document-surface-pointer-capture-x pane) nil
            (document-surface-pointer-capture-y pane) nil)
      (document-surface-repaint-inline-object pane object)
      t)))

(defun document-surface-inline-mouse-move (pane x y)
  "把移动送到捕获对象；按住期间不拉文本选区。返回 T 表示已消费。"
  (let ((object (document-surface-pointer-capture-object pane)))
    (when object
      (multiple-value-bind (local-x local-y)
          (document-surface-object-local-point pane x y)
        (with-noted-errors ()
          (inline-object-mouse-move object pane local-x local-y)))
      (document-surface-repaint-inline-object pane object)
      t)))

(defun %hover-repaint-throttled-p (pane)
  (let* ((now (get-internal-real-time))
         (units (float internal-time-units-per-second 1.0))
         (last (document-surface-hover-repaint-time pane)))
    (when (> (/ (- now last) units) +inline-mouse-hover-repaint-seconds+)
      (setf (document-surface-hover-repaint-time pane) now)
      t)))

(defun document-surface-inline-hover (pane x y)
  "未按下时的移动：把 pointer 交给对象自己的 hover。不消费事件（返回 NIL）。

只在鼠标真的落在对象盒里时发；离开盒（或换到另一个对象）时给旧对象
`INLINE-OBJECT-POINTER-LEAVE'。"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (layout (and session (document-surface-layout pane)))
         (state (and session (base:session-view-state session)))
         (scroll (or (and state (base:view-state-scroll state)) 0))
         (layout-x (document-surface-pane-x->layout-x x pane))
         (content-y (document-surface-pane-y->content-y y scroll pane))
         (previous (document-surface-hover-object pane))
         (box (and layout document
                   (multiple-value-list
                    (document-surface-object-box-at-pixel
                     layout layout-x content-y document))))
         (object (second box)))
    (cond
      ((and object (inline-object-hover-p object))
       (unless (eq object previous)
         (when previous
           (with-noted-errors () (inline-object-pointer-leave previous pane)))
         (setf (document-surface-hover-object pane) object))
       (let ((box (first box)))
         (with-noted-errors ()
           (inline-object-hover object pane
                                (- layout-x (document-layout-box-x box))
                                (- content-y (document-layout-box-y box)))))
       (when (%hover-repaint-throttled-p pane)
         (document-surface-repaint-inline-object pane object)))
      (previous
       (with-noted-errors () (inline-object-pointer-leave previous pane))
       (setf (document-surface-hover-object pane) nil)
       (document-surface-repaint-inline-object pane previous)))
    nil))

(defun document-surface-leave-inline-hover (pane)
  "指针离开窗格：给当前 hover 对象发 LEAVE。"
  (let ((object (document-surface-hover-object pane)))
    (when object
      (setf (document-surface-hover-object pane) nil)
      (with-noted-errors () (inline-object-pointer-leave object pane))
      (document-surface-repaint-inline-object pane object)))
)
