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

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
