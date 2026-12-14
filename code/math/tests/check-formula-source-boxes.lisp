;;; 审计：多字符原子的 source box。
;;;
;;;   sbcl --non-interactive --load check-formula-source-boxes.lisp
;;;
;;; P0-C：一个数字/标识符/文本叶由多个字符 noad 组成时，它们共享同一个
;;; document path，FORMULA-SOURCE-BOX 原先只返回第一个字符的盒，导致 caret/
;;; 点击格只有一位数字宽。现在多 noad 原子包成一个带 path 的 ord 容器。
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


(defun source-of (expression path)
  "BOX source node for PATH, and its width/height/depth; NIL if missing."
  (let* ((formula (eikonal.math:make-math-formula expression))
         (box (eikonal.math:formula-box formula)))
    (multiple-value-bind (node x baseline)
        (eikonal.math::formula-source-box box path)
      (when node
        (list node x baseline
              (eikonal.math:formula-box-width node)
              (eikonal.math:formula-box-height node)
              (eikonal.math:formula-box-depth node))))))

(defun source-width (expression path)
  (nth 3 (source-of expression path)))

;;; 一个数字在平铺结构里也必须覆盖整格，而不是第一位。
(let ((width (source-width (eikonal.math:plus 12 3) '(0))))
  (check "加法里的两位数 source box 覆盖两位"
         (and width (> width 327681))
         (format nil "width=~s" width)))

(let ((width (source-width (eikonal.math:seq 12 (eikonal.math:var "x")) '(0))))
  (check "相邻排布里两位数覆盖两位"
         (and width (> width 327681))
         (format nil "width=~s" width)))

(let ((width (source-width (eikonal.math:seq 12 #\= 3) '(0))))
  (check "关系里的两位数覆盖两位"
         (and width (> width 327681))
         (format nil "width=~s" width)))

;;; 多字母标识符同理。
(let ((width (source-width (eikonal.math:seq (eikonal.math:var "abc") (eikonal.math:var "x")) '(0))))
  (check "多字母标识符 source box 覆盖整串"
         (and width (> width 327681))
         (format nil "width=~s" width)))

;;; 子式盒（formula-sub-boxes）现在给整格宽度，且高度/深度非零（WIP 的
;;; :CHAR 字体度量修复也覆盖这一层的容器）。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:plus 12 3)))
       (sub (find '(0) (eikonal.math:formula-sub-boxes formula)
                  :key #'car :test #'equal)))
  ;; The API box is in pixels (default scale 1/32768): one digit is 10.0.
  (check "formula-sub-boxes 的两位数盒覆盖整格"
         (and sub (> (eikonal.editor.api:box-width (cdr sub)) 10))
         (format nil "~s" sub))
  (check "formula-sub-boxes 的盒子高/深非零"
         (and sub (plusp (+ (eikonal.editor.api:box-height (cdr sub))
                            (eikonal.editor.api:box-depth (cdr sub)))))
         (format nil "~s" sub)))

;;; P0-D：每种 form 的内容参数都要有一个可命中的 source box，不能是 KERN/
;;; 零面积，也不能缺路径。这里挑有嵌套/结构化参数的 form 逐项验证。
(flet ((has-box-p (expression path)
         (multiple-value-bind (node x baseline)
             (eikonal.math::formula-source-box
              (eikonal.math:formula-box
               (eikonal.math:make-math-formula expression))
              path)
           (declare (ignore x baseline))
           (and node
                (not (eq (eikonal.math.typesetting:n-type node) :kern))
                (plusp (eikonal.math:formula-box-width node))
                (plusp (+ (eikonal.math:formula-box-height node)
                          (eikonal.math:formula-box-depth node)))))))
  (dolist (case (list (list (eikonal.math:frac (eikonal.math:sup (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b")) 2) #\x) '((0)))
                      (list (eikonal.math:seq (eikonal.math:big :sum #\i #\j) (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))) '((1)))
                      (list (eikonal.math:radical (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:var "n")) '((0) (1)))
                      (list (eikonal.math:factorial (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))) '((0)))
                      (list (eikonal.math:operator "argmax" (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))) '((1)))
                      (list (eikonal.math:operator-limits "argmax" (eikonal.math:var "l") (eikonal.math:var "u") (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))) '((1) (2) (3)))
                      (list (eikonal.math:above (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:frac (eikonal.math:var "c") (eikonal.math:var "d"))) '((0) (1)))
                      (list (eikonal.math:lprime (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))) '((0)))
                      (list (eikonal.math:accent :hat (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))) '((1)))
                      (list (eikonal.math:boxed (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))) '((0)))
                      (list (eikonal.math:matrix (eikonal.math:row (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b")) #\c)) '((0 0)))
                      (list (eikonal.math:array-form '(:left) (eikonal.math:row (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b")) #\c)) '((1 0)))))
    (dolist (path (second case))
      (check (format nil "~s path ~s 有可命中的盒"
                     (first case) path)
             (has-box-p (first case) path)
             (format nil "~s" (source-of (first case) path))))))

;;; A root sequence is the normal page formula shape, and it used to be the
;;; blind spot: the typesetter mixed CHAR noads with container boxes while the
;;; old root annotator treated the first container as argument 0.  The
;;; invariant is per content leaf: every leaf the arrow keys can stop on must
;;; have a source box, including operator characters, a prime mark, an accented
;;; nucleus and every matrix cell.
(defun leaf-has-box-p (expression path)
  (let* ((formula (eikonal.math:make-math-formula expression))
         (box (eikonal.math:formula-box formula)))
    (multiple-value-bind (node x baseline)
        (eikonal.math::formula-source-box box path)
      (declare (ignore x baseline))
      (and node
           (plusp (eikonal.math:formula-box-width node))
           (plusp (+ (eikonal.math:formula-box-height node)
                     (eikonal.math:formula-box-depth node)))))))

(let* ((expression
         (eikonal.math:seq
          #\MATHEMATICAL_LEFT_ANGLE_BRACKET
          (eikonal.math:var "a")
          #\|
          (eikonal.math:rprime (eikonal.math:var "a") "'")
          #\MATHEMATICAL_RIGHT_ANGLE_BRACKET
          #\=
          (eikonal.math:big :prod (eikonal.math:var "k"))
          #\(
          1
          #\+
          (eikonal.math:sub (eikonal.math:accent :bar (eikonal.math:var "a"))
                            (eikonal.math:var "k"))
          #\)))
       (formula (eikonal.math:make-math-formula expression))
       (node (eikonal.math:formula-node formula))
       (leaves (eikonal.math::formula-content-leaf-paths node)))
  (check "seq 根公式里的算符是内容叶"
         (member '(2) leaves :test #'equal)
         (format nil "leaves=~s" leaves))
  (dolist (path leaves)
    (check (format nil "seq 根公式内容叶 ~s 有盒" path)
           (leaf-has-box-p expression path)
           (format nil "~s" (source-of expression path))))
  ;; A synthetic style path inside a prime mark must not leak out of the hit
  ;; test: focusing it would signal in FORMULA-EDITOR-FOCUS.
  (let ((prime (find-if
                (lambda (path)
                  (multiple-value-bind (text kind)
                      (eikonal.math::formula-text-leaf-value
                       (eikonal.math::formula-path-value node path))
                    (declare (ignore kind))
                    (equal text "'")))
                leaves)))
    (multiple-value-bind (node* x baseline)
        (eikonal.math::formula-source-box
         (eikonal.math:formula-box formula) prime)
      (multiple-value-bind (left top right bottom)
          (eikonal.math::formula-source-box-rect
           (eikonal.math:formula-box formula) node* x baseline)
        (declare (ignore left right))
        (let* ((scale (eikonal.math::formula-effective-scale formula))
               (hit (eikonal.math::formula-path-at-position
                     formula
                     (* scale x)
                     (* scale (/ (+ top bottom) 2)))))
          (check "prime 的命中路径是合法节点路径"
                 (and hit (eikonal.math::formula-path-valid-p node hit))
                 (format nil "hit=~s" hit)))))))

;;; Nested forms used to fall off the root annotator entirely.
(let* ((expression (eikonal.math:seq
                    (eikonal.math:var "x")
                    (eikonal.math:sub (eikonal.math:accent :bar (eikonal.math:var "a"))
                                      (eikonal.math:var "k"))))
       (formula (eikonal.math:make-math-formula expression)))
  (dolist (path (eikonal.math::formula-content-leaf-paths
                 (eikonal.math:formula-node formula)))
    (check (format nil "seq 里的重音内容叶 ~s 有盒" path)
           (leaf-has-box-p expression path)
           (format nil "~s" (source-of expression path)))))

(let* ((expression (eikonal.math:seq
                    (eikonal.math:var "x")
                    (eikonal.math:matrix
                     (eikonal.math:row (eikonal.math:var "a") (eikonal.math:var "b"))
                     (eikonal.math:row 1 2))))
       (formula (eikonal.math:make-math-formula expression)))
  (dolist (path (eikonal.math::formula-content-leaf-paths
                 (eikonal.math:formula-node formula)))
    (check (format nil "seq 里的矩阵格 ~s 有盒" path)
           (leaf-has-box-p expression path)
           (format nil "~s" (source-of expression path)))))

;;; The remaining 「hidden cell」 shapes: text/upright atoms, delimiter
;;; arguments, WIDE rewrites, WITH attribute composition, a composite fence
;;; content, and a reference label.  Each must either be a leaf with a box or
;;; be metadata with no leaf at all.
(let ((cases
        (list (cons "text" (eikonal.math:text "ab"))
              (cons "upright" (eikonal.math:upright "dx"))
              (cons "delim" (eikonal.math:delim :paren #\a :paren))
              (cons "left" (eikonal.math:left :paren #\a))
              (cons "right" (eikonal.math:right :paren #\a))
              (cons "mid" (eikonal.math:mid :bar))
              (cons "wide-underbar" (eikonal.math:wide :underbar #\a))
              (cons "wide-brace" (eikonal.math:wide :brace #\a))
              (cons "wide-underbrace" (eikonal.math:wide :underbrace #\a))
              (cons "with-multi" (eikonal.math:with '(:color :red :style :text) #\a))
              (cons "with-empty" (eikonal.math:with '() #\a))
              (cons "fence-seq" (eikonal.math:fence :paren (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:var "b"))))
              (cons "reference" (eikonal.math:ref "eq:1"))
              (cons "seq-text" (eikonal.math:seq #\x (eikonal.math:text "ab")))
              (cons "seq-upright" (eikonal.math:seq #\x (eikonal.math:upright "dx")))
              (cons "seq-delim" (eikonal.math:seq #\x (eikonal.math:delim :paren #\a :paren)))
              (cons "seq-left" (eikonal.math:seq #\x (eikonal.math:left :paren #\a)))
              (cons "seq-wide-underbar" (eikonal.math:seq #\x (eikonal.math:wide :underbar #\a)))
              (cons "seq-wide-brace" (eikonal.math:seq #\x (eikonal.math:wide :brace #\a)))
              (cons "seq-with-multi" (eikonal.math:seq #\x (eikonal.math:with '(:color :red :style :text) #\a)))
              (cons "seq-fence-seq" (eikonal.math:seq #\x (eikonal.math:fence :paren (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:var "b")))))
              (cons "seq-reference" (eikonal.math:seq (eikonal.math:var "x") (eikonal.math:ref "eq:1"))))))
  (dolist (case cases)
    (let* ((expression (cdr case))
           (formula (eikonal.math:make-math-formula expression)))
      (dolist (path (eikonal.math::formula-content-leaf-paths
                     (eikonal.math:formula-node formula)))
        (check (format nil "~a 的内容叶 ~s 有盒" (car case) path)
               (leaf-has-box-p expression path)
               (format nil "~s" (source-of expression path)))))))

;;; MC2 P1：复合格进同一张 cell 索引 —— fence/with content 没有真实容器盒，
;;; FORMULA-SUB-BOXES 必须给一个合成并集盒；cell/ink 两个入口也要分开。
(dolist (case (list (list "fence-content" (eikonal.math:fence :paren (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:var "b"))) '(1))
                      (list "with-content" (eikonal.math:with '(:color :red) #\a) '(1))
                      (list "sequence-cell" (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:var "b")) '(0))))
  (let* ((expression (second case))
         (path (third case))
         (formula (eikonal.math:make-math-formula expression))
         (sub (find path (eikonal.math:formula-sub-boxes formula)
                    :key #'car :test #'equal)))
    (check (format nil "复合格 ~a 的 cell ~s 在 sub-boxes 里" (first case) path)
           (and sub
                (plusp (eikonal.editor.api:box-width (cdr sub))))
           (format nil "~s" sub))
    (multiple-value-bind (cell-node cell-x cell-base)
        (eikonal.math:formula-cell-box formula path)
      (declare (ignore cell-x cell-base))
      (check (format nil "复合格 ~a 的 cell ~s 有 cell box" (first case) path)
             (not (null cell-node))
             (format nil "~s" cell-node)))))

;;; 文本叶：cell box 可以比 ink box 宽（accent skew / limit rebox），但 ink
;;; 必须存在且不更宽；字符 offset/选区读 ink。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:frac (eikonal.math:text "abcd") (eikonal.math:var "c"))))
       (path '(0 0)))
  (multiple-value-bind (cell-node cell-x cell-base)
      (eikonal.math:formula-cell-box formula path)
    (declare (ignore cell-x cell-base))
    (multiple-value-bind (ink-node ink-x ink-base)
        (eikonal.math:formula-ink-box formula path)
      (declare (ignore ink-x ink-base))
      (check "文本叶同时有 cell box 与 ink box"
             (and cell-node ink-node)
             (format nil "cell=~s ink=~s" cell-node ink-node))
      (check "文本叶的 ink 不宽于 cell"
             (and cell-node ink-node
                  (<= (eikonal.math:formula-box-width ink-node)
                      (eikonal.math:formula-box-width cell-node)))
             (format nil "cell=~s ink=~s"
                     (and cell-node (eikonal.math:formula-box-width cell-node))
                     (and ink-node (eikonal.math:formula-box-width ink-node)))))))

(format t "~&@@@ 多字符原子 source box 数 = ~a，失败数 = ~a~%@@@ DONE~%"
        (- *checks* *failures*) *failures*)
(finish-output)
