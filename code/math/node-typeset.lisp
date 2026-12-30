;;;; node-typeset.lisp — 语义节点 -> noad 的 CLOS 分派（MC1a）。
;;;;
;;;; 旧 MATH-NOADS 的 `(case (car expression))` 不再存在：一个节点类一个方法。
;;;; 这里复用 math-objects.lisp 的 noad 构造 helper（noad-field / nucleus-field /
;;;; operator-noads / custom-operator-noads ...），方法的参数从 NODE-ARGUMENTS
;;;; 取，因此路径编号与旧 form 完全一致。

(in-package #:eikonal.math)

;;; ---------------------------------------------------------------------------
;;; 公用小工具
;;; ---------------------------------------------------------------------------

(defun typeset-argument (arguments index path path-p)
  (math-noads (nth index arguments)
              (and path-p (append path (list index))) path-p))

(defun typeset-arg-field (arguments index path path-p)
  "The INDEX-th argument as a field, tagged with that argument's path.

The field's source is the argument path (not the parent's); CLEAN-BOX copies
it to the box the script/fraction/accent code builds from the field."
  (let ((argument-path (and path-p (append path (list index)))))
    (let ((field (tex:make-sub-mlist-field
                  (link-noads (typeset-argument arguments index path path-p)))))
      (when argument-path
        (setf (tex:field-source field) argument-path))
      field)))

(defun typeset-arguments (arguments path path-p &optional (start 0))
  (loop for argument in (nthcdr start arguments)
        for index from start
        append (math-noads argument
                           (and path-p (append path (list index))) path-p)))

