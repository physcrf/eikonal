;;; 审计：公式像素命中与结构编辑状态。
;;;
;;; P1 之后结构编辑状态属于 view state，不再挂在公式对象上。这里验的是：
;;;   * 版式盒 → 点击像素 → 子式路径（分数、上下标、根号、矩阵、fence）；
;;;   * 同一个公式在两个 view state 里各有自己的焦点/键入/撤销；
;;;   * 结构光标只由“这个 view state 指向这个公式”决定，预览/帮助没有状态就不画；
;;;   * 直接键入、退格、undo/redo 与结构命令仍然工作。
;;;
;;;   sbcl --non-interactive --load check-formula-click.lisp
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



(defparameter *cell-scale* 2/65536)

(defun source-geometry (formula path)
  (eikonal.math:formula-source-box (eikonal.math:formula-box formula) path))

(defun source-center (formula path)
  "The pixel center of PATH as (values x y), Y measured down from the formula top.

Use the same y-up -> y-down conversion as the editor's source-box rectangle;
doing it by hand here once mirrored a fraction's numerator and denominator and
let a click test pass while the actual hit test was wrong."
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

(defparameter *fraction*
  (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:var "c")) :scale *cell-scale*))

(multiple-value-bind (n0 x0 b0) (source-geometry *fraction* '(0))
  (declare (ignore n0))
  (multiple-value-bind (n1 x1 b1) (source-geometry *fraction* '(1))
    (declare (ignore n1))
    (check "分数分子盒在分母上方" (> b0 b1) (format nil "~a > ~a" b0 b1))
    (check "分数分子/分母左缘对齐" (= x0 x1) (format nil "~a vs ~a" x0 x1))))

(check "分子里的 a 命中 (0 0)" (equal (hit-at *fraction* '(0 0)) '(0 0)))
(check "分子里的 b 命中 (0 1)，不是整块分子"
       (equal (hit-at *fraction* '(0 1)) '(0 1)))
(check "分母命中 (1)" (equal (hit-at *fraction* '(1)) '(1)))

(defparameter *sup* (eikonal.math:make-math-formula (eikonal.math:sup (eikonal.math:var "a") 2) :scale *cell-scale*))
(multiple-value-bind (n0 x0 b0) (source-geometry *sup* '(0))
  (declare (ignore n0))
  (multiple-value-bind (n1 x1 b1) (source-geometry *sup* '(1))
    (declare (ignore n1))
    (check "上标盒在 base 右侧" (> x1 x0) (format nil "~a > ~a" x1 x0))
    (check "上标盒 baseline 更高" (> b1 b0) (format nil "~a > ~a" b1 b0))))
(check "上标脚本命中 (1)" (equal (hit-at *sup* '(1)) '(1)))

(defparameter *matrix*
  (eikonal.math:make-math-formula (eikonal.math:matrix (eikonal.math:row (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:row (eikonal.math:var "c") (eikonal.math:var "d")))
                                  :scale *cell-scale*))
(multiple-value-bind (n00 x00 b00) (source-geometry *matrix* '(0 0))
  (declare (ignore n00))
  (multiple-value-bind (n01 x01 b01) (source-geometry *matrix* '(0 1))
    (declare (ignore n01))
    (check "矩阵同一行的单元格横向递增" (< x00 x01) (format nil "~a < ~a" x00 x01))
    (check "矩阵同一行的单元格同一 baseline" (= b00 b01))))
(check "矩阵 (0 0) 命中 (0 0)" (equal (hit-at *matrix* '(0 0)) '(0 0)))
(check "矩阵 (1 1) 命中 (1 1)" (equal (hit-at *matrix* '(1 1)) '(1 1)))

(defparameter *fence*
  (eikonal.math:make-math-formula (eikonal.math:fence :paren (eikonal.math:var "x")) :scale *cell-scale*))
(multiple-value-bind (node x baseline) (source-geometry *fence* '(1))
  (declare (ignore node baseline))
  (check "fence 内容盒在左括号右侧" (plusp x) (format nil "x=~a" x)))
(check "fence 内容命中 (1)" (equal (hit-at *fence* '(1)) '(1)))

(defparameter *function-form*
  (eikonal.math:make-math-formula (eikonal.math:application "sin" (eikonal.math:seq (eikonal.math:var "x") #\= 1)) :scale *cell-scale*))
(multiple-value-bind (node x baseline)
    (source-geometry *function-form* '(0 0))
  (declare (ignore x baseline))
  (check "函数参数里的 x 有源盒" (not (null node))))
(multiple-value-bind (node x baseline)
    (source-geometry *function-form* '(0 1))
  (declare (ignore x baseline))
  (check "函数参数里的 1 有源盒" (not (null node))))
(check "函数参数里的 x 能被点中"
       (equal (hit-at *function-form* '(0 0)) '(0 0)))
(check "函数参数里的 1 能被点中"
       (equal (hit-at *function-form* '(0 1)) '(0 1)))

(defparameter *untagged*
  (eikonal.math:make-math-formula (eikonal.math:operator "sin" (eikonal.math:var "x")) :scale *cell-scale*))
(check "命名算符字形是算符格（MC2 P2）"
       (equal (eikonal.math:formula-path-at-position *untagged* 5 10) '(0)))
(check "公式外部的点回落到根"
       (null (eikonal.math:formula-path-at-position *fraction* -10 10)))

;;; ---------------------------------------------------------------------------
;;; 两个 view state：焦点、键入、撤销互不影响
;;; ---------------------------------------------------------------------------

(defparameter *view-a* (eikonal.editor.api:make-view-state))
(defparameter *view-b* (eikonal.editor.api:make-view-state))
(defparameter *state-a* (eikonal.math:ensure-formula-edit-state *view-a*))
(defparameter *state-b* (eikonal.math:ensure-formula-edit-state *view-b*))

(defparameter *formula-a* (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:var "c"))))
(defparameter *formula-b* (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:var "c"))))

(eikonal.math:formula-editor-focus *state-a* *formula-a* '(0 1))
(eikonal.math:formula-editor-focus *state-b* *formula-b* '(1))

(check "A 窗焦点 (0 1)" (equal (eikonal.math:formula-editor-path *state-a*) '(0 1)))
(check "B 窗焦点 (1)" (equal (eikonal.math:formula-editor-path *state-b*) '(1)))

(eikonal.math:formula-editor-type-character *state-a* #\z)
(check "A 窗键入 b→z" (equal (eikonal.math:formula-expression *formula-a*)
                              '(frac (+ a z) c)))
(check "B 窗公式不变" (equal (eikonal.math:formula-expression *formula-b*)
                              '(frac (+ a b) c)))
(check "B 窗结构光标不落在 A 的公式上"
       (not (eikonal.math:formula-editor-visible-p *state-b* *formula-a*)))
;; visible-p 要求 view 的 document caret 带 INTERNAL（光标确实在公式里）；
;; 这个审计没有文档，手动放一个带 INTERNAL 的 caret 代表“光标在公式内”。
(setf (eikonal.editor.api:view-state-caret *view-a*)
      (eikonal.editor.api:make-document-position 0 0 #(1 0 0)))
(check "A 窗结构光标可见"
       (eikonal.math:formula-editor-visible-p *state-a* *formula-a*))

(eikonal.math:formula-editor-type-character *state-a* #\y)
(check "A 窗继续键入成标识符 zy（MI1）"
       (equal (eikonal.math:formula-expression *formula-a*)
              '(frac (+ a zy) c)))
(eikonal.math:formula-editor-backspace *state-a*)
(check "A 窗退格缩回 z"
       (equal (eikonal.math:formula-expression *formula-a*)
              '(frac (+ a z) c)))
(eikonal.math:formula-editor-undo *state-a*)
(check "A 窗本地 undo 先回到退格前的 zy（MI1）"
       (equal (eikonal.math:formula-expression *formula-a*)
              '(frac (+ a zy) c)))
(eikonal.math:formula-editor-undo *state-a*)
(check "A 窗再 undo 回到 b"
       (equal (eikonal.math:formula-expression *formula-a*)
              '(frac (+ a b) c)))
(check "B 窗的撤销栈仍为空"
       (null (eikonal.math:formula-edit-state-undo-stack *state-b*)))

(eikonal.math:formula-editor-focus *state-b* *formula-b* '(0 0))
(eikonal.math:formula-editor-type-character *state-b* #\a)
(eikonal.math:formula-editor-type-character *state-b* #\+)
(eikonal.math:formula-editor-type-character *state-b* #\b)
(check "B 窗直接敲 a+b 长成加法结构"
       (equal (eikonal.math:formula-expression *formula-b*)
              '(frac (+ (+ a b) b) c)))
(eikonal.math:formula-editor-undo *state-b*)
(check "B 窗本地 undo 一次撤掉整段 a+b"
       (equal (eikonal.math:formula-expression *formula-b*)
              '(frac (+ a b) c)))

(eikonal.math:formula-editor-deactivate *state-b*)
(check "关掉 B 窗后 B 不再指向公式"
       (null (eikonal.math:formula-edit-state-formula *state-b*)))
(check "关掉 B 窗不影响 A 窗"
       (eq (eikonal.math:formula-edit-state-formula *state-a*) *formula-a*))

;;; ---------------------------------------------------------------------------
;;; 结构命令仍然工作（换一个干净的 state）
;;; ---------------------------------------------------------------------------

(defparameter *view-c* (eikonal.editor.api:make-view-state))
(defparameter *state-c* (eikonal.math:ensure-formula-edit-state *view-c*))
(defparameter *formula-c* (eikonal.math:make-math-formula (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:var "c"))))

(eikonal.math:formula-editor-focus *state-c* *formula-c* '(0))
(eikonal.math:formula-editor-insert *state-c* 'b)
(check "insert 在焦点后插入兄弟"
       (and (equal (eikonal.math:formula-expression *formula-c*) '(list a b c))
            (equal (eikonal.math:formula-editor-path *state-c*) '(1))))
(eikonal.math:formula-editor-delete *state-c*)
(check "delete 删除焦点并回到父路径"
       (and (equal (eikonal.math:formula-expression *formula-c*) '(list a c))
            (null (eikonal.math:formula-editor-path *state-c*))))

(defparameter *formula-d* (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:var "c"))))
(eikonal.math:formula-editor-focus *state-c* *formula-d* '(0 1))
(eikonal.math:formula-editor-wrap *state-c* :sup '2)
(check "wrap :sup 包住当前子式"
       (and (equal (eikonal.math:formula-expression *formula-d*)
                   '(frac (+ a (sup b 2)) c))
            (equal (eikonal.math:formula-editor-path *state-c*) '(0 1 1))))

;;; ---------------------------------------------------------------------------
;;; object edit 进 simple-document 事务
;;; ---------------------------------------------------------------------------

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

;;; ---------------------------------------------------------------------------
;;; 源码标注覆盖：重音/二项式/over/under/大运算符/颜色样式
;;; ---------------------------------------------------------------------------

(dolist (case (list (cons (eikonal.math:accent :hat (eikonal.math:var "x")) '(1))
                    (cons (eikonal.math:binom #\a #\b) '(0))
                    (cons (eikonal.math:overline #\x) '(0))
                    (cons (eikonal.math:underline #\x) '(0))
                    (cons (eikonal.math:seq (eikonal.math:big :sum #\i #\n) #\x) '(3))
                    (cons (eikonal.math:color :red #\x) '(1))
                    (cons (eikonal.math:style :text #\x) '(1))
                    (cons (eikonal.math:neg #\x) '(0))))
  (let* ((expression (car case))
         (path (cdr case))
         (formula (eikonal.math:make-math-formula expression :scale *cell-scale*)))
    (check (format nil "~s 的 ~s 可被点中" expression path)
           (equal (hit-at formula path) path))))

(report-audit :label "检查")
(finish-output)
