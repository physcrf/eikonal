;;; 审计：公式 cell 模型不变量（MC2 · P0）。
;;;
;;;   sbcl --non-interactive --load check-formula-cell-invariant.lisp
;;;
;;; 目标不是再列一遍「哪些 form 有盒」，而是把 MC2 要收口的不变量写成可执行
;;; 断言，并对**所有** math-node 子类、复合 cell、以及 quapi 页面语料逐条检查：
;;;
;;;   1. 每个可停 cell 的 path 都能被节点树解析；
;;;   2. 每个可停 cell 都有盒（真实盒或同一套索引给出的合成盒）；
;;;   3. FORMULA-SUB-BOXES 的 path 都是合法 cell path；
;;;   4. 点击 cell 的盒中心返回该 cell 或其子 cell 的合法 path；
;;;   5. L/R 序列按路径顺序、不重复；
;;;   6. 字符范围用的 ink 盒不宽于 cell 盒；
;;;   7. 根单原子公式（path NIL）有明确行为。
;;;
;;; 已知缺口先显式 allowlist，P2 实现命名算符格后必须删除 allowlist：
;;;   - MATH-BIG / MATH-NAMED-OPERATOR / MATH-LIMITS-OPERATOR 的算符字形
;;;     目前不是可停 cell（MC2 §1 第 1 条）。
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

(defparameter *operator-cell-allowlist* nil
  "MC2 P2 之后没有例外：BIG / 命名算符 / limits 算符的字形都是 cell。")

