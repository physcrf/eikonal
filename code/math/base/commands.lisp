;;;; commands.lisp -- 基本数学命令库（包 EIKONAL.MATH.BASE）：一张**查询表**，把散在
;;;; 几张生成表里的「一个数学命令」收成同一个条目，供补全、模板、文档与导出共用。
;;;;
;;;; 这一层和 EIKONAL.MATH（公式对象、排版、结构编辑）分开：本包只有「名字 ->
;;;; 它是什么、怎么排、LaTeX 怎么写」这份目录，不碰 node/formula。字体与符号表
;;;; 仍由 EIKONAL.MATH 生成/维护，这里只做投影（IMPORT-FROM，不改数据）。
;;;;
;;;; 领域包（notation/calculus/quantum/units/…）放各学科/用途新增的命令
;;;; （qty/dv/bra…），本包放「TeX 本来就有的基本命令」（符号、函数、大算符、
;;;; 定界符、结构命令）。
;;;;
;;;; 之前同一个名字的信息分在五处：
;;;;   * SYMBOLS.LISP          算符（name unicode class family code）
;;;;   * SYMBOLS-EXTRA.LISP    生成表缺的算符（同上，手写）
;;;;   * NOADS.LISP            *COMPOSITE-SYMBOLS*（cdots 这种多字形）、
;;;;                           *ASCII-NAME-ALIASES*（<=、to、Re …）
;;;;   * SYMBOLS.LISP          *FUNCTION-NAMES* / *LIMIT-FUNCTION-NAMES* /
;;;;                           *BINARY-FUNCTION-NAMES* / *BIG-OPERATORS*
;;;;   * LATEX-EXPORT.LISP     +LATEX-COMPOSITE-SYMBOLS+（LaTeX 命令名）
;;;; 排版查一套、导出查另一套、补全再查第三套，于是 `(var "cdots")` 排得出却导出成
;;;; `\mathit{cdots}`，`(var "uparrow")` 干脆排不出来。这里把「名字 -> 它是什么、
;;;; 怎么排、LaTeX 怎么写」定成一条记录，别的层只查这一张表。
;;;;
;;;; 缺口（不在这里猜）：
;;;;   * \neq 在 Computer Modern 里没有单字形（plain.tex 是 \not= 叠印），
;;;;     本仓的 cmsy 表里也没有对应槽位，所以 (var "neq") 仍然画不出来；
;;;;     要写不等于请用 (negate (var "="))，导出即 \not=。
;;;;   * \hbar、\mapsto、\models、\angle、\vdots、\ddots 同上：槽位要由
;;;;     dev/tools/generate-symbols.py 读完整的 fontmath.ltx 才能补，别手填。
(cl:in-package #:eikonal.math.base)

;;; 谓词改名：MATH-COMMAND-P 是下面「名字是不是一条命令」的公开函数；defstruct
;;; 默认会生成同名谓词，在同一文件里重新定义会 clobber 结构谓词（严格编译设置下
;;; 直接是错误，2026-11-29 拆包时暴露）。
(defstruct (math-command (:constructor %make-math-command)
                         (:predicate %math-command-p))
  name      ; string：正式名字（别名先归一到这里）
  kind      ; :symbol :composite :function :limit-function :binary-function
            ; :big :fence :structure
  glyph     ; symbol: (class family code)；composite: ((class family code) …)
            ; fence: (small-family small-code large-family large-code)
            ; big: (class family code limits multiplicity)
            ; structure/function: NIL
  latex     ; LaTeX 写法（不含 $…$）；NIL 表示由名字直接拼（\sin、\operatorname）
  doc       ; 一句话说明
  )

(defparameter *base-commands* (make-hash-table :test #'equal)
  "名字 -> MATH-COMMAND。键是**正式名字**；别名用 FIND-MATH-COMMAND 归一。")

(defparameter *base-command-order* '()
  "登记顺序（补全菜单按这个顺序分组展示时用）。")

(defun register-math-command (name kind &key glyph latex doc)
  "登记一个基本数学命令；返回条目。同名重复登记覆盖旧条目。"
  (let ((command (%make-math-command :name name :kind kind :glyph glyph
                                     :latex latex :doc doc)))
    (unless (gethash name *base-commands*)
      (push name *base-command-order*))
    (setf (gethash name *base-commands*) command)))

(defun canonical-command-name (name)
  "别名归一到正式名字；不在别名表里就原样返回。"
  (or (cdr (assoc name *ascii-name-aliases* :test #'string-equal)) name))

(defun find-math-command (name)
  "按名字（含别名、大小写不敏感）取命令条目；没有给 NIL。"
  (or (gethash (canonical-command-name name) *base-commands*)
      (gethash name *base-commands*)
      (loop for key being the hash-keys of *base-commands*
            when (string-equal key name)
              do (return (gethash key *base-commands*)))))

(defun math-command-p (name)
  (and (find-math-command name) t))

(defun math-command-names (&key kind)
  "所有命令名（排过序）；KIND 给定时只列这一类。"
  (let ((names (if kind
                   (loop for name in *base-command-order*
                         when (eq (math-command-kind
                                   (gethash name *base-commands*))
                                  kind)
                           collect name)
                   *base-command-order*)))
    (sort (copy-list names) #'string-lessp)))

;;; ---------------------------------------------------------------------------
;;; 从生成表与手写补充表登记
;;; ---------------------------------------------------------------------------
;;;
;;; 这些表在 SYMBOLS / SYMBOLS-EXTRA / NOADS 里已经存在；这里只做投影，不改数据。
;;; 顺序有讲究：先符号，再复合符号（同名的复合符号更具体），函数/大算符/定界符最后。

(dolist (entry *symbols*)
  (destructuring-bind (name unicode class family code) entry
    (declare (ignore unicode))
    (register-math-command name :symbol :glyph (list class family code)
                           :latex (latex-symbol-command name)
                           :doc "一元算符（符号表）")))

(dolist (entry *extra-symbols*)
  (destructuring-bind (name unicode class family code) entry
    (declare (ignore unicode))
    (register-math-command name :symbol :glyph (list class family code)
                           :latex (latex-symbol-command name)
                           :doc "一元算符（补充表：箭头等）")))

(dolist (entry *composite-symbols*)
  (register-math-command (first entry) :composite :glyph (rest entry)
                         :latex (latex-symbol-command (first entry))
                         :doc "多字形复合符号（省略号等）"))

(dolist (name *function-names*)
  (register-math-command name :function
                         :latex (if (member name +latex-function-names+
                                            :test #'string-equal)
                                    (format nil "\\~a" name)
                                    (format nil "\\operatorname{~a}" name))
                         :doc "直立函数名，上下标在右"))

(dolist (name *limit-function-names*)
  (register-math-command name :limit-function
                         :latex (format nil "\\~a" name)
                         :doc "直立函数名，行间公式把上下标放到上下"))

(dolist (name *binary-function-names*)
  (register-math-command name :binary-function
                         :latex (format nil "\\~a" name)
                         :doc "直立二元算符（a mod b）"))

;; 大算符与「同名的一元算符」会撞车（\cap 是 ∩，\bigcap 才是大算符）。TeX 自己
;; 用 BIG- 前缀区分，符号表里也已经有 big-cap/big-sum 这些名字，于是：撞车的名字
;; 只登记成 big-NAME，没撞车的（sum、prod、int、iint …）两个名字都登记。
(dolist (entry *big-operators*)
  (destructuring-bind (name class family code limits multiplicity) entry
    (let* ((big-name (format nil "big-~a" name))
           (latex (or (cdr (assoc big-name +latex-composite-symbols+
                                  :test #'string=))
                      (format nil "\\big~a" name)))
           (glyph (list class family code limits multiplicity)))
      (register-math-command big-name :big :glyph glyph :latex latex
                             :doc "大算符（行间公式把上下限放到上下）")
      (unless (gethash name *base-commands*)
        (register-math-command name :big :glyph glyph :latex latex
                               :doc "大算符（行间公式把上下限放到上下）")))))

;; 定界符只补「还不认识」的名字：uparrow 既是 cmsy 的关系符，也是可伸缩定界符，
;; 但一个裸名字 `(var "uparrow")` 指的是前者，不能在这里被 fence 覆盖掉。
(dolist (entry *fences*)
  (unless (gethash (first entry) *base-commands*)
    (register-math-command (first entry) :fence :glyph (rest entry)
                           :latex (latex-delimiter-name (first entry))
                           :doc "定界符（配对成圆括号、方括号或角括号）")))

;;; ---------------------------------------------------------------------------
;;; 结构命令：名字是对的，节点由构造器造（FRAC / RADICAL / MATRIX …），
;;; 这里只登记「有这么个命令、怎么导出」，便于补全菜单统一列出。
;;; ---------------------------------------------------------------------------

(dolist (entry '(("frac" "\\frac{}{}" "分数")
                 ("sqrt" "\\sqrt{}" "根式")
                 ("root" "\\sqrt[]{}" "n 次根")
                 ("binom" "\\binom{}{}" "二项式系数")
                 ("matrix" "\\begin{matrix}…\\end{matrix}" "矩阵")
                 ("pmatrix" "\\begin{pmatrix}…\\end{pmatrix}" "圆括号矩阵")
                 ("bmatrix" "\\begin{bmatrix}…\\end{bmatrix}" "方括号矩阵")
                 ("cases" "\\begin{cases}…\\end{cases}" "分段函数")
                 ("text" "\\text{}" "正文字")
                 ("upright" "\\mathrm{}" "直立标识符")
                 ("mathbb" "\\mathbb{}" "黑板体字母")
                 ("bb" "\\mathbb{}" "MATHBB 的短别名")
                 ("mathcal" "\\mathcal{}" "花体字母")
                 ("cal" "\\mathcal{}" "MATHCAL 的短别名")
                 ("mathfrak" "\\mathfrak{}" "哥特体字母")
                 ("frak" "\\mathfrak{}" "MATHFRAK 的短别名")
                 ("mathbf" "\\mathbf{}" "粗体直立字母")
                 ("bf" "\\mathbf{}" "MATHBF 的短别名")
                 ("bm" "\\bm{}" "粗斜体字母（导出为 \\boldsymbol）")
                 ("boldsymbol" "\\boldsymbol{}" "粗体符号（amsmath）")
                 ("math-alphabet" "\\mathbb{}" "按样式选择字母字体")))
  (register-math-command (first entry) :structure :latex (second entry)
                         :doc (third entry)))

;;; ---------------------------------------------------------------------------
;;; 与补全菜单对齐
;;; ---------------------------------------------------------------------------

(defun math-command-completion-names ()
  "补全用的名字表：符号/复合符号/函数/大算符/定界符/结构命令，去重排序。

只留字母数字名字：键入语言只读字母词，`big-sum` 这种带连字符的候选点了也用不上
（与 +FORMULA-COMPLETION-NAMES+ 的过滤规则一致）。"
  (sort (remove-duplicates
         (remove-if-not
          (lambda (name)
            (and (stringp name)
                 (plusp (length name))
                 (every (lambda (character)
                          (or (alpha-char-p character)
                              (digit-char-p character)))
                        name)))
          *base-command-order*)
         :test #'string=)
        #'string< :key #'string-downcase))
