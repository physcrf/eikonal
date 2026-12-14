;;; 审计：MC1 公式语义节点与构造器。
;;;
;;;   sbcl --non-interactive --load check-math-nodes.lisp
;;;
;;; 盯的是节点层本身（不是排版几何）：
;;;   * 构造器返回节点，NODE->FORM 是可执行的构造器调用；
;;;   * BIG 是算符原子（没有 body），上下限经 SUB/SUP 归一化；
;;;   * 旧 quoted-list 视图仍能给出旧路径编号（BIG body 并回参数 3…）；
;;;   * 页面白名单登记了构造器，provider 是 eikonal.math；
;;;   * 保存 -> 重开（eval 构造器形式）后节点语义相等。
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

(defun node-equal-p (a b)
  (eikonal.math:node-equal a b))

(defun formula-of (node)
  (eikonal.math:make-math-formula node :scale 2/65536))

;;; ---------------------------------------------------------------------------
;;; 1. 构造器与写回
;;; ---------------------------------------------------------------------------

(let* ((node (eikonal.math:seq
              (eikonal.math:big :int 0 'beta)
              (eikonal.math:text "d")
              (eikonal.math:var "tau")))
       (form (eikonal.math:node->form node)))
  (check "seq/big/text/var 构造器把值包成节点"
         (every #'eikonal.math:formula-tree-p
                (eikonal.math:node-arguments node)))
  (check "NODE->FORM 输出构造器调用（可执行）"
         (and (consp form)
              (eq (first form) 'eikonal.math:seq))
         (format nil "~s" form))
  (check "写回形式 eval 回来后语义相等"
         (node-equal-p node (eval form)))
  (check "公式对象保存节点真相"
         (node-equal-p node (eikonal.math:formula-node (formula-of node)))))

(check "变量 canonical 写回是 #\\a（方言 2026-12-04：单字符变量写字符）"
       (equal (eikonal.math:node->form (eikonal.math:var "a"))
              #\a))

(check "数字写回是字面量"
       (eql (eikonal.math:node->form (eikonal.math:num 3/4)) 3/4))

;;; ---------------------------------------------------------------------------
;;; 2. BIG：算符原子 + SUB/SUP 归一化
;;; ---------------------------------------------------------------------------

(let* ((big (eikonal.math:big :int 0 'beta))
       (arguments (eikonal.math:node-arguments big)))
  (check "BIG 没有 body 槽（参数只有 name/sub/sup）"
         (= (length arguments) 3)
         (format nil "~s" arguments))
  (check "BIG 的上下限是节点"
         (and (eikonal.math:formula-tree-p (second arguments))
              (eikonal.math:formula-tree-p (third arguments)))))

(let* ((base (eikonal.math:big #\∫))
       (with-sub (eikonal.math:sub base 0))
       (with-both (eikonal.math:sup with-sub 'beta)))
  (check "SUB 归一化到 BIG 的 sub 槽"
         (equal (eikonal.math:node->form with-sub)
                '(eikonal.math:big #\∫ 0)))
  (check "SUP 归一化到 BIG 的 sup 槽（顺序无关）"
         (equal (eikonal.math:node->form with-both)
                '(eikonal.math:big #\∫ 0 #\β)))
  (check "同一槽重复给报错"
         (handler-case
             (progn (eikonal.math:sub with-sub 1) nil)
           (error () t))))

(check "普通 base 上的 SUB 是上下标节点"
       (let ((node (eikonal.math:sub (eikonal.math:var "x") 2)))
         (and (typep node 'eikonal.math::math-subscript)
              (equal (eikonal.math:node->form node)
                     '(eikonal.math:sub #\x 2)))))

(check "BIG 后面的兄弟在旧视图里并回 body 参数"
       (let* ((node (eikonal.math:seq
                     (eikonal.math:big :int 0 'beta)
                     (eikonal.math:text "d")
                     (eikonal.math:var "tau")))
              (view (eikonal.math:node->expression node)))
         (and (equal (first view) 'list)
              (equal (second view)
                     '(big int 0 beta (text "d") tau))
              ;; 根上的视图不再多包一层 LIST（旧引擎的 body 路径是 3）。
              (equal (eikonal.math:formula-expression (formula-of node))
                     '(big int 0 beta (text "d") tau)))))

;;; ---------------------------------------------------------------------------
;;; 3. 页面白名单
;;; ---------------------------------------------------------------------------

(dolist (name '("SEQ" "BIG" "SUB" "SUP" "TEXT" "FENCE" "ACCENT" "OP" "LIM" "APP"
                "DELIM" "FRAC" "RADICAL" "PLUS" "TIMES"))
  (check (format nil "构造器 ~a 登记为页面操作符" name)
         (let ((symbol (find-symbol name :eikonal.math)))
           (and symbol
                (eikonal.page:page-operator-p symbol)
                (string-equal
                 (eikonal.page:page-operator-provider symbol)
                 "eikonal.math")))))

;;; ---------------------------------------------------------------------------
;;; 4. 旧页面读入 / 写回
;;; ---------------------------------------------------------------------------

(let ((formula (eikonal.math:make-math-formula
                (eikonal.math:seq (eikonal.math:var "x") #\= (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:radical 2)))) ))
  (check "旧 quoted list 读入后视图是平坦序列（关系不再是节点）"
         (equal (eikonal.math:formula-expression formula)
                '(list x = (frac (+ a b) (sqrt 2)))))
  (check "旧 quoted list 的节点写回是新构造器形式"
         (let ((form (eikonal.math:node->form
                      (eikonal.math:formula-node formula))))
           (and (string= "SEQ" (symbol-name (first form)))
                (search "RADICAL" (format nil "~s" form))))))

;;; ---------------------------------------------------------------------------
;;; 5. 语义相等
;;; ---------------------------------------------------------------------------

(check "同一棵树语义相等"
       (node-equal-p (eikonal.math:fence
                      :bracket
                      (eikonal.math:seq (eikonal.math:var "a")
                                        (eikonal.math:plus 'b 'c)))
                     (eikonal.math:fence
                      :bracket
                      (eikonal.math:seq (eikonal.math:var "a")
                                        (eikonal.math:plus 'b 'c)))))

(check "不同结构不相等"
       (not (node-equal-p (eikonal.math:frac 'a 'b)
                          (eikonal.math:seq 'a #\/ 'b))))


;;; ---------------------------------------------------------------------------
;;; 5b. 高方括号走 cmex 变体链，不退回 ASCII 数字
;;; ---------------------------------------------------------------------------

(let* ((node (eikonal.math:delim "|" (eikonal.math:var "a") "rangle"))
       (dump (eikonal.math.typesetting:render-to-string
              (eikonal.math::math-formula-box node))))
  (check "bra/ket 的 | 和 rangle 有 cmsy 度量，不退成 ASCII h/i"
         (and (search "CHAR #\\∣" dump)
              (search "CHAR #\\⟩" dump)
              (not (search "CHAR #\\h" dump))
              (not (search "CHAR #\\i" dump)))
         (format nil "~a" dump)))

(let* ((node (eikonal.math:fence
              :bracket
              (eikonal.math:seq (eikonal.math:accent :bar 'a)
                                (eikonal.math:text ",")
                                'a)))
       (dump (eikonal.math.typesetting:render-to-string
              (eikonal.math::math-formula-box node))))
  (check "高方括号仍是括号，不画成数字 2/3"
         (and (search "CHAR #\\[" dump)
              (not (search "CHAR #\\2" dump)))
         (format nil "~a" dump)))

;;; ---------------------------------------------------------------------------
;;; 5.5. AT1.2：ARRAY* 的属性槽与写回
;;; ---------------------------------------------------------------------------

(let* ((node (eikonal.math:array* '(:left :center)
                                  (list (eikonal.math:row (eikonal.math:var "a")
                                                          (eikonal.math:var "b")))
                                  :rules '(:top :bottom)
                                  :colsep 1.0 :rowsep 0.25 :cell-style :inline))
       (form (eikonal.math:node->form node)))
  (check "ARRAY* 写回 head 是 ARRAY*"
         (eq (first form) 'eikonal.math:array*)
         (format nil "~s" (first form)))
  (check "ARRAY* 写回 eval 回来后语义相等"
         (node-equal-p node (eval form))
         (format nil "~s" form))
  (check "ARRAY* 属性完整写在 plist 里"
         (equal (eikonal.math::math-array-attributes node)
                '(:rules (:top :bottom) :colsep 1.0 :rowsep 0.25
                  :cell-style :inline))
         (format nil "~s" (eikonal.math::math-array-attributes node)))
  (check "NODE-FROM-ARGUMENTS 保留 ARRAY* 属性"
         (equal (eikonal.math::math-array-attributes
                 (eikonal.math::node-from-arguments
                  node (eikonal.math:node-arguments node)))
                (eikonal.math::math-array-attributes node))))

(let* ((node (eikonal.math:array-form '(:left)
                                      (eikonal.math:row (eikonal.math:var "a"))))
       (form (eikonal.math:node->form node)))
  (check "旧 ARRAY-FORM 没有属性、写回仍是 ARRAY-FORM"
         (and (null (eikonal.math::math-array-attributes node))
              (eq (first form) 'eikonal.math:array-form))
         (format nil "~s" form)))

;;; AT1.4：列跨度格
(let* ((cell (eikonal.math:grid-cell (eikonal.math:var "a") :col-span 2))
       (form (eikonal.math:node->form cell)))
  (check "GRID-CELL 写回保留跨度且可 eval 回同一节点"
         (and (eq (first form) 'eikonal.math:grid-cell)
              (node-equal-p cell (eval form)))
         (format nil "~s" form))
  (check "GRID-CELL 的跨度默认 :row-span 1"
         (equal (eikonal.math::math-grid-cell-span cell)
                '(:col-span 2 :row-span 1))
         (format nil "~s" (eikonal.math::math-grid-cell-span cell))))
(let* ((cell (eikonal.math:grid-cell (eikonal.math:var "a") :col-span 2))
       (array (eikonal.math:array-form
               '(:left :center)
               (eikonal.math:row cell)
               (eikonal.math:row (eikonal.math:var "b")
                                 (eikonal.math:var "c"))))
       (view (eikonal.math:formula-expression
              (eikonal.math:make-math-formula array))))
  (check "含 GRID-CELL 的阵列旧视图可派生（编辑面不因跨度断掉）"
         (equal view
                '(array (:left :center)
                        (row (grid-cell a :col-span 2 :row-span 1))
                        (row b c)))
         (format nil "~s" view)))

;;; ---------------------------------------------------------------------------
;;; 6. 公开 API 只收节点；旧 list 直接拒绝
;;; ---------------------------------------------------------------------------

(check "生产默认拒绝 quoted-list 公式"
       (let ((*features* (remove :eikonal-test *features*)))
         (handler-case (progn (eikonal.math:make-math-formula (list 'seq 'x '= 1)) nil)
           (error () t))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
