;;; P3 结构编辑模型审计：路径定位、导航、替换/插入/删除，以及公式对象上的焦点状态。
;;;
;;;   sbcl --non-interactive --load check-formula-structure.lisp
;;;
;;; 这里不打开窗口，也不拉动钳；只验证公式表达式的树模型和 formula 对象状态。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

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

(defparameter *source-formula* (eikonal.math:make-math-formula '(frac (+ a b) c)))
(defparameter *nested-fraction*
  (eikonal.math:make-math-formula '(frac (frac a b) c)))
(defun source-box-p (expression path)
  (multiple-value-bind (box x y)
      (eikonal.math::formula-source-box
       (eikonal.math:formula-box (eikonal.math:make-math-formula expression))
       path)
    (declare (ignore x y))
    (not (null box))))

(check "上标 base/script 有源盒"
       (and (source-box-p '(sup a b) '(0))
            (source-box-p '(sup a b) '(1))))
(check "下标 base/script 有源盒"
       (and (source-box-p '(sub a i) '(0))
            (source-box-p '(sub a i) '(1))))
(check "根号内容有源盒"
       (source-box-p '(sqrt x) '(0)))
(check "list 参数有源盒"
       (and (source-box-p '(list a b) '(0))
            (source-box-p '(list a b) '(1))))
(check "矩阵单元格有源盒"
       (and (source-box-p '(matrix (row a b) (row c d)) '(0 0))
            (source-box-p '(matrix (row a b) (row c d)) '(1 1))))

(check "fence 内容有源盒"
       (source-box-p '(fence :paren x) '(1)))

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

(defparameter *formula* (eikonal.math:make-math-formula '(frac (+ a b) c)))

(check "公式初始没有结构焦点"
       (not (eikonal.math:formula-editor-active-p *formula*)))

(eikonal.math:formula-editor-focus *formula* '(0))
(check "进入焦点后 active 为真"
       (eikonal.math:formula-editor-active-p *formula*))
(check "焦点在分子"
       (equal (eikonal.math:formula-editor-current *formula*) '(+ a b)))

;; 结构光标的 active 状态在 formula 对象上，但**能不能画**取决于当前视图的 point：
;; 同一个对象被预览/帮助/另一个标签页画到时不能各亮一根。
(let* ((buffer (eikonal.base:make-empty-standard-buffer))
       (cursor (eikonal.text.editing:point buffer)))
  (eikonal.cluffer:insert-item cursor *formula*)
  (eikonal.cluffer:insert-item cursor #\x)
  (setf (eikonal.cluffer:cursor-position cursor) 0)
  (check "公式在 point 上时结构光标可见"
         (eikonal.math::formula-editor-visible-p *formula* buffer))
  (setf (eikonal.cluffer:cursor-position cursor) 2)
  (check "point 离开公式后结构光标失效"
         (not (eikonal.math::formula-editor-visible-p *formula* buffer)))
  ;; 点击公式聚焦时故意不移动文本光标：结构编辑器记住的目标也要能画。
  (let ((eikonal.math::*active-structure-formula* *formula*)
        (eikonal.math::*active-structure-buffer* buffer))
    (check "点击聚焦后 point 不在公式上仍显示结构光标"
           (eikonal.math::formula-editor-visible-p *formula* buffer))))

(eikonal.math:formula-editor-focus *formula* nil)
(eikonal.math:formula-editor-focus-first *formula*)
(check "first 进入第一个参数"
       (equal (eikonal.math:formula-editor-path *formula*) '(0)))

(eikonal.math:formula-editor-focus-child *formula* 1)
(check "child 进入参数 1"
       (equal (eikonal.math:formula-editor-path *formula*) '(0 1)))

(eikonal.math:formula-editor-focus-previous *formula*)
(check "previous 回到同一个父下的参数 0"
       (equal (eikonal.math:formula-editor-path *formula*) '(0 0)))

(eikonal.math:formula-editor-focus-parent *formula*)
(eikonal.math:formula-editor-focus-parent *formula*)
(check "parent 两次回到根"
       (equal (eikonal.math:formula-editor-path *formula*) nil))

(eikonal.math:formula-editor-focus *formula* '(0))
(let ((old-width (eikonal.math:formula-size *formula*)))
  (eikonal.math:formula-editor-replace *formula* '(sqrt a))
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
       (plusp (eikonal.math:formula-size (eikonal.math:make-math-formula '(empty)))))
(defparameter *wrap-formula* (eikonal.math:make-math-formula '(frac (+ a b) c)))
(eikonal.math:formula-editor-focus *wrap-formula* '(0 1))
(eikonal.math:formula-editor-wrap *wrap-formula* :sup '2)
(check "wrap :sup 包住当前子式"
       (and (equal (eikonal.math:formula-expression *wrap-formula*)
                   '(frac (+ a (sup b 2)) c))
            (equal (eikonal.math:formula-editor-path *wrap-formula*) '(0 1 1))))

(eikonal.math:formula-editor-focus *wrap-formula* '(0 1))
(eikonal.math:formula-editor-wrap *wrap-formula* :frac 'x)
(check "wrap :frac 继续包住同一个路径"
       (equal (eikonal.math:formula-expression *wrap-formula*)
              '(frac (+ a (frac (sup b 2) x)) c)))

(eikonal.math:formula-editor-focus *wrap-formula* '(0 1))
(eikonal.math:formula-editor-wrap *wrap-formula* :sqrt)
(check "wrap :sqrt"
       (equal (eikonal.math:formula-expression *wrap-formula*)
              '(frac (+ a (sqrt (frac (sup b 2) x))) c)))

(defparameter *slot-formula* (eikonal.math:make-math-formula '(frac a b)))
(eikonal.math:formula-editor-focus *slot-formula* '(1))
(eikonal.math:formula-editor-wrap *slot-formula* :sup)
(check "wrap 无参数生成空槽并聚焦脚本"
       (and (equal (eikonal.math:formula-expression *slot-formula*)
                   '(frac a (sup b (empty))))
            (equal (eikonal.math:formula-editor-path *slot-formula*) '(1 1))))

(defparameter *type-formula* (eikonal.math:make-math-formula '(list a c)))
(eikonal.math:formula-editor-focus *type-formula* '(0))
(eikonal.math:formula-editor-type *type-formula* "hello")
(check "type 多字符变成 text"
       (equal (eikonal.math:formula-editor-current *type-formula*)
              (list 'text "hello")))
(eikonal.math:formula-editor-type *type-formula* "42")
(check "type 数字变成数字"
       (eql (eikonal.math:formula-editor-current *type-formula*) 42))
(eikonal.math:formula-editor-type *type-formula* "z")
(check "type 单字母变成变量"
       (eq (eikonal.math:formula-editor-current *type-formula*) 'z))

(defparameter *list-formula* (eikonal.math:make-math-formula '(list a c)))
(eikonal.math:formula-editor-focus *list-formula* '(0))
(eikonal.math:formula-editor-insert *list-formula* 'b)
(check "insert 在焦点后插入兄弟"
       (and (equal (eikonal.math:formula-expression *list-formula*)
                   '(list a b c))
            (equal (eikonal.math:formula-editor-path *list-formula*) '(1))))

(eikonal.math:formula-editor-delete *list-formula*)
(check "delete 删除焦点并回到父路径"
       (and (equal (eikonal.math:formula-expression *list-formula*)
                   '(list a c))
            (equal (eikonal.math:formula-editor-path *list-formula*) nil)))

(eikonal.math:formula-editor-deactivate *formula*)
(check "退出后 active 为假、路径清空"
       (and (not (eikonal.math:formula-editor-active-p *formula*))
            (null (eikonal.math:formula-editor-path *formula*))))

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
  "The pixel center of PATH as (values x y), Y measured down from the formula top."
  (multiple-value-bind (node x baseline) (source-geometry formula path)
    (values (* *cell-scale* (+ x (/ (eikonal.math:formula-box-width node) 2)))
            (- (* *cell-scale* (eikonal.typesetting:n-height
                                (eikonal.math:formula-box formula)))
               (* *cell-scale*
                  (+ baseline
                     (/ (- (eikonal.math:formula-box-depth node)
                           (eikonal.math:formula-box-height node))
                        2)))))))

(defun hit-at (formula path)
  (multiple-value-bind (x y) (source-center formula path)
    (eikonal.math:formula-path-at-position formula x y)))

(defparameter *cell-fraction*
  (eikonal.math:make-math-formula '(frac (+ a b) c) :scale *cell-scale*))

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
  (eikonal.math:make-math-formula '(sup a 2) :scale *cell-scale*))
(multiple-value-bind (n0 x0 b0) (source-geometry *cell-sup* '(0))
  (declare (ignore n0))
  (multiple-value-bind (n1 x1 b1) (source-geometry *cell-sup* '(1))
    (declare (ignore n1))
    (check "上标盒在 base 右侧" (> x1 x0) (format nil "~a > ~a" x1 x0))
    (check "上标盒 baseline 更高" (> b1 b0) (format nil "~a > ~a" b1 b0))))
(check "上标脚本命中 (1)" (equal (hit-at *cell-sup* '(1)) '(1)))

(defparameter *cell-sub*
  (eikonal.math:make-math-formula '(sub a i) :scale *cell-scale*))
(multiple-value-bind (n0 x0 b0) (source-geometry *cell-sub* '(0))
  (declare (ignore n0))
  (multiple-value-bind (n1 x1 b1) (source-geometry *cell-sub* '(1))
    (declare (ignore n1))
    (check "下标盒在 base 右侧" (> x1 x0) (format nil "~a > ~a" x1 x0))
    (check "下标盒 baseline 更低" (< b1 b0) (format nil "~a < ~a" b1 b0))))
(check "下标脚本命中 (1)" (equal (hit-at *cell-sub* '(1)) '(1)))

(defparameter *cell-sqrt*
  (eikonal.math:make-math-formula '(sqrt x) :scale *cell-scale*))
(multiple-value-bind (node x baseline) (source-geometry *cell-sqrt* '(0))
  (declare (ignore node baseline))
  (check "根号内容盒在根号右侧" (plusp x) (format nil "x=~a" x)))
(check "根号内容命中 (0)" (equal (hit-at *cell-sqrt* '(0)) '(0)))

(defparameter *cell-fence*
  (eikonal.math:make-math-formula '(fence :paren x) :scale *cell-scale*))
(multiple-value-bind (node x baseline) (source-geometry *cell-fence* '(1))
  (declare (ignore node baseline))
  (check "fence 内容盒在左括号右侧" (plusp x) (format nil "x=~a" x)))
(check "fence 内容命中 (1)" (equal (hit-at *cell-fence* '(1)) '(1)))

(defparameter *cell-matrix*
  (eikonal.math:make-math-formula '(matrix (row a b) (row c d))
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
  (eikonal.math:make-math-formula '(list a b) :scale *cell-scale*))
(check "list 第二项命中 (1)" (equal (hit-at *cell-list* '(1)) '(1)))

(defparameter *cell-untagged*
  (eikonal.math:make-math-formula '(operator "sin" x) :scale *cell-scale*))
(check "没有源盒的结构回落到根"
       (null (eikonal.math:formula-path-at-position *cell-untagged* 5 10)))
(check "公式外部的点回落到根"
       (null (eikonal.math:formula-path-at-position *cell-fraction* -10 10)))

;;; ---------------------------------------------------------------------------
;;; 5. 直接键入的简单中缀：字符流 -> 表达式
;;; ---------------------------------------------------------------------------

(defparameter *typed-package* (find-package :cl-user))
(defun typed (string)
  (eikonal.math::formula-parse-typed-string string *typed-package*))

(check "a+b 解析成加法" (equal (typed "a+b") '(+ a b)) (format nil "~s" (typed "a+b")))
(check "乘除优先级：a+b*c"
       (equal (typed "a+b*c") '(+ a (* b c)))
       (format nil "~s" (typed "a+b*c")))
(check "x^2 解析成上标" (equal (typed "x^2") '(sup x 2)) (format nil "~s" (typed "x^2")))
(check "x_1 解析成下标" (equal (typed "x_1") '(sub x 1)) (format nil "~s" (typed "x_1")))
(check "a/b 解析成分数" (equal (typed "a/b") '(frac a b)) (format nil "~s" (typed "a/b")))
(check "括号解析成 fence"
       (equal (typed "(a+b)") '(fence :paren (+ a b)))
       (format nil "~s" (typed "(a+b)")))
(check "多字母名字是 text" (equal (typed "sin") '(text "sin")) (format nil "~s" (typed "sin")))
(check "不完整的 a+ 不解析" (null (typed "a+")) (format nil "~s" (typed "a+")))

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