(defun invisible-cell-p (node path)
  "True when PATH is inside HPHANTOM / VPHANTOM / SMASH.

These wrappers deliberately drop one dimension (or all ink) in TeX: hphantom
keeps width but has no height/depth, vphantom keeps vertical size but has zero
width, smash has zero height/depth.  They are explicit no-box synthetic cells
in the ME1 contract, not missing typesetter source boxes."
  (loop for depth from 0 to (length path)
        for ancestor = (eikonal.math::formula-path-value
                        node (subseq path 0 depth))
        when (and (eikonal.math:formula-tree-p ancestor)
                  (or (typep ancestor 'eikonal.math::math-hphantom)
                      (typep ancestor 'eikonal.math::math-vphantom)
                      (typep ancestor 'eikonal.math::math-smash)))
          return t))

(defparameter *samples*
  ;; 每个 math-node 直接子类一条样例公式。BIG 用 SEQ 包住 body（节点的根形态）。
  `(("number" . ,(eikonal.math:num 12))
    ("variable" . ,(eikonal.math:var "x"))
    ("text" . ,(eikonal.math:text "ab"))
    ("literal" . "ab")
    ("symbol" . ,(eikonal.math:seq #\=))
    ("upright" . ,(eikonal.math:upright "dx"))
    ("sequence" . ,(eikonal.math:seq #\a #\b))
    ("application" . ,(eikonal.math:application 'sin (eikonal.math:var "x")))
    ("infix" . ,(eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")))
    ("relation" . ,(eikonal.math:seq (eikonal.math:var "a") #\= 1))
    ("fraction" . ,(eikonal.math:frac #\a #\b))
    ("division" . ,(eikonal.math:divide (eikonal.math:var "a") (eikonal.math:var "b")))
    ("binomial" . ,(eikonal.math:binom (eikonal.math:var "n") (eikonal.math:var "k")))
    ("sqrt" . ,(eikonal.math:radical #\x nil))
    ("superscript" . ,(eikonal.math:sup #\a 2))
    ("subscript" . ,(eikonal.math:sub (eikonal.math:var "a") (eikonal.math:var "k")))
    ("left-superscript" . ,(eikonal.math:lsup 2 (eikonal.math:var "a")))
    ("left-subscript" . ,(eikonal.math:lsub (eikonal.math:var "k") (eikonal.math:var "a")))
    ("left-scripts" . ,(eikonal.math:lscripts 1 2 (eikonal.math:var "a")))
    ("left-prime" . ,(eikonal.math:lprime (eikonal.math:var "a")))
    ("right-prime" . ,(eikonal.math:rprime (eikonal.math:var "a")))
    ("big" . ,(eikonal.math:seq (eikonal.math:big :sum 0 (eikonal.math:var "n"))
                                (eikonal.math:var "k")))
    ("named-operator" . ,(eikonal.math:operator "sin" #\x))
    ("limits-operator" . ,(eikonal.math:operator-limits "lim" 0 (eikonal.math:var "n")
                                                       (eikonal.math:var "x")))
    ("accent" . ,(eikonal.math:accent :hat (eikonal.math:var "a")))
    ("wide" . ,(eikonal.math:wide :bar (eikonal.math:var "a")))
    ("fence" . ,(eikonal.math:fence :paren (eikonal.math:seq (eikonal.math:var "a")
                                                             (eikonal.math:var "b"))))
    ("delimiter" . ,(eikonal.math:delim :paren (eikonal.math:var "a") :paren))
    ("left-delimiter" . ,(eikonal.math:left :paren (eikonal.math:var "a")))
    ("right-delimiter" . ,(eikonal.math:right :paren (eikonal.math:var "a")))
    ("mid" . ,(eikonal.math:seq (eikonal.math:var "a") (eikonal.math:mid :bar)))
    ("spacing" . ,(eikonal.math:seq (eikonal.math:var "a") (eikonal.math:spacing :thin)))
    ("style" . ,(eikonal.math:style :text (eikonal.math:text "if")))
    ("color" . ,(eikonal.math:color :red (eikonal.math:var "a")))
    ("with" . ,(eikonal.math:with '(:color :red) (eikonal.math:var "a")))
    ("matrix" . ,(eikonal.math:matrix (eikonal.math:row (eikonal.math:var "a")
                                                        (eikonal.math:var "b"))
                                      (eikonal.math:row 1 2)))
    ("array" . ,(eikonal.math:array-form '(:left :right)
                                         (eikonal.math:row (eikonal.math:var "a")
                                                           (eikonal.math:var "b"))))
    ("row" . ,(eikonal.math:row (eikonal.math:var "a") (eikonal.math:var "b")))
    ("grid-cell" . ,(eikonal.math:grid-cell (eikonal.math:var "a") :col-span 2))
    ("neg" . ,(eikonal.math:neg (eikonal.math:var "a")))
    ("not" . ,(eikonal.math:negate (eikonal.math:var "a")))
    ("boxed" . ,(eikonal.math:boxed (eikonal.math:var "a")))
    ("hphantom" . ,(eikonal.math:hphantom (eikonal.math:var "a")))
    ("vphantom" . ,(eikonal.math:vphantom (eikonal.math:var "a")))
    ("smash" . ,(eikonal.math:smash (eikonal.math:var "a")))
    ("cancel" . ,(eikonal.math:cancel (eikonal.math:var "a")))
    ("overline" . ,(eikonal.math:overline (eikonal.math:var "a")))
    ("underline" . ,(eikonal.math:underline (eikonal.math:var "a")))
    ("overbrace" . ,(eikonal.math:overbrace (eikonal.math:var "a")))
    ("underbrace" . ,(eikonal.math:underbrace (eikonal.math:var "a")))
    ("factorial" . ,(eikonal.math:factorial (eikonal.math:var "a")))
    ("above" . ,(eikonal.math:above (eikonal.math:var "t") (eikonal.math:var "a")))
    ("below" . ,(eikonal.math:below (eikonal.math:var "b") (eikonal.math:var "a")))
    ("empty" . ,(eikonal.math:empty))
    ("reference" . ,(eikonal.math:ref "eq:one"))
    ("literal-delimiter" . ,(eikonal.math:ldelim "|")))
  "每条样例覆盖一个 node class；值同时用来跑不变量检查。")

;;; quapi 语料（2026-11-26 的 Fermionic coherent states / QuAPI 页面，抽代表式）。
(defparameter *quapi-corpus*
  (list
   (eikonal.math:seq
    (eikonal.math:sub (eikonal.math:accent :hat (eikonal.math:var "a"))
                      (eikonal.math:var "k"))
    #\|
    0
    #\MATHEMATICAL_RIGHT_ANGLE_BRACKET
    #\=
    (eikonal.math:spacing :quad)
    (eikonal.math:sub (eikonal.math:sup (eikonal.math:accent :hat (eikonal.math:var "a"))
                                        (eikonal.math:var "dagger"))
                      (eikonal.math:var "k"))
    #\|
    1
    #\MATHEMATICAL_RIGHT_ANGLE_BRACKET)
   (eikonal.math:seq
    #\|
    (eikonal.math:var "a")
    #\MATHEMATICAL_RIGHT_ANGLE_BRACKET
    #\=
    (eikonal.math:sup
     (eikonal.math:var "e")
     (eikonal.math:seq #\-
                       (eikonal.math:big :sum (eikonal.math:var "k"))
                       (eikonal.math:sub (eikonal.math:var "a") (eikonal.math:var "k"))
                       (eikonal.math:sub
                        (eikonal.math:sup (eikonal.math:accent :hat (eikonal.math:var "a"))
                                          (eikonal.math:var "dagger"))
                        (eikonal.math:var "k"))))
    #\|
    0
    #\MATHEMATICAL_RIGHT_ANGLE_BRACKET
    #\=
    (eikonal.math:big :prod (eikonal.math:var "k"))
    #\(
    1
    #\-
    (eikonal.math:sub (eikonal.math:var "a") (eikonal.math:var "k"))
    (eikonal.math:sub (eikonal.math:sup (eikonal.math:accent :hat (eikonal.math:var "a"))
                                        (eikonal.math:var "dagger"))
                      (eikonal.math:var "k"))
    #\))
   (eikonal.math:seq
    (eikonal.math:big :int)
    (eikonal.math:text "d")
    (eikonal.math:sub (eikonal.math:var "a") (eikonal.math:var "k"))
    1
    #\=
    0
    (eikonal.math:text ",")
    (eikonal.math:spacing :quad)
    (eikonal.math:big :int)
    (eikonal.math:text "d")
    (eikonal.math:sub (eikonal.math:var "a") (eikonal.math:var "k"))
    (eikonal.math:sub (eikonal.math:var "a") (eikonal.math:var "k"))
    #\=
    1)
   (eikonal.math:seq
    (eikonal.math:operator "Tr")
    (eikonal.math:spacing :thin)
    (eikonal.math:accent :hat (eikonal.math:var "A"))
    #\=
    (eikonal.math:big :int)
    (eikonal.math:text "D")
    #\[
    (eikonal.math:accent :bar (eikonal.math:var "a"))
    (eikonal.math:var "a")
    #\]
    (eikonal.math:sup
     (eikonal.math:var "e")
     (eikonal.math:seq
      #\-
      (eikonal.math:big :sum (eikonal.math:var "k"))
      (eikonal.math:sub (eikonal.math:accent :bar (eikonal.math:var "a"))
                        (eikonal.math:var "k"))
      (eikonal.math:spacing :thin)
      (eikonal.math:sub (eikonal.math:var "a") (eikonal.math:var "k"))))
    #\MATHEMATICAL_LEFT_ANGLE_BRACKET
    (eikonal.math:spacing :thin)
    #\-
    (eikonal.math:var "a")
    (eikonal.math:spacing :thin)
    #\|
    (eikonal.math:accent :hat (eikonal.math:var "A"))
    #\|
    (eikonal.math:spacing :thin)
    (eikonal.math:var "a")
    (eikonal.math:spacing :thin)
    #\MATHEMATICAL_RIGHT_ANGLE_BRACKET)
   (eikonal.math:fence
    :bracket
    (eikonal.math:matrix
     (eikonal.math:row (eikonal.math:factorial (eikonal.math:var "a"))
                       (eikonal.math:frac (eikonal.math:var "b") (eikonal.math:var "c")))
     (eikonal.math:row (eikonal.math:radical (eikonal.math:var "d"))
                       (eikonal.math:overbrace (eikonal.math:var "e")))))))

;;; ---------------------------------------------------------------------------
;;; 工具
;;; ---------------------------------------------------------------------------

(defun node-classes-in (node)
  "NODE 树里出现的所有 formula-tree class（含根）。

用 NODE-ARGUMENTS 而不是 FORMULA-CHILD：BIG 的路径视图把 body 兄弟展开成
参数，FORMULA-CHILD 会把 (big ...) 自身跳过，覆盖检查就漏掉 MATH-BIG。"
  (let ((classes '()))
    (labels ((walk (value)
               (when (eikonal.math:formula-tree-p value)
                 (pushnew (class-of value) classes :test #'eq)
                 (dolist (argument (eikonal.math:node-arguments value))
                   (walk argument)))))
      (walk node))
    classes))

(defun operator-head-paths (node &optional path)
  "公式里每个算符格的 path（BIG / 命名算符 / limits 算符的 PATH 0）。

BIG-first 的 SEQ 把算符折进自己的 path 0；其它算符节点在节点 path 的 0 号头格。
"
  (let ((paths '()))
    (labels ((walk (value value-path)
               (when (eikonal.math:formula-tree-p value)
                 (cond
                   ((or (eikonal.math::formula-cell-operator-p value)
                        (eikonal.math::formula-cell-big-sequence-p value))
                    (push (append value-path '(0)) paths)
                    (dolist (index (eikonal.math::formula-content-argument-indices value))
                      (walk (eikonal.math:formula-child value index)
                            (append value-path (list index)))))
                   (t
                    (dolist (index (eikonal.math::formula-content-argument-indices value))
                      (walk (eikonal.math:formula-child value index)
                            (append value-path (list index)))))))))
      (walk node path))
    (nreverse paths)))

(defun formula-cell-box (formula path)
  "P0 阶段唯一入口：FORMULA-SOURCE-BOX（P1 会换成 FORMULA-CELL-BOX）。"
  (eikonal.math::formula-source-box (eikonal.math:formula-box formula) path))

(defun box-present-p (formula path)
  (multiple-value-bind (node x baseline) (formula-cell-box formula path)
    (declare (ignore x baseline))
    (and node
         (plusp (eikonal.math:formula-box-width node))
         (plusp (+ (eikonal.math:formula-box-height node)
                   (eikonal.math:formula-box-depth node))))))

(defun path-descendant-or-equal-p (path ancestor)
  (or (equal path ancestor)
      (and (> (length path) (length ancestor))
           (equal (subseq path 0 (length ancestor)) ancestor))))

(defun click-center-path (formula path)
  "PATH 的 cell 盒中心点击返回的 path。"
  (let ((box (eikonal.math:formula-box formula))
        (scale (eikonal.math::formula-effective-scale formula)))
    (multiple-value-bind (node x baseline) (formula-cell-box formula path)
      (when node
        (multiple-value-bind (left top right bottom)
            (eikonal.math::formula-source-box-rect box node x baseline)
          (eikonal.math::formula-path-at-position
           formula
           (* scale (/ (+ left right) 2))
           (* scale (/ (+ top bottom) 2))))))))

(defun audit-formula (label expression)
  (let* ((formula (eikonal.math:make-math-formula expression))
         (node (eikonal.math:formula-node formula))
         (leaves (eikonal.math::formula-content-leaf-paths node)))
    ;; 0. 根单原子/空公式：path NIL 是整条公式也是唯一叶，行为写明。
    (when (and (= (length leaves) 1) (null (first leaves)))
      (check (format nil "~a：根单 cell 的 path 是 NIL" label)
             (null (first leaves))
             "root atom")
      (check (format nil "~a：根单 cell 不产生 sub-box" label)
             (null (eikonal.math:formula-sub-boxes formula))
             (format nil "~s" (eikonal.math:formula-sub-boxes formula)))
      (setf leaves '()))
    ;; 1. 所有可停 cell 的 path 合法且有序、不重复。
    (check (format nil "~a：cell path 全部可被节点树解析" label)
           (every (lambda (path) (eikonal.math:formula-path-valid-p node path))
                  leaves)
           (format nil "~s" leaves))
    (check (format nil "~a：L/R 序列不重复" label)
           (= (length leaves) (length (remove-duplicates leaves :test #'equal)))
           (format nil "~s" leaves))
    (check (format nil "~a：L/R 序列按路径顺序" label)
           (equal leaves (sort (copy-list leaves)
                               #'eikonal.math::formula-path-less-p))
           (format nil "~s" leaves))
    ;; 2. 每个 cell 有盒；点击中心落在该 cell 或子 cell。
    (dolist (path leaves)
      (unless (invisible-cell-p node path)
        (let ((present (box-present-p formula path)))
          (check (format nil "~a：cell ~s 有盒" label path)
                 present
                 (format nil "~a" present))
          (check (format nil "~a：cell ~s 的 caret 由 cell index 给出（不落几何回退）"
                         label path)
                 (not (null (eikonal.math::formula-caret-local-box formula path 0)))
                 "FORMULA-CARET-POSITION fallback")
          (when present
            (let ((hit (click-center-path formula path)))
              (check (format nil "~a：cell ~s 中心点击返回合法 cell" label path)
                     (and hit
                          (eikonal.math:formula-path-valid-p node hit)
                          (path-descendant-or-equal-p hit path))
                     (format nil "hit=~s" hit)))))))
    ;; 2b. 统一 cell 索引：每个 cell（含复合格）都有盒，且都在 sub-boxes 里。
    (let* ((cells (eikonal.math:formula-cell-paths formula))
           (index (eikonal.math:formula-cell-index formula))
           (sub-paths (mapcar #'car (eikonal.math:formula-sub-boxes formula))))
      (dolist (path cells)
        (unless (invisible-cell-p node path)
          (check (format nil "~a：cell index 覆盖 ~s" label path)
                 (gethash path index)
                 (format nil "~a" (not (null (gethash path index)))))
          (check (format nil "~a：sub-boxes 覆盖 cell ~s" label path)
                 (member path sub-paths :test #'equal)
                 (format nil "~a" (not (null (member path sub-paths :test #'equal)))))
          (when (gethash path index)
            (let ((hit (click-center-path formula path)))
              (check (format nil "~a：复合格/cell ~s 中心点击合法" label path)
                     (and hit
                          (eikonal.math:formula-path-valid-p node hit)
                          (path-descendant-or-equal-p hit path))
                     (format nil "hit=~s" hit)))))))
    ;; 3. FORMULA-SUB-BOXES 的 path 都是合法 cell path。
    (dolist (entry (eikonal.math:formula-sub-boxes formula))
      (let ((path (car entry)))
        (check (format nil "~a：sub-box ~s 是合法 cell path" label path)
               (eikonal.math:formula-path-valid-p node path)
               (format nil "~s" (eikonal.math:formula-path-valid-p node path)))))
    ;; 4. source paths（排版层标注）全部能回到节点树。
    (dolist (path (eikonal.math::formula-source-paths (eikonal.math:formula-box formula)))
      (check (format nil "~a：source path ~s 可解析" label path)
             (eikonal.math:formula-path-valid-p node path)
             (format nil "~s" path)))
    ;; 5. 字符范围只用 ink 盒：最深盒不宽于 cell 盒。
    (dolist (path leaves)
      (when (and (eikonal.math::formula-content-leaf-path-p formula path)
                 (not (invisible-cell-p node path)))
        (multiple-value-bind (text kind)
            (eikonal.math::formula-text-leaf-value
             (eikonal.math:formula-path-value node path))
          (declare (ignore kind))
          (when (and text (plusp (length text)))
            (let* ((box (eikonal.math:formula-box formula))
                   (cell-width
                     (multiple-value-bind (cell-node cx cb)
                         (formula-cell-box formula path)
                       (declare (ignore cx cb))
                       (and cell-node (eikonal.math:formula-box-width cell-node))))
                   (ink-width
                     (multiple-value-bind (ink-node ix ib)
                         (eikonal.math::formula-source-box-deepest box path)
                       (declare (ignore ix ib))
                       (and ink-node (eikonal.math:formula-box-width ink-node)))))
              (check (format nil "~a：文本叶 ~s 的 ink 盒不宽于 cell 盒" label path)
                     (and cell-width ink-width (<= ink-width cell-width))
                     (format nil "cell=~s ink=~s" cell-width ink-width)))))))
    ;; 6. MC2 P2：每个算符字形都是导航 cell，有盒、可点，allowlist 为空。
    (let ((operator-paths (operator-head-paths node)))
      (when operator-paths
        (check (format nil "~a：找到算符 cell" label)
               (plusp (length operator-paths))
               (format nil "~s" operator-paths)))
      (dolist (path operator-paths)
        (check (format nil "~a：算符 cell ~s 在 L/R 序列里" label path)
               (member path leaves :test #'equal)
               (format nil "leaves=~s" leaves))
        (check (format nil "~a：算符 cell ~s 有盒" label path)
               (box-present-p formula path)
               (format nil "~a" (box-present-p formula path)))
        (let ((hit (click-center-path formula path)))
          (check (format nil "~a：算符 cell ~s 中心点击合法" label path)
                 (and hit
                      (eikonal.math:formula-path-valid-p node hit)
                      (path-descendant-or-equal-p hit path))
                 (format nil "hit=~s" hit)))))
    formula))

;;; ---------------------------------------------------------------------------
;;; 1. 覆盖所有 node class
;;; ---------------------------------------------------------------------------

(let ((samples (mapcar #'cdr *samples*))
      (seen '()))
  (dolist (expression samples)
    (pushnew (class-of (eikonal.math:formula-node
                        (eikonal.math:make-math-formula expression)))
             seen :test #'eq))
  (dolist (sample *samples*)
    (when (eikonal.math:formula-tree-p (cdr sample))
      (dolist (class (node-classes-in (eikonal.math:coerce-formula-node (cdr sample))))
        (pushnew class seen :test #'eq))))
  (let ((all (loop for class in (sb-mop:class-direct-subclasses
                                 (find-class 'eikonal.math::math-node))
                   collect class)))
    (dolist (class all)
      (check (format nil "node class ~a 有 cell 不变量样例" class)
             (member class seen :test #'eq)
             (format nil "sample table 未覆盖 ~a" class)))))

;;; ---------------------------------------------------------------------------
;;; 2. 每个样例跑不变量
;;; ---------------------------------------------------------------------------

(dolist (sample *samples*)
  (handler-case
      (audit-formula (car sample) (cdr sample))
    (error (condition)
      (check (format nil "~a：排版/审计不报错" (car sample)) nil
             (format nil "~a" condition)))))

;;; ---------------------------------------------------------------------------
;;; 3. quapi 语料
;;; ---------------------------------------------------------------------------

(loop for expression in *quapi-corpus*
      for index from 1
      do (handler-case
             (audit-formula (format nil "quapi-~d" index) expression)
           (error (condition)
             (check (format nil "quapi-~d：排版/审计不报错" index) nil
                    (format nil "~a" condition)))))

(format t "~&@@@ cell 不变量检查数 = ~a，失败数 = ~a~%@@@ DONE~%"
        *checks* *failures*)
(finish-output)