(defun variable-noads (name)
  "变量/名字 NAME（字符串）的 noads。

已知符号名（alpha、Beta、varepsilon…）走符号表；单个字母按原样大小写做数学变量；
其余名字按小写名字查表。

单个**非 ASCII** 字母（`#\\ε`）要先翻成符号表里的名字再排：不然文本字体那条路会给出
和 CM 斜体不同的字形（2026-12-04 方言：希腊字母走 Unicode 字符）。"
  (cond
    ((known-symbol-p name) (symbol-noads name))
    ((and (= (length name) 1)
          (alpha-char-p (char name 0))
          (symbol-name-of-code (char-code (char name 0))))
     (symbol-noads (symbol-name-of-code (char-code (char name 0)))))
    ((and (= (length name) 1) (alpha-char-p (char name 0)))
     (text-noads name))
    (t (let ((lower (string-downcase name)))
         ;; 保留键入时的拼写大小写（`xN` 排成 x、N 两个数学变量）；全大写的
         ;; 老名字仍按小写查表，旧文档的渲染不变。
         (if (and (some #'lower-case-p name) (not (known-symbol-p lower)))
             (text-noads name)
             (symbol-noads lower))))))

;;; ---------------------------------------------------------------------------
;;; Atoms
;;; ---------------------------------------------------------------------------

(defmethod typeset-node ((node math-number) &optional path path-p)
  (atom-noads (number-noads (first (node-arguments node))) path path-p))

(defmethod typeset-node ((node math-variable) &optional path path-p)
  (atom-noads (variable-noads (first (node-arguments node))) path path-p))

(defmethod typeset-node ((node math-text) &optional path path-p)
  ;; ME2：TEXT/UPRIGHT 的包装节点就是唯一 cell/leaf；字符串只是 payload，
  ;; 不再把 source box 打在 (PATH 0)。
  (tag-noads (list (text-noad (first (node-arguments node)) :host-text t))
             (and path-p path)))

(defmethod typeset-node ((node math-symbol) &optional path path-p)
  "算符字符原子：只用符号表的 class（Rel/Bin/Ord）决定间距，不分组。

字符原子先按码点翻回符号名再排：`#\\∞` 要走 CM 的 ∞（655361），不能用文本字体那个
窄的（327680）；`#\\=` 这类 ASCII 也有别名表兜底。"
  (let* ((name (first (node-arguments node)))
         (canonical (and (stringp name)
                         (= 1 (length name))
                         (symbol-name-of-code (char-code (char name 0))))))
    (atom-noads (cond (canonical (symbol-noads canonical))
                      ((known-symbol-p name) (symbol-noads name))
                      (t (text-noads name)))
                path path-p)))

(defmethod typeset-node ((node math-upright) &optional path path-p)
  (tag-noads (list (text-noad (first (node-arguments node))))
             (and path-p path)))

(defmethod typeset-node ((node math-literal-delimiter) &optional path path-p)
  (let ((string (first (node-arguments node))))
    (unless (and (stringp string) (= (length string) 1))
      (error "(ldelim ...) 需要一个字符的字符串，收到 ~s。" string))
    (tag-noads (text-noads string) (and path-p path))))

;;; ---------------------------------------------------------------------------
;;; 顺序、应用、中缀、关系
;;; ---------------------------------------------------------------------------

(defmethod typeset-node ((node math-sequence) &optional path path-p)
  ;; 旧视图把 BIG 之后的兄弟并回它的 body（旧 form 的参数 3、4…）。排版这里
  ;; 用同一套路径给这些兄弟打 source，这样 MC1c 之前的 caret/命中仍能对上；
  ;; 节点本身没有 body 槽。根上的 BIG 没有外面的 LIST，body 路径是 3、4…。
  (when (and (null path)
             (let ((first (first (node-arguments node))))
               (typep first 'math-big)))
    (return-from typeset-node
      (let* ((children (node-arguments node))
             (big (first children)))
        (append (math-noads big nil path-p)
                (loop for child in (rest children)
                      for index from 3
                      append (math-noads
                              child (and path-p (list index)) path-p))))))
  (let ((result '())
        (big-index nil)
        (body-offset 0))
    (loop for child in (node-arguments node)
          for index from 0
          do (cond
               ((and (typep child 'math-big) (zerop index))
                ;; 序列以 BIG 开头：旧 form 折成 `(big name sub sup body…)`，
                ;; 节点路径也按这份编号展开（NODE-BIG-SEQUENCE-P）。BIG 自己的
                ;; SUB/SUP 因此落在**本序列**的 1、2 号槽，body 兄弟是 3、4…；
                ;; 不能再套一层 `(path 0)`，否则与 NODE-PATH-VALUE 对不上。
                (setf big-index 0
                      body-offset 0)
                (setf result
                      (nconc result
                             (math-noads child (and path-p path) path-p))))
               ((typep child 'math-big)
                ;; BIG 在序列中间（`= \prod (…) = …` 这种一条公式里夹一个
                ;; 算符）：body 仍是普通兄弟，路径就是它在序列里的下标。以前
                ;; 这里无条件折成 `(big 3…)`，盒子 source path 与节点路径对不上，
                ;; 公式里大半格子没有盒，右键在开头两格之间来回跳（用户
                ;; 2026-11-26 报公式 (7)）。
                (setf big-index nil
                      body-offset 0)
                (setf result
                      (nconc result
                             (math-noads child
                                         (and path-p
                                              (append path (list index)))
                                         path-p))))
               (big-index
                (setf result
                      (nconc result
                             (math-noads child
                                         (and path-p
                                              (append path
                                                      (list (+ 3 body-offset))))
                                         path-p)))
                (incf body-offset))
               (t
                (setf result
                      (nconc result
                             (math-noads child
                                         (and path-p
                                              (append path (list index)))
                                         path-p))))))
    result))

(defmethod typeset-node ((node math-application) &optional path path-p)
  (let* ((arguments (node-arguments node))
         ;; head 现在是字符串（页面写 (app "sin" …)）；老的符号头也照 APPLICATION-HEAD-NAME
         ;; 归一，别在这里假设它一定是符号。
         (head (application-head-name node)))
    (cond
      ((known-symbol-p head)
       (let ((name (intern (string-upcase head) :eikonal.math)))
         (case (length arguments)
           (0 (name-noads name))
           (1 (append (name-noads name) (typeset-argument arguments 0 path path-p)))
           (t (operator-noads (loop repeat (1- (length arguments))
                                    collect name)
                              arguments path path-p)))))
      ((member head *limit-function-names* :test #'string-equal)
       (limit-noads head arguments path path-p))
      ((member head *binary-function-names* :test #'string-equal)
       (binary-function-noads head arguments path path-p))
      ((member head *function-names* :test #'string-equal)
       (append (list (function-noad head nil))
               (typeset-arguments arguments path path-p)))
      (t (error "~s 不是公式形式（head ~s）。" node head)))))

(defmethod typeset-node ((node math-infix) &optional path path-p)
  (let ((arguments (node-arguments node))
        (operator (math-infix-operator node)))
    (if (and (eq operator :minus) (= (length arguments) 1))
        (append (list (char-noad :ord 2 0))
                (typeset-argument arguments 0 path path-p))
        (operator-noads (loop repeat (1- (length arguments))
                              collect (ecase operator
                                        (:plus '+)
                                        (:minus '-)
                                        (:times '*)))
                        arguments path path-p))))

;;; ---------------------------------------------------------------------------
;;; 分式、根式、上下标
;;; ---------------------------------------------------------------------------

(defmethod typeset-node ((node math-fraction) &optional path path-p)
  (let ((arguments (node-arguments node)))
    (list (tex:make-fraction-noad nil
                                  (typeset-arg-field arguments 0 path path-p)
                                  (typeset-arg-field arguments 1 path path-p)))))

(defmethod typeset-node ((node math-division) &optional path path-p)
  (typeset-node (make-instance 'math-fraction :arguments (node-arguments node))
                path path-p))

(defmethod typeset-node ((node math-binomial) &optional path path-p)
  (let ((arguments (node-arguments node)))
    (list (tex:make-fraction-noad 0
                                  (typeset-arg-field arguments 0 path path-p)
                                  (typeset-arg-field arguments 1 path path-p)
                                  (tex:make-delimiter 0 40 3 0)
                                  (tex:make-delimiter 0 41 3 1)))))

(defmethod typeset-node ((node math-sqrt) &optional path path-p)
  (let* ((arguments (node-arguments node))
         (noad (tex:make-radical-noad
                (nucleus-field (first arguments)
                               (and path-p (append path '(0))) path-p)
                (tex:make-delimiter 2 112 3 112))))
    (when (second arguments)
      (setf (tex:n-supscr noad)
            (typeset-arg-field arguments 1 path path-p)))
    (list noad)))

(defmethod typeset-node ((node math-superscript) &optional path path-p)
  (script-noads :superscript
                (first (node-arguments node))
                (second (node-arguments node))
                path path-p))

(defmethod typeset-node ((node math-subscript) &optional path path-p)
  (script-noads :subscript
                (first (node-arguments node))
                (second (node-arguments node))
                path path-p))

(defmethod typeset-node ((node math-left-superscript) &optional path path-p)
  (let ((arguments (node-arguments node)))
    (list (tex:prescript-noad
           (typeset-arg-field arguments 1 path path-p)
           :supscr (typeset-arg-field arguments 0 path path-p)))))

(defmethod typeset-node ((node math-left-subscript) &optional path path-p)
  (let ((arguments (node-arguments node)))
    (list (tex:prescript-noad
           (typeset-arg-field arguments 1 path path-p)
           :subscr (typeset-arg-field arguments 0 path path-p)))))

(defmethod typeset-node ((node math-left-scripts) &optional path path-p)
  (let ((arguments (node-arguments node)))
    (list (tex:prescript-noad
           (typeset-arg-field arguments 2 path path-p)
           :subscr (typeset-arg-field arguments 0 path path-p)
           :supscr (typeset-arg-field arguments 1 path path-p)))))

(defun prime-mark-node (marks)
  "撇号串 MARKS -> 画成上标的节点。

  以前这里直接 `(text "'")`：用的是**正文字体**里的 ASCII 撇号，在数学排版里那是一
  条又高又小、而且竖直的短线，不是撇号该有的斜撇（用户 2026-11-26 报「prime 位置
  偏高，形状偏小，而且不是斜的」）。数学撇号 U+2032 在数学字体里本来就是一撇斜的，
  放到上标位置就是 TeX 里 x' 的样子；符号表里它的名字是 prime，走 (var \"prime\")
  就落进数学字体（family 0），间距按 Ord 走。

  MARKS 里的 `'`、`’`、`′` 一律按数学撇号画，其它字符仍按正文画（比如有人写
  (rprime x \"*\")）。多个撇号逐字排开。

  字号取 text 档：TeX 里 x' 的撇号是 script 号（10pt 正文 → 7pt，撇号高
  0.5556 em ≈ 0.9 倍 x-height），按 TeX 的规矩排出来偏小，用户 2026-11-26 要求
  "再大一点"。text 档是这台排版机上的下一档（没有中间档：字体只有 10/7/5pt 三种
  设计），撇号因此是 0.5556 em ≈ 1.29 倍 x-height，比 TeX 大四成左右。

  要更细的档位就得给绘制加一个缩放系数（现在只有整档切换）。"""
  (let* ((marks (or marks "'"))
         (nodes (loop for char across marks
                      collect (if (member char '(#\' #\’ #\′))
                                  (style :text (var "prime"))
                                  (text (string char))))))
    (cond ((null nodes) (style :text (var "prime")))
          ((null (rest nodes)) (first nodes))
          (t (apply #'seq nodes)))))

(defun attach-script-field (kind noads field)
  "Attach the already-built FIELD to the last of NOADS."
  (unless noads
    (setf noads (list (tex:ord-noad (tex:make-empty-field)))))
  (let ((tail (car (last noads))))
    (ecase kind
      (:superscript (setf (tex:n-supscr tail) field))
      (:subscript (setf (tex:n-subscr tail) field))))
  noads)

(defun prime-mark-nodes (marks)
  "MARKS as plain nodes: the math prime glyph for a quote, TEXT otherwise."
  (loop for char across (or marks "'")
        collect (if (member char '(#\' #\’ #\′))
                    (var "prime")
                    (text (string char)))))

(defun prime-mark-field (marks path path-p)
  "The prime mark as a field addressable at PATH, with no absolute style.

The old code typeset a synthetic `(style :text (var \"prime\"))` node, whose
content got the synthetic path (PATH 1), and then wrapped the field in an
absolute STYLED noad.  The field is attached as the base's superscript, so the
mlist's own sup_style selection already picks script for a text base and
scriptscript for a script base.  Forcing an absolute script style made a prime
inside a script context (e.g. the lower limit \\sum_{\\zeta',k}) stay at script
size and pushed the sum's depth down; leaving the field unstyled lets the
enclosing superscript choose the right size at every level."
  (let* ((noads (loop for node in (prime-mark-nodes marks)
                      append (math-noads node path path-p)))
         (field (tex:make-sub-mlist-field (link-noads noads))))
    (when (and path-p path)
      (setf (tex:field-source field) path))
    field))

(defmethod typeset-node ((node math-right-prime) &optional path path-p)
  (attach-script-field :superscript
                       (math-noads (first (node-arguments node))
                                   (and path-p (append path '(0))) path-p)
                       (prime-mark-field
                        (second (node-arguments node))
                        (and path-p (append path '(1))) path-p)))

(defmethod typeset-node ((node math-left-prime) &optional path path-p)
  (let ((arguments (node-arguments node)))
    (list (tex:prescript-noad
           (typeset-arg-field arguments 0 path path-p)
           :supscr (prime-mark-field
                    (second arguments)
                    (and path-p (append path '(1))) path-p)))))

;;; ---------------------------------------------------------------------------
;;; 大算符、命名算符
;;; ---------------------------------------------------------------------------

(defmethod typeset-node ((node math-big) &optional path path-p)
  (big-noads (node-arguments node) path path-p))

(defmethod typeset-node ((node math-named-operator) &optional path path-p)
  (let ((arguments (node-arguments node)))
    (custom-operator-noads (first arguments) (rest arguments)
                           :path path :path-p path-p)))

(defmethod typeset-node ((node math-limits-operator) &optional path path-p)
  (let ((arguments (node-arguments node)))
    (custom-operator-noads (first arguments) (cdddr arguments)
                           :limits t
                           :lower (second arguments)
                           :upper (third arguments)
                           :body-index 3
                           :path path :path-p path-p)))

;;; ---------------------------------------------------------------------------
;;; 重音、宽重音、定界符
;;; ---------------------------------------------------------------------------

(defmethod typeset-node ((node math-accent) &optional path path-p)
  (let ((arguments (node-arguments node)))
    (let* ((requested (string-downcase (princ-to-string (first arguments))))
           (code (cdr (assoc requested *accent-chars* :test #'string=))))
      (unless code
        (error "~s is not an accent I know (~{~a~^, ~})."
               (first arguments) (mapcar #'car *accent-chars*)))
      (unless (second arguments)
        (error "~s 没有底数。" node))
      (list (tex:make-accent-noad
             (tex:make-mchar :family 0 :code code)
             (nucleus-field (second arguments)
                            (and path-p (append path '(1))) path-p))))))

(defmethod typeset-node ((node math-wide) &optional path path-p)
  (let* ((arguments (node-arguments node))
         (kind (string-downcase (princ-to-string (first arguments))))
         (content (second arguments)))
    (cond
      ((assoc kind *accent-chars* :test #'string=)
       (list (tex:wide-noad
              (noad-field content
                          (and path-p (append path '(1))) path-p)
              (tex:make-mchar :family 0
                              :code (cdr (assoc kind *accent-chars*
                                                :test #'string=))))))
      ;; These names used to delegate to the OVERLINE/UNDERLINE/BRACE nodes
      ;; with the SAME path.  Those nodes' content is argument 0, while a WIDE
      ;; node's content is argument 1, so the content box was stamped at
      ;; (PATH 0) and the editor's (PATH 1) leaf had no box.  Build the noad
      ;; here with the WIDE content path instead.
      ((string= kind "bar")
       (list (tex:make-over-noad
              (nucleus-field content
                             (and path-p (append path '(1))) path-p))))
      ((string= kind "underbar")
       (list (tex:make-under-noad
              (nucleus-field content
                             (and path-p (append path '(1))) path-p))))
      ((string= kind "brace")
       (list (tex:brace-noad
              (noad-field content
                          (and path-p (append path '(1))) path-p))))
      ((string= kind "underbrace")
       (list (tex:brace-noad
              (noad-field content
                          (and path-p (append path '(1))) path-p)
              :under t)))
      (t
       (let* ((noads (symbol-noads kind))
              (noad (first noads))
              (field (and noad (tex:n-nucleus noad))))
         (unless (and field (tex:field-math-char-p field))
           (error "~s 不是宽字形；请用重音名、符号名、bar、underbar、brace 或 underbrace。"
                  kind))
         (list (tex:wide-noad
                (noad-field content
                            (and path-p (append path '(1))) path-p)
                (tex:field-value field))))))))

(defmethod typeset-node ((node math-fence) &optional path path-p)
  (let* ((arguments (node-arguments node))
         (pair (fence-pair (first arguments)))
         (content (second arguments))
         (content-path (and path-p (append path '(1))))
         (right (tex:right-noad (fence-delimiter (cdr pair)))))
    (when path-p
      (setf (tex:n-source right) path))
    (append (list (tex:left-noad (fence-delimiter (car pair))))
            (math-noads content content-path path-p)
            (list right))))

(defmethod typeset-node ((node math-delimiter) &optional path path-p)
  (let* ((arguments (node-arguments node))
         (fixed (fourth arguments))
         (left (tex:left-noad (fence-delimiter (first arguments))))
         (right (tex:right-noad (fence-delimiter (third arguments)))))
    ;; N-INFO T 是旧的最小固定字形；数字是 \big@size 的倍数
    ;; （1 / 3/2 / 2 / 5/2 对应 \big / \Big / \bigg / \Bigg）。
    (when fixed
      (setf (tex:n-info left) fixed
            (tex:n-info right) fixed))
    (append (list left)
            (typeset-argument arguments 1 path path-p)
            (list right))))

(defmethod typeset-node ((node math-left-delimiter) &optional path path-p)
  (let* ((arguments (node-arguments node))
         (delimiter (tex:left-noad (fence-delimiter (first arguments)))))
    (when (third arguments)
      (setf (tex:n-info delimiter) (third arguments)))
    (append (list delimiter)
            (if (second arguments)
                (typeset-argument arguments 1 path path-p)
                nil))))

(defmethod typeset-node ((node math-right-delimiter) &optional path path-p)
  (let* ((arguments (node-arguments node))
         (delimiter (tex:right-noad (fence-delimiter (first arguments)))))
    (when (third arguments)
      (setf (tex:n-info delimiter) (third arguments)))
    (append (if (second arguments)
                (typeset-argument arguments 1 path path-p)
                nil)
            (list delimiter))))

(defmethod typeset-node ((node math-mid) &optional path path-p)
  (declare (ignore path path-p))
  (let* ((arguments (node-arguments node))
         (noad (tex:mid-noad (fence-delimiter (first arguments)))))
    (when (second arguments)
      (setf (tex:n-info noad) (second arguments)))
    (list noad)))

(defmethod typeset-node ((node math-spacing) &optional path path-p)
  (declare (ignore path path-p))
  (math-space-noads (first (node-arguments node))))

;;; ---------------------------------------------------------------------------
;;; 样式、颜色、属性
;;; ---------------------------------------------------------------------------

(defun formula-math-style (kind)
  "Map a STYLE/WITH style keyword to the engine's math-style object."
  (let ((kind (string-downcase (princ-to-string kind))))
    (cond ((member kind '("text" "inline") :test #'string=)
           tex:text-style)
          ((string= kind "display") tex:display-style)
          ((string= kind "script") tex:script-style)
          ((string= kind "scriptscript") tex:script-script-style)
          (t (error "~s 不是数学样式。" kind)))))

(defmethod typeset-node ((node math-style) &optional path path-p)
  (let* ((arguments (node-arguments node))
         (style (formula-math-style (first arguments))))
    (list (tex:styled-noad (typeset-arg-field arguments 1 path path-p) style))))

(defmethod typeset-node ((node math-color) &optional path path-p)
  (let ((arguments (node-arguments node)))
    (list (tex:color-noad
           (typeset-arg-field arguments 1 path path-p)
           (formula-color (first arguments))))))

(defun wrap-with-attribute-noads (attributes noads content-path)
  "Wrap NOADS in the attribute noads of ATTRIBUTES, all at CONTENT-PATH.

A WITH node has exactly one content cell (argument 1), no matter how many
attributes it carries.  Building nested COLOR/STYLE *nodes* and typesetting
them added one path level per attribute, so `(with (:color :red :style :text)
x)` gave x path (P 1 1) while the editor navigates to (P 1).  Wrapping the noads
directly keeps every attribute on the same content cell."
  (let ((result noads))
    (loop for (key value) on attributes by #'cddr
          do (let ((field (tex:make-sub-mlist-field (link-noads result))))
               (when content-path
                 (setf (tex:field-source field) content-path))
               (setf result
                     (list (case key
                             (:color (tex:color-noad field (formula-color value)))
                             (:style (tex:styled-noad field (formula-math-style value)))
                             (t (error "~s 不是公式属性。" key)))))))
    result))

(defmethod typeset-node ((node math-with) &optional path path-p)
  (let* ((arguments (node-arguments node))
         (attributes (first arguments))
         (content-path (and path-p (append path '(1))))
         (noads (math-noads (second arguments) content-path path-p)))
    (if attributes
        (wrap-with-attribute-noads attributes noads content-path)
        noads)))

;;; ---------------------------------------------------------------------------
;;; 矩阵
;;; ---------------------------------------------------------------------------

(defmethod typeset-node ((node math-row) &optional path path-p)
  (typeset-arguments (node-arguments node) path path-p))

(defmethod typeset-node ((node math-matrix) &optional path path-p)
  "Rows/cells keep their editor paths: (ROW COL) under the matrix's own path.

The old method ignored PATH, so a matrix inside a sequence had no cell source
boxes at all: arrows landed on cells whose caret could only be guessed from the
formula geometry, and a click anywhere in the grid fell back to the matrix or
to a neighbour (user 2026-11-26: formula (7)'s navigation)."
  (list (tex:make-matrix-noad
         (loop for row in (node-arguments node)
               for r from 0
               do (unless (typep row 'math-row)
                    (error "~s 不是 row。" row))
               collect (loop for cell in (node-arguments row)
                             for c from 0
                             collect
                             (link-noads
                              (math-noads cell
                                          (and path-p
                                               (append path (list r c)))
                                          path-p))))
         ;; AMS matrices are plain arrays: textstyle cells, strut + baselineskip,
         ;; no extra row pad.
         :cell-style :inline :colsep 1.0 :vertical :baseline :jot 0)))

(defmethod typeset-node ((node math-grid-cell) &optional path path-p)
  "A spanning cell is transparent to typesetting; the array handles the span.
It returns the content's noads (not a field), so MATH-NOADS on the cell keeps
working and the content path gains one level: (1+r c 0)."
  (typeset-argument (node-arguments node) 0 path path-p))

(defmethod typeset-node ((node math-array) &optional path path-p)
  "Like MATRIX, but alignment is argument 0 and the cells start at argument 1."
  (let* ((arguments (node-arguments node))
         (alignments (first arguments))
         (rows (rest arguments))
         (attributes (math-array-attributes node))
         (cell-style (getf attributes :cell-style :display))
         (rules (getf attributes :rules :none))
         (colsep (getf attributes :colsep 0.5))
         (rowsep (getf attributes :rowsep 0.5))
         (vertical (getf attributes :vertical :pad))
         (jot (getf attributes :jot 0))
         (baseline-skip (getf attributes :baseline-skip))
         (strut-height (getf attributes :strut-height))
         (strut-depth (getf attributes :strut-depth))
         (spans nil))
    (unless (every (lambda (align) (member align '(:left :center :right)))
                   alignments)
      (error "array 的对齐只能是 :LEFT / :CENTER / :RIGHT，收到 ~s。"
             alignments))
    (unless (member cell-style '(:display :inline))
      (error "array 的 :cell-style 只能是 :DISPLAY / :INLINE，收到 ~s。"
             cell-style))
    ;; AT1.4: collect (row column col-span) for the cells that span columns.
    (loop for row in rows
          for r from 0
          do (loop for cell in (node-arguments row)
                   for c from 0
                   when (typep cell 'math-grid-cell)
                     do (let ((span (math-grid-cell-span cell)))
                          (when (> (getf span :col-span 1) 1)
                            (push (list r c (getf span :col-span 1)) spans)))))
    (list (tex:make-matrix-noad
           (loop for row in rows
                 for r from 1
                 do (unless (typep row 'math-row)
                      (error "array 的每一行必须是 (row ...)，收到 ~s。" row))
                 collect (loop for cell in (node-arguments row)
                               for c from 0
                               collect
                               (link-noads
                                (math-noads cell
                                            (and path-p
                                                 (append path (list r c)))
                                            path-p))))
           :align alignments
           :cell-style cell-style
           :rules rules :colsep colsep :rowsep rowsep
           :vertical vertical :jot jot
           :baseline-skip baseline-skip
           :strut-height strut-height
           :strut-depth strut-depth
           :spans (nreverse spans)))))

;;; ---------------------------------------------------------------------------
;;; 一元包装
;;; ---------------------------------------------------------------------------

(defmethod typeset-node ((node math-neg) &optional path path-p)
  (list (tex:neg-noad (typeset-arg-field (node-arguments node) 0 path path-p))))

(defmethod typeset-node ((node math-not) &optional path path-p)
  (list (tex:neg-noad
         (typeset-arg-field (node-arguments node) 0 path path-p))))

(defmethod typeset-node ((node math-boxed) &optional path path-p)
  (list (tex:boxed-noad (typeset-arg-field (node-arguments node) 0 path path-p))))

(defmethod typeset-node ((node math-hphantom) &optional path path-p)
  (list (tex:phantom-noad (typeset-arg-field (node-arguments node) 0 path path-p))))

(defmethod typeset-node ((node math-vphantom) &optional path path-p)
  (list (tex:vphantom-noad (typeset-arg-field (node-arguments node) 0 path path-p))))

(defmethod typeset-node ((node math-smash) &optional path path-p)
  (list (tex:smash-noad (typeset-arg-field (node-arguments node) 0 path path-p))))

(defmethod typeset-node ((node math-cancel) &optional path path-p)
  (list (tex:cancel-noad (typeset-arg-field (node-arguments node) 0 path path-p))))

(defmethod typeset-node ((node math-overline) &optional path path-p)
  (list (tex:make-over-noad
         (nucleus-field (first (node-arguments node))
                        (and path-p (append path '(0))) path-p))))

(defmethod typeset-node ((node math-underline) &optional path path-p)
  (list (tex:make-under-noad
         (nucleus-field (first (node-arguments node))
                        (and path-p (append path '(0))) path-p))))

(defmethod typeset-node ((node math-overbrace) &optional path path-p)
  (list (tex:brace-noad (typeset-arg-field (node-arguments node) 0 path path-p))))

(defmethod typeset-node ((node math-underbrace) &optional path path-p)
  (list (tex:brace-noad (typeset-arg-field (node-arguments node) 0 path path-p)
                        :under t)))

(defmethod typeset-node ((node math-factorial) &optional path path-p)
  (append (typeset-argument (node-arguments node) 0 path path-p)
          (list (text-noad "!"))))

(defmethod typeset-node ((node math-above) &optional path path-p)
  (let ((arguments (node-arguments node)))
    (stack-noads (first arguments) nil (second arguments) path path-p
                 :top-index 0 :content-index 1)))

(defmethod typeset-node ((node math-below) &optional path path-p)
  (let ((arguments (node-arguments node)))
    (stack-noads nil (first arguments) (second arguments) path path-p
                 :bottom-index 0 :content-index 1)))

(defmethod typeset-node ((node math-reference) &optional path path-p)
  "引用在版面里先画成 (ref: label)；解析/编号是文档级后续工作。"
  (declare (ignore path path-p))
  (tag-noads (list (text-noad (format nil "(ref ~a)"
                                      (first (node-arguments node)))))
             (and path-p path)))

(defmethod typeset-node ((node math-empty) &optional path path-p)
  (tag-noads (list (tex:placeholder-node)) (and path-p path)))
