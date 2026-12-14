;;;; eikonal.math.physics -- 物理学的常用命令，仿 LaTeX physics 包。
;;;;
;;;; 每一个命令都是**普通函数**，建在 eikonal.math.base 的基本命令上（SEQ/VAR/
;;;; FRAC/SUP/DELIM/MID/OPERATOR/SPACING/RELATION），返回基本节点。
;;;; 这样：
;;;;   * 排版不必新写方法 —— 基本节点怎么排，命令就怎么排；
;;;;   * LaTeX 导出不必新写方法 —— 导出的是基本节点的 LaTeX（\dv 展开成
;;;;     \frac{\mathrm{d}f}{\mathrm{d}x}，与 physics 包排出来一样）；
;;;;   * 页面存的是**展开式**（节点没有新的类，MAKE-LOAD-FORM 写的就是基本构造器），
;;;;     所以用了这些命令的页面不依赖本系统就能打开。
;;;; 代价是页面里看不出原来写的是 \dv；要保留命令名需要新的节点类（后续再说）。
;;;;
;;;; 名字取 physics 包的，冲突处让开：
;;;;   * \div 是 LaTeX 的除号 (÷)，散度叫 DIVERGENCE（\divergence）；
;;;;   * \grad / \curl / \laplacian / \Tr / \tr / \order 与包一致；
;;;;   * \neq 在 Computer Modern 里没有单字形（plain.tex 是 \not=），所以
;;;;     不等于写成 (ne a b)，落在 NEGATE 上，LaTeX 导出即 \not=。
(cl:in-package #:eikonal.math.physics)

;;; ---------------------------------------------------------------------------
;;; 小工具：命令要用到的节点
;;; ---------------------------------------------------------------------------

(defun %seq (&rest nodes) (apply #'seq nodes))
(defun %d () (upright "d"))
(defun %partial () (var "partial"))
(defun %nabla () (var "nabla"))

(defun %fenced (open content close)
  (delim open content close))

;;; ---------------------------------------------------------------------------
;;; 括号与范数
;;; ---------------------------------------------------------------------------

(defun qty (content &key (open "(") (close ")"))
  "自适应的括号：默认圆括号，OPEN/CLOSE 给定界符名字（\"[\" \"]\"、\"lbrace\"/\"rbrace\"）。"
  (%fenced open content close))

(defun abs (content)
  "绝对值：|content|。"
  (%fenced "|" content "|"))

(defun norm (content)
  "范数：‖content‖（双竖线）。"
  (%fenced "Vert" content "Vert"))

;;; ---------------------------------------------------------------------------
;;; 微分与导数
;;; ---------------------------------------------------------------------------

(defun dd (&optional content)
  "微分算子：直立 d；给 CONTENT 就是 d content（\\dd{x}）。"
  (if content (%seq (%d) content) (%d)))

(defun %derivative (mark kind f x n)
  "d^n f / d x^n 或 ∂^n f / ∂x^n；MARK 是 d 或 ∂。"
  (let* ((power (and n (plusp n) (> n 1) n))
         (numerator (%seq (if power (sup mark power) mark) f))
         (denominator (%seq mark (if power (sup x power) x))))
    (declare (ignore kind))
    (frac numerator denominator)))

(defun dv (f x &key (n 1))
  "全导数 d^n f / d x^n（physics 的 \\dv[n]{f}{x}）。"
  (%derivative (%d) :d f x n))

(defun pdv (f x &key (n 1))
  "偏导数 ∂^n f / ∂x^n（physics 的 \\pdv[n]{f}{x}）。"
  (%derivative (%partial) :partial f x n))

;;; ---------------------------------------------------------------------------
;;; Dirac 记号
;;; ---------------------------------------------------------------------------

;;; 括号用 DELIM 一次配好：LaTeX 里就是 `\left|\psi\right\rangle`，
;;; 中间的分隔竖线用 MID（`\middle|`）；\middle 必须在同一对 \left…\right 里，
;;; 所以整条式子写成一个 DELIM，而不是 left/right 各半个拼起来。

(defun ket (label)
  "右矢 |label⟩。"
  (%fenced "|" label "rangle"))

(defun bra (label)
  "左矢 ⟨label|。"
  (%fenced "langle" label "|"))

(defun braket (left-label &optional right-label)
  "⟨a|b⟩；只给一个参数时是 ⟨a|a⟩。"
  (let ((right (or right-label left-label)))
    (%fenced "langle" (%seq left-label (mid "|") right) "rangle")))

(defun ev (operator state)
  "期望值 ⟨state|operator|state⟩（physics 的 \\ev{A}{\\psi}）。"
  (%fenced "langle"
           (%seq state (mid "|") operator
                 (mid "|") state)
           "rangle"))

(defun mel (left-label operator right-label)
  "矩阵元 ⟨left|operator|right⟩（physics 的 \\mel）。"
  (%fenced "langle"
           (%seq left-label (mid "|") operator
                 (mid "|") right-label)
           "rangle"))

;;; ---------------------------------------------------------------------------
;;; 算符名与对易子
;;; ---------------------------------------------------------------------------

(defun Tr (&optional content &key (style :upper))
  "迹算符；给 CONTENT 就是 Tr[content]。STYLE 为 :lower 时写成小写 tr。

Lisp 的符号名不分大小写，`Tr` 与 `tr` 是同一个函数，所以大小写靠关键字选，
不能靠两个名字——命令表里因此只有 TR 与 TRACE 两条。"
  (let ((operator (operator (if (eq style :lower) "tr" "Tr"))))
    (if content (%seq operator (%fenced "[" content "]")) operator)))

(defun trace (&optional content &key (style :upper))
  "TR 的别名，名字更好打；STYLE 同上。"
  (Tr content :style style))

(defun comm (a b &key (form :square))
  "对易子 [a,b]；FORM 给 :anticommutator 时是反对易子 {a,b}。"
  (let ((open "lbrace") (close "rbrace"))
    (when (eq form :square)
      (setf open "[" close "]"))
    (%fenced open (%seq a #\, b) close)))

(defun acomm (a b)
  "反对易子 {a,b}。"
  (comm a b :form :anticommutator))

(defun order (content)
  "量级 O(content)。"
  (%seq (var "O") (%fenced "(" content ")")))

(defun ne (a b)
  "a ≠ b。平坦序列：`(seq a (var \"neq\") b)`，LaTeX 导出是 `a \\neq b`。

排版的缺口：Computer Modern 没有 ≠ 的单字形（plain.tex 的 \\neq 是 \\not= 叠印），
本仓的 cmsy 表里也没有槽位，所以屏幕上这个字形目前是空的；导出正确。"
  (seq a (var "neq") b))

;;; ---------------------------------------------------------------------------
;;; 向量微积分
;;; ---------------------------------------------------------------------------

(defun grad (&optional content)
  "梯度算符 ∇；给 CONTENT 是 ∇content。"
  (if content (%seq (%nabla) (spacing :thin) content) (%nabla)))

(defun divergence (&optional content)
  "散度 ∇·content（不叫 DIV，LaTeX 的 \\div 是除号）。"
  (let ((operator (%seq (%nabla) (var "cdot"))))
    (if content
        (%seq operator (spacing :thin) content)
        operator)))

(defun curl (&optional content)
  "旋度 ∇×content。"
  (let ((operator (%seq (%nabla) (var "times"))))
    (if content
        (%seq operator (spacing :thin) content)
        operator)))

(defun laplacian (&optional content)
  "Laplacian ∇²content。"
  (let ((operator (sup (%nabla) 2)))
    (if content (%seq operator content) operator)))

;;; ---------------------------------------------------------------------------
;;; 命令表：名字、参数表、说明（补全菜单/模板/文档共用）
;;; ---------------------------------------------------------------------------

(defparameter *physics-commands*
  '(("qty"        (content &key open close) "自适应括号")
    ("abs"        (content)                  "绝对值")
    ("norm"       (content)                 "范数")
    ("dd"         (&optional content)       "微分 d")
    ("dv"         (f x &key n)              "全导数 d^n f/dx^n")
    ("pdv"        (f x &key n)              "偏导数 ∂^n f/∂x^n")
    ("bra"        (label)                   "左矢 ⟨a|")
    ("ket"        (label)                   "右矢 |a⟩")
    ("braket"     (left &optional right)    "⟨a|b⟩")
    ("ev"         (operator state)          "期望值 ⟨ψ|A|ψ⟩")
    ("mel"        (left operator right)     "矩阵元 ⟨a|A|b⟩")
    ("Tr"         (&optional content)       "迹 Tr")
    ("trace"      (&optional content &key style) "TR 的别名；:style :lower 写小写 tr")
    ("comm"       (a b &key form)           "对易子 [a,b]")
    ("acomm"      (a b)                     "反对易子 {a,b}")
    ("order"      (content)                 "量级 O(…)")
    ("ne"         (a b)                     "不等于 a ≠ b")
    ("grad"       (&optional content)       "梯度 ∇")
    ("divergence" (&optional content)       "散度 ∇·")
    ("curl"       (&optional content)       "旋度 ∇×")
    ("laplacian"  (&optional content)       "Laplacian ∇²"))
  "物理命令：(名字 参数表 说明)。参数表只是给补全/文档看的形状说明。")

(defun physics-command-names ()
  "物理命令名（补全菜单用）。"
  (mapcar #'first *physics-commands*))

(defun physics-command-p (name)
  (and (assoc name *physics-commands* :test #'string-equal) t))

;;; ---------------------------------------------------------------------------
;;; 页面构造器（.eikon）
;;; ---------------------------------------------------------------------------
;;;
;;; 页面里写 (eikonal.math.physics:dv (var "f") (var "x")) 即可；页头会自动声明
;;; eikonal-requires: eikonal.math.physics。存盘时写的是展开后的基本节点，
;;; 所以读回页面不需要本系统。

(eval-when (:load-toplevel :execute)
  (dolist (symbol '(qty abs norm dd dv pdv bra ket braket ev mel Tr trace
                    comm acomm order ne grad divergence curl laplacian))
    (eikonal.page:define-page-operator
        symbol
      :provider :eikonal.math.physics
      :documentation "physics 风格命令：展开成基本数学节点。")))
