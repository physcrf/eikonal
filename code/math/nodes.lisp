;;;; nodes.lisp — 公式的语义节点与构造器（MC1a）。
;;;;
;;;; 公式不再是一条 quoted Lisp list，而是一棵 FORMULA-TREE：每个节点是一个
;;;; CLOS 实例，构造器负责类型/槽位校验，排版层按类分派（NODE-TYPESET）。
;;;;
;;;; 路径模型保持与旧 form 相同的编号：NODE-ARGUMENTS 返回旧形式的参数序列
;;;; （包括 metadata 参数，例如 (FENCE :PAREN X) 里的 :PAREN），所以焦点、
;;;; 选区、命中与写回用的是同一套地址。构造器是 canonical API：
;;;;
;;;;   (seq (big :int 0 (var "beta"))
;;;;        (text "d")
;;;;        (var "tau"))
;;;;
;;;; BIG 是算符原子，没有 body 槽；积分体/求和体是 SEQ 里的后续兄弟。
;;;; 同一棵公式不会同时以 quoted list 与节点两种真相存在。

(in-package #:eikonal.math)

;;; ---------------------------------------------------------------------------
;;; 类
;;; ---------------------------------------------------------------------------

(defclass formula-tree ()
  ()
  (:documentation "公式语义树的根类。不可变：构造返回新对象，编辑走 copy-on-write。"))

(defclass math-node (formula-tree)
  ((%arguments :initarg :arguments :initform '() :reader node-arguments
               :documentation "旧形式的参数序列（路径编号与它一致）。")
   (%origin-head :initarg :origin-head :initform nil :accessor math-origin-head
                 :documentation "旧页面读入时的原 head 符号（^ 与 sup、<= 与 leq
这类同义写法）；只影响 MC1c 之前的旧 list 视图。"))
  (:documentation "所有 math-* 节点的共同基类。"))

(defclass math-number (math-node) ())
(defclass math-variable (math-node)
  ((%origin :initarg :origin :initform nil :reader math-variable-origin
            :documentation "旧页面读入时的原始符号；只为兼容视图保留，序列化不用它。")))
(defclass math-text (math-node) ())
(defclass math-symbol (math-node) ()
  (:documentation "算符/符号字符原子（= + * …）；只带 TeX spacing class，不分组。"))
(defclass math-upright (math-node) ())
(defclass math-sequence (math-node) ())

(defclass math-application (math-node)
  ((%head :initarg :head :reader math-application-head)))

(defclass math-infix (math-node)
  ((%operator :initarg :operator :reader math-infix-operator
              :documentation ":PLUS :MINUS :TIMES")))

(defclass math-fraction (math-node) ())
(defclass math-division (math-node) ())
(defclass math-binomial (math-node) ())
(defclass math-sqrt (math-node) ())

(defclass math-superscript (math-node) ())
(defclass math-subscript (math-node) ())
(defclass math-left-superscript (math-node) ())
(defclass math-left-subscript (math-node) ())
(defclass math-left-scripts (math-node) ())
(defclass math-left-prime (math-node) ())
(defclass math-right-prime (math-node) ())

(defclass math-big (math-node) ())
(defclass math-named-operator (math-node) ())
(defclass math-limits-operator (math-node) ())

(defclass math-accent (math-node) ())
(defclass math-wide (math-node) ())
(defclass math-fence (math-node) ())
(defclass math-delimiter (math-node) ())
(defclass math-left-delimiter (math-node) ())
(defclass math-right-delimiter (math-node) ())
(defclass math-mid (math-node) ())
(defclass math-spacing (math-node) ())
(defclass math-style (math-node) ())
(defclass math-color (math-node) ())
(defclass math-with (math-node) ())

(defclass math-matrix (math-node) ())
(defclass math-grid-cell (math-node)
  ((%span :initarg :span :initform '(:col-span 1 :row-span 1)
          :reader math-grid-cell-span
          :documentation "AT1.4：格跨度 plist（:col-span / :row-span）。")))
(defclass math-array (math-node)
  ((%attributes :initarg :attributes :initform nil
                :reader math-array-attributes
                :documentation "阵列格式 plist：:rules / :colsep / :rowsep /
:cell-style，可选 :vertical / :jot（见 ARRAY*）。旧 ARRAY-FORM
页面没有这个槽值，写回仍是 ARRAY-FORM。")))
(defclass math-row (math-node) ())

(defclass math-neg (math-node) ())
(defclass math-not (math-node) ())
(defclass math-boxed (math-node) ())
(defclass math-hphantom (math-node) ())
(defclass math-vphantom (math-node) ())
(defclass math-smash (math-node) ())
(defclass math-cancel (math-node) ())
(defclass math-overline (math-node) ())
(defclass math-underline (math-node) ())
(defclass math-overbrace (math-node) ())
(defclass math-underbrace (math-node) ())
(defclass math-factorial (math-node) ())
(defclass math-above (math-node) ())
(defclass math-below (math-node) ())
(defclass math-empty (math-node) ())
(defclass math-reference (math-node) ())
(defclass math-literal-delimiter (math-node) ())

;;; ---------------------------------------------------------------------------
;;; 协议：参数、重建、头名、metadata
;;; ---------------------------------------------------------------------------

(defgeneric node-from-arguments (node arguments)
  (:documentation "与 NODE 同类、同 discriminator，参数换成 ARGUMENTS 的新节点。"))

(defmethod node-from-arguments ((node math-node) arguments)
  (make-instance (class-of node) :arguments arguments
                                :origin-head (math-origin-head node)))

(defmethod node-from-arguments ((node math-variable) arguments)
  (make-instance 'math-variable :arguments arguments
                                :origin (math-variable-origin node)
                                :origin-head (math-origin-head node)))

(defmethod node-from-arguments ((node math-application) arguments)
  (make-instance 'math-application :arguments arguments
                                   :head (math-application-head node)
                                   :origin-head (math-origin-head node)))

(defmethod node-from-arguments ((node math-infix) arguments)
  (make-instance 'math-infix :arguments arguments
                             :operator (math-infix-operator node)
                             :origin-head (math-origin-head node)))

(defmethod node-from-arguments ((node math-array) arguments)
  "Keep the array's format attributes when only its rows/alignments change
(AT1.1 row/column commands go through this method)."
  (make-instance 'math-array :arguments arguments
                             :attributes (copy-list (math-array-attributes node))
                             :origin-head (math-origin-head node)))

(defmethod node-from-arguments ((node math-grid-cell) arguments)
  (make-instance 'math-grid-cell :arguments arguments
                                 :span (copy-list (math-grid-cell-span node))
                                 :origin-head (math-origin-head node)))

(defvar *node-head-names* (make-hash-table :test #'eq)
  "节点类 -> 旧形式的 head 名（大写字符串）。")

(defun register-node-head (class name)
  (setf (gethash class *node-head-names*) name)
  class)

(defgeneric node-head-name (node)
  (:documentation "NODE 的旧形式 head 名（大写字符串）；atom 给 NIL。")
  (:method ((node formula-tree))
    (gethash (class-name (class-of node)) *node-head-names*)))

(dolist (pair '((math-number . nil)
                (math-variable . nil)
                (math-text . "TEXT")
                (math-upright . "UPRIGHT")
                (math-sequence . "LIST")
                (math-application . nil)   ; head 由槽决定
                (math-infix . nil)         ; 头由 operator 决定
                (math-fraction . "FRAC")
                (math-division . "/")
                (math-binomial . "BINOM")
                (math-sqrt . "SQRT")
                (math-superscript . "SUP")
                (math-subscript . "SUB")
                (math-left-superscript . "LSUP")
                (math-left-subscript . "LSUB")
                (math-left-scripts . "LSCRIPTS")
                (math-left-prime . "LPRIME")
                (math-right-prime . "RPRIME")
                (math-big . "BIG")
                (math-named-operator . "OPERATOR")
                (math-limits-operator . "OPERATOR-LIMITS")
                (math-accent . "ACCENT")
                (math-wide . "WIDE")
                (math-fence . "FENCE")
                (math-delimiter . "DELIM")
                (math-left-delimiter . "LEFT")
                (math-right-delimiter . "RIGHT")
                (math-mid . "MID")
                (math-spacing . "SPACING")
                (math-style . "STYLE")
                (math-color . "COLOR")
                (math-with . "WITH")
                (math-matrix . "MATRIX")
                (math-grid-cell . "GRID-CELL")
                (math-array . "ARRAY")
                (math-row . "ROW")
                (math-neg . "NEG")
                (math-not . "NOT")
                (math-boxed . "BOXED")
                (math-hphantom . "HPHANTOM")
                (math-vphantom . "VPHANTOM")
                (math-smash . "SMASH")
                (math-cancel . "CANCEL")
                (math-overline . "OVER")
                (math-underline . "UNDER")
                (math-overbrace . "OVERBRACE")
                (math-underbrace . "UNDERBRACE")
                (math-factorial . "FACTORIAL")
                (math-above . "ABOVE")
                (math-below . "BELOW")
                (math-empty . "EMPTY")
                (math-reference . "REF")
                (math-literal-delimiter . "LDELIM")))
  (when (cdr pair)
    (register-node-head (car pair) (cdr pair))))

;;; 带 discriminator 的类：头名由槽决定（app/infix 在上面的表里留空）。

;;; 关系（= < > ≤ ≥ ∈ …）不是节点：它们在版面里就是带 Rel spacing 的字符/符号
;;; 原子（`(seq (var "a") #\= (var "b"))`）。旧 MATH-RELATION 分组 2026-11-29
;;; 删除：eikonal 只排版，不维护数学语义，写盘本来也展平成平坦序列。
(defmethod node-head-name ((node math-application))
  (string-upcase (application-head-name node)))

(defmethod node-head-name ((node math-symbol))
  "符号原子的 head 名就是它自己（`=`、`+`）：算子 presentation 靠它找字形盒。"
  (first (node-arguments node)))

(defmethod node-head-name ((node math-infix))
  (ecase (math-infix-operator node)
    (:plus "+")
    (:minus "-")
    (:times "*")))

(defun formula-tree-p (value)
  (typep value 'formula-tree))

(defun math-number-p (value) (typep value 'math-number))
(defun math-variable-p (value) (typep value 'math-variable))
(defun math-text-p (value) (typep value 'math-text))
(defun math-upright-p (value) (typep value 'math-upright))
(defun math-empty-p (value) (typep value 'math-empty))
(defun math-sequence-p (value) (typep value 'math-sequence))

(defun formula-head-name (value)
  "VALUE 的 head 名；atom 给 NIL。旧代码里的 FORMULA-FORM-HEAD-NAME 走这里。"
  (and (formula-tree-p value)
       (node-head-name value)))

(defvar *node-metadata-argument-indices*
  '(("FENCE" . (0)) ("ACCENT" . (0)) ("WIDE" . (0))
    ("ARRAY" . (0)) ("COLOR" . (0)) ("STYLE" . (0)) ("WITH" . (0))
    ("OPERATOR" . (0)) ("OPERATOR-LIMITS" . (0)) ("LDELIM" . (0))
    ;; Delimiter atoms are structural, not cells: (delim L C R) has one
    ;; content argument (1), (left/right L C) one (1), (mid L) none, and a
    ;; reference's label (0) is metadata.  Without these entries arrows stopped
    ;; on the delimiter keyword (a leaf with no box) before reaching the cell.
    ("DELIM" . (0 2 3)) ("LEFT" . (0)) ("RIGHT" . (0)) ("MID" . (0))
    ("REF" . (0)) ("SPACING" . (0))
    ("BIG" . (0)))
  "head 名 -> 不属于用户内容、但仍在路径参数里占位的下标。

谓词 `FORMULA-METADATA-ARGUMENT-P` 在 STRUCTURE-PATH.LISP（比本文件晚加载）：
MC1c 起它同时服务 list 与节点形态，head 大小写不敏感。这里不要再定义一份 ——
曾经两边各有一份，编译时报 redefining。")

;;; ---------------------------------------------------------------------------
;;; 节点编辑角色（ME2 §3.1）
;;; ---------------------------------------------------------------------------

(defparameter *formula-node-editing-roles*
  (let ((table (make-hash-table :test #'eq)))
    (dolist (pair '((math-number . :char-atom)
                    (math-variable . :char-atom)
                    (math-symbol . :char-atom)
                    (math-text . :text-atom)
                    (math-upright . :text-atom)
                    (math-empty . :empty)
                    (math-literal-delimiter . :literal-delimiter)
                    (math-big . :operator-head)
                    (math-named-operator . :operator-head)
                    (math-limits-operator . :operator-head)
                    (math-sequence . :container)
                    (math-application . :container)
                    (math-infix . :container)
                    (math-fraction . :container)
                    (math-division . :container)
                    (math-binomial . :container)
                    (math-sqrt . :container)
                    (math-superscript . :container)
                    (math-subscript . :container)
                    (math-left-superscript . :container)
                    (math-left-subscript . :container)
                    (math-left-scripts . :container)
                    (math-left-prime . :container)
                    (math-right-prime . :container)
                    (math-accent . :container)
                    (math-wide . :container)
                    (math-fence . :container)
                    (math-delimiter . :container)
                    (math-left-delimiter . :container)
                    (math-right-delimiter . :container)
                    (math-style . :container)
                    (math-color . :container)
                    (math-with . :container)
                    (math-matrix . :container)
                    (math-grid-cell . :container)
                    (math-array . :container)
                    (math-row . :container)
                    (math-neg . :container)
                    (math-not . :container)
                    (math-boxed . :container)
                    (math-hphantom . :container)
                    (math-vphantom . :container)
                    (math-smash . :container)
                    (math-cancel . :container)
                    (math-overline . :container)
                    (math-underline . :container)
                    (math-overbrace . :container)
                    (math-underbrace . :container)
                    (math-factorial . :container)
                    (math-above . :container)
                    (math-below . :container)
                    (math-mid . :metadata)
                    (math-spacing . :metadata)
                    (math-reference . :metadata)))
      (setf (gethash (find-class (car pair)) table) (cdr pair)))
    table)
  "math-node 子类 -> 编辑角色。唯一分类口径；新增类没有角色时角色函数报错。")

(defun formula-node-editing-role (value)
  "VALUE 的编辑角色：字符/文本原子、容器、算符头或 metadata。

节点按类查表；旧 quoted-list/cons 视图按 head 名给出同一套角色，至少覆盖
TEXT/UPRIGHT/EMPTY/LDELIM/算符/metadata。未登记节点类直接报错，不落默认分支。"
  (cond
    ((formula-tree-p value)
     (or (gethash (class-of value) *formula-node-editing-roles*)
         (error "公式节点类 ~a 没有编辑角色。" (class-name (class-of value)))))
    ((or (stringp value) (numberp value)
         (and (symbolp value) value))
     :char-atom)
    ((consp value)
     (let ((head (string-upcase (princ-to-string (first value)))))
       (cond
         ((member head '("TEXT" "UPRIGHT") :test #'string=) :text-atom)
         ((string= head "EMPTY") :empty)
         ((string= head "LDELIM") :literal-delimiter)
         ((member head '("BIG" "OPERATOR" "OPERATOR-LIMITS") :test #'string=)
          :operator-head)
         ((member head '("SPACING" "MID" "REF") :test #'string=) :metadata)
         (t :container))))
    (t :container)))

(defun formula-node-path-leaf-role-p (role)
  "ROLE 是否在路径模型里是一个叶子（本身即 cell，没有可编辑子路径）。"
  (member role '(:char-atom :text-atom :empty :literal-delimiter)))

;;; ---------------------------------------------------------------------------
;;; 规范化与构造器
;;; ---------------------------------------------------------------------------

(defun %ensure-name-string (name)
  "NAME 作为变量名的字符串：字符串原样，符号按旧规则（普通符号小写、关键字首字母大写）。"
  (typecase name
    (string name)
    (character (string name))
    (symbol (if (keywordp name)
                (string-capitalize (string-downcase (symbol-name name)))
                (string-downcase (symbol-name name))))
    (t (error "~s 不是公式变量名。" name))))

(defun %variable-name (name)
  "变量名归一成字符串：字母符号名（`alpha`、`varepsilon`、`Gamma`）收成它那个 Unicode 字符。

节点只存字符；命令名是查表用的键（补全、Tab 变体、LaTeX 导出都按码点反查
SYMBOL-NAME-OF-CODE），不进节点 —— 同一个字形只有一种写法。
例外：ASCII 字母同形的字体名（`mathd`、`mathD`、`mathcatalan`）是直立字体变体、
不是字母字形，先按名字保留。"
  (let* ((string (%ensure-name-string name))
         (char (and (> (length string) 1)
                    (symbol-char string))))
    (if (and char (not (and (alpha-char-p char) (< (char-code char) 128))))
        (string char)
        string)))

(defun %character-atom (char)
  "页面里的字符原子：字母是变量，数字是数字，其余是带 spacing class 的符号原子。

这是方言的入口（`#\\a` / `#\\ε` / `#\\=` / `#\\∞`），与 `(seq #\\= …)` 是同一件事。"
  (cond
    ((alpha-char-p char)
     (make-instance 'math-variable :arguments (list (string char))))
    ((digit-char-p char)
     (make-instance 'math-number :arguments (list (digit-char-p char))))
    (t (make-instance 'math-symbol :arguments (list (string char))))))

(defun %upright-glyph-char (name)
  "NAME 是直立字体字形名（mathd、mathD、mathcatalan）时给它的字符，否则 NIL。

这几行的字母同形于 ASCII（d/D/C），字体是直立而不是斜体：节点应当是 `(uprt \"d\")`，
不是变量。留在变量里 NODE->FORM 会把它写成 `#\\d`、LaTeX 会写成 `\\mathit{mathd}`，"
  (let ((char (and (stringp name) (> (length name) 1) (symbol-char name))))
    (and char (alpha-char-p char) (< (char-code char) 128) char)))

(defun %glyph-node (name &optional origin)
  "符号表里的字形名 NAME 收成节点：直立字体名给 UPRT，其余字形给它的字符原子。

非字母字形（`infty' → ∞、`times' → ×）落成 MATH-SYMBOL，跟直接写 `#\\∞' 同一个节点；
不在表里的名字（`eff'、`sgn'）仍是多字符变量。"
  (let ((upright (and (null origin) (%upright-glyph-char name)))
        (char (and (> (length (%ensure-name-string name)) 1)
                   (symbol-char (%ensure-name-string name)))))
    (cond
      (upright (make-instance 'math-upright :arguments (list (string upright))))
      ((and char (not (alpha-char-p char))) (%character-atom char))
      (t (make-instance 'math-variable
                        :arguments (list (%variable-name name))
                        :origin origin)))))

(defun ensure-formula-node (value)
  "VALUE 作为节点返回：节点原样；字符/字符串/数字/符号包成对应 atom；quoted list 报错。

字符串是**变量**（多字符标识符，`\"sgn\"`），字面文字要写 `(text \"…\")`：
2026-12-04 方言收紧，裸字符串不再是 literal（见 documentation/eikon-mode.md）。"
  (cond
    ((formula-tree-p value) value)
    ((null value) (error "公式参数是 NIL；空槽请用 (empty)。"))
    ((numberp value) (make-instance 'math-number :arguments (list value)))
    ((characterp value) (%character-atom value))
    ((stringp value)
     (%glyph-node value))
    ((symbolp value)
     (%glyph-node value value))
    ((consp value)
     (error "公式不再接受 quoted list：~s。请用构造器（seq/frac/fence/...）。"
            value))
    (t (error "~s 不是公式的一部分。" value))))

(defun %node (class &rest arguments)
  (make-instance class :arguments arguments))

(defun %optional-node (value)
  (and (not (null value)) (ensure-formula-node value)))

;;; Atoms

(defun var (name)
  "变量原子：(var \"a\")。也接受符号/关键字/字符。

页面方言里不再写 `(var …)`（`#\\a`、`\"sgn\"` 就是变量），这是 Lisp 侧的构造器。"
  (%glyph-node name))

(defun num (value)
  "数字原子。"
  (unless (numberp value)
    (error "~s 不是数字。" value))
  (make-instance 'math-number :arguments (list value)))

(defun text (string)
  "直立文本原子：(text \"d\")。"
  (unless (stringp string)
    (error "~s 不是字符串。" string))
  (make-instance 'math-text :arguments (list string)))

(defun upright (string)
  "直立数学文本原子（页面写 `(uprt \"d\")`）：本身是数学符号，只是字形竖直。"
  (unless (stringp string)
    (error "~s 不是字符串。" string))
  (make-instance 'math-upright :arguments (list string)))

(defun uprt (string)
  "页面构造器：直立数学原子 —— `(uprt \"d\")`、`(uprt #\\d)`。"
  (upright (if (characterp string) (string string) string)))

;;; Sequence

(defun seq (&rest children)
  "顺序单元：子节点按排版/编辑顺序排列。"
  (make-instance 'math-sequence
                 :arguments (mapcar #'ensure-formula-node children)))

;;; Infix

(defun %make-infix (operator children)
  (make-instance 'math-infix :operator operator
                             :arguments (mapcar #'ensure-formula-node children)))

(defun plus (&rest children) (%make-infix :plus children))
(defun minus (&rest children) (%make-infix :minus children))
(defun times (&rest children) (%make-infix :times children))
(defun divide (numerator denominator)
  (make-instance 'math-division
                 :arguments (list (ensure-formula-node numerator)
                                  (ensure-formula-node denominator))))

;;; Fractions / radicals

(defun frac (numerator denominator)
  (make-instance 'math-fraction
                 :arguments (list (ensure-formula-node numerator)
                                  (ensure-formula-node denominator))))

(defun binom (numerator denominator)
  (make-instance 'math-binomial
                 :arguments (list (ensure-formula-node numerator)
                                  (ensure-formula-node denominator))))

(defun radical (radicand &optional index)
  (make-instance 'math-sqrt
                 :arguments (list (ensure-formula-node radicand)
                                  (%optional-node index))))

;;; Scripts / primes

(defun %big-slot (base slot value)
  "把 VALUE 填进 BASE（math-big）的 SLOT；重复填同一槽报错。"
  (let* ((arguments (copy-list (node-arguments base)))
         (position (ecase slot (:sub 1) (:sup 2)))
         (old (nth position arguments)))
    (when old
      (error "这个 big 算符的 ~(~a~) 已经给过了：~s。" slot old))
    (setf (nth position arguments) (ensure-formula-node value))
    (node-from-arguments base arguments)))

(defun sub (base script)
  "下标：普通 base 生成上下标节点；base 是 math-big 时写回它的 sub 槽。"
  (if (typep base 'math-big)
      (%big-slot base :sub script)
      (make-instance 'math-subscript
                     :arguments (list (ensure-formula-node base)
                                      (ensure-formula-node script)))))

(defun sup (base script)
  "上标：普通 base 生成上下标节点；base 是 math-big 时写回它的 sup 槽。"
  (if (typep base 'math-big)
      (%big-slot base :sup script)
      (make-instance 'math-superscript
                     :arguments (list (ensure-formula-node base)
                                      (ensure-formula-node script)))))

(defun lsub (script base)
  (make-instance 'math-left-subscript
                 :arguments (list (ensure-formula-node script)
                                  (ensure-formula-node base))))

(defun lsup (script base)
  (make-instance 'math-left-superscript
                 :arguments (list (ensure-formula-node script)
                                  (ensure-formula-node base))))

(defun lscripts (sub sup base)
  (make-instance 'math-left-scripts
                 :arguments (list (ensure-formula-node sub)
                                  (ensure-formula-node sup)
                                  (ensure-formula-node base))))

(defun lprime (base &optional (marks "'"))
  (make-instance 'math-left-prime
                 :arguments (list (ensure-formula-node base) marks)))

(defun rprime (base &optional (marks "'"))
  (make-instance 'math-right-prime
                 :arguments (list (ensure-formula-node base) marks)))

;;; Big operators

(defun %big-name (name)
  "大算符名的关键字：字符走码点反查（`#\\∑` -> :SUM），其余按关键字/符号/字符串。

页面方言里两种写法都收：`(big #\\∑ …)` 是默认（能写字符就用字符），
没有码点的自定义大算符才写名字。"
  (let ((string (cond ((characterp name)
                       (or (symbol-name-of-code (char-code name))
                           (error "~s 不是表里的大算符字符。" name)))
                      ((keywordp name) (symbol-name name))
                      ((symbolp name) (symbol-name name))
                      ((stringp name) name)
                      (t (error "~s 不是 big 算符名。" name)))))
    (intern (string-upcase string) :keyword)))

(defun big (name &optional sub sup)
  "大算符原子：(big #\\∑ #\\k) / (big :sum #\\k)。没有 body；积分体是兄弟节点。"
  (make-instance 'math-big
                 :arguments (list (%big-name name)
                                  (%optional-node sub)
                                  (%optional-node sup))))

;;; Named operators

(defun operator (name &rest body)
  "正体算符名（页面写 `(op \"sin\")`）。BODY 只有旧路径用，页面走 `app`。"
  (make-instance 'math-named-operator
                 :arguments (cons (literal-string* name)
                                  (mapcar #'ensure-formula-node body))))

(defun operator-limits (name lower upper &rest body)
  "带上下限的正体算符名（页面写 `(lim \"lim\" #\\n)`），尾随 NIL 省略。"
  (make-instance 'math-limits-operator
                 :arguments (list* (literal-string* name)
                                   (%optional-node lower)
                                   (%optional-node upper)
                                   (mapcar #'ensure-formula-node body))))

;;; 页面方言的短名（页面只登记这三个；operator / operator-limits / application
;;; 仍是 Lisp 侧构造器，供导入器与内部调用）

(defun op (name)
  "页面构造器：正体算符名原子，不吃参数 —— `(op \"sin\")`。"
  (operator name))

(defun lim (name &optional lower upper)
  "页面构造器：带上下限的正体算符 —— `(lim \"lim\" #\\n)`，上限可省。"
  (operator-limits name lower upper))

(defun app (name &rest arguments)
  "页面构造器：函数应用 —— `(app \"sin\" #\\x)`（Op 间距，不是乘法）。"
  (apply #'application name arguments))

;;; ---------------------------------------------------------------------------
;;; 常用算符别名：`(sin x)` == `(app "sin" x)`（页面方言 2026-12-04）
;;; ---------------------------------------------------------------------------
;;;
;;; 方便手写：三角函数、初等函数、线性代数记号不必套 `app`。写端仍只写规范形式
;;; `(app "sin" …)`，所以别名只影响读入，不会让同一形状有两种写法。

(defparameter +function-alias-names+
  '("sin" "cos" "tan" "cot" "sec" "csc"
    "sinh" "cosh" "tanh" "arcsin" "arccos" "arctan"
    "log" "ln" "exp"
    "sgn" "det" "Re" "Im" "dim" "ker")
  "页面里可以直接写 `(sin x)` 的函数名；都等于 `(app \"sin\" x)`。")

(defmacro define-function-alias (name)
  "把 NAME 定义成页面构造器：(NAME &rest ARGS) -> (app \"NAME\" ARGS…)。"
  `(defun ,name (&rest arguments)
     (declare (dynamic-extent arguments))
     (apply #'app ,(string-downcase (symbol-name name)) arguments)))

(dolist (name +function-alias-names+)
  (let ((symbol (intern (string-upcase name) *package*)))
    (eval `(define-function-alias ,symbol))
    (eikonal.page:define-page-operator symbol)))

(defun application-head-name (application)
  "APPLICATION 的名字（小写字符串）：字符串头原样，符号头按 SYMBOL-NAME。

页面写字符串（`(app \"sin\" …)`）；老的符号头仍认，但不写进页面。"
  (let ((head (math-application-head application)))
    (string-downcase
     (typecase head
       (symbol (symbol-name head))
       (string head)
       (t (string head))))))

(defun literal-string* (value)
  "构造器里的名字：字符串原样，符号小写；不依赖 math-objects 的 LITERAL-STRING。"
  (typecase value
    (string value)
    (symbol (string-downcase (symbol-name value)))
    (t (error "~s 不是公式里的名字。" value))))

;;; Accents / fences / delimiters / spacing

(defun accent (kind nucleus)
  (make-instance 'math-accent
                 :arguments (list (%keyword kind) (ensure-formula-node nucleus))))

(defun wide (kind content)
  (make-instance 'math-wide
                 :arguments (list (%keyword kind) (ensure-formula-node content))))

(defun wide* (kind content) (wide kind content))

(defun fence (kind content)
  (make-instance 'math-fence
                 :arguments (list (%keyword kind) (ensure-formula-node content))))

(defun delim (left content right &optional fixed)
  "定界符组。FIXED 非空时括号用最小字形、不随内容长高（TeX 的 `\\langle … \\rangle`
而不是 `\\left\\langle … \\right\\rangle`）。"
  ;; 定界符名字保留原样（lbrace / |(| / :paren）：FENCE-DELIMITER 按符号/关键字
  ;; 的拼法查表，强制转 keyword 会把 lbrace 变成 Lbrace 而查不到。
  (make-instance 'math-delimiter
                 :arguments (if fixed
                                (list left (ensure-formula-node content) right fixed)
                                (list left (ensure-formula-node content) right))))

(defun left (kind &optional content size)
  "A left delimiter; optional SIZE marks a fixed \\big/\\Big-style size.

SIZE is a multiple of TeX's \\big@size (1, 3/2, 2, 5/2).  The delimiter is a
standalone noad -- it does not own the content up to a matching right, which
is what lets \\bigl...\\bigr pair across rows of an array."
  (make-instance 'math-left-delimiter
                 :arguments (append (list kind (%optional-node content))
                                    (when size (list size)))))

(defun right (kind &optional content size)
  (make-instance 'math-right-delimiter
                 :arguments (append (list kind (%optional-node content))
                                    (when size (list size)))))

(defun mid (kind &optional size)
  "A middle delimiter; optional SIZE marks a plain \\big/\\Big (an ord atom).

Without SIZE this is \\middle, sized by the enclosing fence group.  With SIZE
it is the undirected \\big/\\Big command, which TeX makes an Ord atom (unlike
\\bigl/\\bigr, whose directional forms are Open/Close)."
  (make-instance 'math-mid
                 :arguments (append (list kind)
                                    (when size (list size)))))

(defun spacing (kind)
  "间距原子（页面写 `(spc :thin)`）。"
  (make-instance 'math-spacing :arguments (list (%keyword kind))))

(defun spc (kind)
  "页面构造器：间距原子 —— `(spc :thin)` `(spc :quad)`。"
  (spacing kind))

(defun %keyword (value)
  (cond ((keywordp value) value)
        ((symbolp value) (intern (string-upcase (symbol-name value)) :keyword))
        ((stringp value) (intern (string-upcase value) :keyword))
        (t (error "~s 不是关键字名。" value))))

;;; Style / colour / attributes

(defun style (kind content)
  (make-instance 'math-style
                 :arguments (list (%keyword kind) (ensure-formula-node content))))

(defun color (name content)
  (make-instance 'math-color
                 :arguments (list name (ensure-formula-node content))))

(defun with (attributes content)
  (unless (and (listp attributes) (evenp (length attributes)))
    (error "with 的属性必须是偶数长度的 plist，收到 ~s。" attributes))
  (make-instance 'math-with
                 :arguments (list (copy-list attributes)
                                  (ensure-formula-node content))))

;;; Matrices

(defun row (&rest cells)
  (make-instance 'math-row
                 :arguments (mapcar #'ensure-formula-node cells)))

(defun matrix (&rest rows)
  (make-instance 'math-matrix
                 :arguments (mapcar (lambda (r)
                                      (unless (typep r 'math-row)
                                        (error "matrix 的每个元素必须是 (row ...)，收到 ~s。"
                                               r))
                                      r)
                                    rows)))

(defun array-form (alignments &rest rows)
  (unless (listp alignments)
    (error "array 的第一项必须是 :left/:center/:right 的列表，收到 ~s。"
           alignments))
  (make-instance 'math-array
                 :arguments (cons (copy-list alignments)
                                  (mapcar (lambda (r)
                                            (unless (typep r 'math-row)
                                              (error "array 的每个元素必须是 (row ...)，收到 ~s。"
                                                     r))
                                            r)
                                          rows))))

(defparameter +math-array-attribute-keys+
  '(:rules :colsep :rowsep :cell-style :vertical :jot :baseline-skip
    :strut-height :strut-depth)
  "ARRAY* 认识的格式键；未知键直接报错，不静默丢。")

(defparameter +math-array-rule-kinds+
  '(:none :rows :columns :all
    :top :bottom :header :between-rows :between-columns)
  "规则线词汇：:ROWS / :COLUMNS / :ALL 是快捷值，列表里用其余单个关键字。")

(defun normalize-math-array-attributes
    (attributes &key (rules :none) (colsep 0.5) (rowsep 0.5)
                       (cell-style :display) vertical jot baseline-skip
                       strut-height strut-depth)
  "Validate and normalize an array's format plist.
Returns a fresh plist with all four keys, so the page form is self-describing."
  (when attributes
    (unless (evenp (length attributes))
      (error "array* 的属性必须是偶数长度的 plist，收到 ~s。" attributes))
    (loop for (key) on attributes by #'cddr
          unless (member key +math-array-attribute-keys+)
            do (error "~s 不是阵列格式键（要 ~s）。"
                      key +math-array-attribute-keys+)))
  (let ((rules (or (getf attributes :rules) rules))
        (colsep (or (getf attributes :colsep) colsep))
        (rowsep (or (getf attributes :rowsep) rowsep))
        (cell-style (or (getf attributes :cell-style) cell-style))
        (vertical (or (getf attributes :vertical) vertical))
        (jot (or (getf attributes :jot) jot)))
    (unless (or (member rules '(:none :rows :columns :all))
                (and (listp rules)
                     (every (lambda (kind)
                              (member kind '(:top :bottom :header
                                             :between-rows :between-columns)))
                            rules)))
      (error "~s 不是阵列规则线（要 :none/:rows/:columns/:all 或 ~s 的列表）。"
             rules '(:top :bottom :header :between-rows :between-columns)))
    (dolist (pair (list (cons :colsep colsep) (cons :rowsep rowsep)))
      (unless (and (realp (cdr pair)) (not (minusp (cdr pair))))
        (error "阵列的 ~a 必须是非负实数，收到 ~s。" (car pair) (cdr pair))))
    (unless (member cell-style '(:display :inline))
      (error "阵列的 :cell-style 只能是 :display / :inline，收到 ~s。" cell-style))
    (when (and vertical (not (member vertical '(:pad :baseline :cases))))
      (error "阵列的 :vertical 只能是 :pad / :baseline / :cases，收到 ~s。" vertical))
    (when (and jot (not (and (realp jot) (not (minusp jot)))))
      (error "阵列的 :jot 必须是非负实数，收到 ~s。" jot))
    (when (and baseline-skip
               (not (and (realp baseline-skip) (plusp baseline-skip))))
      (error "阵列的 :baseline-skip 必须是正实数，收到 ~s。" baseline-skip))
    (dolist (pair (list (cons :strut-height strut-height)
                        (cons :strut-depth strut-depth)))
      (let ((value (cdr pair)))
        (when (and value (not (and (realp value) (not (minusp value)))))
          (error "阵列的 ~a 必须是非负实数，收到 ~s。" (car pair) value))))
    (append (list :rules (if (listp rules) (remove-duplicates rules) rules)
                  :colsep colsep :rowsep rowsep :cell-style cell-style)
            (when vertical (list :vertical vertical))
            (when jot (list :jot jot))
            (when baseline-skip (list :baseline-skip baseline-skip))
            (when strut-height (list :strut-height strut-height))
            (when strut-depth (list :strut-depth strut-depth)))))

;;; ---------------------------------------------------------------------------
;;; AT1.4：带跨度的阵列格
;;; ---------------------------------------------------------------------------
;;;
;;; 一个 GRID-CELL 包住格的公式节点，跨度放在自己的槽里（不塞进参数表，格的
;;; 路径仍是 (1+r c)）。当前只合并列：行跨度要在行/列两套盒计算之外再做真二维
;;; 排布（或 \multicolumn 式的负 kern 补偿），评估后按 AT1 §6 的降级处理，
;;; ROW-SPAN > 1 直接报错，不静默画错。

(defun grid-cell (content &key (col-span 1) (row-span 1))
  "A math-array cell that spans COL-SPAN columns (AT1.4).
CONTENT is the cell's formula node.  ROW-SPAN > 1 is not supported yet: the
row-based grid cannot place one box beside several rows without a real 2-D
packing pass, so it is rejected instead of rendering a wrong table."
  (unless (and (integerp col-span) (plusp col-span))
    (error "grid-cell 的 :col-span 必须是正整数，收到 ~s。" col-span))
  (unless (and (integerp row-span) (plusp row-span))
    (error "grid-cell 的 :row-span 必须是正整数，收到 ~s。" row-span))
  (when (> row-span 1)
    (error "grid-cell 暂不支持 :row-span ~d（AT1.4 只合并列；行跨度需要二维排布）。"
           row-span))
  (make-instance 'math-grid-cell
                 :arguments (list (ensure-formula-node content))
                 :span (list :col-span col-span :row-span 1)))

(defun array* (alignments rows
               &key (rules :none) (colsep 0.5) (rowsep 0.5)
                    (cell-style :display) vertical jot baseline-skip
                    strut-height strut-depth)
  "A math array with format attributes (AT1.2).

ALIGNMENTS is the same (:left/:center/:right …) list ARRAY-FORM takes; ROWS is
a list of (row …).  RULES is :none/:rows/:columns/:all or a list of :top
:bottom :header :between-rows :between-columns; COLSEP/ROWSEP are multiples of
a quad (0.5 keeps today's quad/2); CELL-STYLE is :display (the current
behaviour: inherit the outer style) or :inline (LaTeX array's \textstyle).
VERTICAL :PAD keeps the historical padding model; :BASELINE adds a strut and
TeX interline glue.  JOT is the extra baseline gap in quad units."
  (unless (listp alignments)
    (error "array* 的 ALIGNMENTS 必须是列表，收到 ~s。" alignments))
  (unless (and (listp rows) (every (lambda (r) (typep r 'math-row)) rows))
    (error "array* 的 ROWS 必须是 (row ...) 的列表，收到 ~s。" rows))
  (make-instance 'math-array
                 :arguments (cons (copy-list alignments) (copy-list rows))
                 :attributes (normalize-math-array-attributes
                              nil :rules rules :colsep colsep
                                   :rowsep rowsep :cell-style cell-style
                                   :vertical vertical :jot jot
                                   :baseline-skip baseline-skip
                                   :strut-height strut-height
                                   :strut-depth strut-depth)))

;;; Unary wrappers

(defun neg (content)
  (make-instance 'math-neg :arguments (list (ensure-formula-node content))))

(defun negate (content)
  (make-instance 'math-not :arguments (list (ensure-formula-node content))))

(defun boxed (content)
  (make-instance 'math-boxed :arguments (list (ensure-formula-node content))))

(defun hphantom (content)
  (make-instance 'math-hphantom :arguments (list (ensure-formula-node content))))

(defun vphantom (content)
  (make-instance 'math-vphantom :arguments (list (ensure-formula-node content))))

(defun smash (content)
  (make-instance 'math-smash :arguments (list (ensure-formula-node content))))

(defun cancel (content)
  (make-instance 'math-cancel :arguments (list (ensure-formula-node content))))

(defun overline (content)
  (make-instance 'math-overline :arguments (list (ensure-formula-node content))))

(defun underline (content)
  (make-instance 'math-underline :arguments (list (ensure-formula-node content))))

(defun overbrace (content)
  (make-instance 'math-overbrace :arguments (list (ensure-formula-node content))))

(defun underbrace (content)
  (make-instance 'math-underbrace :arguments (list (ensure-formula-node content))))

(defun factorial (&optional (content (empty)))
  (make-instance 'math-factorial :arguments (list (ensure-formula-node content))))

(defun above (top content)
  (make-instance 'math-above
                 :arguments (list (ensure-formula-node top)
                                  (ensure-formula-node content))))

(defun below (bottom content)
  (make-instance 'math-below
                 :arguments (list (ensure-formula-node bottom)
                                  (ensure-formula-node content))))

(defun empty ()
  (make-instance 'math-empty))

(defun ref (label)
  "公式引用：(ref \"eq:one\") 在 LaTeX 里是 \\ref{eq:one}。

LABEL 是公式标签；拒绝花括号/反斜杠与空白，避免写进 LaTeX 时破坏语法。"
  (unless (stringp label)
    (error "ref 的标签必须是字符串，收到 ~s。" label))
  (let ((label (string-trim '(#\Space #\Tab #\Newline #\Return) label)))
    (when (zerop (length label))
      (error "ref 的标签不能是空串。"))
    (when (find-if (lambda (char) (member char '(#\{ #\} #\\ #\Space #\Tab #\Newline #\Return)))
                   label)
      (error "ref 的标签 ~s 不能包含空白、花括号或反斜杠。" label))
    (make-instance 'math-reference :arguments (list label))))

(defun ldelim (string)
  (make-instance 'math-literal-delimiter :arguments (list string)))

(defun application (head &rest children)
  "函数应用：(application \"sin\" #\\x)。HEAD 收字符串或符号，统一按小写字符串存。

页面写 `(app \"sin\" …)`。名字是字符串而不是符号：符号的身份挂在包上，跨页面包比较
`node-equal` 会不等，同一形状就有了两种形式（2026-12-04 方言定稿）。"
  (let ((name (typecase head
                (string head)
                (symbol (string-downcase (symbol-name head)))
                (t (error "application 的 head 必须是字符串或符号，收到 ~s。"
                          head)))))
    (make-instance 'math-application
                   :head name
                   :arguments (mapcar #'ensure-formula-node children))))

;;; Convenience constructors (keep the old surface where it is cheap)

(defun pmod (value)
  (fence :paren (seq (text "mod") (spacing :thin) value)))

(defun pmatrix (&rest rows) (fence :paren (apply #'matrix rows)))
(defun bmatrix (&rest rows) (fence :bracket (apply #'matrix rows)))
(defun vmatrix (&rest rows) (fence :bar (apply #'matrix rows)))
(defun bmatrix* (&rest rows) (fence :brace (apply #'matrix rows)))

(defun grid (alignments &rest rows)
  (apply #'array-form alignments rows))

(defun cases (&rest rows)
  "A case split: the brace is on the LEFT only, as in LaTeX's `cases`
(`\\left\\{ … \\right.`), where the right side is TeX's null delimiter.  A
symmetric `(fence :brace …)` would draw a second brace on the right, which is
not what a case split means."
  ;; LaTeX's cases uses \arraystretch 1.2: its row strut is 20% taller.
  (delim "lbrace" (array* '(:left :left) rows
                          :cell-style :inline
                          :colsep 1.0
                          :vertical :cases :jot 0) "."))

(defun aligned (&rest rows)
  (apply #'array-form '(:right :left) rows))

(defun overset (top base) (above top base))
(defun underset (bottom base) (below bottom base))
(defun stackrel (top base) (above top base))

;;; ---------------------------------------------------------------------------
;;; 序列化：节点 -> 构造器调用（页面写回 / MAKE-LOAD-FORM）
;;; ---------------------------------------------------------------------------

(defgeneric node->form (node)
  (:documentation "NODE 的构造器调用形式（可被页面读者执行回同一个节点）。"))

(defun page-syntax-symbol (name)
  "页面形式里的构造器符号；短算符退场后就是 EIKONAL.MATH 的构造器。"
  (intern (string-upcase name) :eikonal.math))

(defun layout-seq-items (node)
  "NODE 作为平坦序列的 items：node->form 是 (seq …) 就展开，否则是单元素表。

关系/中缀/嵌套 seq 在版面上都只是顺序，写回时摊平成一条 seq；只有
frac/sqrt/script/fence/big 这些真正分组的结构保留嵌套。"
  (let ((form (node->form node)))
    (if (and (consp form)
             (eq (first form) (page-syntax-symbol "seq")))
        (rest form)
        (list form))))

(defun %serialize-value (value)
  (cond
    ((formula-tree-p value) (node->form value))
    ((keywordp value) value)
    ((member value '(t nil) :test #'eq) value)
    ((symbolp value) (list 'quote value))
    ((listp value) (list 'quote (copy-list value)))
    (t value)))

(defun %call (constructor values)
  (cons constructor (mapcar #'%serialize-value values)))

(defmacro define-node-form (class constructor)
  `(defmethod node->form ((node ,class))
     (%call ',constructor (node-arguments node))))

(define-node-form math-fraction frac)
(define-node-form math-binomial binom)
(define-node-form math-sqrt radical)
(define-node-form math-superscript sup)
(define-node-form math-subscript sub)
(define-node-form math-left-superscript lsup)
(define-node-form math-left-subscript lsub)
(define-node-form math-left-scripts lscripts)
(define-node-form math-left-prime lprime)
(define-node-form math-right-prime rprime)
(define-node-form math-accent accent)
(define-node-form math-wide wide)
(define-node-form math-fence fence)
(define-node-form math-delimiter delim)
(define-node-form math-left-delimiter left)
(define-node-form math-right-delimiter right)
(define-node-form math-mid mid)
(defmethod node->form ((node math-spacing))
  "间距写 `(spc :thin)`。"
  (cons (page-syntax-symbol "spc")
        (mapcar #'%serialize-value (node-arguments node))))
(define-node-form math-style style)
(define-node-form math-color color)
(define-node-form math-with with)
(define-node-form math-matrix matrix)
(define-node-form math-array array-form)
(define-node-form math-row row)
(define-node-form math-neg neg)
(define-node-form math-boxed boxed)
(define-node-form math-hphantom hphantom)
(define-node-form math-vphantom vphantom)
(define-node-form math-smash smash)
(define-node-form math-cancel cancel)
(define-node-form math-overline overline)
(define-node-form math-underline underline)
(define-node-form math-overbrace overbrace)
(define-node-form math-underbrace underbrace)
(define-node-form math-factorial factorial)
(define-node-form math-above above)
(define-node-form math-below below)
(define-node-form math-literal-delimiter ldelim)

;;; AT1.4: a spanning cell writes GRID-CELL with its span keywords.
(defmethod node->form ((node math-grid-cell))
  (cons (page-syntax-symbol "grid-cell")
        (append (mapcar #'node->form (node-arguments node))
                (loop for (key value) on (math-grid-cell-span node) by #'cddr
                      append (list key value)))))

;;; AT1.2: an attributed array writes ARRAY* (old ARRAY-FORM pages are unchanged).
(defmethod node->form ((node math-array))
  (let ((attributes (math-array-attributes node)))
    (if (null attributes)
        (%call 'array-form (node-arguments node))
        (list* (page-syntax-symbol "array*")
               (list 'quote (copy-list (first (node-arguments node))))
               (cons 'list (mapcar #'node->form (rest (node-arguments node))))
               (loop for (key value) on attributes by #'cddr
                     append (list key (%serialize-value value)))))))

(defmethod node->form ((node math-number))
  (first (node-arguments node)))

(defmethod node->form ((node math-variable))
  "变量：单个字符写字符（`#\\ε`、`#\\E`），多字符标识符写字符串（`\"sgn\"`）。

字母符号名（`alpha`/`Gamma`）先收成它那个字符：页面里同一形状只有一种写法。
节点自身也只收成这个字符（多字符标识符仍按名字）；LaTeX 导出按码点反查命令，
:ASCII 风格写 `\alpha`。"
  (let* ((name (first (node-arguments node)))
         (char (and (stringp name)
                    (> (length name) 1)
                    (letter-symbol-char name)))
         (name (if char (string char) name)))
    (if (and (stringp name) (= 1 (length name)))
        (char name 0)
        name)))

(defmethod node->form ((node math-text))
  (%call 'text (node-arguments node)))

(defmethod node->form ((node math-symbol))
  "符号原子写成它那个字符：= 就是 #\\=，∞ 就是 #\\∞，没有 relation/infix 包装。

符号名（\\infty、\\langle）在表里都有码点，所以这里总能写出字符；真的没有码点就报错，
不要把名字当字符串写出去（读回来会变成变量，同一形状就有了两种形式）。"
  (let ((name (first (node-arguments node))))
    (cond
      ((and (stringp name) (= 1 (length name))) (char name 0))
      ((and (stringp name) (symbol-char name))
       (symbol-char name))
      (t (error "符号原子 ~s 在符号表里没有码点，写不成页面形式。" name)))))

(defmethod node->form ((node math-upright))
  "直立数学原子写 `(uprt \"d\")`。"
  (cons (page-syntax-symbol "uprt")
        (mapcar #'%serialize-value (node-arguments node))))

(defmethod node->form ((node math-sequence))
  "序列写回成一条平坦 (seq …)：嵌套序列/关系/中缀都摊平。"
  (cons (page-syntax-symbol "seq")
        (loop for child in (node-arguments node)
              append (layout-seq-items child))))



(defmethod node->form ((node math-empty))
  '(empty))

(defmethod node->form ((node math-reference))
  (%call 'ref (node-arguments node)))

(defmethod node->form ((node math-application))
  "函数应用写成 `(app \"sin\" …)`：名字是字符串，见 APPLICATION。"
  (cons (page-syntax-symbol "app")
        (cons (application-head-name node)
              (mapcar #'node->form (node-arguments node)))))

(defmethod node->form ((node math-infix))
  "中缀节点写成平坦序列：a + b 是 (seq a #\\+ b)，没有 infix 节点。"
  (let ((operator (ecase (math-infix-operator node)
                    (:plus "+")
                    (:minus "-")
                    (:times "*")))
        (children (node-arguments node)))
    (if (= (length children) 1)
        ;; 一元负号：前缀字符。
        (cons (page-syntax-symbol "seq")
              (cons (char operator 0) (layout-seq-items (first children))))
        (cons (page-syntax-symbol "seq")
              (loop for child in children
                    for first-p = t then nil
                    append (if first-p
                               (layout-seq-items child)
                               (cons (char operator 0)
                                     (layout-seq-items child))))))))

(defmethod node->form ((node math-division))
  "除法在版面上就是分式；写回用 (frac …)（布局相同，页面不再有 / 结构）。"
  (%call (page-syntax-symbol "frac") (node-arguments node)))

(defmethod node->form ((node math-big))
  "大算符：名字有码点就写字符（`(big #\\∑ #\\k)`），没有才写名字；尾随 NIL 省掉。"
  (let* ((arguments (copy-list (node-arguments node)))
         (name (first arguments))
         (char (and (keywordp name)
                    (symbol-char (string-downcase (symbol-name name)))))
         (items (list* (or char name)
                       (mapcar (lambda (argument)
                                 (and argument (node->form argument)))
                               (rest arguments)))))
    (loop while (and (cdr items) (null (car (last items))))
          do (setf items (butlast items)))
    (cons (page-syntax-symbol "big") items)))

(defmethod node->form ((node math-named-operator))
  "正体算符名：`(op \"sin\")`。名字是字符串，走 %SERIALIZE-VALUE 原样带出去。"
  (cons (page-syntax-symbol "op")
        (mapcar #'%serialize-value (node-arguments node))))

(defmethod node->form ((node math-limits-operator))
  "带上下限的正体算符：`(lim \"lim\" #\\n)`，尾随 NIL 省掉。"
  (let ((items (cons (first (node-arguments node))
                     (mapcar #'%serialize-value (rest (node-arguments node))))))
    (loop while (and (cdr items) (null (car (last items))))
          do (setf items (butlast items)))
    (cons (page-syntax-symbol "lim") items)))

(defmethod node->form ((node math-not))
  (%call 'negate (node-arguments node)))

;;; ---------------------------------------------------------------------------
;;; 语义相等（保存/重开判据）
;;; ---------------------------------------------------------------------------

(defun node-equal (a b)
  "两棵公式树是否排成同一种版面（布局相等）。

比较 NODE->FORM：infix/division 会展开成平坦序列；关系本来就是字符/符号原子，
没有可展开的分组（2026-11-29 起 MATH-RELATION 已删除）。这是 MC1“只专注排版、
不维护数学语义”的口径。"
  (equal (node->form a) (node->form b)))

;;; ---------------------------------------------------------------------------
;;; 旧形式视图（过渡）：节点 -> quoted list
;;; ---------------------------------------------------------------------------
;;;
;;; MC1c 会把结构编辑/输入引擎迁到节点协议；在那之前，编辑器仍按旧路径模型
;;; 操作一条 Lisp list。这个视图是从节点**派生**出来的（不存第二份真相），
;;; 只用于过渡：写盘、类型判定与 READ 都走节点。BIG 的 body 在旧形式里是
;;; 紧随其后的兄弟，所以视图把 SEQ 里 BIG 之后的兄弟并回 body。

(defparameter +formula-variable-package-name+ "EIKONAL.MATH.VARIABLES"
  "变量视图（旧符号）用的包名；MC1d 会把它定成持久变量包。")

(defun formula-variable-package ()
  "旧视图里变量符号的包：页面 reader 绑定的 CL-USER。

MC1d 会给变量一个持久包；在那之前，视图符号必须落在旧代码/旧测试读到的同一个
包（CL-USER）里，否则 roundtrip 后 `equal` 不成立。"
  (or (find-package :common-lisp-user)
      (find-package +formula-variable-package-name+)))

(defun variable-view-symbol (node)
  "旧 quoted-list 视图里的变量符号。

字符变量的名字是字符（`τ`）；视图要的是 TeXmacs 名字（`TAU`），否则 `(string-upcase "τ")`
会给出希腊大写字母、还把旧视图的期望全打乱（2026-12-04 方言）。"
  (or (math-variable-origin node)
      (let* ((name (first (node-arguments node)))
             (canonical (and (stringp name)
                             (= 1 (length name))
                             (alpha-char-p (char name 0))
                             ;; ASCII 字母保留自己：符号表把 #\i 的规范名记成
                             ;; "mathi"（\imath 的拼法），旧视图不能因此把 i 写成 MATHI。
                             (if (< (char-code (char name 0)) 128)
                                 (string (char name 0))
                                 (symbol-name-of-code (char-code (char name 0)))))))
        (intern (string-upcase (or canonical name))
                (formula-variable-package)))))

(defun %view (value)
  (if (formula-tree-p value) (node->expression value) value))

(defun %view-list (values)
  (mapcar #'%view values))

(defun %node->expression (node)
  "NODE 的旧 quoted-list 视图（未做包规范化；见 NODE->LEGACY-FORM）。"
  (etypecase node
    (math-number (first (node-arguments node)))
    (math-variable (variable-view-symbol node))
    (math-text (list 'text (first (node-arguments node))))
    (math-symbol (intern (first (node-arguments node))
                          (formula-variable-package)))
    (math-upright (list 'upright (first (node-arguments node))))
    (math-sequence
     (let ((children (node-arguments node))
           (result '()))
       (loop while children
             for child = (first children)
             do (if (typep child 'math-big)
                    (let ((big-arguments (node-arguments child)))
                      (push (list* 'big (intern (symbol-name (first big-arguments))
                                                  (formula-variable-package))
                                   (%view (second big-arguments))
                                   (%view (third big-arguments))
                                   (%view-list (rest children)))
                            result)
                      (setf children nil))
                    (progn (push (%view child) result)
                           (setf children (rest children)))))
       (cons 'list (nreverse result))))
    (math-application
     ;; head 存的是小写字符串（页面写 (app "sin" …)）；旧 quoted-list 视图要的是符号
     ;; （`(sin x)`），否则视图变成 ("sin" x)，旧用例与旧编辑代码全对不上。
     (cons (intern (string-upcase (application-head-name node))
                   (formula-variable-package))
           (%view-list (node-arguments node))))
    (math-infix
     (cons (ecase (math-infix-operator node)
             (:plus '+)
             (:minus '-)
             (:times '*))
           (%view-list (node-arguments node))))
    (math-fraction
     (list (or (math-origin-head node) 'frac)
           (%view (first (node-arguments node)))
           (%view (second (node-arguments node)))))
    (math-division
     (list (or (math-origin-head node) '/)
           (%view (first (node-arguments node)))
           (%view (second (node-arguments node)))))
    (math-binomial
     (list 'binom (%view (first (node-arguments node)))
           (%view (second (node-arguments node)))))
    (math-sqrt
     (list* 'sqrt (%view (first (node-arguments node)))
            (let ((index (second (node-arguments node))))
              (when index (list (%view index))))))
    (math-superscript
     (list (or (math-origin-head node) 'sup)
           (%view (first (node-arguments node)))
           (%view (second (node-arguments node)))))
    (math-subscript
     (list (or (math-origin-head node) 'sub)
           (%view (first (node-arguments node)))
           (%view (second (node-arguments node)))))
    (math-left-superscript
     (list 'lsup (%view (first (node-arguments node)))
           (%view (second (node-arguments node)))))
    (math-left-subscript
     (list 'lsub (%view (first (node-arguments node)))
           (%view (second (node-arguments node)))))
    (math-left-scripts
     (list 'lscripts (%view (first (node-arguments node)))
           (%view (second (node-arguments node)))
           (%view (third (node-arguments node)))))
    (math-left-prime
     (list 'lprime (%view (first (node-arguments node)))
           (second (node-arguments node))))
    (math-right-prime
     (list 'rprime (%view (first (node-arguments node)))
           (second (node-arguments node))))
    (math-big
     (let ((arguments (node-arguments node)))
       ;; 旧 form 的 big 名字是符号（SUM/INT），节点里存的是关键字；视图转回
       ;; CL-USER 符号，引擎/测试的 `equal` 才成立。
       (list 'big (intern (symbol-name (first arguments))
                          (formula-variable-package))
             (%view (second arguments))
             (%view (third arguments)))))
    (math-named-operator
     (list* 'operator (first (node-arguments node))
            (%view-list (rest (node-arguments node)))))
    (math-limits-operator
     (list* 'operator-limits (first (node-arguments node))
            (%view (second (node-arguments node)))
            (%view (third (node-arguments node)))
            (%view-list (cdddr (node-arguments node)))))
    (math-accent
     (let ((kind (first (node-arguments node))))
       (list 'accent
             (if (keywordp kind)
                 (intern (symbol-name kind) (formula-variable-package))
                 kind)
             (%view (second (node-arguments node))))))
    (math-wide
     (list 'wide (first (node-arguments node))
           (%view (second (node-arguments node)))))
    (math-fence
     (list 'fence (first (node-arguments node))
           (%view (second (node-arguments node)))))
    (math-delimiter
     (let ((arguments (node-arguments node)))
       (append (list 'delim (first arguments)
                     (%view (second arguments))
                     (third arguments))
               (when (fourth arguments) (list (fourth arguments))))))
    (math-left-delimiter
     (let ((arguments (node-arguments node)))
       (append (list 'left (first arguments) (%view (second arguments)))
               (when (third arguments) (list (third arguments))))))
    (math-right-delimiter
     (let ((arguments (node-arguments node)))
       (append (list 'right (first arguments) (%view (second arguments)))
               (when (third arguments) (list (third arguments))))))
    (math-mid
     (let ((arguments (node-arguments node)))
       (append (list 'mid (first arguments))
               (when (second arguments) (list (second arguments))))))
    (math-spacing (list 'spacing (first (node-arguments node))))
    (math-style (list 'style (first (node-arguments node))
                      (%view (second (node-arguments node)))))
    (math-color (list 'color (first (node-arguments node))
                      (%view (second (node-arguments node)))))
    (math-with (list 'with (copy-list (first (node-arguments node)))
                     (%view (second (node-arguments node)))))
    (math-matrix (cons 'matrix (%view-list (node-arguments node))))
    (math-array (cons 'array (cons (copy-list (first (node-arguments node)))
                                   (%view-list (rest (node-arguments node))))))
    (math-grid-cell
     (list* 'grid-cell (%view (first (node-arguments node)))
            (loop for (key value) on (math-grid-cell-span node) by #'cddr
                  append (list key value))))
    (math-row (cons 'row (%view-list (node-arguments node))))
    (math-neg (list 'neg (%view (first (node-arguments node)))))
    (math-not (list 'not (%view (first (node-arguments node)))))
    (math-boxed (list 'boxed (%view (first (node-arguments node)))))
    (math-hphantom (list 'hphantom (%view (first (node-arguments node)))))
    (math-vphantom (list 'vphantom (%view (first (node-arguments node)))))
    (math-smash (list 'smash (%view (first (node-arguments node)))))
    (math-cancel (list 'cancel (%view (first (node-arguments node)))))
    (math-overline (list 'over (%view (first (node-arguments node)))))
    (math-underline (list 'under (%view (first (node-arguments node)))))
    (math-overbrace (list 'overbrace (%view (first (node-arguments node)))))
    (math-underbrace (list 'underbrace (%view (first (node-arguments node)))))
    (math-factorial (list 'factorial (%view (first (node-arguments node)))))
    (math-above (list 'above (%view (first (node-arguments node)))
                      (%view (second (node-arguments node)))))
    (math-below (list 'below (%view (first (node-arguments node)))
                      (%view (second (node-arguments node)))))
    (math-empty (list 'empty))
    (math-reference (list 'ref (first (node-arguments node))))
    (math-literal-delimiter (list 'ldelim (first (node-arguments node))))))

;;; ---------------------------------------------------------------------------
;;; 排版入口
;;; ---------------------------------------------------------------------------

(defun coerce-formula-node (expression)
  "EXPRESSION 作为语义节点：节点原样，原子包成 atom。

quoted-list 直接报错（.eikon 页面没有旧格式兼容层；测试也不再走这条
测试专用的转换路径，测试数据用构造器直接建节点）。"
  (cond
    ((formula-tree-p expression) expression)
    ((consp expression)
     (error "MAKE-MATH-FORMULA 只接受语义节点；~s 是 quoted-list 写法。"
            expression))
    (t (ensure-formula-node expression))))

(defgeneric typeset-node (node &optional path path-p)
  (:documentation "把语义节点 NODE 排成 noad 序列；PATH 是它的公式路径。

方法在 NODE-TYPESET.LISP（math-objects.lisp 之后加载，因为它复用 NOAD 构造
helper）。排版层不再有 `(case (car expr))` 的 head 分派。"))

;;; ---------------------------------------------------------------------------
;;; 页面白名单（MC1b）
;;; ---------------------------------------------------------------------------
;;;
;;; 页面白名单（MC1b，2026-12-04 方言定稿）
;;;
;;; 构造器是 pure 函数：页面里可以写 (seq #\a #\= #\b) 或 (big #\∑ #\k)，读页面时
;;; 参数按白名单递归求值，得到的节点直接交给 MAKE-MATH-FORMULA。未登记的操作符仍然
;;; 不执行（EF1 的白名单边界不变）。
;;;
;;; 页面只认短名 op / lim / app；`operator` / `operator-limits` / `application` 仍是
;;; Lisp 侧构造器（导入器与内部代码在用），但**不再登记**，页面写它们会得到占位。
;;; `var` 同理：页面里变量就是字符或字符串。

(dolist (symbol '(seq num text uprt plus minus times divide
                  frac binom radical sub sup lsub lsup lscripts lprime rprime
                  big op lim app accent wide wide* fence delim
                  left right mid spc style color with row matrix array-form array* grid-cell
                  neg negate boxed hphantom vphantom smash cancel overline underline overbrace underbrace
                  factorial above below empty ldelim ref
                  pmod pmatrix bmatrix vmatrix bmatrix* grid cases aligned
                  overset underset stackrel))
  (eikonal.page:define-page-operator symbol))

(defun expression-view-symbol (symbol)
  "把 eikonal.math 的内部 head 换成页面 reader 包（CL-USER）里的同名符号。

旧页面在 CL-USER 里读，旧代码/测试按 `equal` 比较符号身份；视图要从节点派生，
就必须把 FRAC/BIG 这类 head 放到同一个包，才和旧读入结果相等。
MC1c 之后视图消失，变量用 (var 「…」) 的字符串身份，不再依赖包。"
  (if (and (symbolp symbol)
           (not (keywordp symbol))
           (eq (symbol-package symbol) (find-package :eikonal.math)))
      (intern (symbol-name symbol) (formula-variable-package))
      symbol))

(defun expression-view-intern (form)
  (cond
    ((consp form)
     (cons (expression-view-intern (car form))
           (expression-view-intern (cdr form))))
    (t (expression-view-symbol form))))


(defun node->expression-root-form (node)
  "FORMULA-EXPRESSION 的根视图。

根就是 BIG + body 兄弟时，旧表达式是 `(BIG name lower upper body...)` 本身（不是
`(LIST (BIG ...))`）：旧引擎的 body 路径是 3、4…，不能平白多一层。嵌套的序列
仍由 NODE->LEGACY-FORM 给出 `(LIST ...)`。"
  (if (and (typep node 'math-sequence)
           (let ((first (first (node-arguments node))))
             (typep first 'math-big)))
      (let* ((children (node-arguments node))
             (big (first children))
             (arguments (node-arguments big)))
        (expression-view-intern
         (list* 'big (intern (symbol-name (first arguments))
                              (formula-variable-package))
                (%view (second arguments))
                (%view (third arguments))
                (%view-list (rest children)))))
      (node->expression node)))

(defun node->expression (node)
  "NODE 的旧 quoted-list 视图（兼容 MC1c 之前的编辑引擎）。"
  (expression-view-intern (%node->expression node)))
