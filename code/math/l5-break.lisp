;;;; l5-break.lisp — L5 第一片：公式顶层断点单元。
;;;;
;;;; 目标不是马上改版面，而是先给「子式参与断行」一个纯函数契约：
;;;; 给定公式和可用宽度，把顶层 SEQ 切成若干**断点单元**（每组以二元/关系算符结尾，
;;;; 算符留在行尾），返回每组的子节点区间与几何。版面层下一片再消费它。
;;;;
;;;; 只切顶层 math-sequence；frac/sqrt/script/fence 等结构内部不切（后续再深入）。
(cl:in-package #:eikonal.math)

(defstruct (formula-piece (:constructor %make-formula-piece
                              (&key start end x width height depth)))
  "公式顶层的一个断点单元：子节点区间 [START, END) 与盒几何（公式坐标）。"
  (start 0 :type integer :read-only t)
  (end 0 :type integer :read-only t)
  (x 0.0 :type real :read-only t)
  (width 0.0 :type real :read-only t)
  (height 0.0 :type real :read-only t)
  (depth 0.0 :type real :read-only t))

(defparameter +formula-break-operator-strings+
  '("+" "-" "*" "/" "=" "<" ">" "," ";" ":"
    "≤" "≥" "≠" "∈" "∉" "→" "⇒" "⇔")
  "顶层断点：这些字符/符号之后可以断行（算符留在行尾）。")

