;;; 审计：array 的格子看得见——每格一圈 1px 浅灰框（TeXmacs 编辑视图的样子）。
;;;
;;;   sbcl --non-interactive --load check-array-grid.lisp
;;;
;;; 用户 2026-12-04：TeXmacs 里光标进 array 能清楚看见 array 的块，(6) 看不到。用本机
;;; TeXmacs 2.1.4 截图量了它的画法：每格一个 1px、grey 237（≈0.93）的框，格子之间
;;; 不共享边线，光标在不在里面都画，不填色。这里按同样的形状实现：
;;; FORMULA-ARRAY-GRID-PATHS 收集所有 array 的所有格子（含嵌套），
;;; DRAW-FORMULA-ARRAY-GRID 逐个描框。
;;;
;;; 分两层验：路径收集（纯函数）+ 离屏光栅上真的画出了像素。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (asdf:load-system "eikonal.math"))

;;; ---------------------------------------------------------------------------
;;; 1. 路径：每个 array 的每一格，嵌套也要
;;; ---------------------------------------------------------------------------

(defun two-by-two ()
  (eikonal.math:array-form
   '(:left :left)
   (eikonal.math:row (eikonal.math:seq #\a #\a) (eikonal.math:seq #\b #\b))
   (eikonal.math:row (eikonal.math:seq #\c #\c) (eikonal.math:seq #\d #\d))))

(let* ((node (eikonal.math:coerce-formula-node (two-by-two)))
       (paths (eikonal.math::formula-array-grid-paths node)))
  (check "2×2 的 array 有 4 个格子"
         (= 4 (length paths))
         (format nil "~s" paths))
  (check "格子路径按 (行 格) 给出"
         (equal '((1 0) (1 1) (2 0) (2 1)) paths)
         (format nil "~s" paths)))

; 外层 1×3，第三格里再嵌一个 2×2：两层都收（TeXmacs 每层 array 的每格都画）。
(let* ((inner (two-by-two))
       (outer (eikonal.math:array-form
               '(:left :center :left)
               (eikonal.math:row #\x #\= (eikonal.math:delim "lbrace" inner "{"))))
       (node (eikonal.math:coerce-formula-node outer))
       (paths (eikonal.math::formula-array-grid-paths node)))
  (check "嵌套 array：外层 3 格 + 内层 4 格都收"
         (= 7 (length paths))
         (format nil "~s" paths))
  (check "内层格子路径带外层那一格的前缀"
         (member '(1 2 1 2 1) paths :test #'equal)
         (format nil "~s" paths))
)

;;; ---------------------------------------------------------------------------
;;; 2. 真的画出来：行对齐的网格（横线横跨整行、竖线跨整行高度）
;;; ---------------------------------------------------------------------------

(defparameter +audit-grid-ink+
  (climi::make-rgb-color (/ 127 255.0) (/ 202 255.0) (/ 202 255.0))
  "审计自选的“平时”格线色 #7fcaca：主题/兜底是浅灰，量像素时按颜色分离更稳。")

(defparameter +audit-grid-focus-ink+
  (climi::make-rgb-color 0.0 (/ 200 255.0) (/ 200 255.0))
  "审计自选的“焦点在公式里”格线色 #00c8c8。")

(defun render-grid-only (&optional (caret-path t))
  "只在白底上画网格，便于数像素（DRAW-INLINE-OBJECT 自己也会画网格）。

   CARET-PATH 是审计假装的结构光标位置（画布上没有编辑状态），NIL 就是“光标不在
   公式里”，这时一条线也不该有。"
  (let ((eikonal.math::*formula-array-grid-ink-override*
          (list +audit-grid-ink+ +audit-grid-focus-ink+))
        (eikonal.math::*formula-array-grid-caret-path-override* caret-path)
        (object (eikonal.math:make-math-formula (two-by-two))))
    (eikonal.clim.raster-image:with-output-to-rgba-pattern (canvas :width 200 :height 120)
      (let* ((box (eikonal.math::formula-box object))
             (scale (eikonal.math::formula-effective-scale object canvas))
             (formula-top (- 80 (* scale (eikonal.math::formula-box-height box)))))
        (eikonal.math::draw-formula-array-grid canvas object box 20 formula-top scale
                                               caret-path)))))

(defun grid-ink-p (pixel)
  "审计里格线的两种墨色：平时 #7fcaca，焦点在公式里时 #00c8c8（见 RENDER-GRID-ONLY）。"
  (let ((red (ldb (byte 8 16) pixel))
        (green (ldb (byte 8 8) pixel))
        (blue (ldb (byte 8 0) pixel)))
    (or (and (= red 127) (= green 202) (= blue 202))
        (and (= red 0) (= green 200) (= blue 200)))))

(defun glyph-ink-p (pixel)
  "字墨（不是网格、也不是白底）：用来量格线离字有多远。"
  (let ((red (ldb (byte 8 16) pixel))
        (green (ldb (byte 8 8) pixel))
        (blue (ldb (byte 8 0) pixel)))
    (and (not (grid-ink-p pixel))
         (or (< red 230) (< green 230) (< blue 230)))))

(defun grid-ink-pixels (image)
  "网格墨色像素个数。"
  (let* ((array (climi::pattern-array image))
         (width (climi::pattern-width image))
         (height (climi::pattern-height image))
         (count 0))
    (dotimes (y height)
      (dotimes (x width)
        (when (grid-ink-p (aref array y x))
          (incf count))))
    count))

(defun grid-runs (image orientation minimum)
  "ORIENTATION 是 :horizontal 或 :vertical，返回长度 ≥ MINIMUM 的实心线段数。"
  (let* ((array (climi::pattern-array image))
         (width (climi::pattern-width image))
         (height (climi::pattern-height image))
         (runs 0))
    (flet ((ink-p (x y) (grid-ink-p (aref array y x))))
      (if (eq orientation :horizontal)
          (dotimes (y height)
            (let ((run 0))
              (dotimes (x width)
                (if (ink-p x y) (incf run)
                    (progn (when (>= run minimum) (incf runs)) (setf run 0))))
              (when (>= run minimum) (incf runs))))
          (dotimes (x width)
            (let ((run 0))
              (dotimes (y height)
                (if (ink-p x y) (incf run)
                    (progn (when (>= run minimum) (incf runs)) (setf run 0))))
              (when (>= run minimum) (incf runs))))))
    runs))

(let* ((image (render-grid-only))
       (ink (grid-ink-pixels image))
       (horizontal (grid-runs image :horizontal 30))
       (vertical (grid-runs image :vertical 10)))
  (check "画出了网格墨色像素" (> ink 60) (format nil "像素 = ~d" ink))
  ;; 完整网格但只在格与格之间画一条线：2×2 = 外框上下 2 + 中间 1 = 3 条横线，
  ;; 外框左右 2 + 中间 1 = 3 条竖线。
  (check "横线：外框上下 + 一行间线"
         (= horizontal 3) (format nil "横线段 = ~d" horizontal))
  (check "竖线：外框左右 + 一列间线"
         (= vertical 3) (format nil "竖线段 = ~d" vertical)))

;; 用户 2026-12-05：平时不显示格线，光标到了才显示。
(let ((image (render-grid-only nil)))
  (check "光标不在公式里时一条格线也不画"
         (zerop (grid-ink-pixels image))
         (format nil "像素 = ~d" (grid-ink-pixels image))))


;; 没有 array 的公式不画网格（draw-inline-object 里也不该多出 176 灰）。
(let ((image (eikonal.clim.raster-image:with-output-to-rgba-pattern (canvas :width 200 :height 120)
               (let ((object (eikonal.math:make-math-formula
                              (eikonal.math:seq #\a #\+ #\b))))
                 (multiple-value-bind (width ascent descent)
                     (eikonal.math:formula-size object)
                   (declare (ignore width descent))
                   (eikonal.editor.api:draw-inline-object object canvas 20 80 ascent))))))
  (check "没有 array 的公式不画网格"
         (zerop (grid-ink-pixels image))
         (format nil "像素 = ~d" (grid-ink-pixels image))))

;;; ---------------------------------------------------------------------------
;;; 3. 格线离内容有多远：(6) 的三种挤压都得消失
;;;
;;; 用户 2026-12-05：(6) 里 G_12 的下标正好压在列线上、大括号被列线穿过、中间的
;;; cases 外框离字只有 1px。根子是格线从**字形墨迹**反推：下标/定界符的盒与墨迹
;;; 不一致，反推出来的列线就落在字里。现在几何来自排版（LAYOUT-GRID 记在盒上、
;;; 格子左右各占半个列距），所以每条线离字至少半个列距。
;;; ---------------------------------------------------------------------------

(defun equation-six ()
  "(6) 的形状：一行五格 G_12 = { cases } = iθ(t2-t1)e^…,。

   格子和公式里的一模一样（用户 2026-12-05：等号也占格子，cases 是 2×2）：
   下标格、等号格、大括号包着的嵌套 array 格、第二个等号格、指数格。"
  (eikonal.math:array-form
   '(:right :center :center :center :left)
   (eikonal.math:row
    (eikonal.math:sub (eikonal.math:var "G") 12)
    #\=
    (eikonal.math:delim
     "lbrace"
     (eikonal.math:array-form
      '(:left :left)
      (eikonal.math:row 0
                        (eikonal.math:seq (eikonal.math:sub (eikonal.math:var "t") 1)
                                          #\>
                                          (eikonal.math:sub (eikonal.math:var "t") 2)))
      (eikonal.math:row
       (eikonal.math:seq
        (eikonal.math:var "i")
        (eikonal.math:sup
         #\e
         (eikonal.math:seq #\- (eikonal.math:var "i")
                           (eikonal.math:sub (eikonal.math:var "E") 0)
                           (eikonal.math:delim
                            "("
                            (eikonal.math:seq (eikonal.math:sub (eikonal.math:var "t") 1)
                                              #\-
                                              (eikonal.math:sub (eikonal.math:var "t") 2))
                            ")"))))
       (eikonal.math:seq (eikonal.math:sub (eikonal.math:var "t") 1)
                         #\<
                         (eikonal.math:sub (eikonal.math:var "t") 2))))
     ".")
    #\=
    (eikonal.math:seq
     (eikonal.math:var "i")
     (eikonal.math:var "θ")
     (eikonal.math:delim
      "("
      (eikonal.math:seq (eikonal.math:sub (eikonal.math:var "t") 2)
                        #\-
                        (eikonal.math:sub (eikonal.math:var "t") 1))
      ")")
     (eikonal.math:sup
      #\e
      (eikonal.math:seq #\- (eikonal.math:var "i")
                        (eikonal.math:sub (eikonal.math:var "E") 0)
                        (eikonal.math:delim
                         "("
                         (eikonal.math:seq (eikonal.math:sub (eikonal.math:var "t") 1)
                                           #\-
                                           (eikonal.math:sub (eikonal.math:var "t") 2))
                         ")")))
     #\,))))

(defun cases-caret-path ()
  "假装结构光标停在 (6) 的 cases 里：内层 array 的源路径再往里走一格。

   （格线的几何检查要求两层框都在，光标只在最外层时内层是不画的。）"
  (let* ((object (eikonal.math:make-math-formula (equation-six)))
         (entries (eikonal.math::formula-grid-boxes (eikonal.math::formula-box object))))
    (append (fourth (second entries)) '(1 0))))

(defun render-formula-grid (expression &optional (caret-path t))
  "白底上画整条公式（网格 + 字），这样像素里两种墨都在。

   格线强制成青色（*FORMULA-ARRAY-GRID-INK-OVERRIDE*），像素才能按颜色把格线和
   字墨分开；主题里格线是灰的，跟着主题改会让“格线离字几像素”的测量跟主题耦合。
   CARET-PATH 是假装的结构光标位置，决定画几层（见 RENDER-GRID-ONLY）。"
  (let ((eikonal.math::*formula-array-grid-ink-override*
          (list +audit-grid-ink+ +audit-grid-focus-ink+))
        (eikonal.math::*formula-array-grid-caret-path-override* caret-path)
        (object (eikonal.math:make-math-formula expression)))
    (eikonal.clim.raster-image:with-output-to-rgba-pattern (canvas :width 460 :height 150)
      (eikonal.clim:draw-rectangle* canvas 0 0 459 149 :filled t
                                    :ink (climi::make-rgb-color 1 1 1))
      (multiple-value-bind (width ascent descent)
          (eikonal.math:formula-size object canvas)
        (declare (ignore width descent))
        (eikonal.editor.api:draw-inline-object object canvas 12 100 ascent)))))

(defun ink-gap (array width height x y dx dy)
  "从 (X Y) 沿 (DX DY) 走，撞到字墨要走多少像素；40 步内没有就 NIL。"
  (loop for step from 1 to 40
        do (let ((xx (+ x (* dx step)))
                 (yy (+ y (* dy step))))
             (when (or (minusp xx) (minusp yy) (>= xx width) (>= yy height))
               (return nil))
             (when (glyph-ink-p (aref array yy xx))
               (return step)))
        finally (return nil)))

(defun grid-line-clearance (image)
  "每条格线到最近字墨的像素距离：返回 (values 竖线 横线)，各自是 ((位置 . 距离) ...)。

  距离按线自己的跨度逐像素取最小值，横竖线交叉处的像素不算进跨度。"
  (let* ((array (climi::pattern-array image))
         (width (climi::pattern-width image))
         (height (climi::pattern-height image))
         (column-count (make-array width :initial-element 0))
         (row-count (make-array height :initial-element 0)))
    (dotimes (y height)
      (dotimes (x width)
        (when (grid-ink-p (aref array y x))
          (incf (aref column-count x))
          (incf (aref row-count y)))))
    (let ((vlines (loop for x below width when (> (aref column-count x) 20) collect x))
          (hlines (loop for y below height when (> (aref row-count y) 20) collect y)))
      (values
       (loop for vx in vlines
             collect
             (cons vx (loop for y below height
                            unless (member y hlines)
                              when (grid-ink-p (aref array y vx))
                                minimize (min (or (ink-gap array width height vx y -1 0) 40)
                                              (or (ink-gap array width height vx y 1 0) 40)))))
       (loop for hy in hlines
             collect
             (cons hy (loop for x below width
                            unless (member x vlines)
                              when (grid-ink-p (aref array hy x))
                                minimize (min (or (ink-gap array width height x hy 0 -1) 40)
                                              (or (ink-gap array width height x hy 0 1) 40)))))))))

(defun glyph-ink-bounds (image)
  "字墨的上下边界 (values top bottom)，用来量外框的上下留白。"
  (let* ((array (climi::pattern-array image))
         (width (climi::pattern-width image))
         (height (climi::pattern-height image))
         (top nil) (bottom nil))
    (dotimes (y height)
      (dotimes (x width)
        (when (glyph-ink-p (aref array y x))
          (setf top (if top (min top y) y)
                bottom (if bottom (max bottom y) y)))))
    (values top bottom)))

;; 光标在外层 array 时只画外层：内层 array 的框里面必须干干净净。
(let* ((object (eikonal.math:make-math-formula (equation-six)))
       (box (eikonal.math::formula-box object))
       (entries (eikonal.math::formula-grid-boxes box))
       (inner (second entries))
       (inner-source (fourth inner))
       (inner-path (append inner-source '(1 0))))
  (labels ((nested-rect-pixels (image)
             "内层 array 框<b>里面</b>的格线像素数（框线本身不算）。"
             (let* ((array (climi::pattern-array image))
                    (scale (eikonal.math::formula-effective-scale object :headless))
                    (formula-top (- 100 (* scale (eikonal.math::formula-box-height box))))
                    (rect (multiple-value-list
                           (eikonal.math::formula-source-box-rect
                            box (first inner) (second inner) (third inner))))
                    (left (+ 12 (* scale (first rect)) 2))
                    (top (+ formula-top (* scale (second rect)) 2))
                    (right (- (+ 12 (* scale (third rect))) 2))
                    (bottom (- (+ formula-top (* scale (fourth rect))) 2))
                    (count 0))
               (loop for y from (round top) below (round bottom)
                     do (loop for px from (round left) below (round right)
                              when (grid-ink-p (aref array y px)) do (incf count)))
               count)))
    (let* ((outer-only (render-formula-grid (equation-six) t))
           (inside (render-formula-grid (equation-six) inner-path)))
      (check "光标在外层 array 时只画外层框（cases 里没有线）"
             (and (> (grid-ink-pixels outer-only) 0)
                  (zerop (nested-rect-pixels outer-only)))
             (format nil "外层像素 = ~d，cases 里 = ~d"
                     (grid-ink-pixels outer-only) (nested-rect-pixels outer-only)))
      (check "光标进到 cases 时内外两层都画"
             (plusp (nested-rect-pixels inside))
             (format nil "cases 里 = ~d" (nested-rect-pixels inside)))
      ;; 公式里只有一个 array，光标在他处：一条线也不该有（不能拿空集合去 reduce）。
      (let ((outside (render-formula-grid
                      (eikonal.math:seq #\a #\+
                                        (eikonal.math:array-form '(:center :center)
                                          (eikonal.math:row 1 2)
                                          (eikonal.math:row 3 4)))
                      '(0))))
        (check "光标在 array 外面时也不画格线"
               (zerop (grid-ink-pixels outside))
               (format nil "像素 = ~d" (grid-ink-pixels outside)))))))

;; 用户 2026-12-05：底色用蓝色；进子结构时是**那一层自己**变深，最多三层。
(defun backing-image (object caret-path)
  "只画聚焦底色（不带字、不带格线）的位图，原点照 RENDER-FORMULA-GRID 的 12/100。"
  (eikonal.clim.raster-image:with-output-to-rgba-pattern (canvas :width 700 :height 200)
    (eikonal.clim:draw-rectangle* canvas 0 0 699 199 :filled t
                                  :ink (climi::make-rgb-color 1 1 1))
    (eikonal.math::draw-formula-focus-background canvas object 12 100 caret-path)))

(defun rgb (pixel)
  (list (ldb (byte 8 16) pixel)
        (ldb (byte 8 8) pixel)
        (ldb (byte 8 0) pixel)))

(defun blue-p (colour)
  "底色读起来是蓝的：蓝通道最亮，而且和红通道拉开距离。"
  (destructuring-bind (red green blue) colour
    (and (> blue (+ red 12)) (>= blue green))))

(let* ((object (eikonal.math:make-math-formula (two-by-two)))
       (flat (backing-image object nil))
       (level1 (rgb (aref (climi::pattern-array flat) 100 15))))
  (check "聚焦底色是蓝色"
         (blue-p level1)
         (format nil "墨色 = ~s" level1)))

;; (6)：光标在外层时 cases 那块是第 2 档，进到 cases 里是第 3 档；同一行左边
;; （不在 cases 里）始终是第 2 档——变深的只有子结构自己那块。
(let* ((object (eikonal.math:make-math-formula (equation-six)))
       (box (eikonal.math::formula-box object))
       (scale (eikonal.math::formula-effective-scale object :headless))
       (top (- 100 (* scale (eikonal.math::formula-box-height box))))
       (entries (eikonal.math::formula-grid-boxes box))
       (inner (second entries))
       (rect (multiple-value-list
              (eikonal.math::formula-source-box-rect
               box (first inner) (second inner) (third inner))))
       ;; 取样点：cases 矩形的右下角往里 3px（那里是空白 pad，没有字），
       ;; 以及矩形右侧外面 3px（同一行、不属于 cases 的地方）。
       (cases-x (round (+ 12 (* scale (third rect)) -3)))
       (cases-y (round (+ top (* scale (fourth rect)) -3)))
       (left-x (round (+ 12 (* scale (third rect)) 3)))
       (outer (backing-image object t))
       (inside (backing-image object (append (fourth inner) '(1 0)))))
  (flet ((at (image x y) (rgb (aref (climi::pattern-array image) y x))))
    (let ((cases-outer (at outer cases-x cases-y))
          (cases-inside (at inside cases-x cases-y))
          (left-outer (at outer left-x cases-y))
          (left-inside (at inside left-x cases-y)))
      (check "进到 cases 里，cases 自己那块更深"
             (and (blue-p cases-inside) (< (second cases-inside) (second cases-outer)))
             (format nil "cases ~s → ~s" cases-outer cases-inside))
      (check "同一个公式里，cases 外面的部分不变深"
             (equal left-outer left-inside)
             (format nil "左侧 ~s → ~s" left-outer left-inside))
      (check "变深还是蓝的（不是灰）"
             (and (blue-p cases-outer) (blue-p cases-inside))
             (format nil "~s / ~s" cases-outer cases-inside)))))

(let* ((object (eikonal.math:make-math-formula (equation-six)))
       (box (eikonal.math::formula-box object))
       (cases-path (cases-caret-path)))
  (check "层数就是光标套着的 array 层数（(6)：外层 1，进 cases 2，不在公式里 0）"
         (equal (list (eikonal.math::formula-grid-level box t)
                      (eikonal.math::formula-grid-level box cases-path)
                      (eikonal.math::formula-grid-level box nil))
                '(1 2 0))
         (format nil "~s" (list (eikonal.math::formula-grid-level box t)
                                (eikonal.math::formula-grid-level box cases-path)
                                (eikonal.math::formula-grid-level box nil))))
  (let ((third (eikonal.math::formula-focus-background-ink 3))
        (fourth (eikonal.math::formula-focus-background-ink 4)))
    (check "底色最多三档（第 4 层不再更深）"
           (equal (multiple-value-list (eikonal.clim:color-rgb third))
                  (multiple-value-list (eikonal.clim:color-rgb fourth)))
           (format nil "第 3 档 ~s / 第 4 档 ~s"
                   (multiple-value-list (eikonal.clim:color-rgb third))
                   (multiple-value-list (eikonal.clim:color-rgb fourth))))
    (check "三档都还是蓝的（往蓝里混，不往黑里混）"
           (every (lambda (level)
                    (multiple-value-bind (red green blue)
                        (eikonal.clim:color-rgb
                         (eikonal.math::formula-focus-background-ink level))
                      (declare (ignore green))
                      ;; 这里是 0..1 的分量，不是 0..255 的像素
                      (> blue (+ red 0.05))))
                  '(1 2 3))
           (format nil "~s"
                   (loop for level from 1 to 3
                         collect (mapcar (lambda (x) (round (* 255 x)))
                                         (multiple-value-list
                                          (eikonal.clim:color-rgb
                                           (eikonal.math::formula-focus-background-ink level)))))))))

(let* ((image (render-formula-grid (equation-six) (cases-caret-path)))
       (vertical (nth-value 0 (grid-line-clearance image)))
       (horizontal (nth-value 1 (grid-line-clearance image)))
       (lines (append vertical horizontal))
       (worst (reduce #'min lines :key #'cdr)))
  ;; 外层 3 列：外框左右 2 + 列线 2 + 上下 2；内层 2×2：左右 2 + 列线 1 + 上下 2。
  (check "嵌套 array 的两层框都画了"
         (>= (length lines) 10) (format nil "格线 = ~s" lines))
  (check "格线离字至少 2px（下标、大括号、内层框都不再被压）"
         (>= worst 2)
         (format nil "最窄 ~dpx：~s" worst lines))
  ;; 用户 2026-12-05：外围大格子位置偏下。格盒的竖向范围比它画的东西松（可伸长
  ;; 定界符的 vlist 声明 depth 是目标高度，pieces 按自己基线叠），所以外框按“画出来
  ;; 的”范围摆，上下留白应当对齐。
  (let* ((horizontal (nth-value 1 (grid-line-clearance image)))
         (frame-top (first (first horizontal)))
         (frame-bottom (first (car (last horizontal)))))
    (multiple-value-bind (ink-top ink-bottom) (glyph-ink-bounds image)
      (check "外框上下留白对称（不再偏低）"
             (<= (abs (- (- ink-top frame-top) (- frame-bottom ink-bottom))) 3)
             (format nil "上 ~dpx / 下 ~dpx" (- ink-top frame-top)
                     (- frame-bottom ink-bottom)))))
  (check "外框在竖线的最外圈"
         (let ((left (first (first vertical)))
               (right (first (car (last vertical))))
               (inner (mapcar #'first (butlast (rest vertical)))))
           (and (every (lambda (x) (< left x)) inner)
                (every (lambda (x) (< x right)) inner)))
         (format nil "竖线 = ~s" vertical)))

;; 排版层：几何记在盒上（不是画的时候现推），列线就在列距正中。
(let* ((object (eikonal.math:make-math-formula (equation-six)))
       (box (eikonal.math::formula-box object))
       (boxes (eikonal.math::formula-grid-boxes box)))
  (check "两层 array 各在自己的盒上记了格线"
         (= 2 (length boxes))
         (format nil "~s" (mapcar #'second boxes)))
  (let ((rects (mapcar (lambda (entry)
                         (destructuring-bind (node gx baseline source) entry
                           (declare (ignore source))
                           (multiple-value-list
                            (eikonal.math::formula-source-box-rect
                             box node gx baseline))))
                       boxes)))
    (check "内层 array 的框在外层框里面"
           (destructuring-bind (outer inner) rects
             (and (< (first outer) (first inner))
                  (< (second outer) (second inner))
                  (> (third outer) (third inner))
                  (> (fourth outer) (fourth inner))))
           (format nil "~s" rects)))
  (let* ((outer (first (first boxes)))
         (grid (eikonal.math.typesetting::n-grid outer))
         (items (loop for node = (eikonal.math.typesetting::n-list outer)
                      then (eikonal.math.typesetting::n-link node)
                      while node collect node))
         (pad (getf grid :pad))
         ;; 竖列：vlist 首项是半个列距的 kern，第二项才是第一行；
         ;; 行里首项也是同样的 kern，然后是第一格。
         (row-items (loop for node = (eikonal.math.typesetting::n-list (second items))
                          then (eikonal.math.typesetting::n-link node)
                          while node collect node))
         (first-cell (second row-items)))
    (check "阵列上下左右各留半个列距（外框不贴字）"
           (and (plusp pad)
                (= pad (eikonal.math.typesetting::n-width (first items)))
                (= pad (eikonal.math.typesetting::n-width (first row-items))))
           (format nil "pad = ~d，上下 kern = ~d，左右 kern = ~d"
                   pad
                   (eikonal.math.typesetting::n-width (first items))
                   (eikonal.math.typesetting::n-width (first row-items))))
    (check "列线落在列距正中"
           (= (first (getf grid :column-lines))
              (+ pad (eikonal.math.typesetting::n-width first-cell) pad))
           (format nil "列线 = ~s，pad = ~d，首列宽 = ~d"
                   (getf grid :column-lines) pad
                   (eikonal.math.typesetting::n-width first-cell))))
  ;; 用户 2026-12-05：格线和蓝色底色错位。底色是公式的盒（DRAW-FORMULA-FOCUS-
  ;; BACKGROUND 用 FORMULA-SIZE），所以外框必须正好是这个盒——上下也都是。
  (let* ((formula-height (eikonal.math::formula-box-height box))
         (formula-depth (eikonal.math::formula-box-depth box))
         (outer (first boxes))
         (rect (multiple-value-list
                (eikonal.math::formula-source-box-rect
                 box (first outer) (second outer) (third outer)))))
    (destructuring-bind (left top right bottom) rect
      (declare (ignore left right))
      (check "外框就是公式的盒（与蓝色底色同一个矩形）"
             (and (<= (abs top) 1)
                  (<= (abs (- bottom (+ formula-height formula-depth))) 1))
             (format nil "框 ~,2f..~,2f，盒 0.00..~,2f"
                     top bottom (+ formula-height formula-depth)))))
  ;; 用户 2026-12-05：(6) 里的 cases 相对大括号偏高。大括号和 cases 都以轴线为
  ;; 中心，所以两层框的竖向中心必须重合。
  (let* ((rects (mapcar (lambda (entry)
                          (destructuring-bind (node gx baseline source) entry
                            (declare (ignore source))
                            (multiple-value-list
                             (eikonal.math::formula-source-box-rect
                              box node gx baseline))))
                        boxes))
         (centres (mapcar (lambda (rect)
                            (/ (+ (second rect) (fourth rect)) 2))
                          rects)))
    (check "内层 array 与外壳同心（cases 不再偏高）"
           (<= (abs (- (first centres) (second centres))) 2)
           (format nil "中心 ~,2f / ~,2f" (first centres) (second centres)))))

(report-audit :label "array 网格检查")
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
