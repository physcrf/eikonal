;;; MC1c 第一步：节点路径协议与旧 list 视图的等价性。
;;;
;;;   sbcl --non-interactive --load check-node-paths.lisp
;;;
;;; MC1 之后公式的真相是 formula-tree 节点，但编辑引擎仍用 FORMULA-EXPRESSION 的
;;; 旧 list 视图。STRUCTURE-PATH 的 FORMULA-PATH-* 现在按参数类型分派；本审计
;;; 对同一棵公式同时取节点与旧视图，逐 path 比较取子式、替换、插入、删除，确
;;; 认两条实现给出同一棵树。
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

(defun node-of (expression)
  "旧视图（formula-expression）→ 节点。

quoted-list 的生产/测试读取已删除；SSOT 测试仍要比较节点协议和旧视图，所以这里
只保留本审计用到的旧视图 form（var/list/+ /frac/sqrt/big/fence/text）的转换，
不把它接回 MAKE-MATH-FORMULA。"
  (cond
    ((eikonal.math:formula-tree-p expression) expression)
    ((consp expression)
     (let ((head (string-downcase (princ-to-string (first expression))))
           (arguments (rest expression)))
       (flet ((node-arg (index) (node-of (nth index arguments))))
         (cond
           ((string= head "var") (eikonal.math:var (first arguments)))
           ((string= head "list")
            (apply #'eikonal.math:seq (mapcar #'node-of arguments)))
           ((string= head "+")
            (apply #'eikonal.math:plus (mapcar #'node-of arguments)))
           ((string= head "*")
            (apply #'eikonal.math:times (mapcar #'node-of arguments)))
           ((string= head "-")
            (apply #'eikonal.math:minus (mapcar #'node-of arguments)))
           ((string= head "frac") (eikonal.math:frac (node-arg 0) (node-arg 1)))
           ((string= head "sqrt")
            (eikonal.math:radical (node-arg 0)
                                  (and (second arguments) (node-arg 1))))
           ((string= head "fence")
            (eikonal.math:fence (first arguments) (node-arg 1)))
           ((string= head "text") (eikonal.math:text (first arguments)))
           ((string= head "big")
            (let* ((name (first arguments))
                   (lower (second arguments))
                   (upper (third arguments))
                   (body (cdddr arguments))
                   (operator (eikonal.math:big
                              name
                              (and lower (node-of lower))
                              (and upper (node-of upper)))))
              (if body
                  (apply #'eikonal.math:seq operator
                         (mapcar #'node-of body))
                  operator)))
           (t (error "node-of: unsupported old view form ~s" expression))))))
    (t (eikonal.math:coerce-formula-node expression))))

(defun expression-of (node)
  (eikonal.math:node->expression node))

(defun same-tree-p (a b)
  (eikonal.math:node-equal (node-of a) (node-of b)))

(defun same-root-tree-p (a b)
  "按 FORMULA-EXPRESSION 的根视图比较（BIG 根会折成旧 (BIG ...) 形状）。"
  (equal (eikonal.math::node->expression-root-form (node-of a))
         (eikonal.math::node->expression-root-form (node-of b))))

(defun make-pair (expression)
  (let ((formula (eikonal.math:make-math-formula expression)))
    (values (eikonal.math::formula-node formula)
            (eikonal.math:formula-expression formula))))

;;; ---------------------------------------------------------------------------
;;; 1. PATH 取值：节点与旧 list 视图等价
;;; ---------------------------------------------------------------------------

(defparameter *paths*
  '(nil (0) (1) (0 0) (0 1) (1 0) (1 1)))

;; BIG 的 body 是父 SEQ 的兄弟，参数编号归一留到 MC1c 下一刀（见 structure-path
;; 的 node-path-arguments 注释），这里先不比较 BIG 根。
(dolist (expression (list (eikonal.math:var "x")
                          (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b"))
                          (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b"))
                                            (eikonal.math:radical (eikonal.math:var "x")))
                          (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:var "b"))
                          (eikonal.math:text "hello")))
  (multiple-value-bind (node view) (make-pair expression)
    (let ((label (format nil "~s" expression)))
      (dolist (path *paths*)
        (when (eikonal.math:formula-path-valid-p view path)
          (let ((expression-value (eikonal.math:formula-path-value view path))
                (node-value (eikonal.math:formula-path-value node path)))
            ;; metadata 槽（:paren/:space 等 keyword）不是公式值，单独测。
            (unless (keywordp expression-value)
              (check (format nil "~a 在 path ~s 处节点/旧视图一致" label path)
                     (eikonal.math:node-equal (node-of expression-value)
                                              (node-of node-value))
                     (format nil "view=~s node=~s"
                             expression-value node-value)))))))))

;;; 两条路径对“越界/atom 上取子式”给同样的失败。
(multiple-value-bind (node view) (make-pair (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")))
  (check "节点 path 越界报错"
         (handler-case
             (progn (eikonal.math:formula-path-value node '(2)) nil)
           (error () t))
         "path (2) out of range")
  (check "旧视图 path 越界报错"
         (handler-case
             (progn (eikonal.math:formula-path-value view '(2)) nil)
           (error () t))
         "path (2) out of range")
  (multiple-value-bind (atom-node atom-view) (make-pair 'x)
    (check "节点 atom 没有子式"
           (and (not (eikonal.math:formula-path-valid-p atom-node '(0)))
                (not (eikonal.math:formula-path-valid-p atom-view '(0))))
           "x (0)")))

;;; SQRT 的可选根指数在节点里占第二个槽；旧 form 在 NIL 时只写一个参数。
(multiple-value-bind (node view) (make-pair (eikonal.math:radical (eikonal.math:var "x")))
  (check "sqrt 无根指数：节点路径参数按旧 form 归一"
         (= 1 (length (eikonal.math::node-path-arguments node)))
         (format nil "args=~s" (eikonal.math::node-path-arguments node)))
  (check "sqrt 无根指数：path (1) 在节点/旧视图都无效"
         (and (not (eikonal.math:formula-path-valid-p node '(1)))
              (not (eikonal.math:formula-path-valid-p view '(1))))
         "path (1)"))
(multiple-value-bind (node view) (make-pair (eikonal.math:radical (eikonal.math:var "x") 3))
  (check "sqrt 有根指数：节点/旧视图的 path (1) 都是 3"
         (and (equal (eikonal.math:formula-path-value view '(1)) 3)
              (eikonal.math:node-equal
               (eikonal.math:formula-path-value node '(1)) (node-of 3)))
         (format nil "node=~s view=~s"
                 (eikonal.math:formula-path-value node '(1))
                 (eikonal.math:formula-path-value view '(1)))))

;;; ---------------------------------------------------------------------------
;;; 2. 替换：同一 path 上两条实现得到同一棵树
;;; ---------------------------------------------------------------------------

(multiple-value-bind (node view) (make-pair (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")))
  (let ((node-result (eikonal.math:formula-path-replace node '(0) (node-of 'z)))
        (view-result (eikonal.math:formula-path-replace view '(0) 'z)))
    (check "path-replace: 节点/旧视图结果一致"
           (same-tree-p (expression-of node-result) view-result)
           (format nil "node=~s view=~s"
                   (expression-of node-result) view-result))))

(multiple-value-bind (node view) (make-pair (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:radical (eikonal.math:var "x"))))
  (let ((node-result (eikonal.math:formula-path-replace
                      node '(0 1) (eikonal.math:var "q")))
        (view-result (eikonal.math:formula-path-replace
                        view '(0 1) '(var "q"))))
    (check "path-replace 深路径: 节点/旧视图结果一致"
           (same-tree-p (expression-of node-result) view-result)
           (format nil "node=~s view=~s"
                   (expression-of node-result) view-result))))

;;; 根替换直接返回 replacement。
(let ((node (node-of (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")))))
  (check "根 path 替换返回 replacement"
         (eikonal.math:node-equal
          (eikonal.math:formula-path-replace node nil (node-of 'z))
          (node-of 'z))
         "root replace"))

;;; ---------------------------------------------------------------------------
;;; 3. 插入/删除
;;; ---------------------------------------------------------------------------

(multiple-value-bind (node view) (make-pair (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")))
  (let ((node-result (eikonal.math:formula-path-insert
                      node '(0) (eikonal.math:var "z")))
        (view-result (eikonal.math:formula-path-insert
                        view '(0) '(var "z"))))
    (check "path-insert: 节点/旧视图结果一致"
           (same-tree-p (expression-of node-result) view-result)
           (format nil "node=~s view=~s"
                   (expression-of node-result) view-result))))

(multiple-value-bind (node view) (make-pair (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:var "b") (eikonal.math:var "c")))
  (let ((node-result (eikonal.math:formula-path-delete node '(1)))
        (view-result (eikonal.math:formula-path-delete view '(1))))
    (check "path-delete: 节点/旧视图结果一致"
           (same-tree-p (expression-of node-result) view-result)
           (format nil "node=~s view=~s"
                   (expression-of node-result) view-result))))

(multiple-value-bind (node view) (make-pair (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")))
  (check "根插入报错（节点与旧视图一致）"
         (and (handler-case
                  (progn (eikonal.math:formula-path-insert
                          node nil (node-of 'z))
                         nil)
                (error () t))
              (handler-case
                  (progn (eikonal.math:formula-path-insert view nil 'z) nil)
                (error () t)))
         "root insert")
  (check "根删除报错（节点与旧视图一致）"
         (and (handler-case
                  (progn (eikonal.math:formula-path-delete node nil) nil)
                (error () t))
              (handler-case
                  (progn (eikonal.math:formula-path-delete view nil) nil)
                (error () t)))
         "root delete"))

;;; BIG：body 是父 SEQ 的兄弟，路径要折回旧 form 的 3、4…
(multiple-value-bind (node view) (make-pair (eikonal.math:seq (eikonal.math:big :int 0 (eikonal.math:var "beta")) (eikonal.math:var "gamma")))
  (check "BIG 带 body：节点/旧视图子式数一致（name sub sup body）"
         (and (= 4 (eikonal.math:formula-child-count node))
              (= 4 (eikonal.math:formula-child-count view)))
         (format nil "node=~d view=~d"
                 (eikonal.math:formula-child-count node)
                 (eikonal.math:formula-child-count view)))
  (dolist (path '((1) (2) (3)))
    (check (format nil "BIG 带 body：path ~s 节点/旧视图一致" path)
           (eikonal.math:node-equal
            (node-of (eikonal.math:formula-path-value view path))
            (node-of (eikonal.math:formula-path-value node path)))
           (format nil "view=~s node=~s"
                   (eikonal.math:formula-path-value view path)
                   (eikonal.math:formula-path-value node path))))
  (let ((node-result (eikonal.math:formula-path-replace
                      node '(3) (eikonal.math:var "z")))
        (view-result (eikonal.math:formula-path-replace
                        view '(3) '(var "z"))))
    (check "BIG body 替换：节点/旧视图结果一致"
           (same-root-tree-p node-result view-result)
           (format nil "node=~s view=~s"
                   (expression-of node-result) view-result)))
  (let ((node-result (eikonal.math:formula-path-delete node '(3)))
        (view-result (eikonal.math:formula-path-delete view '(3))))
    (check "BIG body 删除：节点/旧视图结果一致"
           (same-root-tree-p node-result view-result)
           (format nil "node=~s view=~s"
                   (expression-of node-result) view-result))))

(multiple-value-bind (node view) (make-pair (eikonal.math:big :int 0 (eikonal.math:var "beta")))
  (check "BIG 无 body：path (3) 两边都无效"
         (and (not (eikonal.math:formula-path-valid-p node '(3)))
              (not (eikonal.math:formula-path-valid-p view '(3))))
         "path (3)"))

;;; ---------------------------------------------------------------------------
;;; 4. metadata 下标与内容子式计数
;;; ---------------------------------------------------------------------------

(dolist (case (list (list (eikonal.math:fence :paren (eikonal.math:var "x")) '(1))
                    (list (eikonal.math:big :int 0 (eikonal.math:var "beta")) '(1 2))
                    (list (eikonal.math:seq (eikonal.math:big :int 0 (eikonal.math:var "beta"))
                                           (eikonal.math:var "gamma"))
                          '(1 2 3))
                    (list (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))
                          '(0 1))
                    (list (eikonal.math:radical (eikonal.math:var "x")) '(0))
                    (list (eikonal.math:text "hi") '(0))))
  (destructuring-bind (expression expected) case
    (multiple-value-bind (node view) (make-pair expression)
      (check (format nil "~s 的内容参数下标（节点）" expression)
             (equal (eikonal.math::formula-content-argument-indices node)
                    expected)
             (format nil "got=~s"
                     (eikonal.math::formula-content-argument-indices node)))
      (check (format nil "~s 的内容参数下标（旧视图）" expression)
             (equal (eikonal.math::formula-content-argument-indices view)
                    expected)
             (format nil "got=~s"
                     (eikonal.math::formula-content-argument-indices view)))
      (check (format nil "~s 的内容子式计数一致" expression)
             (= (eikonal.math:formula-child-count node)
                (eikonal.math:formula-child-count view))
             (format nil "node=~d view=~d"
                     (eikonal.math:formula-child-count node)
                     (eikonal.math:formula-child-count view))))))

(report-audit :label "MC1c 节点路径")
(if (zerop *failures*)
    (progn (format t "~&@@@ NODE-PATHS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ NODE-PATHS-FAILED~%") (uiop:quit 1)))
