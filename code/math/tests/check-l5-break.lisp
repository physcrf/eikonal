;;; 审计：L5 第一片 —— 公式顶层断点单元（纯函数契约）。
;;;
;;;   sbcl --non-interactive --load check-l5-break.lisp
;;;
;;; 只测切分契约，不测版面（版面层下一片再接）：
;;;   * 顶层 SEQ 在算符之后成组，算符留在行尾；
;;;   * 宽度够时不断（返回 NIL），非 SEQ 不断；
;;;   * 区间覆盖全部子节点、几何为正。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.math"))

(defun make-sum-formula ()
  (eikonal.math:make-math-formula
   (eikonal.math:seq (eikonal.math:var "a") #\+
                     (eikonal.math:var "b") #\+
                     (eikonal.math:var "c"))))

(let* ((formula (make-sum-formula))
       (pieces (eikonal.math:formula-break-pieces formula :max-width 1)))
  (check "窄宽度下切成多片" (and pieces (> (length pieces) 1))
         (length pieces))
  (check "第一片从 0 开始"
         (zerop (eikonal.math::formula-piece-start (first pieces))))
  (check "最后一片到子节点末尾"
         (= 5 (eikonal.math::formula-piece-end (car (last pieces)))))
  (check "区间连续覆盖所有子节点"
         (loop for (a b) on pieces
               always (and (eikonal.math::formula-piece-start a)
                           (or (null b)
                               (= (eikonal.math::formula-piece-end a)
                                  (eikonal.math::formula-piece-start b)))))
         (mapcar (lambda (piece)
                   (list (eikonal.math::formula-piece-start piece)
                         (eikonal.math::formula-piece-end piece)))
                 pieces))
  (check "每片宽度/高度为正"
         (every (lambda (piece)
                  (and (plusp (eikonal.math::formula-piece-width piece))
                       (plusp (eikonal.math::formula-piece-height piece))))
                pieces))
  (check "算符留在片尾（非末片在 + 之后）"
         (loop for piece in (butlast pieces)
               always (evenp (eikonal.math::formula-piece-end piece)))
         (mapcar #'eikonal.math::formula-piece-end pieces)))

(let* ((formula (make-sum-formula))
       (pieces (eikonal.math:formula-break-pieces formula :max-width 100000)))
  (check "宽度足够时不断" (null pieces) pieces))

(let ((formula (eikonal.math:make-math-formula
                (eikonal.math:frac (eikonal.math:var "a")
                                   (eikonal.math:var "b")))))
  (check "非顶层 SEQ 不断"
         (null (eikonal.math:formula-break-pieces formula :max-width 1))))

(let ((formula (eikonal.math:make-math-formula
                (eikonal.math:plus (eikonal.math:var "a")
                                   (eikonal.math:var "b")))))
  (check "单个 infix 子节点不断（结构内部留给后续）"
         (null (eikonal.math:formula-break-pieces formula :max-width 1))))

;;; 版面 seam：打开开关后 core 把顶层断点单元排成独立盒；关闭时仍是一个盒。
(defun layout-inline-object-boxes (formula)
  (eikonal.typesetting:layout-cache-clear)
  (let* ((document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.editor.api:make-inline-object formula))))
         (layout (eikonal.typesetting:typeset-document
                  document (eikonal.typesetting:make-fixed-metrics) :width 1)))
    (loop for line across (eikonal.typesetting:layout-lines layout)
          append (loop for box in (eikonal.typesetting:line-box-boxes line)
                       when (typep box 'eikonal.typesetting:box)
                         collect box))))

(let ((eikonal.math::*formula-subformula-breaking-p* t))
  (let* ((formula (make-sum-formula))
         (boxes (layout-inline-object-boxes formula))
         (pieces (remove-if-not
                  (lambda (box)
                    (typep box 'eikonal.typesetting.clim:typeset-object-piece-box))
                  boxes)))
    (check "打开开关后版面里有 3 个 piece 盒"
           (= 3 (length pieces))
           (format nil "boxes=~d pieces=~d" (length boxes) (length pieces)))))

(let ((eikonal.math::*formula-subformula-breaking-p* nil))
  (let* ((formula (make-sum-formula))
         (boxes (layout-inline-object-boxes formula))
         (pieces (remove-if-not
                  (lambda (box)
                    (typep box 'eikonal.typesetting.clim:typeset-object-piece-box))
                  boxes)))
    (check "关闭开关时仍是整条公式一个盒（0 个 piece）"
           (and (zerop (length pieces)) (= 1 (length boxes)))
           (format nil "boxes=~d pieces=~d" (length boxes) (length pieces)))))

;;; piece 视图：点击坐标要加回整条公式的 x 偏移。
(let* ((formula (make-sum-formula))
       (box (eikonal.editor.api:inline-object-typeset-box formula))
       (offset (max 1 (1- (round (eikonal.editor.api:box-width box)))))
       (view (make-instance 'eikonal.math::formula-piece-view
                            :formula formula :piece (list :x offset))))
  (check "piece 视图把 piece.x 加回公式坐标（落到末段）"
         (not (equal (eikonal.editor.api:inline-object-position-at view 0 0)
                     (eikonal.editor.api:inline-object-position-at formula 0 0)))
         (list offset
               (eikonal.editor.api:inline-object-position-at view 0 0)
               (eikonal.editor.api:inline-object-position-at formula 0 0))))

;;; 长公式：断点单元与打开 L5 后的版面耗时（headless 基线，不是真实窗口）。
(defun make-long-formula (&optional (pairs 80))
  (eikonal.math:make-math-formula
   (apply #'eikonal.math:seq
          (loop for index below pairs
                append (list (eikonal.math:var (format nil "x~d" index))
                             #\+)))))

(let* ((formula (make-long-formula 80))
       (box (eikonal.editor.api:inline-object-typeset-box formula))
       (half (max 1 (round (eikonal.editor.api:box-width box) 4)))
       (start (get-internal-real-time))
       (pieces (eikonal.math:formula-break-pieces formula :max-width half))
       (elapsed (/ (* 1000.0 (- (get-internal-real-time) start))
                   internal-time-units-per-second)))
  (check "长公式切成多个断点单元" (and pieces (> (length pieces) 4)) (length pieces))
  (check "断点单元计算 < 200ms" (< elapsed 200.0) elapsed))

(let* ((formula (make-long-formula 80))
       (eikonal.math::*formula-subformula-breaking-p* t)
       (start (get-internal-real-time))
       (boxes (layout-inline-object-boxes formula))
       (elapsed (/ (* 1000.0 (- (get-internal-real-time) start))
                   internal-time-units-per-second))
       (pieces (remove-if-not
                (lambda (box)
                  (typep box 'eikonal.typesetting.clim:typeset-object-piece-box))
                boxes)))
  (check "长公式打开 L5 后仍排成多个 piece 盒"
         (and (> (length pieces) 4) (every #'identity pieces))
         (length pieces))
  (check "长公式打开 L5 的版面 < 1000ms" (< elapsed 1000.0) elapsed))

;;; 结构内部不切：长分式仍是一个盒。
(let* ((long (make-long-formula 20))
       (fraction (eikonal.math:make-math-formula
                  (eikonal.math:frac (eikonal.math:formula-node long)
                                     (eikonal.math:var "y")))))
  (check "长分式不切内部"
         (null (eikonal.math:formula-break-pieces fraction :max-width 1))
         "frac"))

;;; 开关命令：只切变量并让版面重建。
(let ((original eikonal.math::*formula-subformula-breaking-p*))
  (unwind-protect
       (progn
         (eikonal.math::formula-toggle-subformula-breaking)
         (check "开关命令切换 *formula-subformula-breaking-p*"
                (not (eq original eikonal.math::*formula-subformula-breaking-p*))
                eikonal.math::*formula-subformula-breaking-p*)
         (eikonal.math::formula-toggle-subformula-breaking)
         (check "再切一次回到原值"
                (eq original eikonal.math::*formula-subformula-breaking-p*)
                eikonal.math::*formula-subformula-breaking-p*))
    (setf eikonal.math::*formula-subformula-breaking-p* original)))

(report-audit :label "L5 断点单元")
(if (zerop *failures*)
    (progn (format t "~&@@@ L5-BREAK-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ L5-BREAK-FAILED~%") (uiop:quit 1)))
