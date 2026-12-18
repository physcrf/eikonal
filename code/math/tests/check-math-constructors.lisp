;;; 审计：MC1 公式节点/构造器/写回的完整性。
;;;
;;;   sbcl --non-interactive --load check-math-constructors.lisp
;;;
;;; 盯的是“新增节点必须同时有排版与写回”这条规则（MC1 §6/§9）：
;;;   * 每个 FORMULA-TREE 具体类都有 TYPESET-NODE 与 NODE->FORM 方法；
;;;   * 公开构造器都登记成了页面操作符，provider 是 eikonal.math；
;;;   * NODE->FORM 输出的 head 是可执行的页面操作符；
;;;   * MAKE-MATH-FORMULA 的真相是节点，不是 quoted list；
;;;   * 测试用的 quoted-list 构造器默认不在镜像里（按需加载）。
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

;;; ---------------------------------------------------------------------------
;;; 1. 所有具体节点类都覆盖两条路径
;;; ---------------------------------------------------------------------------

(defun concrete-node-classes ()
  "FORMULA-TREE 下所有可实例化的类（排除 FORMULA-TREE 与 MATH-NODE 基类）。"
  (let ((result '()))
    (labels ((walk (class)
               (dolist (sub (sb-mop:class-direct-subclasses class))
                 (if (sb-mop:class-direct-subclasses sub)
                     (walk sub)
                     (unless (member (class-name sub)
                                     '(eikonal.math::formula-tree
                                       eikonal.math::math-node))
                       (push sub result))))))
      (walk (find-class 'eikonal.math::formula-tree))
      result)))

(let ((classes (concrete-node-classes)))
  (check "节点类不为空" (plusp (length classes))
         (format nil "~d classes" (length classes)))
  (dolist (class classes)
    (check (format nil "~a 有 typeset-node 方法" (class-name class))
           (not (null (find-method #'eikonal.math::typeset-node nil
                                   (list class) nil)))
           (format nil "~a" (class-name class)))
    (check (format nil "~a 有 NODE->FORM 方法" (class-name class))
           (not (null (find-method #'eikonal.math:node->form nil
                                   (list class) nil)))
           (format nil "~a" (class-name class)))))

;;; ---------------------------------------------------------------------------
;;; 2. 构造器是登记过的页面操作符
;;; ---------------------------------------------------------------------------

;;; 页面登记的操作符（2026-12-04 方言：页面只写短名 op / lim / app；变量就是字符或
;;; 字符串，`var` 不再是页面操作符）。这四个 Lisp 侧构造器仍导出，但**不该**登记。
(defparameter *constructors*
  '(seq num text uprt plus minus times divide frac binom radical
    sub sup lsub lsup lscripts lprime rprime big op lim app
    accent wide wide* fence delim left right mid spc style color with row
    matrix array-form array* grid-cell neg negate boxed hphantom vphantom smash cancel overline underline overbrace
    underbrace factorial above below empty ldelim
    pmod pmatrix bmatrix vmatrix bmatrix* grid cases aligned overset underset
    stackrel))

(defparameter *lisp-only-constructors*
  '(var operator operator-limits application upright spacing)
  "导出但**不**登记为页面操作符的构造器：导入器/内部代码在用，页面不写它们。")

(dolist (name *constructors*)
  (let ((symbol (find-symbol (string-upcase name) :eikonal.math)))
    (check (format nil "构造器 ~a 已导出并登记为页面操作符" name)
           (and symbol
                (eq (symbol-package symbol) (find-package :eikonal.math))
                (eq (nth-value 1 (find-symbol (string-upcase name) :eikonal.math))
                    :external)
                (eikonal.page:page-operator-p symbol)
                (string-equal "eikonal.math"
                              (eikonal.page:page-operator-provider symbol))))))

(dolist (name *lisp-only-constructors*)
  (let ((symbol (find-symbol (string-upcase name) :eikonal.math)))
    (check (format nil "构造器 ~a 是 Lisp 侧专用，未登记为页面操作符" name)
           (and symbol
                (eq (symbol-package symbol) (find-package :eikonal.math))
                (not (eikonal.page:page-operator-p symbol))))))

;;; ---------------------------------------------------------------------------
;;; 3. 写回形式可执行
;;; ---------------------------------------------------------------------------

(let* ((node (eikonal.math:seq
              (eikonal.math:big :int 0 'beta)
              (eikonal.math:text "d")
              (eikonal.math:var "tau")
              (eikonal.math:fence
               :bracket
               (eikonal.math:plus (eikonal.math:accent :bar 'a) 'h))))
       (form (eikonal.math:node->form node)))
  (check "NODE->FORM 的 head 是登记过的页面操作符"
         (eikonal.page:page-operator-p (first form))
         (format nil "~s" (first form)))
  (check "NODE->FORM 写回的树重新求值后语义相等"
         (eikonal.math:node-equal node (eval form))))

(let ((formula (eikonal.math:make-math-formula (eikonal.math:var "a"))))
  (check "MAKE-MATH-FORMULA 存的是节点真相"
         (typep (eikonal.math:formula-node formula)
                'eikonal.math:formula-tree))
  (check "旧 list 视图仍可派生，但不再是存储"
         (symbolp (eikonal.math:formula-expression formula))))

;;; ---------------------------------------------------------------------------
;;; 5. 旧内容错误：(text "∫ …") 审计
;;; ---------------------------------------------------------------------------

(defun raw-text-formula-p (node)
  "NODE 里有没有把整条公式塞进直立文本的 (text ...) 写法。

整条公式写成一段直立文本（例如带积分号的整式）时排版上看不出语义：不能被聚焦、不能结构编辑，
也拿不到积分号/上下限。审计把这种内容标出来，要求改用 (big :int …) + seq。
"
  (or (and (typep node 'eikonal.math::math-text)
           (let ((string (first (eikonal.math::node-arguments node))))
             (and (stringp string)
                  (some (lambda (character)
                          (find character "∫∬∭∮∑∏√"))
                        string))))
      (some #'raw-text-formula-p
            (remove-if-not #'eikonal.math:formula-tree-p
                           (eikonal.math::node-arguments node)))))

(check "整段直立文本的公式被审计标出"
       (raw-text-formula-p
        (eikonal.math:text "∫ da 1 = 0"))
       "text with an integral sign")

(check "语义化的积分公式不被误报"
       (not (raw-text-formula-p
             (eikonal.math:seq
              (eikonal.math:big :int)
              (eikonal.math:text "d")
              (eikonal.math:var "a")
              1))))

(check "普通直立文本不被误报"
       (not (raw-text-formula-p (eikonal.math:text "if"))))

(format t "~&@@@ 构造器完整性检查数 = ~d，失败数 = ~d~%@@@ DONE~%"
        *checks* *failures*)
(finish-output)
