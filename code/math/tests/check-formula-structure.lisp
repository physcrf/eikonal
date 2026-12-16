;;; P3 结构编辑模型审计：路径定位、导航、替换/插入/删除，以及公式对象上的焦点状态。
;;;
;;;   sbcl --non-interactive --load check-formula-structure.lisp
;;;
;;; 这里不打开窗口，也不拉动钳；只验证公式表达式的树模型和 formula 对象状态。
(cl:in-package #:cl-user)
;; 本仓 tests/ 只放测试；bootstrap 与审计小工具仍来自同级的 eikonal checkout。
(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))

;; 显式登记本仓的 .asd，再按系统名加载；不走 eikonal.package:load-package。
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.math"))



(defparameter *expression* '(frac (+ a b) c))

(check "路径 NIL 是整条公式"
       (equal (eikonal.math:formula-path-value *expression* nil) *expression*))

(check "路径 (0) 是分数的分子"
       (equal (eikonal.math:formula-path-value *expression* '(0)) '(+ a b)))

(check "路径 (0 1) 是分子里的 b"
       (equal (eikonal.math:formula-path-value *expression* '(0 1)) 'b))

(check "参数个数"
       (= (eikonal.math:formula-child-count *expression*) 2))

(check "按参数取子式"
       (equal (eikonal.math:formula-child *expression* 1) 'c))

(check "非法路径被拒绝"
       (handler-case (progn (eikonal.math:formula-path-value *expression* '(3)) nil)
         (error () t)))

(check "替换嵌套子式"
       (equal (eikonal.math:formula-path-replace *expression* '(0 1) 'x)
              '(frac (+ a x) c)))

(check "在子式后面插入兄弟"
       (equal (eikonal.math:formula-path-insert '(list a c) '(0) 'b)
              '(list a b c)))

(check "删除子式"
       (equal (eikonal.math:formula-path-delete '(list a b c) '(1))
              '(list a c)))

(check "根不能插入兄弟"
       (handler-case (progn (eikonal.math:formula-path-insert *expression* nil 'x) nil)
         (error () t)))

(check "根不能删除"
       (handler-case (progn (eikonal.math:formula-path-delete *expression* nil) nil)
         (error () t)))

(defparameter *source-formula* (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:var "c"))))
(defparameter *nested-fraction*
  (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:var "c"))))
(defun source-box-p (expression path)
  (multiple-value-bind (box x y)
      (eikonal.math::formula-source-box
       (eikonal.math:formula-box (eikonal.math:make-math-formula expression))
       path)
    (declare (ignore x y))
    (not (null box))))

(check "上标 base/script 有源盒"
       (and (source-box-p (eikonal.math:sup #\a #\b) '(0))
            (source-box-p (eikonal.math:sup #\a #\b) '(1))))
(check "下标 base/script 有源盒"
       (and (source-box-p (eikonal.math:sub (eikonal.math:var "a") (eikonal.math:var "i")) '(0))
            (source-box-p (eikonal.math:sub (eikonal.math:var "a") (eikonal.math:var "i")) '(1))))
(check "根号内容有源盒"
       (source-box-p (eikonal.math:radical (eikonal.math:var "x")) '(0)))
(check "list 参数有源盒"
       (and (source-box-p (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:var "b")) '(0))
            (source-box-p (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:var "b")) '(1))))
(check "矩阵单元格有源盒"
       (and (source-box-p (eikonal.math:matrix (eikonal.math:row (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:row (eikonal.math:var "c") (eikonal.math:var "d"))) '(0 0))
            (source-box-p (eikonal.math:matrix (eikonal.math:row (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:row (eikonal.math:var "c") (eikonal.math:var "d"))) '(1 1))))

(check "fence 内容有源盒"
       (source-box-p (eikonal.math:fence :paren (eikonal.math:var "x")) '(1)))

(check "嵌套分数逐层有源盒"
       (and (multiple-value-bind (box x y)
                (eikonal.math::formula-source-box
                 (eikonal.math:formula-box *nested-fraction*) '(0 0))
              (declare (ignore x y)) box)
            (multiple-value-bind (box x y)
                (eikonal.math::formula-source-box
                 (eikonal.math:formula-box *nested-fraction*) '(0 1))
              (declare (ignore x y)) box)))

(check "分数分子/分母有源盒标记"
       (and (multiple-value-bind (box x y)
                (eikonal.math::formula-source-box
                 (eikonal.math:formula-box *source-formula*) '(0))
              (declare (ignore x y)) box)
            (multiple-value-bind (box x y)
                (eikonal.math::formula-source-box
                 (eikonal.math:formula-box *source-formula*) '(1))
              (declare (ignore x y)) box)))

(defparameter *formula* (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:var "c"))))
;; P1: structural edit state belongs to a view state, not to the formula.
(defparameter *view-state* (eikonal.editor.api:make-view-state))
(defparameter *edit-state* (eikonal.math:ensure-formula-edit-state *view-state*))

(check "公式初始没有结构焦点"
       (not (eikonal.math:formula-editor-active-p *edit-state*)))

(eikonal.math:formula-editor-focus *edit-state* *formula* '(0))
(check "进入焦点后 active 为真"
       (eikonal.math:formula-editor-active-p *edit-state*))
(check "焦点在分子"
       (equal (eikonal.math:formula-editor-current *edit-state*) '(+ a b)))

;; 结构光标属于 view state：这个 view 指向公式才画；另一个 view / 预览 /
;; 帮助窗口没有这个状态，就不画。同一个对象不被状态污染。
;; visible-p 还要求 view 的 document caret 带 INTERNAL（光标确实在公式里）；
;; 这个审计没有文档，手动放一个带 INTERNAL 的 caret 代表“光标在公式内”。
(setf (eikonal.editor.api:view-state-caret *view-state*)
      (eikonal.editor.api:make-document-position 0 0 #(1 0 0)))
(check "这个 view 的结构光标可见"
       (eikonal.math:formula-editor-visible-p *edit-state* *formula*))
(let ((other-view (eikonal.editor.api:make-view-state)))
  (check "另一个 view 没有公式状态"
         (null (eikonal.math:formula-edit-state-of other-view)))
  (let ((other-state (eikonal.math:ensure-formula-edit-state other-view)))
    (check "另一个 view 不显示同一公式的结构光标"
           (not (eikonal.math:formula-editor-visible-p other-state *formula*)))
    ;; 同一份文档的两窗各有 path/键入/undo。
    (let ((second (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:var "c"))))
          (other-formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:var "c")))))
      (eikonal.math:formula-editor-focus *edit-state* second nil)
      (eikonal.math:formula-editor-focus other-state other-formula '(0 1))
      (check "两窗各自持有焦点路径"
             (and (null (eikonal.math:formula-editor-path *edit-state*))
                  (equal (eikonal.math:formula-editor-path other-state) '(0 1))))
      (eikonal.math:formula-editor-type-character other-state #\z)
      (check "另一窗的键入只改它自己的公式"
             (and (equal (eikonal.math:formula-expression other-formula)
                         '(frac (+ a z) c))
                  (equal (eikonal.math:formula-expression second)
                         '(frac (+ a b) c))))
      (eikonal.math:formula-editor-deactivate other-state)
      (check "关掉另一窗不清本窗的目标"
             (eq (eikonal.math:formula-edit-state-formula *edit-state*) second))
      (eikonal.math:formula-editor-focus *edit-state* *formula* nil))))

(eikonal.math:formula-editor-focus *edit-state* *formula* nil)
(eikonal.math:formula-editor-focus-first *edit-state*)
(check "first 进入第一个参数"
       (equal (eikonal.math:formula-editor-path *edit-state*) '(0)))

(eikonal.math:formula-editor-focus-child *edit-state* 1)
(check "child 进入参数 1"
       (equal (eikonal.math:formula-editor-path *edit-state*) '(0 1)))

(eikonal.math:formula-editor-focus-previous *edit-state*)
(check "previous 回到同一个父下的参数 0"
       (equal (eikonal.math:formula-editor-path *edit-state*) '(0 0)))

(eikonal.math:formula-editor-focus-parent *edit-state*)
(eikonal.math:formula-editor-focus-parent *edit-state*)
(check "parent 两次回到根"
       (equal (eikonal.math:formula-editor-path *edit-state*) nil))

;;; FENCE kind / ACCENT 名 / BIG 名是元数据参数，不是格。first / last / previous
;;; 必须跳过它们；否则 C-c C-f 落到 :PAREN，下一次键入会试图用字母替换 kind。
(let* ((fence (eikonal.math:make-math-formula (eikonal.math:fence :paren (eikonal.math:empty))))
       (state (eikonal.math:ensure-formula-edit-state
               (eikonal.editor.api:make-view-state))))
  (eikonal.math:formula-editor-focus state fence nil)
  (eikonal.math:formula-editor-focus-first state)
  (check "fence 的 first 落在内容 (1)，不是 kind (0)"
         (equal (eikonal.math:formula-editor-path state) '(1))
         (format nil "~s" (eikonal.math:formula-editor-path state)))
  (check "fence 的 first 不是元数据参数"
         (not (eikonal.math:formula-metadata-argument-p
               "fence" (first (eikonal.math:formula-editor-path state)))))
  (eikonal.math:formula-editor-focus state fence nil)
  (eikonal.math:formula-editor-focus-last state)
  (check "fence 的 last 仍是内容 (1)"
         (equal (eikonal.math:formula-editor-path state) '(1)))
  (check "fence 只有 1 个内容参数"
         (= (eikonal.math:formula-content-child-count
             (eikonal.math:formula-expression fence))
            1))
  (eikonal.math:formula-editor-focus state fence '(1))
  (check "内容参数上没有上一个内容兄弟"
         (handler-case
             (progn (eikonal.math:formula-editor-focus-previous state) nil)
           (error () t))))

(let* ((accent (eikonal.math:make-math-formula (eikonal.math:accent :hat (eikonal.math:var "x"))))
       (state (eikonal.math:ensure-formula-edit-state
               (eikonal.editor.api:make-view-state))))
  (eikonal.math:formula-editor-focus state accent nil)
  (eikonal.math:formula-editor-focus-first state)
  (check "accent 的 first 落在参数 (1)"
         (equal (eikonal.math:formula-editor-path state) '(1))
         (format nil "~s" (eikonal.math:formula-editor-path state))))

(let* ((big (eikonal.math:make-math-formula
             (eikonal.math:seq (eikonal.math:big :sum (eikonal.math:empty) (eikonal.math:empty)) (eikonal.math:empty))))
       (state (eikonal.math:ensure-formula-edit-state
               (eikonal.editor.api:make-view-state))))
  (eikonal.math:formula-editor-focus state big nil)
  (eikonal.math:formula-editor-focus-first state)
  (check "big 的 first 落在第一个内容槽 (1)"
         (equal (eikonal.math:formula-editor-path state) '(1))
         (format nil "~s" (eikonal.math:formula-editor-path state))))

(eikonal.math:formula-editor-focus *edit-state* *formula* '(0))
(let ((old-width (eikonal.math:formula-size *formula*)))
  (eikonal.math:formula-editor-replace *edit-state* (eikonal.math:radical (eikonal.math:var "a")))
  (check "replace 更新表达式并重排"
         (and (equal (eikonal.math:formula-expression *formula*)
                     '(frac (sqrt a) c))
              (not (= old-width (eikonal.math:formula-size *formula*))))))

(check "分数分子/分母的 caret 位置"
       (and (equal (multiple-value-list
                    (eikonal.math:formula-caret-position *formula* '(0)))
                   '(0.5 0.25))
            (equal (multiple-value-list
                    (eikonal.math:formula-caret-position *formula* '(1)))
                   '(0.5 0.75))))

(check "空槽有可见宽度"
       (plusp (eikonal.math:formula-size (eikonal.math:make-math-formula (eikonal.math:empty)))))
(defparameter *wrap-formula* (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:var "c"))))
(eikonal.math:formula-editor-focus *edit-state* *wrap-formula* '(0 1))
(eikonal.math:formula-editor-wrap *edit-state* :sup '2)
(check "wrap :sup 包住当前子式"
       (and (equal (eikonal.math:formula-expression *wrap-formula*)
                   '(frac (+ a (sup b 2)) c))
            (equal (eikonal.math:formula-editor-path *edit-state*) '(0 1 1))))

(eikonal.math:formula-editor-focus *edit-state* *wrap-formula* '(0 1))
(eikonal.math:formula-editor-wrap *edit-state* :frac 'x)
(check "wrap :frac 继续包住同一个路径"
       (equal (eikonal.math:formula-expression *wrap-formula*)
              '(frac (+ a (frac (sup b 2) x)) c)))

(eikonal.math:formula-editor-focus *edit-state* *wrap-formula* '(0 1))
(eikonal.math:formula-editor-wrap *edit-state* :sqrt)
(check "wrap :sqrt"
       (equal (eikonal.math:formula-expression *wrap-formula*)
              '(frac (+ a (sqrt (frac (sup b 2) x))) c)))

(defparameter *slot-formula* (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
(eikonal.math:formula-editor-focus *edit-state* *slot-formula* '(1))
(eikonal.math:formula-editor-wrap *edit-state* :sup)
(check "wrap 无参数生成空槽并聚焦脚本"
       (and (equal (eikonal.math:formula-expression *slot-formula*)
                   '(frac a (sup b (empty))))
            (equal (eikonal.math:formula-editor-path *edit-state*) '(1 1))))

(defparameter *type-formula* (eikonal.math:make-math-formula (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:var "c"))))
(eikonal.math:formula-editor-focus *edit-state* *type-formula* '(0))
(eikonal.math:formula-editor-type *edit-state* "hello")
(check "type 多字符变成标识符（MI1）"
       (let ((value (eikonal.math:formula-editor-current *edit-state*)))
         (and (symbolp value)
              (string-equal (symbol-name value) "HELLO"))))
(eikonal.math:formula-editor-type *edit-state* "42")
(check "type 数字变成数字"
       (eql (eikonal.math:formula-editor-current *edit-state*) 42))
(eikonal.math:formula-editor-type *edit-state* "z")
(check "type 单字母变成变量"
       (eq (eikonal.math:formula-editor-current *edit-state*) 'z))

(defparameter *list-formula* (eikonal.math:make-math-formula (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:var "c"))))
(eikonal.math:formula-editor-focus *edit-state* *list-formula* '(0))
(eikonal.math:formula-editor-insert *edit-state* 'b)
(check "insert 在焦点后插入兄弟"
       (and (equal (eikonal.math:formula-expression *list-formula*)
                   '(list a b c))
            (equal (eikonal.math:formula-editor-path *edit-state*) '(1))))

(eikonal.math:formula-editor-delete *edit-state*)
(check "delete 删除焦点并回到父路径"
       (and (equal (eikonal.math:formula-expression *list-formula*)
                   '(list a c))
            (equal (eikonal.math:formula-editor-path *edit-state*) nil)))

(eikonal.math:formula-editor-deactivate *edit-state*)
(check "退出后 active 为假、路径清空"
       (and (not (eikonal.math:formula-editor-active-p *edit-state*))
            (null (eikonal.math:formula-editor-path *edit-state*))))

;;; ---------------------------------------------------------------------------
;;; 4. 源盒几何与像素命中：点击公式时要落在正确的那一格
;;; ---------------------------------------------------------------------------
;;;
;;; 这些数字全部来自排版引擎的盒，不是按比例猜的：分子盒的 baseline 必须高于
;;; 分母，上标盒在 base 右侧且更高，矩阵第 0 行在第 1 行上方。命中测试在同一个
;;; 坐标系里做（X 从左边缘、Y 从顶边），所以这几条一旦退化成近似值就会失败。

(defparameter *cell-scale* 2/65536)

(defun source-geometry (formula path)
  (eikonal.math:formula-source-box (eikonal.math:formula-box formula) path))

(defun source-center (formula path)
  "The pixel center of PATH as (values x y), Y measured down from the formula top.

Y goes through the same source-box rectangle conversion as the editor's hit
test; computing the mirror by hand here once hid a y-sign bug that made clicks
land in the wrong cell."
  (multiple-value-bind (node x baseline) (source-geometry formula path)
    (multiple-value-bind (left top right bottom)
        (eikonal.math::formula-source-box-rect
         (eikonal.math:formula-box formula) node x baseline)
      (declare (ignore left right))
      (values (* *cell-scale* (+ x (/ (eikonal.math:formula-box-width node) 2)))
              (* *cell-scale* (/ (+ top bottom) 2))))))

(defun hit-at (formula path)
  (multiple-value-bind (x y) (source-center formula path)
    (eikonal.math:formula-path-at-position formula x y)))

(defparameter *cell-fraction*
  (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:var "c")) :scale *cell-scale*))

(multiple-value-bind (n0 x0 b0) (source-geometry *cell-fraction* '(0))
  (declare (ignore n0))
  (multiple-value-bind (n1 x1 b1) (source-geometry *cell-fraction* '(1))
    (declare (ignore n1))
    (check "分数分子盒在分母上方" (> b0 b1) (format nil "~a > ~a" b0 b1))
    (check "分数分子/分母左缘对齐" (= x0 x1) (format nil "~a vs ~a" x0 x1))))

(check "分子里的 a 命中 (0 0)" (equal (hit-at *cell-fraction* '(0 0)) '(0 0)))
(check "分子里的 b 命中 (0 1)，不是整块分子"
       (equal (hit-at *cell-fraction* '(0 1)) '(0 1)))
(check "分母命中 (1)" (equal (hit-at *cell-fraction* '(1)) '(1)))

(defparameter *cell-sup*
  (eikonal.math:make-math-formula (eikonal.math:sup (eikonal.math:var "a") 2) :scale *cell-scale*))
(multiple-value-bind (n0 x0 b0) (source-geometry *cell-sup* '(0))
  (declare (ignore n0))
  (multiple-value-bind (n1 x1 b1) (source-geometry *cell-sup* '(1))
    (declare (ignore n1))
    (check "上标盒在 base 右侧" (> x1 x0) (format nil "~a > ~a" x1 x0))
    (check "上标盒 baseline 更高" (> b1 b0) (format nil "~a > ~a" b1 b0))))
(check "上标脚本命中 (1)" (equal (hit-at *cell-sup* '(1)) '(1)))

(defparameter *cell-sub*
  (eikonal.math:make-math-formula (eikonal.math:sub (eikonal.math:var "a") (eikonal.math:var "i")) :scale *cell-scale*))
(multiple-value-bind (n0 x0 b0) (source-geometry *cell-sub* '(0))
  (declare (ignore n0))
  (multiple-value-bind (n1 x1 b1) (source-geometry *cell-sub* '(1))
    (declare (ignore n1))
    (check "下标盒在 base 右侧" (> x1 x0) (format nil "~a > ~a" x1 x0))
    (check "下标盒 baseline 更低" (< b1 b0) (format nil "~a < ~a" b1 b0))))
(check "下标脚本命中 (1)" (equal (hit-at *cell-sub* '(1)) '(1)))

(defparameter *cell-sqrt*
  (eikonal.math:make-math-formula (eikonal.math:radical (eikonal.math:var "x")) :scale *cell-scale*))
(multiple-value-bind (node x baseline) (source-geometry *cell-sqrt* '(0))
  (declare (ignore node baseline))
  (check "根号内容盒在根号右侧" (plusp x) (format nil "x=~a" x)))
(check "根号内容命中 (0)" (equal (hit-at *cell-sqrt* '(0)) '(0)))

(defparameter *cell-fence*
  (eikonal.math:make-math-formula (eikonal.math:fence :paren (eikonal.math:var "x")) :scale *cell-scale*))
(multiple-value-bind (node x baseline) (source-geometry *cell-fence* '(1))
  (declare (ignore node baseline))
  (check "fence 内容盒在左括号右侧" (plusp x) (format nil "x=~a" x)))
(check "fence 内容命中 (1)" (equal (hit-at *cell-fence* '(1)) '(1)))

(defparameter *cell-matrix*
  (eikonal.math:make-math-formula (eikonal.math:matrix (eikonal.math:row (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:row (eikonal.math:var "c") (eikonal.math:var "d")))
                                  :scale *cell-scale*))
(multiple-value-bind (n00 x00 b00) (source-geometry *cell-matrix* '(0 0))
  (declare (ignore n00))
  (multiple-value-bind (n01 x01 b01) (source-geometry *cell-matrix* '(0 1))
    (declare (ignore n01))
    (check "矩阵同一行的单元格横向递增" (< x00 x01) (format nil "~a < ~a" x00 x01))
    (check "矩阵同一行的单元格同一 baseline" (= b00 b01))))
(multiple-value-bind (n00 x00 b00) (source-geometry *cell-matrix* '(0 0))
  (declare (ignore n00 x00))
  (multiple-value-bind (n10 x10 b10) (source-geometry *cell-matrix* '(1 0))
    (declare (ignore n10 x10))
    (check "矩阵第 0 行在第 1 行上方" (> b00 b10) (format nil "~a > ~a" b00 b10))))
(check "矩阵 (0 0) 命中 (0 0)" (equal (hit-at *cell-matrix* '(0 0)) '(0 0)))
(check "矩阵 (1 1) 命中 (1 1)" (equal (hit-at *cell-matrix* '(1 1)) '(1 1)))

(defparameter *cell-list*
  (eikonal.math:make-math-formula (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:var "b")) :scale *cell-scale*))
(check "list 第二项命中 (1)" (equal (hit-at *cell-list* '(1)) '(1)))

(defparameter *cell-untagged*
  (eikonal.math:make-math-formula (eikonal.math:operator "sin" (eikonal.math:var "x")) :scale *cell-scale*))
(check "命名算符字形是算符格（MC2 P2）"
       (equal (eikonal.math:formula-path-at-position *cell-untagged* 5 10) '(0)))
(check "公式外部的点回落到根"
       (null (eikonal.math:formula-path-at-position *cell-fraction* -10 10)))

;;; ---------------------------------------------------------------------------
;;; 6. object edit：simple-document 的通用 undo/redo
;;; ---------------------------------------------------------------------------
;;; 缓冲区那条路由 document-adapter 单独分派；这里验 document 协议本身也能
;;; 走同一套 revert/redo 闭包。

(let* ((state (list :before))
       (document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "x")))))
  (eikonal.document:with-document-transaction (document)
    (eikonal.document:note-document-object-edit
     document
     (lambda () (setf (first state) :before))
     (lambda () (setf (first state) :after)))
    (setf (first state) :after))
  (check "object edit 进 simple-document 事务" (eq (first state) :after))
  (eikonal.document:document-undo document)
  (check "simple-document undo 调 revert 闭包" (eq (first state) :before))
  (eikonal.document:document-redo document)
  (check "simple-document redo 调 redo 闭包" (eq (first state) :after)))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
