;;;; 公式结构编辑：路径模型。
;;;;
;;;; 从 STRUCTURE.LISP 拆出：路径按“参数”编号（NIL 整条公式，(0) 第一个参数，
;;;; (0 1) 第一个参数这个形式的第二个参数），是焦点、选区、提交和命中测试共用的
;;;; 地址模型。这里只有纯函数，不碰 view state。
;;;;
;;;; 路径与 TeXmacs 的“格”对应，不把 head 当成内容。
;;;;
;;;; MI3/MC1c：同一套路径同时服务旧 quoted-list 视图和 MC1 语义节点。节点的
;;;; NODE-ARGUMENTS 保持旧 form 的参数编号（含 metadata 占位），所以 FORMULA-PATH-*
;;;; 按参数类型分派；调用方可以逐个子系统从 list 切到节点，而不改 path 语义。

(in-package #:eikonal.math)

;;; ---------------------------------------------------------------------------
;;; 节点路径（MC1c）
;;; ---------------------------------------------------------------------------

(defun node-leaf-p (node)
  "节点在路径模型里是叶子：没有可编辑的子式。

MATH-NUMBER/MATH-VARIABLE/MATH-LITERAL 的 NODE-ARGUMENTS 存的是值本身（数字、
名字、字符串），不是子节点；旧 list 视图里它们也是 atom。

MATH-SYMBOL 是字符算符原子（`=`、`+`、`|`、括号）。它以前不在叶子里，而
NODE-HEAD-NAME 对它返回 NIL，于是 FORMULA-CONTENT-ARGUMENT-INDICES 返回空：
页面上每个算符都对方向键不可见，左/右从 `a` 直接跳到下一个字母，中间的 `= + |`
全被跨过（用户 2026-11-26 的「跳步」）。算符也是公式里的一个格，必须能停。"
  (or (typep node 'math-number)
      (typep node 'math-variable)
      (typep node 'math-symbol)))

(defun node-big-sequence-p (node)
  "NODE 是「BIG 算符 + body 兄弟」的 SEQ 形态。

MC1 把积分/求和体表示成 BIG 之后的兄弟节点；旧 form 把它们折回
`(big name sub sup body…)` 的参数编号。只有 SEQ 的**第一个**孩子是 BIG 的常见
根/嵌套形态做这层归一。"
  (and (typep node 'math-sequence)
       (let ((children (node-arguments node)))
         (and children (typep (first children) 'math-big)))))

(defun formula-operator-node-p (value)
  "True for the three named-operator node classes (BIG, OPERATOR, OPERATOR-LIMITS)."
  (or (typep value 'math-big)
      (typep value 'math-named-operator)
      (typep value 'math-limits-operator)))

(defun formula-big-sequence-body (sequence)
  "The body of a BIG-first SEQUENCE as a plain sequence (or an empty slot)."
  (let ((body (rest (node-arguments sequence))))
    (if body
        (node-from-arguments sequence body)
        (empty))))

(defun formula-big-sequence-with-operator (sequence operator)
  "SEQUENCE with its BIG header replaced by OPERATOR; body siblings stay."
  (if operator
      (node-from-arguments
       sequence (cons operator (rest (node-arguments sequence))))
      (formula-big-sequence-body sequence)))

(defun formula-operator-head-cell (expression path)
  "When PATH is an operator-head cell, return (values OPERATOR PARENT PARENT-PATH BIG-SEQ-P).

The operator cell of a named operator is its PATH 0 head argument; a BIG-first
sequence folds the operator into its own path 0 (the name slot).  Path 0 resolves
to the operator node, not to the name keyword, so navigation/copy/delete see an
atom with scripts; the name itself stays metadata in the node arguments."
  (when (and (consp path) (eql (first (last path)) 0))
    (let* ((parent-path (butlast path))
           (parent (if parent-path
                       ; swallow-ok: 公式结构路径值探测回落；结构数据不变
                       (ignore-errors (node-path-value expression parent-path))
                       expression)))
      (cond
        ((formula-operator-node-p parent)
         (values parent parent parent-path nil))
        ((node-big-sequence-p parent)
         (values (first (node-arguments parent)) parent parent-path t))
        (t (values nil nil nil nil))))))

(defun node-big-header-arguments (node)
  "SEQ-WITH-BIG 的 BIG 头参数 (name sub sup)。"
  (node-arguments (first (node-arguments node))))

(defun node-big-expanded-arguments (node)
  "SEQ-WITH-BIG 按旧 form 编号的参数序列。"
  (append (node-big-header-arguments node)
          (rest (node-arguments node))))

(defun node-path-arguments (node)
  "节点按**旧 form 参数**看的参数序列。

MC1a 的节点多数与旧 form 同形，但有三处要在路径层归一：
- atom（number/variable/literal）没有参数；
- SQRT 的第二个槽是可选根指数，旧 form 在它为 NIL 时只写一个参数；
- BIG 的 body 是父 SEQ 的兄弟，路径重新展开成
  `(big name sub sup body…)` 的旧编号。"
  (cond
    ((node-leaf-p node) '())
    ((node-big-sequence-p node) (node-big-expanded-arguments node))
    ((typep node 'math-sqrt)
     (let ((arguments (node-arguments node)))
       (if (and (= (length arguments) 2) (null (second arguments)))
           (list (first arguments))
           arguments)))
    (t (node-arguments node))))

(defun node-path-rebuild (node arguments)
  "把按旧 form 参数给的 ARGUMENTS 装回 NODE 同类节点。"
  (if (node-big-sequence-p node)
      (let* ((header-length (length (node-big-header-arguments node)))
             (header (subseq arguments 0 (min header-length
                                              (length arguments))))
             (body (nthcdr header-length arguments))
             (big (node-from-arguments (first (node-arguments node)) header)))
        (node-from-arguments node (cons big body)))
      (if (and (typep node 'math-sqrt)
           (= (length arguments) 1)
           (= (length (node-arguments node)) 2))
      (node-from-arguments node (append arguments (list nil)))
      (node-from-arguments node arguments))))

(defun node-path-value (node path)
  "NODE 在 PATH 处的子节点；NIL 是整棵树。"
  (if (null path)
      node
      (let ((arguments (node-path-arguments node))
            (index (first path)))
        (unless (and (integerp index) (<= 0 index)
                     (< index (length arguments)))
          (error "~s is not an argument of ~s." index node))
        (node-path-value (nth index arguments) (rest path)))))

(defun node-path-valid-p (node path)
  (handler-case (progn (node-path-value node path) t)
    (error () nil)))

(defun node-path-replace (node path replacement)
  "NODE 在 PATH 处的子节点换成 REPLACEMENT。

终端的 REPLACEMENT 原样放入参数表：公式格是节点，TEXT/字符串/数字叶的参数
本身就是原始值（字符串/数），路径 (0) 指向它们时不能强转成节点。
调用方负责把公式格的值先转成节点。"
  (if (null path)
      replacement
      (let* ((arguments (node-path-arguments node))
             (index (first path)))
        (unless (and (integerp index) (<= 0 index)
                     (< index (length arguments)))
          (error "~s is not an argument of ~s." index node))
        (let ((new-arguments (copy-list arguments)))
          (setf (nth index new-arguments)
                (node-path-replace (nth index arguments) (rest path)
                                   replacement))
          (node-path-rebuild node new-arguments)))))

(defun node-path-insert (node path replacement)
  "在 PATH 处子节点之后插入 REPLACEMENT，作为兄弟。"
  (unless path
    (error "Cannot insert a sibling at the root."))
  (let* ((parent (butlast path))
         (index (first (last path)))
         (parent-node (node-path-value node parent))
         (arguments (node-path-arguments parent-node)))
    (unless (and (integerp index) (<= 0 index) (< index (length arguments)))
      (error "~s is not an argument of ~s." index parent-node))
    (node-path-replace
     node parent
     (node-path-rebuild
      parent-node
      (append (subseq arguments 0 (1+ index))
              (list (if (formula-tree-p replacement)
                        replacement
                        (coerce-formula-node replacement)))
              (subseq arguments (1+ index)))))))

(defun node-path-delete (node path)
  "删除 PATH 处的子节点。"
  (unless path
    (error "Cannot delete the root."))
  (let* ((parent (butlast path))
         (index (first (last path)))
         (parent-node (node-path-value node parent))
         (arguments (node-path-arguments parent-node)))
    (unless (and (integerp index) (<= 0 index) (< index (length arguments)))
      (error "~s is not an argument of ~s." index parent-node))
    (node-path-replace
     node parent
     (node-path-rebuild
      parent-node
      (append (subseq arguments 0 index)
              (subseq arguments (1+ index)))))))

;;; ---------------------------------------------------------------------------
;;; 路径（list / node 双分派）
;;; ---------------------------------------------------------------------------

(defun formula-path-value (expression path)
  "The subexpression of EXPRESSION at PATH (NIL is the whole expression).

EXPRESSION 是 formula-tree 节点时走 NODE-PATH-VALUE；否则保持旧 quoted-list
语义。两种形态的编号一致。操作符格（MC2 P2）的 path 0 解析成算符节点本身。"
  (if (formula-tree-p expression)
      (multiple-value-bind (operator parent parent-path big-seq-p)
          (formula-operator-head-cell expression path)
        (declare (ignore parent parent-path big-seq-p))
        (if operator
            operator
            (node-path-value expression path)))
      (if (null path)
          expression
          (progn
            (unless (consp expression)
              (error "~s has no subexpression at ~s." expression path))
            (let ((index (first path)))
              (unless (and (integerp index) (<= 0 index)
                           (< index (1- (length expression))))
                (error "~s is not an argument of ~s." index expression))
              (formula-path-value (nth (1+ index) expression) (rest path)))))))

(defun formula-path-valid-p (expression path)
  (handler-case (progn (formula-path-value expression path) t)
    (error () nil)))

(defun formula-child-count (expression)
  "How many arguments EXPRESSION has as a formula form (0 for atoms)."
  (if (formula-tree-p expression)
      (length (node-path-arguments expression))
      (if (consp expression) (1- (length expression)) 0)))

(defun formula-child (expression index)
  "The INDEX-th argument of EXPRESSION."
  (unless (and (integerp index) (<= 0 index)
               (< index (formula-child-count expression)))
    (error "~s is not an argument of ~s." index expression))
  (if (formula-tree-p expression)
      (nth index (node-path-arguments expression))
      (nth (1+ index) expression)))

(defun formula-metadata-argument-p (head index)
  "True when argument INDEX of form HEAD is metadata, not typed content.

Fence kinds, accent names and big-operator names are arguments in the
expression tree but are not cells a user types into.  Paths still address them
(the serializer and the renderer read them by position), but navigation and
selection must skip them.  MC1c 起同一张表服务 list 与节点形态（head 大小写
不敏感）。"
  (and (stringp head)
       (member index
               (cdr (assoc head *node-metadata-argument-indices*
                           :test #'string-equal))
               :test #'eql)))

(defun formula-content-argument-indices (expression)
  "The argument indices of EXPRESSION that hold typed content, in order."
  (let ((head (cond ((and (formula-tree-p expression)
                          (node-big-sequence-p expression))
                     "BIG")
                    ((formula-tree-p expression)
                     (node-head-name expression))
                    ((consp expression)
                     (princ-to-string (first expression)))
                    (t nil))))
    (if head
        (loop for index from 0 below (formula-child-count expression)
              ;; A missing optional argument (NIL) is not a cell: there is no
              ;; box and nothing to type into.  It used to be returned here and
              ;; FOCUS-FIRST/LAST could land on it, leaving the caret to the
              ;; geometry fallback.
              unless (or (formula-metadata-argument-p head index)
                         (null (formula-child expression index)))
                collect index)
        '())))

(defun formula-content-child-count (expression)
  "How many typed-content arguments EXPRESSION has."
  (length (formula-content-argument-indices expression)))

(defun formula-path-replace (expression path replacement)
  "A copy of EXPRESSION with the node at PATH replaced by REPLACEMENT.

An operator-head cell replaces the whole operator atom (and, for a BIG-first
sequence, keeps the body siblings): typing on the operator cell must not write
into the name keyword."
  (if (formula-tree-p expression)
      (multiple-value-bind (operator parent parent-path big-seq-p)
          (formula-operator-head-cell expression path)
        (if operator
            (let* ((replacement (if (formula-tree-p replacement)
                                    replacement
                                    (coerce-formula-node replacement)))
                   (new-parent (if big-seq-p
                                   (formula-big-sequence-with-operator parent replacement)
                                   replacement)))
              (if parent-path
                  (formula-path-replace expression parent-path new-parent)
                  new-parent))
            (node-path-replace expression path replacement)))
      (if (null path)
          replacement
          (let* ((index (first path))
                 (args (rest expression)))
            (unless (and (integerp index) (<= 0 index) (< index (length args)))
              (error "~s is not an argument of ~s." index expression))
            (cons (first expression)
                  (loop for argument in args
                        for i from 0
                        collect (if (= i index)
                                    (formula-path-replace
                                     argument (rest path) replacement)
                                    argument)))))))

(defun formula-path-insert (expression path replacement)
  "Insert REPLACEMENT after the node at PATH, as a sibling."
  (if (formula-tree-p expression)
      (multiple-value-bind (operator parent parent-path big-seq-p)
          (formula-operator-head-cell expression path)
        (declare (ignore parent big-seq-p))
        (if operator
            (if parent-path
                (formula-path-insert expression parent-path replacement)
                (error "Cannot insert a sibling of the root operator."))
            (node-path-insert expression path replacement)))
      (progn
        (unless path
          (error "Cannot insert a sibling at the root."))
        (let* ((parent (butlast path))
               (index (first (last path)))
               (parent-expression (formula-path-value expression parent))
               (args (rest parent-expression)))
          (unless (and (integerp index) (<= 0 index) (< index (length args)))
            (error "~s is not an argument of ~s." index parent-expression))
          (formula-path-replace
           expression parent
           (cons (first parent-expression)
                 (append (subseq args 0 (1+ index))
                         (list replacement)
                         (subseq args (1+ index)))))))))

(defun formula-path-delete (expression path)
  "Delete the node at PATH from its parent.

Deleting an operator-head cell removes the operator atom; a BIG-first sequence
keeps its body siblings as a plain sequence."
  (if (formula-tree-p expression)
      (multiple-value-bind (operator parent parent-path big-seq-p)
          (formula-operator-head-cell expression path)
        (if operator
            (cond
              ((null parent-path)
               (if big-seq-p
                   (formula-big-sequence-body parent)
                   (empty)))
              (big-seq-p
               (formula-path-replace expression parent-path
                                     (formula-big-sequence-body parent)))
              (t (formula-path-delete expression parent-path)))
            (node-path-delete expression path)))
      (progn
        (unless path
          (error "Cannot delete the root."))
        (let* ((parent (butlast path))
               (index (first (last path)))
               (parent-expression (formula-path-value expression parent))
               (args (rest parent-expression)))
          (unless (and (integerp index) (<= 0 index) (< index (length args)))
            (error "~s is not an argument of ~s." index parent-expression))
          (formula-path-replace
           expression parent
           (cons (first parent-expression)
                 (append (subseq args 0 index) (subseq args (1+ index)))))))))

;;; ---------------------------------------------------------------------------
;;; 输入辅助
;;; ---------------------------------------------------------------------------

(defparameter +formula-fullwidth-delimiter-aliases+
  '((#\（ . #\() (#\） . #\)) 
    (#\［ . #\[) (#\］ . #\])
    (#\｛ . #\{) (#\｝ . #\})
    (#\｜ . #\|))
  "Full-width delimiters a CJK input method produces, mapped to their ASCII form.

A Chinese IME commonly emits `（`/`）`; without this table neither auto-pairing nor
the typed parser recognised them, so the characters stayed in the pending run and
the formula looked frozen (user 2026-11-23).  The mapping is only for math
syntax; inside a `(TEXT ...)` leaf the character is still inserted literally.")

(defun formula-canonical-delimiter (character)
  "CHARACTER with a full-width delimiter folded to its ASCII spelling."
  (or (cdr (assoc character +formula-fullwidth-delimiter-aliases+))
      character))

(defun formula-path-string (path)
  (if path (format nil "~{~a~^.~}" path) "root"))

(defun formula-path-append (path index)
  (append path (list index)))