(defun formula-break-operator-node-p (node)
  "NODE 是顶层可断行的算符吗？"
  (or (typep node 'math-infix)
      (and (typep node 'math-symbol)
           (member (first (node-arguments node))
                   +formula-break-operator-strings+ :test #'string=))))

(defun formula-top-level-boxes (formula stream)
  "顶层子节点 (INDEX BOX) 列表；缺盒或路径不连续时返回 NIL（不硬断）。"
  (let ((boxes (make-array (length (node-arguments (formula-node formula)))
                           :initial-element nil)))
    (dolist (entry (formula-sub-boxes formula stream))
      (let ((path (car entry)))
        (when (= 1 (length path))
          (setf (aref boxes (first path)) (cdr entry)))))
    ;; source 标注偶尔漏掉个别原子（长 seq 里观测到）。缺盒的 child 不能直接
    ;; 放弃断行：按前后邻居的 x 估一个空位盒，断点仍落在真实边界上。
    (loop for index below (length boxes)
          unless (aref boxes index)
            do (let* ((previous (loop for before downfrom (1- index) to 0
                                      when (aref boxes before) return it))
                      (next (loop for after from (1+ index) below (length boxes)
                                  when (aref boxes after) return it))
                      (x (cond (previous (+ (api:box-x previous)
                                            (api:box-width previous)))
                               (next (api:box-x next))
                               (t 0.0)))
                      (end (if next (api:box-x next) (+ x 1.0))))
                 (setf (aref boxes index)
                       (api:make-box :x x :width (max 0.0 (- end x))
                                     :height (or (and previous (api:box-height previous))
                                                 (and next (api:box-height next))
                                                 0.0)
                                     :depth (or (and previous (api:box-depth previous))
                                                (and next (api:box-depth next))
                                                0.0)
                                     :source (vector index)))))
    (loop for index below (length boxes)
          collect (list index (aref boxes index)))))

(defun formula-break-units (formula stream)
  "顶层断点单元 (START END X WIDTH) 列表；按算符分组，算符留在行尾。"
  (let* ((node (formula-node formula))
         (children (and (typep node 'math-sequence) (node-arguments node)))
         (boxes (formula-top-level-boxes formula stream))
         (count (length children)))
    (when (and boxes (> count 1))
      (let* ((box-vector (map 'vector #'second boxes))
             (scale (formula-effective-scale formula stream))
             (full-width (* scale (formula-box-width (formula-box formula))))
             (units '())
             (start 0)
             (start-x 0.0))
        (loop for index below count
              for child in children
              for end = (1+ index)
              for end-x = (if (< end count)
                              (api:box-x (aref box-vector end))
                              full-width)
              when (or (= end count)
                       (formula-break-operator-node-p child))
                do (push (list start end start-x (- end-x start-x)) units)
                   (setf start end start-x end-x))
        (nreverse units)))))

(defun formula-break-pieces (formula &key stream (max-width 0))
  "把公式顶层切成不超过 MAX-WIDTH 的断点单元列表；不需要断时返回 NIL。

只切顶层 math-sequence；结构内部（分式/根号/上下标/定界符）不切。"
  (when (and (numberp max-width) (plusp max-width))
    (let ((units (formula-break-units formula stream)))
      (when units
        (let* ((pieces '())
               (current '())
               (current-width 0.0)
               (boxes (formula-top-level-boxes formula stream)))
          (labels ((finish ()
                     (let* ((first (first (last current)))
                            (last-unit (first current))
                            (start (first first))
                            (end (second last-unit))
                            (x (third first))
                            (width (- (+ (third last-unit) (fourth last-unit)) x))
                            (height 0.0)
                            (depth 0.0))
                       (loop for index from start below end
                             for box = (second (nth index boxes))
                             do (setf height (max height (api:box-height box))
                                      depth (max depth (api:box-depth box))))
                       (%make-formula-piece :start start :end end :x x
                                            :width width :height height
                                            :depth depth))))
            (dolist (unit units)
              (let ((width (fourth unit)))
                (cond
                  ((and current (> (+ current-width width) max-width))
                   (push (funcall #'finish) pieces)
                   (setf current (list unit) current-width width))
                  (t
                   (push unit current)
                   (incf current-width width)))))
            (when current (push (funcall #'finish) pieces))
            (let ((result (nreverse pieces)))
              (when (> (length result) 1) result))))))))

;;; ---------------------------------------------------------------------------
;;; 与 core 的接缝：默认关闭，打开后 core 会把顶层断点单元排成独立盒。
;;; ---------------------------------------------------------------------------

(defvar *formula-subformula-breaking-p* nil
  "打开后 `INLINE-OBJECT-BREAK-PIECES` 才把公式顶层切成断点单元。

默认 NIL：版面行为与 L5 之前完全一样（整条公式一个盒）。L5 的绘制/命中还在
收口，先给测试与后续切换用。")

(defmethod api:inline-object-break-pieces ((object formula) &key stream width)
  "公式的顶层断点单元；只有开关打开且公式确实超宽时返回列表。"
  (when *formula-subformula-breaking-p*
    (let ((pieces (formula-break-pieces object :stream stream :max-width width)))
      (mapcar (lambda (piece)
                (list :object (make-instance 'formula-piece-view
                                             :formula object :piece
                                             (list :x (formula-piece-x piece)
                                                   :width (formula-piece-width piece)
                                                   :height (formula-piece-height piece)
                                                   :depth (formula-piece-depth piece)))
                      :start (formula-piece-start piece)
                      :end (formula-piece-end piece)
                      :x (formula-piece-x piece)
                      :width (formula-piece-width piece)
                      :height (formula-piece-height piece)
                      :depth (formula-piece-depth piece)))
              pieces))))

(defmethod api:paint-inline-object-piece ((object formula) piece stream x baseline ascent)
  "画公式的一个断点单元：把整条公式平移后裁到 piece 的 x 范围。

这比重新排版每个子式简单，也保证边界间距与整条公式完全一致；代价是每个 piece
都重画一次整盒（piece 数很少，先这样）。

点击由 FORMULA-PIECE-VIEW 把 piece.x 加回整条公式坐标；裁剪/选区/滚动已在 raster
下验证，开关仍默认关闭，等真实窗口事件循环验收。"
  (let* ((piece-x (or (getf piece :x) 0))
         (width (getf piece :width))
         (height (or (getf piece :height) ascent))
         (depth (or (getf piece :depth) 0))
         ; swallow-ok: L5 内联对象绘制/刷新回落；排版数据不受影响
         (medium (ignore-errors (eikonal.clim:sheet-medium stream)))
         (old-clip (and medium (eikonal.clim:medium-clipping-region medium))))
    (unwind-protect
         (progn
           (when (and medium width)
             (setf (eikonal.clim:medium-clipping-region medium)
                   (eikonal.clim:make-bounding-rectangle
                    x (- baseline height) (+ x width) (+ baseline depth))))
           (api:render-inline-object object stream (- x piece-x) baseline ascent))
      (when medium
        (setf (eikonal.clim:medium-clipping-region medium) old-clip)))))

;;; ---------------------------------------------------------------------------
;;; piece 视图：点击/选区需要把 piece 局部坐标换回整条公式的坐标。
;;; ---------------------------------------------------------------------------

(defclass formula-piece-view ()
  ((formula :initarg :formula :reader formula-piece-view-formula)
   (piece :initarg :piece :reader formula-piece-view-piece))
  (:documentation "一个断点单元的对象视图：委托公式，并把 piece.x 加回点击坐标。"))

(defmethod api:inline-object-click ((view formula-piece-view) pane line column x y)
  (api:inline-object-click (formula-piece-view-formula view) pane line column
                           (+ x (getf (formula-piece-view-piece view) :x 0))
                           y))

(defmethod api:inline-object-position-at ((view formula-piece-view) x y &optional stream)
  (api:inline-object-position-at (formula-piece-view-formula view)
                                 (+ x (getf (formula-piece-view-piece view) :x 0))
                                 y stream))

(defmethod api:inline-object-select-internal ((view formula-piece-view) pane internal side)
  (api:inline-object-select-internal (formula-piece-view-formula view)
                                     pane internal side))

(defmethod api:inline-object-presentation-type ((view formula-piece-view))
  (api:inline-object-presentation-type (formula-piece-view-formula view)))

(defmethod eikonal.presentation:inline-object-presentation-kind ((view formula-piece-view))
  (eikonal.presentation:inline-object-presentation-kind
   (formula-piece-view-formula view)))

(defmethod api:paint-inline-object-piece ((view formula-piece-view) piece stream x baseline ascent)
  (api:paint-inline-object-piece (formula-piece-view-formula view)
                                 (formula-piece-view-piece view)
                                 stream x baseline ascent))

;;; ---------------------------------------------------------------------------
;;; 开关命令（默认仍关闭；给真实窗口验收用）
;;; ---------------------------------------------------------------------------

(api:define-user-command (formula-toggle-subformula-breaking
                          :name "Toggle formula subformula breaking"
                          :command-table api:global-table
                          :safety :write :approval :never) ()
  "打开/关闭 L5：display 公式按断点单元拆成多个 piece 盒（M-x）。

默认关闭；打开后当前窗格会刷新。裁剪/选区/滚动已在 raster 下验证；真实窗口的
事件循环（鼠标/键盘）还没验收，先用这个命令逐窗口试。
"
  (setf *formula-subformula-breaking-p*
        (not *formula-subformula-breaking-p*))
  ; swallow-ok: L5 内联对象绘制/刷新回落；排版数据不受影响
  (ignore-errors (api:refresh-current-pane eikonal.clim:*application-frame*))
  (api:display-message "公式子式断行：~a"
                       (if *formula-subformula-breaking-p* "开" "关")))
