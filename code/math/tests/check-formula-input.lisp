;;; P4 第一步：TeXmacs 式数学输入的 typed parser 与空槽导航。
;;;
;;;   sbcl --non-interactive --load check-formula-input.lisp
;;;
;;; 不开窗：直接驱动 FORMULA-EDIT-STATE。符号名、关系、空槽顺序、退出/插入
;;; 的文档部分在 check-eikon-mode 里覆盖（需要 document session）。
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



;; These checks cover the paired-FENCE input path, which is the TeXmacs-style
;; default.  The literal one-key path is audited by
;; CHECK-FORMULA-LITERAL-DELIMITERS with the variable explicitly set to NIL.
(setf eikonal.math:*formula-auto-pair-delimiters-p* t)

(defun fresh-state ()
  (eikonal.math:ensure-formula-edit-state (eikonal.editor.api:make-view-state)))

(defun formula-key-table ()
  "The math editing command table, created on demand."
  (eikonal.math::formula-editor-command-table))

(eikonal.editor.api:define-mode formula-key-audit-mode
    (:description "Formula key audit" :lighter "FK")
  nil)

(defmethod eikonal.editor.api:mode-document-capabilities
    ((mode formula-key-audit-mode))
  (declare (ignore mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

(defun punct (name)
  "The view symbol for a one-character math-symbol atom (`,`, `/`, `:`…)."
  (intern name :cl-user))

(defun typed (string)
  "Type STRING one character at a time into a fresh (EMPTY) formula."
  (let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
         (state (fresh-state)))
    (eikonal.math:formula-editor-focus state formula nil)
    (loop for character across string
          do (eikonal.math:formula-editor-type-character state character))
    (eikonal.math:formula-expression
     (eikonal.math:formula-edit-state-formula state))))

;;; ---------------------------------------------------------------------------
;;; 1. 符号名：TeXmacs 的 alpha / Gamma / pi，而不是直立文本
;;; ---------------------------------------------------------------------------

(check "Unicode 减号 a−b 得减法"
       (equal (typed "a−b") '(- a b))
       (format nil "~s" (typed "a−b")))
(check "Unicode 星号 a∗b 得乘法"
       (equal (typed "a∗b") '(* a b))
       (format nil "~s" (typed "a∗b")))
(check "Unicode 除号 a∕b 得除法"
       (equal (typed "a∕b") '(frac a b))
       (format nil "~s" (typed "a∕b")))

(check "直接键入 a×b 得乘法"
       (equal (typed "a×b") '(* a b))
       (format nil "~s" (typed "a×b")))
(check "直接键入 a·b 得乘法"
       (equal (typed "a·b") '(* a b))
       (format nil "~s" (typed "a·b")))
(check "直接键入 a÷b 得除法"
       (equal (typed "a÷b") '(frac a b))
       (format nil "~s" (typed "a÷b")))

(check "直接键入 ∛ 得三次根"
       (equal (typed "∛") '(sqrt (empty) 3))
       (format nil "~s" (typed "∛")))
(check "直接键入 ∛x 进被开方数"
       (equal (typed "∛x") '(sqrt x 3))
       (format nil "~s" (typed "∛x")))
(check "直接键入 ∜x 得四次根"
       (equal (typed "∜x") '(sqrt x 4))
       (format nil "~s" (typed "∜x")))

(check "直接键入 √ 得 sqrt 模板"
       (equal (typed "√") '(sqrt (empty)))
       (format nil "~s" (typed "√")))
(check "直接键入 √x 进根号"
       (equal (typed "√x") '(sqrt x))
       (format nil "~s" (typed "√x")))

(check "直接键入 ∑ 得 big sum 模板"
       (equal (typed "∑")
              '(big sum (empty) (empty) (empty)))
       (format nil "~s" (typed "∑")))
(check "直接键入 ∑x 进 body"
       (equal (typed "∑x")
              '(big sum (empty) (empty) x))
       (format nil "~s" (typed "∑x")))
(check "直接键入 ∫ 得 big int 模板"
       (equal (typed "∫")
              '(big int (empty) (empty) (empty)))
       (format nil "~s" (typed "∫")))

(check "直接键入 α 得 alpha"
       (eq (typed "α") 'alpha)
       (format nil "~s" (typed "α")))
(check "直接键入 ∞ 得 infty"
       (eq (typed "∞") 'infty)
       (format nil "~s" (typed "∞")))
(check "直接键入 a≤b 得关系（平坦序列：a ≤ b）"
       (equal (typed "a≤b") '(list a leq b))
       (format nil "~s" (typed "a≤b")))
(check "直接键入 a≠b 得关系（平坦序列：a ≠ b）"
       (equal (typed "a≠b") '(list a neq b))
       (format nil "~s" (typed "a≠b")))
(check "直接键入 a→b 得关系（平坦序列：a → b）"
       (equal (typed "a→b") '(list a rightarrow b))
       (format nil "~s" (typed "a→b")))

(check "alpha 变希腊字母符号" (equal (typed "alpha") 'alpha)
       (format nil "~s" (typed "alpha")))
(check "Gamma 变大写希腊字母" (eq (typed "Gamma") :Gamma)
       (format nil "~s" (typed "Gamma")))
(check "pi 变圆周率符号" (equal (typed "pi") 'pi)
       (format nil "~s" (typed "pi")))
(check "infty 变无穷符号" (equal (typed "infty") 'infty)
       (format nil "~s" (typed "infty")))
(check "普通多字母名字是数学标识符（MI1）"
       (let ((value (typed "foo")))
         (and (symbolp value)
              (string-equal (symbol-name value) "FOO")))
       (format nil "~s" (typed "foo")))
(check "单个字母仍是变量" (equal (typed "x") 'x)
       (format nil "~s" (typed "x")))
(check "两个普通字母是标识符（MI1）"
       (let ((value (typed "ab")))
         (and (symbolp value)
              (string-equal (symbol-name value) "AB")))
       (format nil "~s" (typed "ab")))
(check "aa 不再渲染成 a-ring"
       (let ((value (typed "aa")))
         (and (symbolp value)
              (string-equal (symbol-name value) "AA")))
       (format nil "~s" (typed "aa")))
(check "hat 暂时只当普通标识符"
       (let ((value (typed "hat")))
         (and (symbolp value)
              (string-equal (symbol-name value) "HAT")))
       (format nil "~s" (typed "hat")))
(check "反斜杠按字面文本输入"
       (equal (typed "\\alpha") '(text "\\alpha"))
       (format nil "~s" (typed "\\alpha")))
(check "单独反斜杠是字面字符"
       (equal (typed "\\") '(text "\\"))
       (format nil "~s" (typed "\\")))
(check "连续反斜杠也是字面字符"
       (equal (typed "\\\\") '(text "\\\\"))
       (format nil "~s" (typed "\\\\")))
(check "... 成省略号" (equal (typed "...") 'ldots)
       (format nil "~s" (typed "...")))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (check "hat 可显式插入 accent 模板"
         (and (eikonal.math:formula-editor-insert-template state "hat")
              (search "\\hat"
                      (eikonal.math:node->latex
                       (eikonal.math:formula-node
                        (eikonal.math:formula-edit-state-formula state)))))
         (format nil "~s"
                 (eikonal.math:formula-edit-state-formula state))))

;;; ---------------------------------------------------------------------------
;;; 2. 关系：<= >= != -> 与算术优先级
;;; ---------------------------------------------------------------------------

(check "a<=b 成 leq" (equal (typed "a<=b") '(list a leq b))
       (format nil "~s" (typed "a<=b")))
(check "a>=b 成 geq" (equal (typed "a>=b") '(list a geq b))
       (format nil "~s" (typed "a>=b")))
(check "a!=b 成 neq" (equal (typed "a!=b") '(list a neq b))
       (format nil "~s" (typed "a!=b")))
(check "a->b 成 rightarrow" (equal (typed "a->b") '(list a rightarrow b))
       (format nil "~s" (typed "a->b")))
(check "a+b=c 的关系低于算术" (equal (typed "a+b=c") '(list (+ a b) = c))
       (format nil "~s" (typed "a+b=c")))
(check "关系左边仍是完整的加法" (equal (typed "a+b<=c") '(list (+ a b) leq c))
       (format nil "~s" (typed "a+b<=c")))
(check "直接键入 a∈b 得 in"
       (equal (typed "a∈b") '(list a in b))
       (format nil "~s" (typed "a∈b")))
(check "直接键入 a≈b 得 approx"
       (equal (typed "a≈b") '(list a approx b))
       (format nil "~s" (typed "a≈b")))
(check "直接键入 a⊆b 得 subseteq"
       (equal (typed "a⊆b") '(list a subseteq b))
       (format nil "~s" (typed "a⊆b")))
(check "ASCII 词关系 a in b"
       (equal (typed "a in b") '(list a in b))
       (format nil "~s" (typed "a in b")))

(check "花括号只分组 {a+b}^2"
       (equal (typed "{a+b}^2") '(sup (+ a b) 2))
       (format nil "~s" (typed "{a+b}^2")))
(check "花括号相邻排布 2{a+b}"
       (equal (typed "2{a+b}") '(list 2 (+ a b)))
       (format nil "~s" (typed "2{a+b}")))

(check "Unicode 角括号 ⟨x⟩"
       (equal (typed "⟨x⟩") '(fence :angle x))
       (format nil "~s" (typed "⟨x⟩")))
(check "Unicode 下取整 ⌊x⌋"
       (equal (typed "⌊x⌋") '(fence :floor x))
       (format nil "~s" (typed "⌊x⌋")))
(check "Unicode 上取整 ⌈x⌉"
       (equal (typed "⌈x⌉") '(fence :ceil x))
       (format nil "~s" (typed "⌈x⌉")))

(check "双竖线成范数 ||x||"
       (equal (typed "||x||") '(fence :double-bar x))
       (format nil "~s" (typed "||x||")))
(check "双竖线里是完整表达式 ||a+b||"
       (equal (typed "||a+b||") '(fence :double-bar (+ a b)))
       (format nil "~s" (typed "||a+b||")))

(check "竖线成绝对值 |x|"
       (equal (typed "|x|") '(fence :bar x))
       (format nil "~s" (typed "|x|")))
(check "绝对值里仍是完整表达式 |a+b|"
       (equal (typed "|a+b|") '(fence :bar (+ a b)))
       (format nil "~s" (typed "|a+b|")))

(check "angle 变角括号模板"
       (equal (typed "anglex") '(fence :angle x))
       (format nil "~s" (typed "anglex")))
(check "norm 变双竖线模板"
       (equal (typed "normx") '(fence :double-bar x))
       (format nil "~s" (typed "normx")))

(check "cancel 变删除线模板"
       (equal (typed "cancelx") '(cancel x))
       (format nil "~s" (typed "cancelx")))
(check "boxed 变方框模板"
       (equal (typed "boxedx") '(boxed x))
       (format nil "~s" (typed "boxedx")))
(check "overbrace 变上花括号模板"
       (equal (typed "overbracex") '(overbrace x))
       (format nil "~s" (typed "overbracex")))

(check "root 变带次数根模板"
       (equal (typed "root") '(sqrt (empty) (empty)))
       (format nil "~s" (typed "root")))
(check "root 后继续键入进被开方数"
       (equal (typed "rootx") '(sqrt x (empty)))
       (format nil "~s" (typed "rootx")))

(check "floor 变下取整模板"
       (equal (typed "floor") '(fence :floor (empty)))
       (format nil "~s" (typed "floor")))
(check "floor 后继续键入"
       (equal (typed "floorx") '(fence :floor x))
       (format nil "~s" (typed "floorx")))
(check "ceil 变上取整模板"
       (equal (typed "ceilx") '(fence :ceil x))
       (format nil "~s" (typed "ceilx")))

(check "text 变空文本模板" (equal (typed "text") '(text ""))
       (format nil "~s" (typed "text")))
(check "text 后继续键入进文本"
       (equal (typed "textabc") '(text "abc"))
       (format nil "~s" (typed "textabc")))
(check "upright 后继续键入进正体文本"
       (equal (typed "uprightabc") '(upright "abc"))
       (format nil "~s" (typed "uprightabc")))

(check "Unicode 负下标 x₋₁"
       (equal (typed "x₋₁") '(sub x -1))
       (format nil "~s" (typed "x₋₁")))
(check "Unicode 正下标 x₊₂"
       (equal (typed "x₊₂") '(sub x 2))
       (format nil "~s" (typed "x₊₂")))

(check "Unicode 下标字母 xₙ"
       (equal (typed "xₙ") '(sub x n))
       (format nil "~s" (typed "xₙ")))
(check "Unicode 下标字母 xᵢ"
       (equal (typed "xᵢ") '(sub x i))
       (format nil "~s" (typed "xᵢ")))

(check "Unicode 负上标 x⁻¹"
       (equal (typed "x⁻¹") '(sup x -1))
       (format nil "~s" (typed "x⁻¹")))
(check "Unicode 正上标 x⁺²"
       (equal (typed "x⁺²") '(sup x 2))
       (format nil "~s" (typed "x⁺²")))

(check "Unicode 上标字母 xⁿ"
       (equal (typed "xⁿ") '(sup x n))
       (format nil "~s" (typed "xⁿ")))
(check "Unicode 上标字母 xⁱ"
       (equal (typed "xⁱ") '(sup x i))
       (format nil "~s" (typed "xⁱ")))

(check "Unicode 上标数字 x²"
       (equal (typed "x²") '(sup x 2))
       (format nil "~s" (typed "x²")))
(check "Unicode 下标数字 x₁"
       (equal (typed "x₁") '(sub x 1))
       (format nil "~s" (typed "x₁")))
(check "Unicode 上下标与加法 x²+y"
       (equal (typed "x²+y") '(+ (sup x 2) y))
       (format nil "~s" (typed "x²+y")))

(check "度数 90° 成上标 degree"
       (equal (typed "90°") '(sup 90 degree))
       (format nil "~s" (typed "90°")))
(check "变量度数 x° 成上标 degree"
       (equal (typed "x°") '(sup x degree))
       (format nil "~s" (typed "x°")))

(check "撇号成上标 prime"
       (equal (typed "x'") '(sup x prime))
       (format nil "~s" (typed "x'")))
(check "Unicode prime 同上标"
       (equal (typed "x′") '(sup x prime))
       (format nil "~s" (typed "x′")))
(check "双撇号叠两个 prime"
       (equal (typed "x''") '(sup (sup x prime) prime))
       (format nil "~s" (typed "x''")))

(check "阶乘 5!" (equal (typed "5!") '(factorial 5))
       (format nil "~s" (typed "5!")))
(check "阶乘 n!" (equal (typed "n!") '(factorial n))
       (format nil "~s" (typed "n!")))
(check "带括号的阶乘 (n+1)!"
       (equal (typed "(n+1)!") '(factorial (fence :paren (+ n 1))))
       (format nil "~s" (typed "(n+1)!")))

(check "科学计数 1e3" (= (typed "1e3") 1000.0)
       (format nil "~s" (typed "1e3")))
(check "科学计数 1.5e-3" (= (typed "1.5e-3") 0.0015)
       (format nil "~s" (typed "1.5e-3")))
(check "科学计数相邻排布 2e2x"
       (equal (typed "2e2x") '(list 200.0 x))
       (format nil "~s" (typed "2e2x")))

(check "小数 3.14" (= (typed "3.14") 3.14)
       (format nil "~s" (typed "3.14")))
(check "小数相邻排布 3.14x"
       (equal (typed "3.14x") '(list 3.14 x))
       (format nil "~s" (typed "3.14x")))
(check "小数加法结构 1.5+2.5"
       (equal (typed "1.5+2.5") '(+ 1.5 2.5))
       (format nil "~s" (typed "1.5+2.5")))

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:big :sum (eikonal.math:empty) (eikonal.math:empty)) (eikonal.math:empty))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(3))
  (eikonal.math:formula-editor-type-character state #\_)
  (check "sum body 里 _ 跳下限"
         (equal (eikonal.math:formula-edit-state-path state) '(1)))
  (eikonal.math:formula-editor-type-character state #\2)
  (check "下限键入进下限槽"
         (equal (eikonal.math:formula-expression formula)
                '(big sum 2 (empty) (empty))))
  (eikonal.math:formula-editor-focus state formula '(3))
  (eikonal.math:formula-editor-type-character state #\^)
  (check "sum body 里 ^ 跳上限"
         (equal (eikonal.math:formula-edit-state-path state) '(2)))
  (eikonal.math:formula-editor-type-character state #\_)
  (check "上限里 _ 回下限"
         (equal (eikonal.math:formula-edit-state-path state) '(1)))
  (eikonal.math:formula-editor-type-character state #\^)
  (check "下限里 ^ 去上限"
         (equal (eikonal.math:formula-edit-state-path state) '(2))))

(check "一元负号 -x" (equal (typed "-x") '(- x))
       (format nil "~s" (typed "-x")))
(check "一元负号低于幂 -x^2"
       (equal (typed "-x^2") '(- (sup x 2)))
       (format nil "~s" (typed "-x^2")))
(check "一元负号后 / 仍是单字符原子"
       (equal (typed "-a/b") (list '- (list 'list 'a (punct "/") 'b)))
       (format nil "~s" (typed "-a/b")))
(check "减法仍是二元 - 2x-3"
       (equal (typed "2x-3") '(- (list 2 x) 3))
       (format nil "~s" (typed "2x-3")))

(check "词二元运算 a mod b"
       (equal (typed "a mod b") '(mod a b))
       (format nil "~s" (typed "a mod b")))
(check "词二元运算 a div b"
       (equal (typed "a div b") '(div a b))
       (format nil "~s" (typed "a div b")))

(check "相邻排布 2x" (equal (typed "2x") '(list 2 x))
       (format nil "~s" (typed "2x")))
(check "相邻排布 2(x+1)"
       (equal (typed "2(x+1)") '(list 2 (fence :paren (+ x 1))))
       (format nil "~s" (typed "2(x+1)")))
(check "相邻排布 a(b+c)"
       (equal (typed "a(b+c)") '(list a (fence :paren (+ b c))))
       (format nil "~s" (typed "a(b+c)")))
(check "f(x 是相邻排布，不生成乘法"
       (equal (typed "f(x") '(list f (fence :paren x)))
       (format nil "~s" (typed "f(x")))
(check "f(x) 关闭后仍是相邻排布"
       (equal (typed "f(x)") '(list f (fence :paren x)))
       (format nil "~s" (typed "f(x)")))
(check "空格分隔 a b 不变成乘法"
       (equal (typed "a b") '(list a b))
       (format nil "~s" (typed "a b")))
(check "多个空格仍是一个分隔"
       (equal (typed "a  b") '(list a b))
       (format nil "~s" (typed "a  b")))
(check "空格围绕 + 仍是加法"
       (equal (typed "a + b") '(+ a b))
       (format nil "~s" (typed "a + b")))
(check "空格分隔后接 +"
       (equal (typed "a b + c")
              '(+ (list a b) c))
       (format nil "~s" (typed "a b + c")))
(check "词运算符两侧空格不变成分隔"
       (equal (typed "a in b") '(list a in b))
       (format nil "~s" (typed "a in b")))
(check "空格后开括号也是分隔，不是乘法"
       (equal (typed "a (b)")
              '(list a (fence :paren b)))
       (format nil "~s" (typed "a (b)")))

;; 空格只是分隔符；空格之后的 Tab 才把分隔符变成有宽度的 SPACING。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (eikonal.math:ensure-formula-edit-state
               (eikonal.editor.api:make-view-state))))
  (eikonal.math:formula-editor-focus state formula nil)
  (loop for character across "a "
        do (eikonal.math:formula-editor-type-character state character))
  (check "空格之后的 Tab 插入有宽度的空格"
         (and (eikonal.math::formula-editor-confirm-space state)
              (progn
                (eikonal.math:formula-editor-type-character state #\b)
                (equal (eikonal.math:formula-expression formula)
                       '(list a (spacing :space) b))))
         (format nil "~s" (eikonal.math:formula-expression formula))))

(check "乘法仍高于加法" (equal (typed "a+b*c") '(+ a (* b c)))
       (format nil "~s" (typed "a+b*c")))

;;; ---------------------------------------------------------------------------
;;; 3. 原有的 / ^ _ 仍然工作（回归）
;;; ---------------------------------------------------------------------------

(check "a/b 直接输入成单字符 / 原子"
       (equal (typed "a/b") (list 'list 'a (punct "/") 'b))
       (format nil "~s" (typed "a/b")))
(check "x^2 仍是上标" (equal (typed "x^2") '(sup x 2))
       (format nil "~s" (typed "x^2")))
(check "x_1 仍是下标" (equal (typed "x_1") '(sub x 1))
       (format nil "~s" (typed "x_1")))
(check "不完整的 a+ 是带空槽的结构（MI1）"
       (equal (typed "a+") '(+ a (empty)))
       (format nil "~s" (typed "a+")))

;;; ---------------------------------------------------------------------------
;;; 3b. 模板：sqrt 得到根号并进入空槽
;;; ---------------------------------------------------------------------------

(check "sqrt 变根号模板" (equal (typed "sqrt") '(sqrt (empty)))
       (format nil "~s" (typed "sqrt")))
(check "sqrt 后继续键入进根号" (equal (typed "sqrtx") '(sqrt x))
       (format nil "~s" (typed "sqrtx")))
(check "frac 变分数模板" (equal (typed "frac") '(frac (empty) (empty)))
       (format nil "~s" (typed "frac")))
(check "frac 后继续键入进分子" (equal (typed "fraca") '(frac a (empty)))
       (format nil "~s" (typed "fraca")))
(check "abs 变绝对值" (equal (typed "abs") '(fence :bar (empty)))
       (format nil "~s" (typed "abs")))
(check "abs 后继续键入进内容" (equal (typed "absx") '(fence :bar x))
       (format nil "~s" (typed "absx")))
(check "matrix 变 2x2 模板"
       (equal (typed "matrix ")
              '(matrix (row (empty) (empty)) (row (empty) (empty))))
       (format nil "~s" (typed "matrix")))
(check "lim 变上下限模板"
       (equal (typed "lim ") '(lim (empty) (empty)))
       (format nil "~s" (typed "lim ")))
(check "lim 后继续键入进下限"
       (equal (typed "limx") '(lim x (empty)))
       (format nil "~s" (typed "limx")))
(check "mod 变二元函数模板"
       (equal (typed "mod ") '(mod (empty) (empty)))
       (format nil "~s" (typed "mod ")))
(check "mod 后继续键入进左参数"
       (equal (typed "moda") '(mod a (empty)))
       (format nil "~s" (typed "moda")))

(check "sin 变函数模板" (equal (typed "sin ") '(sin (empty)))
       (format nil "~s" (typed "sin ")))
(check "sin 后继续键入进参数" (equal (typed "sinx") '(sin x))
       (format nil "~s" (typed "sinx")))
(check "log 变函数模板" (equal (typed "log") '(log (empty)))
       (format nil "~s" (typed "log")))
(check "sinh 不会被 sin 抢先"
       (equal (typed "sinh ") '(sinh (empty)))
       (format nil "~s" (typed "sinh ")))
(check "sinh 后继续键入进参数"
       (equal (typed "sinhx") '(sinh x))
       (format nil "~s" (typed "sinhx")))
(check "liminf 不会被 lim 抢先"
       (equal (typed "liminf ") '(liminf (empty) (empty)))
       (format nil "~s" (typed "liminf ")))

(check "matrix3 变 3x3 矩阵"
       (equal (typed "matrix3")
              '(matrix (row (empty) (empty) (empty))
                       (row (empty) (empty) (empty))
                       (row (empty) (empty) (empty))))
       (format nil "~s" (typed "matrix3")))
(check "pmatrix3 变 3x3 括号矩阵"
       (equal (typed "pmatrix3")
              '(fence :paren
                      (matrix (row (empty) (empty) (empty))
                              (row (empty) (empty) (empty))
                              (row (empty) (empty) (empty)))))
       (format nil "~s" (typed "pmatrix3")))

(check "matrix 后继续键入进首个单元"
       (equal (typed "matrixx")
              '(matrix (row x (empty)) (row (empty) (empty))))
       (format nil "~s" (typed "matrixx")))
;; AT1.0：array / aligned 模板。表达式视图的 head 是 ARRAY（内部节点是
;; MATH-ARRAY，写回页面时才是 ARRAY-FORM）；单元格路径 (1+r c)。
(check "array 变 2x2 对齐阵列"
       (equal (typed "array ")
              '(array (:left :left)
                      (row (empty) (empty))
                      (row (empty) (empty))))
       (format nil "~s" (typed "array ")))
(check "array 后继续键入进首个单元"
       (equal (typed "arrayx")
              '(array (:left :left)
                      (row x (empty))
                      (row (empty) (empty))))
       (format nil "~s" (typed "arrayx")))
(check "aligned 变右-左两列对齐阵列"
       (equal (typed "aligned ")
              '(array (:right :left)
                      (row (empty) (empty))
                      (row (empty) (empty))))
       (format nil "~s" (typed "aligned ")))
(check "hat 暂时是普通标识符"
       (let ((value (typed "hat")))
         (and (symbolp value)
              (string-equal (symbol-name value) "HAT")))
       (format nil "~s" (typed "hat")))
(check "hatx 也按普通标识符输入"
       (let ((value (typed "hatx")))
         (and (symbolp value)
              (string-equal (symbol-name value) "HATX")))
       (format nil "~s" (typed "hatx")))
(check "binom 变二项式模板" (equal (typed "binom") '(binom (empty) (empty)))
       (format nil "~s" (typed "binom")))
(check "binom 后继续键入进上项" (equal (typed "binoma") '(binom a (empty)))
       (format nil "~s" (typed "binoma")))
(check "sum 变上下限模板"
       (equal (typed "sum") '(big sum (empty) (empty) (empty)))
       (format nil "~s" (typed "sum")))
(check "sum 后继续键入进正文"
       (equal (typed "sumx") '(big sum (empty) (empty) x))
       (format nil "~s" (typed "sumx")))
(check "pmatrix 变带括号矩阵"
       (equal (typed "pmatrix ")
              '(fence :paren (matrix (row (empty) (empty))
                                     (row (empty) (empty)))))
       (format nil "~s" (typed "pmatrix")))
(check "cases 变左花括号矩阵（右边是空定界符，不是第二个花括号）"
       (equal (typed "cases ")
              '(delim "lbrace" (matrix (row (empty) (empty))
                                       (row (empty) (empty)))
                      "."))
       (format nil "~s" (typed "cases")))

;;; ---------------------------------------------------------------------------
;;; 3c. 矩阵空槽按行优先顺序走
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:matrix (eikonal.math:row (eikonal.math:empty) (eikonal.math:empty)) (eikonal.math:row (eikonal.math:empty) (eikonal.math:empty)))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (check "矩阵第一个空槽 (0 0)"
         (equal (eikonal.math:formula-editor-next-empty-slot state) '(0 0)))
  (check "矩阵第二个空槽 (0 1)"
         (equal (eikonal.math:formula-editor-next-empty-slot state) '(0 1)))
  (check "矩阵第三个空槽 (1 0)"
         (equal (eikonal.math:formula-editor-next-empty-slot state) '(1 0)))
  (check "矩阵第四个空槽 (1 1)"
         (equal (eikonal.math:formula-editor-next-empty-slot state) '(1 1)))
  (check "矩阵空槽回头到 (0 0)"
         (equal (eikonal.math:formula-editor-next-empty-slot state) '(0 0))))

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:fence :paren (eikonal.math:matrix (eikonal.math:row (eikonal.math:empty) (eikonal.math:empty)) (eikonal.math:row (eikonal.math:empty) (eikonal.math:empty))))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(1 0 0))
  (check "带括号矩阵第二个空槽 (1 0 1)"
         (equal (eikonal.math:formula-editor-next-empty-slot state) '(1 0 1)))
  (check "带括号矩阵焦点留在矩阵里"
         (eikonal.math:formula-path-valid-p
          (eikonal.math:formula-expression formula)
          (eikonal.math:formula-edit-state-path state))))

;;; ---------------------------------------------------------------------------
;;; 3c1. AT1.1：数学阵列的行/列增删（直接驱动模型函数）
;;; ---------------------------------------------------------------------------

(defun array-state (expression path)
  "A fresh edit state on EXPRESSION with the focus at PATH."
  (let* ((formula (eikonal.math:make-math-formula expression))
         (state (fresh-state)))
    (eikonal.math:formula-editor-focus state formula path)
    (values formula state)))

(defun array-expression (state)
  (eikonal.math:formula-expression
   (eikonal.math:formula-edit-state-formula state)))

(let ((formula nil) (state nil))
  (multiple-value-setq (formula state)
    (array-state (eikonal.math:array-form (list :left :center) (eikonal.math:row (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:row (eikonal.math:var "c") (eikonal.math:var "d"))) '(1 0)))
  (eikonal.math::formula-array-insert-row-after state)
  (check "阵列：在第一行后插一行，旧行顺序不变、新行两格空槽"
         (equal (array-expression state)
                '(array (:left :center)
                        (row a b)
                        (row (empty) (empty))
                        (row c d)))
         (format nil "~s" (array-expression state)))
  (check "阵列：插行后旧第二行路径变 (3 0)"
         (eikonal.math:formula-path-valid-p
          (eikonal.math:formula-node (eikonal.math:formula-edit-state-formula
                                      state))
          '(3 0)))
  (check "阵列：插行后焦点落新行同一列 (2 0)"
         (equal (eikonal.math:formula-edit-state-path state) '(2 0))
         (format nil "~s" (eikonal.math:formula-edit-state-path state))))

(let ((formula nil) (state nil))
  (multiple-value-setq (formula state)
    (array-state (eikonal.math:array-form (list :left :center :right) (eikonal.math:row (eikonal.math:var "a") (eikonal.math:var "b") (eikonal.math:var "c")) (eikonal.math:row (eikonal.math:var "d") (eikonal.math:var "e") (eikonal.math:var "f")) (eikonal.math:row (eikonal.math:var "g") (eikonal.math:var "h") (eikonal.math:var "i")))
                 '(2 1)))
  (eikonal.math::formula-array-delete-row state)
  (check "阵列：删掉中间行后只余两行"
         (equal (array-expression state)
                '(array (:left :center :right)
                        (row a b c)
                        (row g h i)))
         (format nil "~s" (array-expression state)))
  (check "阵列：删行后原第三行路径 (3 0) 失效"
         (not (eikonal.math:formula-path-valid-p
               (eikonal.math:formula-node
                (eikonal.math:formula-edit-state-formula state))
               '(3 0))))
  (check "阵列：删行后焦点夹到最后一行"
         (equal (eikonal.math:formula-edit-state-path state) '(2 1))
         (format nil "~s" (eikonal.math:formula-edit-state-path state))))

(let ((formula nil) (state nil))
  (multiple-value-setq (formula state)
    (array-state (eikonal.math:array-form (list :left :center) (eikonal.math:row (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:row (eikonal.math:var "c") (eikonal.math:var "d"))) '(1 0)))
  (eikonal.math::formula-array-insert-column-after state)
  (check "阵列：插列后 :aligns 同步插 :center"
         (equal (array-expression state)
                '(array (:left :center :center)
                        (row a (empty) b)
                        (row c (empty) d)))
         (format nil "~s" (array-expression state)))
  (check "阵列：插列后焦点落新列 (1 1)"
         (equal (eikonal.math:formula-edit-state-path state) '(1 1))
         (format nil "~s" (eikonal.math:formula-edit-state-path state))))

(let ((formula nil) (state nil))
  (multiple-value-setq (formula state)
    (array-state (eikonal.math:array-form (list :left :center :right) (eikonal.math:row (eikonal.math:var "a") (eikonal.math:var "b") (eikonal.math:var "c")) (eikonal.math:row (eikonal.math:var "d") (eikonal.math:var "e") (eikonal.math:var "f")))
                 '(2 1)))
  (eikonal.math::formula-array-delete-column state)
  (check "阵列：删列后 :aligns 同步删除，行内少一格"
         (equal (array-expression state)
                '(array (:left :right)
                        (row a c)
                        (row d f)))
         (format nil "~s" (array-expression state)))
  (check "阵列：删列后焦点夹到剩余列 (2 1)"
         (equal (eikonal.math:formula-edit-state-path state) '(2 1))
         (format nil "~s" (eikonal.math:formula-edit-state-path state))))
(check "阵列行列命令都能被 M-x 找到"
       (every (lambda (name)
                (eikonal.editor.api:find-command-by-name
                 name 'eikonal.editor.api:global-table))
              '("formula-structure-insert-array-row-after"
                "formula-structure-delete-array-row"
                "formula-structure-insert-array-column-after"
                "formula-structure-delete-array-column")))


;;; ---------------------------------------------------------------------------
;;; 3e. 方向键：按版面位置在子式之间移动
;;; ---------------------------------------------------------------------------

(defun move-focus (expression start direction)
  (let* ((formula (eikonal.math:make-math-formula expression))
         (state (fresh-state)))
    (eikonal.math:formula-editor-focus state formula start)
    (values (eikonal.math:formula-editor-move state direction)
            (eikonal.math:formula-edit-state-path state))))

(multiple-value-bind (moved path) (move-focus (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b")) '(0) :down)
  (check "分式里 Down 从分子到分母" (and moved (equal path '(1)))
         (format nil "~s" path)))
(multiple-value-bind (moved path) (move-focus (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b")) '(1) :up)
  (check "分式里 Up 从分母到分子" (and moved (equal path '(0)))
         (format nil "~s" path)))
(multiple-value-bind (moved path)
    (move-focus (eikonal.math:application "cos" (eikonal.math:seq (eikonal.math:var "alpha") (eikonal.math:var "beta"))) '(0 0) :right)
  (check "cos alpha 右移一次就到 beta"
         (and moved (equal path '(0 1)))
         (format nil "path=~s" path)))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:seq (eikonal.math:var "a") #\= (eikonal.math:frac (eikonal.math:var "x") 2))))
       (state (fresh-state)))
  ;; 关系是平坦序列：`(= a (frac x 2))` 现在是 (LIST A = (FRAC X 2))，分式在第 2 格。
  (eikonal.math:formula-editor-focus state formula '(2 1))
  (check "分式分母 Right 先回到分式本身"
         (and (eikonal.math:formula-editor-move state :right)
              (equal (eikonal.math:formula-edit-state-path state) '(2)))
         (format nil "~s path=~s"
                 (eikonal.math:formula-edit-state-formula state)
                 (eikonal.math:formula-edit-state-path state)))
  (check "回到分式后再 Right 才离开公式"
         (and (null (eikonal.math:formula-editor-move state :right))
              (null (eikonal.math:formula-edit-state-formula state)))
         (format nil "~s" (eikonal.math:formula-edit-state-formula state))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "x") 2)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(1))
  (check "根分式的分母 Right 先回到根"
         (and (eikonal.math:formula-editor-move state :right)
              (null (eikonal.math:formula-edit-state-path state))
              (eikonal.math:formula-edit-state-formula state))
         (format nil "path=~s" (eikonal.math:formula-edit-state-path state)))
  (check "根分式再 Right 离开公式"
         (null (eikonal.math:formula-editor-move state :right))))

(multiple-value-bind (moved path) (move-focus (eikonal.math:sup (eikonal.math:var "x") 2) '(0) :up)
  (check "上标里 Up 从底到指数" (and moved (equal path '(1)))
         (format nil "~s" path)))
(multiple-value-bind (moved path) (move-focus (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) '(0) :right)
  (check "加法里 Right 到下一项" (and moved (equal path '(1)))
         (format nil "~s" path)))
(multiple-value-bind (moved path) (move-focus (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) '(1) :left)
  (check "加法里 Left 到上一项" (and moved (equal path '(0)))
         (format nil "~s" path)))
(multiple-value-bind (moved path) (move-focus
                                   (eikonal.math:matrix (eikonal.math:row (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:row (eikonal.math:var "c") (eikonal.math:var "d")))
                                   '(0 0) :right)
  (check "矩阵里 Right 到下一格" (and moved (equal path '(0 1)))
         (format nil "~s" path)))
(multiple-value-bind (moved path) (move-focus
                                   (eikonal.math:matrix (eikonal.math:row (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:row (eikonal.math:var "c") (eikonal.math:var "d")))
                                   '(0 0) :down)
  (check "矩阵里 Down 到下一行" (and moved (equal path '(1 0)))
         (format nil "~s" path)))

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:matrix (eikonal.math:row (eikonal.math:empty) (eikonal.math:empty)) (eikonal.math:row (eikonal.math:empty) (eikonal.math:empty)))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0 0))
  (eikonal.math:formula-editor-move state :right)
  (check "空槽矩阵里 Right 到 (0 1)"
         (equal (eikonal.math:formula-edit-state-path state) '(0 1)))
  (eikonal.math:formula-editor-focus state formula '(0 0))
  (eikonal.math:formula-editor-move state :down)
  (check "空槽矩阵里 Down 到 (1 0)"
         (equal (eikonal.math:formula-edit-state-path state) '(1 0))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:text "abc")))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (eikonal.math:formula-editor-move state :right)
  (eikonal.math:formula-editor-type-character state #\X)
  (eikonal.math:formula-editor-undo state)
  (check "undo 文本插入后 offset 回到编辑前"
         (and (equal (eikonal.math:formula-expression formula) '(text "abc"))
              (= 1 (eikonal.math:formula-edit-state-offset state)))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:text "abc")))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (eikonal.math:formula-editor-move state :right)
  (eikonal.math:formula-editor-type-character state #\X)
  (eikonal.math:formula-editor-type-character state #\Y)
  (check "连续文本插入只记一条 undo"
         (= (length (eikonal.math:formula-edit-state-undo-stack state)) 1))
  (eikonal.math:formula-editor-undo state)
  (check "undo 一次撤掉整段文本输入"
         (equal (eikonal.math:formula-expression formula) '(text "abc"))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:fence :bar (eikonal.math:var "x"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(1))
  (check "方向键跳过 fence 的 kind"
         (and (null (eikonal.math:formula-editor-move state :left))
              (null (eikonal.math:formula-edit-state-formula state)))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0))
  (check "左边没有内容时退出公式"
         (and (null (eikonal.math:formula-editor-move state :left))
              (null (eikonal.math:formula-edit-state-formula state)))))

;;; ---------------------------------------------------------------------------
;;; 3c2. 模板菜单：按名字插模板（命令走 minibuffer 补全）
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (check "模板菜单插入 binom"
         (eikonal.math:formula-editor-insert-template state "binom"))
  (check "模板菜单插到焦点并进第一格"
         (and (equal (eikonal.math:formula-expression formula)
                     '(binom (empty) (empty)))
              (equal (eikonal.math:formula-edit-state-path state) '(0)))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (check "未知模板不动公式"
         (and (null (eikonal.math:formula-editor-insert-template state "nonesuch"))
              (equal (eikonal.math:formula-expression formula) '(empty)))))

;;; ---------------------------------------------------------------------------
;;; 3f. 文本叶里的字符级光标：左右、键入、退格
;;; ---------------------------------------------------------------------------

;; 用户 2026-11-24：`cos alpha` 退格删掉 alpha 后还要能继续删掉 cos。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:application "cos" (eikonal.math:var "alpha"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0))
  (dotimes (index 6) (eikonal.math:formula-editor-backspace state))
  (check "cos alpha 连续退格最终回到空槽"
         (equal (eikonal.math:formula-expression formula) '(empty))
         (format nil "~s" (eikonal.math:formula-expression formula))))


;; MI3.5：空的首因子/中间因子也要能退格删掉，不能卡在 (LIST (EMPTY) V)。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:seq (eikonal.math:empty) (eikonal.math:var "v"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0))
  (eikonal.math:formula-editor-backspace state)
  (check "空的首因子退格后 LIST 折成剩余项"
         (equal (eikonal.math:formula-expression formula) 'v)
         (format nil "~s" (eikonal.math:formula-expression formula)))
  (eikonal.math:formula-editor-backspace state)
  (check "折成剩余项后继续退格回到空槽"
         (equal (eikonal.math:formula-expression formula) '(empty))
         (format nil "~s" (eikonal.math:formula-expression formula))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:text "abcd")))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (dotimes (index 4) (eikonal.math:formula-editor-move state :right))
  (eikonal.math:formula-editor-backspace state)
  (eikonal.math:formula-editor-backspace state)
  (check "连续退格只记一条 undo"
         (= (length (eikonal.math:formula-edit-state-undo-stack state)) 1))
  (eikonal.math:formula-editor-undo state)
  (check "undo 一次恢复整段退格"
         (equal (eikonal.math:formula-expression formula) '(text "abcd"))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:text "abc")))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (check "文本叶初始 offset 是 0"
         (zerop (eikonal.math:formula-edit-state-offset state)))
  (check "文本叶里 Right 走一个字符"
         (and (eikonal.math:formula-editor-move state :right)
              (= (eikonal.math:formula-edit-state-offset state) 1)))
  (eikonal.math:formula-editor-type-character state #\X)
  (check "在 offset 1 插入字符"
         (equal (eikonal.math:formula-expression formula) '(text "aXbc"))
         (format nil "~s" (eikonal.math:formula-expression formula)))
  (check "插入后 offset 前进"
         (= (eikonal.math:formula-edit-state-offset state) 2))
  (eikonal.math:formula-editor-backspace state)
  (check "退格删掉刚插入的字符"
         (equal (eikonal.math:formula-expression formula) '(text "abc")))
  (check "退格后 offset 后退"
         (= (eikonal.math:formula-edit-state-offset state) 1))
  (eikonal.math:formula-editor-move state :left)
  (check "文本叶里 Left 走一个字符"
         (zerop (eikonal.math:formula-edit-state-offset state)))
  (eikonal.math:formula-editor-type-character state #\z)
  (check "offset 0 在叶首插入而不是整格替换"
         (equal (eikonal.math:formula-expression formula) '(text "zabc"))
         (format nil "~s" (eikonal.math:formula-expression formula))))

;;; ---------------------------------------------------------------------------
;;; 3i. 结构选区：mark + 焦点形成范围
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:var "c"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0 0))
  (check "mark 记下当前内容格"
         (equal (eikonal.math:formula-editor-mark state) '(0 0)))
  (eikonal.math:formula-editor-move state :right)
  (check "选区覆盖 a 到 b"
         (equal (eikonal.math:formula-selection-paths state)
                '((0 0) (0 1))))
  (check "选区取值按顺序"
         (equal (mapcar #'eikonal.math:node->expression
                        (eikonal.math:formula-selection-values state))
                '(a b)))
  (check "copy 选区成 list 序列"
         (equal (eikonal.math:node->expression
                 (eikonal.math:formula-editor-copy state))
                '(list a b)))
  (eikonal.math:formula-editor-clear-mark state)
  (eikonal.math:formula-editor-focus state formula '(1))
  (eikonal.math:formula-editor-paste state)
  (check "paste 序列替换当前格"
         (equal (eikonal.math:formula-expression formula)
                '(frac (+ a b) (list a b)))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:var "c"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0 0))
  (eikonal.math:formula-editor-mark state)
  (eikonal.math:formula-editor-move state :right)
  (check "cut 选区把每格清成空槽"
         (progn
           (eikonal.math:formula-editor-cut state)
           (and (equal (eikonal.math:formula-expression formula)
                       '(frac (+ (empty) (empty)) c))
                (equal (eikonal.math:node->expression
                        (eikonal.math:formula-edit-state-clipboard state))
                       '(list a b))
                (null (eikonal.math:formula-edit-state-anchor state))))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0))
  (check "mark 只能落在内容格"
         (null (progn
                 (eikonal.math:formula-editor-focus state formula nil)
                 (eikonal.math:formula-editor-mark state)))))

(check "C-c C-@ 绑定结构选区"
       (string= "C-c C-@"
                (eikonal.editor.api:command-key-string
                 'eikonal.math:formula-mark-subexpression
                 (formula-key-table))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:var "c"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0 0))
  (eikonal.math:formula-editor-mark state)
  (eikonal.math:formula-editor-move state :right)
  (eikonal.math:formula-editor-type-character state #\x)
  (check "键入替换选区：第一格取值，其余清空"
         (equal (eikonal.math:formula-expression formula)
                '(frac (+ x (empty)) c)))
  (check "键入替换选区后锚点清掉"
         (null (eikonal.math:formula-edit-state-anchor state)))
  (eikonal.math:formula-editor-type-character state #\y)
  (check "替换后继续键入留在第一格（标识符 XY）"
         (equal (eikonal.math:formula-expression formula)
                '(frac (+ xy (empty)) c))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:var "c"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0 0))
  (eikonal.math:formula-editor-mark state)
  (eikonal.math:formula-editor-move state :right)
  (eikonal.math:formula-editor-backspace state)
  (check "退格删除选区"
         (and (equal (eikonal.math:formula-expression formula)
                     '(frac (+ (empty) (empty)) c))
              (null (eikonal.math:formula-edit-state-anchor state)))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:var "c"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0 1))
  (eikonal.math:formula-editor-copy state)
  (eikonal.math:formula-editor-focus state formula '(0 0))
  (eikonal.math:formula-editor-mark state)
  (eikonal.math:formula-editor-move state :right)
  (eikonal.math:formula-editor-paste state)
  (check "粘贴替换选区：第一格取剪贴板，其余清空"
         (equal (eikonal.math:formula-expression formula)
                '(frac (+ b (empty)) c))))

;;; ---------------------------------------------------------------------------
;;; 3i2. 选区端点是 compound：取共同父下的兄弟切片
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:times (eikonal.math:var "c") (eikonal.math:var "d")))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0))
  (check "compound 格可设选区锚点"
         (equal (eikonal.math:formula-editor-mark state) '(0)))
  (eikonal.math:formula-editor-focus state formula '(1))
  (check "compound 端点的选区是兄弟切片"
         (equal (eikonal.math:formula-selection-paths state)
                '((0) (1))))
  (check "compound 选区保留整棵子树"
         (equal (mapcar #'eikonal.math:node->expression
                        (eikonal.math:formula-selection-values state))
                '((+ a b) (* c d))))
  (check "copy compound 选区成 list 序列"
         (equal (eikonal.math:node->expression
                 (eikonal.math:formula-editor-copy state))
                '(list (+ a b) (* c d)))))

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:times (eikonal.math:var "c") (eikonal.math:var "d")))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0 0))
  (eikonal.math:formula-editor-mark state)
  (eikonal.math:formula-editor-focus state formula '(0 1))
  (eikonal.math:formula-editor-add-selection state)
  (eikonal.math:formula-editor-focus state formula '(1 0))
  (eikonal.math:formula-editor-mark state)
  (eikonal.math:formula-editor-focus state formula '(1 1))
  (check "附加选区合并两段"
         (equal (eikonal.math:formula-selection-paths state)
                '((0 0) (0 1) (1 0) (1 1))))
  (check "多段选区 copy 成 list"
         (equal (eikonal.math:node->expression
                 (eikonal.math:formula-editor-copy state))
                '(list a b c d)))
  (eikonal.math:formula-editor-cut state)
  (check "多段选区 cut 清空所有格"
         (and (equal (eikonal.math:formula-expression formula)
                     '(frac (+ (empty) (empty)) (* (empty) (empty))))
              (null (eikonal.math:formula-edit-state-extra-selections state)))))

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:times (eikonal.math:var "c") (eikonal.math:var "d")))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0 1))
  (check "select-parent 选中当前父节点的叶"
         (equal (eikonal.math:formula-editor-select-parent state)
                '((0 0) (0 1))))
  (check "select-parent 的选区覆盖 a 到 b"
         (equal (eikonal.math:formula-selection-paths state)
                '((0 0) (0 1))))
  (eikonal.math:formula-editor-focus state formula nil)
  (check "根上 select-parent 选整条公式"
         (equal (eikonal.math:formula-editor-select-parent state)
                '((0 0) (0 1) (1 0) (1 1)))))

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:times (eikonal.math:var "c") (eikonal.math:var "d")))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0 1))
  (eikonal.math:formula-editor-mark state)
  (eikonal.math:formula-editor-focus state formula '(1 0))
  (check "叶端点可跨父节点取叶范围"
         (equal (eikonal.math:formula-selection-paths state)
                '((0 1) (1 0))))
  (check "跨父叶选区保留各自子式"
         (equal (eikonal.math:node->expression
                 (eikonal.math:formula-editor-copy state))
                '(list b c))))

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:times (eikonal.math:var "c") (eikonal.math:var "d")))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0 0))
  (eikonal.math:formula-editor-mark state)
  (eikonal.math:formula-editor-focus state formula '(1))
  (check "跨层端点按共同父取整段"
         (equal (eikonal.math:formula-selection-paths state)
                '((0) (1)))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (handler-case
      (eikonal.math:formula-editor-replace state (eikonal.math:text 42))
    (error () nil))
  (check "提交失败不留下 undo 记录"
         (null (eikonal.math:formula-edit-state-undo-stack state)))
  (check "提交失败不动原公式"
         (equal (eikonal.math:formula-expression formula) '(frac a b)))
  (check "提交失败清掉 draft"
         (null (eikonal.math::formula-edit-state-draft state))))

;;; ---------------------------------------------------------------------------
;;; 3j. 出错恢复：清掉半途状态，不动公式
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0))
  (setf (eikonal.math:formula-edit-state-typing state) "ab"
        (eikonal.math:formula-edit-state-typing-path state) '(0)
        (eikonal.math:formula-edit-state-text-run state) t
        (eikonal.math:formula-edit-state-anchor state) '(0))
  (eikonal.math:formula-editor-recover state)
  (check "recover 清掉键入串"
         (string= (eikonal.math:formula-edit-state-typing state) ""))
  (check "recover 清掉键入路径"
         (null (eikonal.math:formula-edit-state-typing-path state)))
  (check "recover 清掉文本 run"
         (null (eikonal.math:formula-edit-state-text-run state)))
  (check "recover 清掉选区锚点"
         (null (eikonal.math:formula-edit-state-anchor state)))
  (check "recover 不动公式"
         (equal (eikonal.math:formula-expression formula) '(frac a b))))

;;; 出错恢复还要把“失效的焦点路径”收敛掉，否则下一次按键会反复报同一个错。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0))
  (setf (eikonal.math:formula-edit-state-path state) '(9))
  (eikonal.math:formula-editor-recover state)
  (check "recover 清掉失效的焦点路径"
         (null (eikonal.math:formula-edit-state-path state))))

;;; ---------------------------------------------------------------------------
;;; 3g. 不可解析的键入串：留在 pending，状态行看得见，recover 清掉
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (eikonal.math:formula-editor-type-character state #\a)
  (eikonal.math:formula-editor-type-character state #\.)
  (eikonal.math:formula-editor-type-character state #\.)
  (check "不可解析的点串留在 pending"
         (string= "a.." (eikonal.math::formula-edit-state-pending-text state)))
  (check "状态行提示包含 pending 串"
         (and (search "a.." (eikonal.math::formula-typing-hint state))
              t))
  (check "文档保留上一次成功解析的结构，不写半截文本"
         (equal (eikonal.math:formula-expression formula) 'a))
  (eikonal.math:formula-editor-recover state)
  (check "recover 清掉 pending 串"
         (string= "" (eikonal.math::formula-edit-state-pending-text state))))

;;; ---------------------------------------------------------------------------
;;; 3g2. D10：已写字符不丢（结构符号追加 / 标点内容化 / 、/ 与反斜杠收尾）
;;; ---------------------------------------------------------------------------

(check "a√x 保留左操作数"
       (equal (typed "a√x") '(list a (sqrt x)))
       (format nil "~s" (typed "a√x")))
(check "2√x 保留数字左操作数"
       (equal (typed "2√x") '(list 2 (sqrt x)))
       (format nil "~s" (typed "2√x")))
(check "x^2√y 保留幂项，根号成相邻因子"
       (equal (typed "x^2√y") '(list (sup x 2) (sqrt y)))
       (format nil "~s" (typed "x^2√y")))
(check "a∑x 保留左操作数，求和成相邻因子"
       (equal (typed "a∑x")
              '(list a (list (big sum (empty) (empty) x))))
       (format nil "~s" (typed "a∑x")))

(check "a,b 保留逗号与两侧"
       (equal (typed "a,b") (list 'list 'a (punct ",") 'b))
       (format nil "~s" (typed "a,b")))
(check "a, + 空格 保留逗号"
       (equal (typed "a, ") (list 'list 'a (punct ",")))
       (format nil "~s" (typed "a, ")))
(check "f(a,b) 参数不丢"
       (equal (typed "f(a,b)")
              (list 'list 'f (list 'fence :paren (list 'list 'a (punct ",") 'b))))
       (format nil "~s" (typed "f(a,b)")))
(check "1,000 保留数字与逗号（数字仍按原规则取值）"
       (equal (typed "1,000") (list 'list 1 (punct ",") 0))
       (format nil "~s" (typed "1,000")))

(check "a/(b+c) 的 b+c 仍是可编辑数学"
       (equal (typed "a/(b+c)")
              (list 'list 'a (punct "/")
                    (list 'fence :paren (list '+ 'b 'c))))
       (format nil "~s" (typed "a/(b+c)")))
(check "\alpha+1 的 +1 不进入 TEXT 叶"
       (equal (typed "\\alpha+1") '(+ (text "\\alpha") 1))
       (format nil "~s" (typed "\\alpha+1")))

;;; ---------------------------------------------------------------------------
;;; 3h. 点击文本叶定位字符；符号选择菜单
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "abc") (eikonal.math:var "b"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0) 1)
  (eikonal.math:formula-editor-type-character state #\x)
  (check "符号叶内部可按字符插入"
         (let ((value (eikonal.math:formula-expression formula)))
           (and (equal (first value) 'frac)
                (string= (symbol-name (second value)) "AXBC")))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac 123 (eikonal.math:var "b"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0) 1)
  (eikonal.math:formula-editor-type-character state #\9)
  (check "数字叶内部插入后仍是数字"
         (equal (eikonal.math:formula-expression formula) '(frac 1923 b))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "x") (eikonal.math:var "b"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0))
  (eikonal.math:formula-editor-move state :right)
  (check "单字母符号的 Right 仍按子式走，不多花一次字符移动"
         (not (equal (eikonal.math:formula-edit-state-path state) '(0)))))

(let* ((scale 2/65536)
       (formula (eikonal.math:make-math-formula
                 (eikonal.math:frac (eikonal.math:text "abcd") (eikonal.math:var "c")) :scale scale))
       (path '(0)))
  (multiple-value-bind (node sx baseline)
      (eikonal.math:formula-source-box (eikonal.math:formula-box formula) path)
    (declare (ignore baseline))
    (let ((x (* scale (+ sx (* 3/4 (eikonal.math:formula-box-width node))))))
      (check "点击文本叶 75% 处得到 offset 3"
             (= (eikonal.math::formula-text-offset-at-x formula path x) 3)))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (check "符号菜单插入 alpha"
         (eq (eikonal.math:formula-editor-insert-symbol state "alpha") 'alpha))
  (check "符号菜单插入后 offset 归零"
         (zerop (eikonal.math:formula-edit-state-offset state))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (check "符号菜单认大写 Gamma"
         (eq (eikonal.math:formula-editor-insert-symbol state "Gamma") :Gamma)))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (check "未知符号名不动公式"
         (and (null (eikonal.math:formula-editor-insert-symbol state "nonesuch"))
              (equal (eikonal.math:formula-expression formula) '(empty)))))

(check "C-c C-+ 绑定加入选区"
       (string= "C-c C-+"
                (eikonal.editor.api:command-key-string
                 'eikonal.math:formula-add-selection
                 (formula-key-table))))
(check "C-c C-A 绑定选中父节点"
       (string= "C-c C-A"
                (eikonal.editor.api:command-key-string
                 'eikonal.math:formula-select-parent
                 (formula-key-table))))
(check "C-c C-} 绑定模板调色板"
       (string= "C-c C-}"
                (eikonal.editor.api:command-key-string
                 'eikonal.math:formula-choose-template
                 (formula-key-table))))
(check "C-c C-| 绑定图形符号菜单"
       (string= "C-c C-|"
                (eikonal.editor.api:command-key-string
                 'eikonal.math:formula-choose-symbol
                 (formula-key-table))))
(check "C-c C-' 绑定符号菜单"
       (string= "C-c C-'"
                (eikonal.editor.api:command-key-string
                 'eikonal.math:formula-insert-symbol
                 (formula-key-table))))

;;; ---------------------------------------------------------------------------
;;; 3g. 结构剪贴板：copy / cut / paste 子式
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(1))
  (check "copy 返回并记住当前子式"
         (and (eikonal.math:node-equal
               (eikonal.math:formula-editor-copy state)
               (eikonal.math:var "b"))
              (eikonal.math:node-equal
               (eikonal.math:formula-edit-state-clipboard state)
               (eikonal.math:var "b"))))
  (check "copy 同时把公式放进 kill ring"
         (let ((objects (eikonal.editor.api:clipboard-current-inline-objects)))
           (and (typep (first objects) 'eikonal.math:formula)
                (equal (eikonal.math:formula-expression (first objects)) 'b))))
  (eikonal.math:formula-editor-focus state formula '(0))
  (check "paste 用剪贴板替换当前格"
         (and (eikonal.math:node-equal
               (eikonal.math:formula-editor-paste state)
               (eikonal.math:var "b"))
              (equal (eikonal.math:formula-expression formula)
                     '(frac b b)))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(1))
  (check "cut 返回子式并清成空槽"
         (and (eikonal.math:node-equal
               (eikonal.math:formula-editor-cut state)
               (eikonal.math:var "b"))
              (equal (eikonal.math:formula-expression formula)
                     '(frac a (empty)))
              (eikonal.math:node-equal
               (eikonal.math:formula-edit-state-clipboard state)
               (eikonal.math:var "b")))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0))
  (check "原地提交保持公式对象身份"
         (and (eq formula
                  (eikonal.math::formula-commit-object-edit
                   state (eikonal.math:formula-expression formula)
                   '(frac c b)))
              (equal (eikonal.math:formula-expression formula) '(frac c b)))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:text "abcd")))
       (box (eikonal.math:formula-box formula))
       (scale (eikonal.math::formula-effective-scale formula nil)))
  (multiple-value-bind (node sx)
      (eikonal.math::formula-source-box box nil)
    (let ((mid (* scale (+ sx (* 0.5 (eikonal.math:formula-box-width node))))))
      (check "像素位置映射成公式内部坐标"
             (equalp (eikonal.editor.api:inline-object-position-at formula mid 1)
                     #(0 2))
             (format nil "x=~s -> ~s" mid
                     (eikonal.editor.api:inline-object-position-at formula mid 1))))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:text "abcd") (eikonal.math:var "c"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0) 1)
  (eikonal.math:formula-editor-mark state)
  (eikonal.math:formula-editor-move state :right)
  (eikonal.math:formula-editor-move state :right)
  (check "Shift+右在文字叶里扩出字符范围"
         (and (= 1 (eikonal.math::formula-edit-state-anchor-offset state))
              (= 3 (eikonal.math:formula-edit-state-offset state))
              (string= "bc" (eikonal.math:formula-editor-copy state)))))

(let ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:text "abcd") (eikonal.math:var "c")))))
  (check "internal 字符范围直接裁剪成字符串"
         (string= "bc"
                  (eikonal.editor.api:inline-object-copy-object
                   formula #(1 0 1) #(1 0 3)))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:text "abcd") (eikonal.math:var "c"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0) 1)
  (eikonal.math:formula-editor-mark state)
  (eikonal.math:formula-editor-focus state formula '(0) 3)
  (check "文档 copy 的字符范围值是字符串"
         (string= "bc" (eikonal.math::formula-selection-copy-value state formula)))
  (check "同一叶内的字符范围 copy"
         (string= "bc" (eikonal.math:formula-editor-copy state)))
  (check "字符范围 copy 同时进 kill ring"
         (string= "bc" (eikonal.editor.api:clipboard-current-text)))
  (check "字符范围进入文本剪贴板"
         (typep (eikonal.math:formula-edit-state-clipboard state)
                'eikonal.math::formula-text-clipboard)))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:text "abcd") (eikonal.math:var "c"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0) 1)
  (eikonal.math:formula-editor-mark state)
  (eikonal.math:formula-editor-focus state formula '(0) 3)
  (check "字符范围 cut 返回子串"
         (string= "bc" (eikonal.math:formula-editor-cut state)))
  (check "字符范围 cut 同时进 kill ring"
         (string= "bc" (eikonal.editor.api:clipboard-current-text)))
  (check "字符范围 cut 后叶变短"
         (equal (eikonal.math:formula-expression formula) '(frac (text "ad") c))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:text "abcd") (eikonal.math:var "c"))))
       (state (fresh-state))
       (clip (eikonal.math::make-formula-text-clipboard :text "XY")))
  (setf (eikonal.math:formula-edit-state-clipboard state) clip)
  (eikonal.math:formula-editor-focus state formula '(0) 2)
  (check "文本剪贴板按字符偏移插入"
         (and (string= "XY" (eikonal.math:formula-editor-paste state))
              (equal (eikonal.math:formula-expression formula)
                     '(frac (text "abXYcd") c)))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0))
  (check "没有结构选区时不接管文档 copy"
         (null (eikonal.editor.api:inline-object-copy-object formula)))
  (eikonal.math:formula-editor-mark state)
  (eikonal.math:formula-editor-focus state formula '(1))
  (let ((copy (eikonal.math::formula-selection-copy-object state formula)))
    (check "文档 copy 拿到结构选区的新公式对象"
           (and (typep copy 'eikonal.math:formula)
                (not (eq copy formula))
                (equal (eikonal.math:formula-expression copy) '(list a b)))
           (format nil "copy=~s expr=~s" copy
                   (and copy (eikonal.math:formula-expression copy))))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (fresh-state))
       (eikonal.base::*kill-ring* '()))
  (eikonal.editor.api:clipboard-push-text "a+b")
  (eikonal.math:formula-editor-focus state formula '(0))
  (check "kill ring 里的文本可按数学语言解析粘贴"
         (let ((value (eikonal.math:formula-editor-paste state)))
           (and (equal value '(+ a b))
                (equal (eikonal.math:formula-expression formula)
                       '(frac (+ a b) b))))
         (format nil "value=~s expr=~s text=~s"
                 (eikonal.math:formula-editor-paste state)
                 (eikonal.math:formula-expression formula)
                 (eikonal.editor.api:clipboard-current-text))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (fresh-state))
       (eikonal.base::*kill-ring* '()))
  (eikonal.math:formula-editor-focus state formula '(0))
  (multiple-value-bind (value reason) (eikonal.math:formula-editor-paste state)
    (check "空剪贴板 + 空 kill ring：paste 不动公式，返回 :empty"
           (and (null value) (eq reason :empty)
                (equal (eikonal.math:formula-expression formula) '(frac a b)))
           (format nil "value=~s reason=~s" value reason))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (fresh-state))
       (eikonal.base::*kill-ring* '()))
  (eikonal.editor.api:clipboard-push-text "a..")
  (eikonal.math:formula-editor-focus state formula '(0))
  (multiple-value-bind (value reason) (eikonal.math:formula-editor-paste state)
    (check "kill ring 文本不可解析时返回 :unparsed 且不改公式"
           (and (null value) (eq reason :unparsed)
                (equal (eikonal.math:formula-expression formula) '(frac a b)))
           (format nil "value=~s reason=~s" value reason))))

(let* ((formula-a (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state-a (fresh-state))
       (formula-b (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "c") (eikonal.math:var "d"))))
       (state-b (fresh-state)))
  (eikonal.math:formula-editor-focus state-a formula-a '(1))
  (eikonal.math:formula-editor-copy state-a)
  (eikonal.math:formula-editor-focus state-b formula-b '(1))
  (eikonal.math:formula-editor-paste state-b)
  (check "剪贴板可跨 view 粘贴"
         (equal (eikonal.math:formula-expression formula-b) '(frac c b))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (fresh-state))
       )
  (eikonal.math:formula-editor-focus state formula '(1))
  (check "view 剪贴板为空时从 kill ring 粘贴公式"
         (and (eikonal.math:node-equal
               (eikonal.math:formula-editor-paste state)
               (eikonal.math:var "b"))
              (equal (eikonal.math:formula-expression formula) '(frac a b)))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(1))
  (eikonal.math:formula-editor-copy state)
  (eikonal.math:formula-editor-focus state formula nil)
  (eikonal.math:formula-editor-paste state)
  (check "根上 paste 换整条公式"
         (equal (eikonal.math:formula-expression formula) 'b)))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(1))
  (eikonal.math:formula-editor-copy state)
  (check "剪贴板是每 view 独立的"
         (let ((other (fresh-state)))
           (eikonal.math:formula-editor-focus other formula '(0))
           (null (eikonal.math:formula-edit-state-clipboard other)))))

;;; ---------------------------------------------------------------------------
;;; 3d. 符号补全：前缀 -> 候选；重复按循环
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (eikonal.math:formula-editor-type-character state #\a)
  (eikonal.math:formula-editor-type-character state #\l)
  (check "键入前缀时给出候选提示"
         (let ((hint (eikonal.math:formula-completion-hint state)))
           (and (stringp hint)
                (search "alpha" hint))))
  (check "单字符前缀不提示"
         (progn
           (eikonal.math:formula-editor-focus state formula nil)
           (eikonal.math:formula-editor-type-character state #\a)
           (null (eikonal.math:formula-completion-hint state)))))
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (eikonal.math:formula-editor-type-character state #\s)
  (eikonal.math:formula-editor-type-character state #\q)
  (check "模板前缀也提示"
         (let ((hint (eikonal.math:formula-completion-hint state)))
           (and (stringp hint)
                (search "sqrt" hint)))))

(defun type-into (state string)
  (loop for character across string
        do (eikonal.math:formula-editor-type-character state character))
  (eikonal.math:formula-expression
   (eikonal.math:formula-edit-state-formula state)))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (type-into state "inf")
  (multiple-value-bind (name count)
      (eikonal.math:formula-editor-complete-symbol state)
    (check "inf 补全成 infty" (string= name "infty"))
    (check "infty 只有一个候选" (= count 1))
    (check "补全后表达式是符号 infty"
           (eq (eikonal.math:formula-expression
                (eikonal.math:formula-edit-state-formula state))
               'infty))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (type-into state "gam")
  (multiple-value-bind (first-name count)
      (eikonal.math:formula-editor-complete-symbol state)
    (declare (ignore first-name))
    (check "gam 至少有 gamma/Gamma 两个候选" (>= count 2))
    (let ((first (eikonal.math:formula-expression
                  (eikonal.math:formula-edit-state-formula state))))
      (eikonal.math:formula-editor-complete-symbol state)
      (check "再按一次换成另一个候选"
             (not (equal first
                         (eikonal.math:formula-expression
                          (eikonal.math:formula-edit-state-formula state))))))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (type-into state "xyz")
  (check "xyz 没有候选"
         (null (eikonal.math:formula-editor-complete-symbol state)))
  (check "没有候选时公式不变（标识符 XYZ）"
         (equal (eikonal.math:formula-expression formula) 'xyz)))

;;; ---------------------------------------------------------------------------
;;; 3e. Tab 变体：a -> alpha，重复 Tab 循环，Shift-Tab 反向
;;; ---------------------------------------------------------------------------

;; 用户 2026-11-24：大写 I / S 接 Tab 分别是积分号和求和号。
(dolist (spec '(("I" "int" (big int (empty) (empty) (empty)))
                ("S" "sum" (big sum (empty) (empty) (empty)))))
  (destructuring-bind (letter name expected) spec
    (let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
           (state (fresh-state)))
      (eikonal.math:formula-editor-focus state formula nil)
      (type-into state letter)
      (multiple-value-bind (installed count index)
          (eikonal.math:formula-editor-complete-variant state)
        (declare (ignore index))
        (check (format nil "~a + Tab 得到 ~a" letter name)
               (and (string= installed name) (= count 1))
               (format nil "~s ~s" installed count))
        (check (format nil "~a + Tab 后是 big 模板" letter)
               (equal (eikonal.math:formula-expression formula) expected)
               (format nil "~s" (eikonal.math:formula-expression formula)))))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (type-into state "a")
  (multiple-value-bind (name count index candidates)
      (eikonal.math:formula-editor-complete-variant state)
    (declare (ignore candidates))
    (check "a + Tab 得到 alpha"
           (and (string= name "alpha") (= count 1) (= index 1))
           (format nil "~s ~s ~s" name count index))
    (check "a + Tab 后表达式是 alpha 符号"
           (eq (eikonal.math:formula-expression
                (eikonal.math:formula-edit-state-formula state))
               'alpha)
           (format nil "~s"
                   (eikonal.math:formula-expression
                    (eikonal.math:formula-edit-state-formula state)))))
  (multiple-value-bind (name count index)
      (eikonal.math:formula-editor-complete-variant state)
    (declare (ignore index))
    (check "只有一个变体时再 Tab 仍是 alpha"
           (and (string= name "alpha") (= count 1))
           (format nil "~s ~s" name count))))

(let* ((formula (eikonal.math:make-math-formula 'a))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (multiple-value-bind (name count)
      (eikonal.math:formula-editor-complete-variant state)
    (declare (ignore count))
    (check "已有的单字母 a 上按 Tab 也展开"
           (and (string= name "alpha")
                (eq (eikonal.math:formula-expression
                     (eikonal.math:formula-edit-state-formula state))
                    'alpha))
           (format nil "~s ~s" name
                   (eikonal.math:formula-expression
                    (eikonal.math:formula-edit-state-formula state))))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (type-into state "A")
  (multiple-value-bind (name count)
      (eikonal.math:formula-editor-complete-variant state)
    (declare (ignore count))
    (check "A + Tab 得到大写 Alpha"
           (string= name "Alpha")
           (format nil "~s" name))
    (check "A + Tab 保留大写（keyword）"
           (eq (eikonal.math:formula-expression
                (eikonal.math:formula-edit-state-formula state))
               :alpha)
           (format nil "~s"
                   (eikonal.math:formula-expression
                    (eikonal.math:formula-edit-state-formula state))))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (type-into state "e")
  (multiple-value-bind (first count)
      (eikonal.math:formula-editor-complete-variant state)
    (check "e + Tab 先得 varepsilon" (string= first "varepsilon"))
    (check "e 的变体不止一个" (> count 1)))
  (multiple-value-bind (second count)
      (eikonal.math:formula-editor-complete-variant state)
    (check "再 Tab 沿变体表前进" (string= second "mathe")
           (format nil "~s" second))
    (check "e 的变体计数不因循环改变" (= count 4)
           (format nil "~s" count))
    (multiple-value-bind (back)
        (eikonal.math:formula-editor-complete-variant state :previous t)
      (check "Shift-Tab 反向回到 varepsilon"
             (string= back "varepsilon")
             (format nil "~s" back)))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (type-into state "p")
  (multiple-value-bind (first count)
      (eikonal.math:formula-editor-complete-variant state)
    (check "p + Tab 得到 pi" (string= first "pi"))
    (check "pi/mathpi 同字形只算一个，p 还有 varpi" (= count 2)
           (format nil "~s" count))
    (multiple-value-bind (second)
        (eikonal.math:formula-editor-complete-variant state)
      (check "p 的第二个变体是 varpi"
             (string= second "varpi")
             (format nil "~s" second)))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (type-into state "2")
  (check "数字没有 Tab 变体"
         (null (eikonal.math:formula-editor-complete-variant state))))

;; 用户 2026-11-24：a Tab 得到 alpha 后再输入 x，不能把 alpha 覆盖掉。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (type-into state "a")
  (eikonal.math:formula-editor-complete-variant state)
  (type-into state "x")
  (check "alpha 后输入 x 成为相邻因子"
         (equal (eikonal.math:formula-expression
                 (eikonal.math:formula-edit-state-formula state))
                '(list alpha x))
         (format nil "~s"
                 (eikonal.math:formula-expression
                  (eikonal.math:formula-edit-state-formula state))))
  (check "相邻因子后焦点在 x 上"
         (equal (eikonal.math:formula-edit-state-path state) '(1))
         (format nil "~s" (eikonal.math:formula-edit-state-path state))))

;;; ---------------------------------------------------------------------------
;;; 3f. 乘号变体：* + Tab -> times，继续 Tab 走 ast/cdot/star
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (type-into state "a*")
  (multiple-value-bind (name count index candidates)
      (eikonal.math::formula-editor-cycle-operator-variant state)
    (declare (ignore candidates))
    (check "* + Tab 得到 times"
           (and (string= name "times") (= count 5) (= index 2))
           (format nil "~s ~s ~s" name count index))
    (check "乘号变体保留左右操作数和焦点"
           (and (equal (eikonal.math:formula-expression
                        (eikonal.math:formula-edit-state-formula state))
                       '(times a (empty)))
                (equal (eikonal.math:formula-edit-state-path state) '(1)))
           (format nil "~s path=~s"
                   (eikonal.math:formula-expression
                    (eikonal.math:formula-edit-state-formula state))
                   (eikonal.math:formula-edit-state-path state))))
  (multiple-value-bind (name count)
      (eikonal.math::formula-editor-cycle-operator-variant state)
    (check "再 Tab 得到 ast" (string= name "ast")
           (format nil "~s ~s" name count))
    (check "ast 仍是同一个二项式"
           (equal (eikonal.math:formula-expression
                   (eikonal.math:formula-edit-state-formula state))
                  '(ast a (empty)))))
  (multiple-value-bind (name)
      (eikonal.math::formula-editor-cycle-operator-variant state :previous t)
    (check "Shift-Tab 从 ast 回到 times"
           (and (string= name "times")
                (equal (eikonal.math:formula-expression
                        (eikonal.math:formula-edit-state-formula state))
                       '(times a (empty))))
           (format nil "~s" name))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:times (eikonal.math:var "a") (eikonal.math:empty))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(1))
  (multiple-value-bind (name)
      (eikonal.math::formula-editor-cycle-operator-variant state :previous t)
    (check "Shift-Tab 从 * 反向到 star"
           (and (string= name "star")
                (equal (eikonal.math:formula-expression
                        (eikonal.math:formula-edit-state-formula state))
                       '(star a (empty))))
           (format nil "~s" name))))

;;; ---------------------------------------------------------------------------
;;; 4. 空槽：深度优先、到尾回头、Shift-Tab 反向
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:empty) (eikonal.math:empty))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (check "第一个空槽是 (0)"
         (equal (eikonal.math:formula-editor-next-empty-slot state) '(0)))
  (check "第二个空槽是 (1)"
         (equal (eikonal.math:formula-editor-next-empty-slot state) '(1)))
  (check "到尾回头到 (0)"
         (equal (eikonal.math:formula-editor-next-empty-slot state) '(0)))
  (check "Shift-Tab 从 (0) 回到 (1)"
         (equal (eikonal.math:formula-editor-previous-empty-slot state) '(1)))
  (check "焦点确实移到 (1)"
         (equal (eikonal.math:formula-edit-state-path state) '(1))))

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:frac (eikonal.math:plus (eikonal.math:empty) (eikonal.math:var "b")) (eikonal.math:empty))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (check "嵌套空槽先到 (0 0)"
         (equal (eikonal.math:formula-editor-next-empty-slot state) '(0 0)))
  (check "再到外层 (1)"
         (equal (eikonal.math:formula-editor-next-empty-slot state) '(1))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (check "没有空槽时不动"
         (null (eikonal.math:formula-editor-next-empty-slot state))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (check "只有一个根空槽时不重复聚焦"
         (null (eikonal.math:formula-editor-next-empty-slot state))))

;;; ---------------------------------------------------------------------------
;;; 5. 空槽里直接键入；退出清掉焦点
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:empty) (eikonal.math:empty))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(1))
  (eikonal.math:formula-editor-type-character state #\x)
  (check "键入替换焦点空槽"
         (equal (eikonal.math:formula-expression formula) '(frac (empty) x))
         (format nil "~s" (eikonal.math:formula-expression formula))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:empty) (eikonal.math:empty))))
       (view-state (eikonal.editor.api:make-view-state))
       (state (eikonal.math:ensure-formula-edit-state view-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (check "退出前有活动公式"
         (eq (eikonal.math:formula-edit-state-formula state) formula))
  (check "退出返回 t" (eikonal.math:formula-editor-exit state :view-state view-state))
  (check "退出后不再有活动公式"
         (null (eikonal.math:formula-edit-state-formula state)))
  (check "退出后路径清空"
         (null (eikonal.math:formula-edit-state-path state))))

(check "公式实现了 api:inline-object-move"
       (not (null (find-method #'eikonal.editor.api:inline-object-move '()
                               (list (find-class 'eikonal.math:formula)
                                     (find-class t))
                               nil))))

;; 用户 2026-11-23：输入括号后方向键在公式里循环，出不去。空槽没有源盒时，
;; 旧的空间移动会把“第一个内容叶”当成所有方向的目标；当前已经在这个叶子上，
;; 于是 focus 回同一个 path、返回 T，永远不 deactivate。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:fence :paren (eikonal.math:empty))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(1))
  (check "空槽里按 Down 不再吞键"
         (null (eikonal.math:formula-editor-move state :down)))
  (check "空槽里按 Down 后公式退出"
         (null (eikonal.math:formula-edit-state-formula state))))

(dolist (direction '(:left :right :up :down))
  (let* ((formula (eikonal.math:make-math-formula (eikonal.math:fence :paren (eikonal.math:empty))))
         (state (fresh-state)))
    (eikonal.math:formula-editor-focus state formula '(1))
    ;; 2026-12-17 起组格格位把 fence 本身和根也当可停格：Right 先到父/根格，
    ;; 下一次才退出。断言的是“不会无限 focus 同一格”，不再要求一步退出。
    (check (format nil "空槽里按 ~a 不会无限 focus 同一格" direction)
           (let ((before (eikonal.math:formula-edit-state-path state)))
             (let ((moved (eikonal.math:formula-editor-move state direction)))
               (or (null moved)
                   (not (equal before
                               (eikonal.math:formula-edit-state-path state)))))))))

;; 用户 2026-11-23：`(* f (fence :paren x))` 里括号内容没有源盒，光标进不去、
;; 看起来卡在括号里。noad 路径必须传到 fence 的 CONTENT（第二参数），不是
;; 整个 fence。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:times (eikonal.math:var "f") (eikonal.math:fence :paren (eikonal.math:var "x")))))
       (state (fresh-state)))
  (check "fence 内容 (1 1) 有源盒中心"
         (not (null (multiple-value-bind (x y)
                        (eikonal.math::formula-source-box-center formula '(1 1))
                      (and x y)))))
  (check "fence 内容 (1 1) 有光标几何"
         (not (null (multiple-value-bind (x top bottom)
                        (eikonal.math::formula-caret-local-box formula '(1 1) 0)
                      (and x top bottom)))))
  (eikonal.math:formula-editor-focus state formula nil)
  (check "从 * 公式根 Left 进最后一格"
         (progn (eikonal.math:formula-editor-move state :left)
                (equal (eikonal.math:formula-edit-state-path state) '(1 1))))
  (check "fence 内容 Right 回到 fence 组格"
         (progn (eikonal.math:formula-editor-move state :right)
                (equal (eikonal.math:formula-edit-state-path state) '(1))))
  (check "fence 组格再 Right 会退出而不是循环"
         (progn (eikonal.math:formula-editor-move state :right)
                (null (eikonal.math:formula-edit-state-formula state)))))

;; 根光标在公式右沿：打完 `)` 后焦点回到根，再按 Right 应离开公式，不能又进括号。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:fence :paren (eikonal.math:var "x"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (check "括号公式根 Right 离开公式"
         (null (eikonal.math:formula-editor-move state :right)))
  (check "括号公式根 Right 后焦点清掉"
         (null (eikonal.math:formula-edit-state-formula state))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:fence :paren (eikonal.math:var "x"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (check "括号公式根 Left 进入内容格"
         (progn (eikonal.math:formula-editor-move state :left)
                (equal (eikonal.math:formula-edit-state-path state) '(1)))))

;; 用户实际键入 `(x)` 后焦点回到根；Right 必须离开公式，而不是再次进入括号。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (loop for character across "(x)"
        do (eikonal.math:formula-editor-type-character state character))
  (check "键入 (x) 得到关闭的 fence"
         (equal (eikonal.math:formula-expression
                 (eikonal.math:formula-edit-state-formula state))
                '(fence :paren x)))
  (check "键入 (x) 后焦点在根"
         (null (eikonal.math:formula-edit-state-path state)))
  (check "键入 (x) 后 Right 离开公式"
         (null (eikonal.math:formula-editor-move state :right)))
  (check "键入 (x) 后 Right 清掉焦点"
         (null (eikonal.math:formula-edit-state-formula state))))

;; 嵌套括号：`(* f (fence :paren x))` 里在内容 x 上按 `)` 后焦点落在 fence 格
;; `(1)`（右括号），再按 Right 必须离开公式，不能又跳回 `(1 1)`。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:times (eikonal.math:var "f") (eikonal.math:fence :paren (eikonal.math:var "x")))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(1 1))
  (eikonal.math:formula-editor-type-character state #\))
  (check "嵌套 fence 关闭后焦点在 fence 格"
         (equal (eikonal.math:formula-edit-state-path state) '(1)))
  (check "嵌套 fence 格再 Right 离开公式"
         (null (eikonal.math:formula-editor-move state :right)))
  (check "嵌套 fence Right 后焦点清掉"
         (null (eikonal.math:formula-edit-state-formula state))))

;; 关闭内层 fence 后停在 fence 格 (0 1)；按 Left 应回到它自己的内容 (0 1 1)，
;; 不能因为没有源盒就跳到同一条公式的最后一个叶 (1 1)。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:times (eikonal.math:times (eikonal.math:var "f") (eikonal.math:fence :paren (eikonal.math:var "x"))) (eikonal.math:fence :paren (eikonal.math:var "x")))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0 1))
  (check "内层 fence 格 Left 回到自己的内容"
         (progn (eikonal.math:formula-editor-move state :left)
                (equal (eikonal.math:formula-edit-state-path state)
                       '(0 1 1)))))
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:times (eikonal.math:times (eikonal.math:var "f") (eikonal.math:fence :paren (eikonal.math:var "x"))) (eikonal.math:fence :paren (eikonal.math:var "x"))))))
  (multiple-value-bind (x y)
      (eikonal.math::formula-caret-position formula '(0 1))
    (declare (ignore y))
    (check "内层 fence 的 fallback 按父盒而不是整条公式定位"
           (and (> x 0) (< x 0.7))
           (format nil "x=~s" x))))

;; 用户 2026-11-22：公式里打字时光标要跟着走。原子格、正在打的结构格把光标放在格的
;; 右沿（放在左沿就是「不动、还盖住第一个字」）；只是导航进结构格才放左沿。
(check "原子格的光标在格的右沿"
       (= 100 (eikonal.math::formula-caret-cell-x 'f nil 0 100))
       (format nil "~s" (eikonal.math::formula-caret-cell-x 'f nil 0 100)))
(check "结构格的光标在格的右沿（跟着内容往右长）"
       (= 100 (eikonal.math::formula-caret-cell-x '(* a b) nil 0 100))
       (format nil "~s" (eikonal.math::formula-caret-cell-x '(* a b) nil 0 100)))
(check "根焦点光标在公式右沿"
       (= 1.0 (nth-value
               0
               (eikonal.math::formula-caret-position
                (eikonal.math:make-math-formula (eikonal.math:fence :paren (eikonal.math:var "x"))) nil))))
(check "空槽的光标在格左沿（「在这里打」）"
       (= 0 (eikonal.math::formula-caret-cell-x (eikonal.math:empty) nil 0 100)))
(check "文本叶按 offset 插值"
       (= 50 (eikonal.math::formula-caret-cell-x 'x "abcd" 2 100)))
(check "符号叶 offset 0 默认在整格右沿（刚打完词）"
       (= 100 (eikonal.math::formula-caret-cell-x
               'x "abcd" 0 100 :symbol nil)))
(check "符号叶显式落到词首时 offset 0 在左沿"
       (= 0 (eikonal.math::formula-caret-cell-x
             'x "abcd" 0 100 :symbol t)))
(check "符号叶中间 offset 按字符插值"
       (= 25 (eikonal.math::formula-caret-cell-x
              'x "abcd" 1 100 :symbol nil)))

;; 用户 2026-12-06：光标在下标 G_12 里右移会「往回退一下」。数字叶是多格字符，
;; 从左边进来要停在**词首**；以前进格用默认 offset 0，而 offset 0 在符号/数字叶
;; 上画在词尾右沿，于是第一下右键走到 offset 1（半个字宽）反而是左移。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:sub #\G 12)
                                                :scale 1))
       (state (fresh-state))
       (paths (eikonal.math::formula-content-leaf-paths
               (eikonal.math::formula-node formula))))
  (flet ((caret-x ()
           (eikonal.math::formula-caret-local-box
            formula (eikonal.math::formula-edit-state-path state)
            (eikonal.math::formula-edit-state-offset state) nil
            (eikonal.math::formula-edit-state-atom-caret-start-p state))))
    (eikonal.math:formula-editor-focus state formula (first paths))
    (let ((xs (list (caret-x))))
      (dotimes (i 3)
        (eikonal.math:formula-editor-move state :right)
        (push (caret-x) xs))
      (setf xs (reverse xs))
      (check "G_12 下标里右移不回头"
             (every (lambda (a b) (<= a b)) xs (rest xs))
             (format nil "x=~s" xs)))
    ;; 反方向：从右边进来也要停在词尾，再往左能一个字一个字走回词首。
    (eikonal.math:formula-editor-focus state formula (first (last paths)))
    (let ((xs (list (caret-x))))
      (dotimes (i 3)
        (eikonal.math:formula-editor-move state :left)
        (push (caret-x) xs))
      (setf xs (reverse xs))
      (check "G_12 下标里左移一个字一个字走"
             (every (lambda (a b) (>= a b)) xs (rest xs))
             (format nil "x=~s" xs)))))

;; 用户 2026-12-06：表格的行不是左右键走过去的。最右列再按右要**离开这个 array**
;; （到它后面那一格），换行用下键；最左列按左同理往回离开。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:array-form
                  '(:left :left)
                  (eikonal.math:row (eikonal.math:var "a") (eikonal.math:var "b"))
                  (eikonal.math:row (eikonal.math:var "c") (eikonal.math:var "d")))
                 :scale 1))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(1 0))
  (eikonal.math:formula-editor-move state :right)
  (check "表格第一行右移到最右列"
         (equal (eikonal.math:formula-edit-state-path state) '(1 1))
         (format nil "path=~s" (eikonal.math:formula-edit-state-path state)))
  (check "表格最右列再按右离开 array，不落到下一行"
         (not (eikonal.math:formula-editor-move state :right))
         (format nil "path=~s" (eikonal.math:formula-edit-state-path state)))
  (eikonal.math:formula-editor-focus state formula '(1 1))
  (eikonal.math:formula-editor-move state :down)
  (check "表格换行用下键（保持列）"
         (equal (eikonal.math:formula-edit-state-path state) '(2 1))
         (format nil "path=~s" (eikonal.math:formula-edit-state-path state)))
  (eikonal.math:formula-editor-focus state formula '(2 0))
  (check "表格最左列再按左离开 array，不落到上一行"
         (not (eikonal.math:formula-editor-move state :left))
         (format nil "path=~s" (eikonal.math:formula-edit-state-path state))))

;; 嵌套：从内层表格的最右列出来先停在**这一格自己的末尾**（内层 array 上，光标贴
;; 右沿，还留在外层同一个格里），再按一次才到外层同一行的下一格（用户 2026-12-06：
;; 以前直接跳到下一格的 `=`）。
(let* ((inner (eikonal.math:array-form
               '(:left :left)
               (eikonal.math:row (eikonal.math:var "a") (eikonal.math:var "b"))
               (eikonal.math:row (eikonal.math:var "c") (eikonal.math:var "d"))))
       (formula (eikonal.math:make-math-formula
                 (eikonal.math:array-form
                  '(:left :left :left)
                  (eikonal.math:row (eikonal.math:var "o") inner (eikonal.math:var "q"))
                  (eikonal.math:row (eikonal.math:var "p") (eikonal.math:var "r")
                                    (eikonal.math:var "s")))
                 :scale 1))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(1 1 1 1))
  (eikonal.math:formula-editor-move state :right)
  (check "内层表格最右列右移先停在这一格末尾（array 上）"
         (equal (eikonal.math:formula-edit-state-path state) '(1 1))
         (format nil "path=~s" (eikonal.math:formula-edit-state-path state)))
  (eikonal.math:formula-editor-move state :right)
  (check "出格后落到外层同一行的下一格"
         (equal (eikonal.math:formula-edit-state-path state) '(1 2))
         (format nil "path=~s" (eikonal.math:formula-edit-state-path state))))

;; 内层表格正好是外层这一行的最后一格：再往右是离开公式，不是掉进外层下一行
;; （几何兜底以前会把光标塞到右下方那一格）。
(let* ((inner (eikonal.math:array-form
               '(:left :left)
               (eikonal.math:row (eikonal.math:var "a") (eikonal.math:var "b"))
               (eikonal.math:row (eikonal.math:var "c") (eikonal.math:var "d"))))
       (formula (eikonal.math:make-math-formula
                 (eikonal.math:array-form
                  '(:left :left)
                  (eikonal.math:row (eikonal.math:var "o") inner)
                  (eikonal.math:row (eikonal.math:var "p") (eikonal.math:var "q")))
                 :scale 1))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(1 1 1 1))
  (eikonal.math:formula-editor-move state :right)
  (check "内层表格在行尾时右移先停在内层 array 上"
         (equal (eikonal.math:formula-edit-state-path state) '(1 1))
         (format nil "path=~s" (eikonal.math:formula-edit-state-path state)))
  (check "再往右离开公式，不穿到外层下一行"
         (not (eikonal.math:formula-editor-move state :right))
         (format nil "path=~s" (eikonal.math:formula-edit-state-path state))))

;; (6) 的形状：外层 array 里有一格是 cases 表。右移离开 cases 停在格末，再按右进
;; 等号格要落在等号**左边**（用户 2026-12-06：以前落在等号右边，像一步跨过了它）。
;; 等号用 `#\=`（MATH-SYMBOL，没有文字），这一格正是 offset 说不清左右、靠
;; AT-START-P 决定落点的情况。
(let* ((brace (eikonal.math:array-form
               '(:left :left)
               (eikonal.math:row #\a #\b)
               (eikonal.math:row #\c #\d)))
       (formula (eikonal.math:make-math-formula
                 (eikonal.math:array-form
                  '(:right :center :center :center :left)
                  (eikonal.math:row (eikonal.math:sub #\G 12) #\= brace #\= (eikonal.math:var "z")))
                 :scale 1))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(1 2 1 1))
  (eikonal.math:formula-editor-move state :right)
  (check "离开 cases 停在格末（cases 这个 array 上）"
         (equal (eikonal.math:formula-edit-state-path state) '(1 2))
         (format nil "path=~s" (eikonal.math:formula-edit-state-path state)))
  (eikonal.math:formula-editor-move state :right)
  (check "再按右进等号格"
         (equal (eikonal.math:formula-edit-state-path state) '(1 3))
         (format nil "path=~s" (eikonal.math:formula-edit-state-path state)))
  (let ((x (nth-value 0 (eikonal.math::formula-caret-local-box
                         formula '(1 3) 0 nil
                         (eikonal.math::formula-edit-state-atom-caret-start-p state))))
        (left (nth-value 0 (eikonal.math::formula-caret-local-box
                            formula '(1 3) 0 nil t)))
        (right (nth-value 0 (eikonal.math::formula-caret-local-box
                             formula '(1 3) 0 nil nil))))
    (check "进等号格的光标贴等号左边"
           (and (= x left) (< left right))
           (format nil "x=~s 左沿=~s 右沿=~s" x left right)))
  (eikonal.math:formula-editor-move state :right)
  (check "等号格再按右走到等号右边（两个落点，不卡在原地）"
         (and (equal (eikonal.math:formula-edit-state-path state) '(1 3))
              (not (eikonal.math::formula-edit-state-atom-caret-start-p state)))
         (format nil "path=~s" (eikonal.math:formula-edit-state-path state)))
  (eikonal.math:formula-editor-move state :right)
  (check "再按右离开等号格往后走"
         (equal (eikonal.math:formula-edit-state-path state) '(1 4))
         (format nil "path=~s" (eikonal.math:formula-edit-state-path state))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "b") (eikonal.math:var "ffsax")) :scale 1))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(1) 0)
  (check "点击符号词首时 flag 为真"
         (eikonal.math::formula-edit-state-atom-caret-start-p state))
    (multiple-value-bind (left-x left-top left-bottom)
        (eikonal.math::formula-caret-local-box
         formula '(1) 0 nil
         (eikonal.math::formula-edit-state-atom-caret-start-p state))
      (declare (ignore left-top left-bottom))
    (eikonal.math:formula-editor-focus state formula '(1) 2)
    (check "点击符号词首后 flag 清掉"
           (not (eikonal.math::formula-edit-state-atom-caret-start-p state)))
    (multiple-value-bind (middle-x middle-top middle-bottom)
        (eikonal.math::formula-caret-local-box formula '(1) 2)
      (declare (ignore middle-top middle-bottom))
      (check "符号词首光标在中间 offset 左边"
             (< left-x middle-x)
             (format nil "left=~s middle=~s" left-x middle-x)))))

;; 用户 2026-11-23：实际画出来的光标要在公式盒内，且分子/分母不能上下颠倒。
;; 旧代码把整条公式的宽度加到 fence 内容格上，光标落到公式右边界之外被裁掉
;; （「有时候都看不到光标」）；纵向又把 TeX 的上坐标当成了向下坐标。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:fence :paren (eikonal.math:plus (eikonal.math:var "x") 1))
                                                :scale 1))
       (width (eikonal.math::formula-box-width
               (eikonal.math:formula-box formula))))
  (multiple-value-bind (x top bottom)
      (eikonal.math::formula-caret-local-box formula '(1) 0)
    (check "fence 内容格的光标在公式盒内"
           (and (numberp x) (< 0 x) (< x width))
           (format nil "x=~s width=~s" x width))
    (check "fence 内容格的光标有高度"
           (and (< top bottom) (plusp (- bottom top)))
           (format nil "top=~s bottom=~s" top bottom))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:fence :paren (eikonal.math:var "x")) :scale 1))
       (width (eikonal.math::formula-box-width
               (eikonal.math:formula-box formula))))
  (multiple-value-bind (x top bottom)
      (eikonal.math::formula-caret-local-box formula nil 0)
    (declare (ignore top bottom))
    (check "根格的光标不越出公式右边界"
           (<= x width)
           (format nil "x=~s width=~s" x width))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:empty) (eikonal.math:var "b")) :scale 1)))
  (multiple-value-bind (num-x num-top num-bottom)
      (eikonal.math::formula-caret-local-box formula '(0) 0)
    (declare (ignore num-x))
    (multiple-value-bind (den-x den-top den-bottom)
        (eikonal.math::formula-caret-local-box formula '(1) 0)
      (declare (ignore den-x))
      (check "分数分子光标在分母光标上方"
             (and (< num-top num-bottom)
                  (< den-top den-bottom)
                  (< num-bottom den-top))
             (format nil "分子 ~s..~s，分母 ~s..~s"
                     num-top num-bottom den-top den-bottom)))))

;; 用户 2026-11-23：公式编辑状态属于 view，但「焦点在不在公式上」还要看文档光标。
;; 光标移到正文后，公式必须停止画结构光标；否则正文方块光标和公式内部光标
;; 会同时出现，公式还会继续抢命令表。
(let* ((view (eikonal.editor.api:make-view-state))
       (state (eikonal.math:ensure-formula-edit-state view))
       (formula (eikonal.math:make-math-formula (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")))))
  (eikonal.math:formula-editor-focus state formula '(0))
  ;; 无 document 的审计状态不会从公式节点反推出下标；补上后显式同步一次，
  ;; 等价于真实 surface 里 focus 之后自动发生的那一步。
  (setf (eikonal.math:formula-edit-state-node-index state) 7)
  (setf (eikonal.editor.api:view-state-caret view)
        (eikonal.editor.api:make-document-position 7 0))
  (eikonal.math::formula-edit-state-sync-view-caret state)
  (check "公式焦点把 path+offset 写进 document caret 的 internal"
         (equalp (eikonal.editor.api:document-position-internal
                  (eikonal.editor.api:view-state-caret view))
                 #(1 0 0))
         (format nil "~s"
                 (eikonal.editor.api:document-position-internal
                  (eikonal.editor.api:view-state-caret view))))
  ;; 反方向：文档（或另一个命令）改了 caret 的 internal，refresh 应把公式状态收敛
  ;; 到同一个位置，而不是让两个坐标继续分叉。
  (setf (eikonal.math:formula-edit-state-path state) nil)
  (setf (eikonal.editor.api:view-state-caret view)
        (eikonal.editor.api:make-document-position 7 0 #(1 0 0)))
  (check "读 path 时直接采用 document internal"
         (equal (eikonal.math:formula-edit-state-path state) '(0))
         (format nil "~s" (eikonal.math:formula-edit-state-path state)))
  (eikonal.math:formula-edit-state-refresh state)
  (check "refresh 从 document internal 还原公式 path"
         (equal (eikonal.math:formula-edit-state-path state) '(0))
         (format nil "~s" (eikonal.math:formula-edit-state-path state)))
  (check "光标在公式节点上时公式焦点可见"
         (eikonal.math:formula-editor-visible-p state formula))
  (check "光标在公式节点上时焦点判定为真"
         (eikonal.math::formula-edit-state-caret-on-formula-p state))
  (setf (eikonal.editor.api:view-state-caret view)
        (eikonal.editor.api:make-document-position 8 0))
  (check "光标移到正文后公式焦点不可见"
         (not (eikonal.math:formula-editor-visible-p state formula)))
  (check "光标移到正文后焦点判定为假"
         (not (eikonal.math::formula-edit-state-caret-on-formula-p state))))

;; 块内公式：没有顶层 node-index，但 document 路径仍必须是唯一位置。
(let* ((view (eikonal.editor.api:make-view-state))
       (state (eikonal.math:ensure-formula-edit-state view))
       (formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (document (eikonal.editor.api:make-simple-document
                  :nodes (list (eikonal.editor.api:make-block
                                :quote
                                (list (eikonal.editor.api:make-inline-object formula)))))))
  (let ((eikonal.math::*formula-edit-document* document))
    (eikonal.math:formula-editor-focus state formula '(0))
    (check "块内公式得到完整 document 路径"
           (equalp (eikonal.math:formula-edit-state-node-path state) #(0 0))
           (format nil "~s" (eikonal.math:formula-edit-state-node-path state)))
    (check "块内公式没有顶层 node-index"
           (null (eikonal.math:formula-edit-state-node-index state)))
    (check "块内公式的光标是带 internal 的路径位置"
           (let ((caret (eikonal.editor.api:view-state-caret view)))
             (and (equalp (eikonal.editor.api:document-position-path caret) #(0 0))
                  (equalp (eikonal.editor.api:document-position-internal caret)
                          #(1 0 0))))
           (format nil "~s" (eikonal.editor.api:view-state-caret view)))
    (eikonal.math:formula-edit-state-refresh state)
    (check "块内公式的 path 能从 document internal 读回"
           (equal (eikonal.math:formula-edit-state-path state) '(0)))
    (setf (eikonal.editor.api:view-state-caret view)
          (eikonal.editor.api:make-document-position 1 0))
    (check "块内公式光标离开后焦点判定为假"
           (not (eikonal.math::formula-edit-state-caret-on-formula-p state)))))

;; 用户 2026-11-22：聚焦的公式自己画一条窄光标，surface 不再在它上面叠一个方块光标
;; （那个方块正好盖住公式第一个字，看起来像「光标不跟着移动、盖住字符」）。
(check "公式实现了 api:inline-object-caret-p"
       (not (null (find-method #'eikonal.editor.api:inline-object-caret-p '()
                               (list (find-class 'eikonal.math:formula)
                                     (find-class t))
                               nil))))

;; 用户 2026-11-22：方向键落到公式上要「进入」这块行内数学区域。
(check "公式实现了 api:inline-object-enter"
       (not (null (find-method #'eikonal.editor.api:inline-object-enter '()
                               (list (find-class 'eikonal.math:formula)
                                     (find-class t))
                               nil))))

;; 空公式是一块看得见的「小区域」：根上的 (EMPTY) 撑到 1.2em × 0.7em，
;; 不再是 0.5em 宽、没有字形的缝（用户 2026-11-22：「按下 c-m 应该在行内开一个小区域」）。
(check "空公式的盒撑到可编辑区域的大小"
       (let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
              (box (eikonal.math:formula-box formula)))
         (and (>= (eikonal.math::formula-box-width box)
                  eikonal.math::+empty-formula-width+)
              (>= (eikonal.math::formula-box-height box)
                  eikonal.math::+empty-formula-height+)))
       (format nil "~s x ~s"
               (eikonal.math::formula-box-width
                (eikonal.math:formula-box (eikonal.math:make-math-formula (eikonal.math:empty))))
               (eikonal.math::formula-box-height
                (eikonal.math:formula-box (eikonal.math:make-math-formula (eikonal.math:empty))))))

(dolist (pair '(("C-c C-a" . eikonal.math:formula-copy-subexpression)
                ("C-c C-x" . eikonal.math:formula-cut-subexpression)
                ("C-c C-v" . eikonal.math:formula-paste-subexpression)))
  (check (format nil "~a 绑定 ~a" (car pair) (cdr pair))
         (string= (car pair)
                  (eikonal.editor.api:command-key-string
                   (cdr pair) (formula-key-table)))))

(check "C-c C-; 绑定模板菜单"
       (string= "C-c C-;"
                (eikonal.editor.api:command-key-string
                 'eikonal.math:formula-insert-template
                 (formula-key-table))))
(check "M-f 绑定分数"
       (member '((#\f :meta))
               (eikonal.editor.base:command-key-sequences
                'eikonal.math:formula-fraction
                (formula-key-table))
               :test #'equal))
(check "M-s 绑定平方根"
       (member '((#\s :meta))
               (eikonal.editor.base:command-key-sequences
                'eikonal.math:formula-square-root
                (formula-key-table))
               :test #'equal))
(check "M-n 绑定取反"
       (member '((#\n :meta))
               (eikonal.editor.base:command-key-sequences
                'eikonal.math:formula-negate
                (formula-key-table))
               :test #'equal))
(check "M-a 绑定上脚本"
       (member '((#\a :meta))
               (eikonal.editor.base:command-key-sequences
                'eikonal.math:formula-above
                (formula-key-table))
               :test #'equal))
(check "M-b 绑定下脚本"
       (member '((#\b :meta))
               (eikonal.editor.base:command-key-sequences
                'eikonal.math:formula-below
                (formula-key-table))
               :test #'equal))
(check "M-t 绑定表格"
       (member '((#\t :meta))
               (eikonal.editor.base:command-key-sequences
                'eikonal.math::formula-table
                (formula-key-table))
               :test #'equal))

(check "M-w 在公式里绑定结构 copy"
       (member '((#\w :meta))
               (eikonal.editor.base:command-key-sequences
                'eikonal.math:formula-copy-subexpression
                (formula-key-table))
               :test #'equal))
(check "C-y 在公式里绑定结构 paste"
       (member '((#\y :control))
               (eikonal.editor.base:command-key-sequences
                'eikonal.math:formula-paste-subexpression
                (formula-key-table))
               :test #'equal))

(check "C-w 在公式里绑定结构 cut"
       (member '((#\w :control))
               (eikonal.editor.base:command-key-sequences
                'eikonal.math:formula-cut-subexpression
                (formula-key-table))
               :test #'equal))

(check "C-c C-\\ 绑定符号补全"
       (string= "C-c C-\\"
                (eikonal.editor.api:command-key-string
                 'eikonal.math:formula-complete-symbol
                 (formula-key-table))))

;;; ---------------------------------------------------------------------------
;;; 命令表作用域：公式焦点给 math 表；没有公式焦点就不覆盖；Math 键不泄漏到 global
;;; ---------------------------------------------------------------------------

(let* ((buffer (eikonal.base:make-empty-text-buffer))
       (formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (session (eikonal.editor.api:make-document-session
                 buffer :mode (eikonal.editor.api:find-mode "formula-key-audit-mode")
                 :backend :buffer))
       (view (eikonal.editor.api:session-view-state session))
       (state (eikonal.math:ensure-formula-edit-state view)))
  ;; The override resolves the formula through THIS session's document; the
  ;; test formula therefore has to be in it (a focused state alone is not a
  ;; document object).
  (eikonal.editor.api:session-edit
   session :insert-object :nodes (list (eikonal.editor.api:make-inline-object formula)))
  (eikonal.math:formula-editor-focus state formula nil)
  ;; 真正的插入命令会把文档光标放到公式节点上；这里直接 session-edit，补上这一步。
  (setf (eikonal.editor.api:view-state-caret view)
        (eikonal.editor.api:make-document-position 0 0))
  (check "公式焦点让 session 覆盖到 math 命令表"
         (eq (eikonal.editor.api:session-command-table-override session)
             (formula-key-table)))
  (setf (eikonal.editor.api:view-state-caret view)
        (eikonal.editor.api:make-document-position 1 0))
  (check "光标离开公式后 session 不再覆盖到 math 表"
         (null (eikonal.editor.api:session-command-table-override session)))
  (setf (eikonal.editor.api:view-state-caret view)
        (eikonal.editor.api:make-document-position 0 0))
  (check "math 表能解析空槽跳转"
         (not (null (eikonal.editor.api:command-key-string
                     'eikonal.math:formula-next-empty-slot
                     (formula-key-table)))))
  (check "空槽跳转没有泄漏到 global-table"
         (null (eikonal.editor.api:command-key-string
                'eikonal.math:formula-next-empty-slot
                'eikonal.editor.api:global-table)))
  (check "math 表继承文档编辑键"
         (let ((insert-command
                 (eikonal.clim:find-command-from-command-line-name
                  "Insert character in document"
                  (eikonal.editor.api:document-editor-command-table)
                  :errorp nil)))
           (not (null (eikonal.editor.api:command-key-string
                       insert-command (formula-key-table))))))
  ;; 结构提交会替换公式节点并把文档光标放回节点上；这一步也必须保留 internal，
  ;; 否则提交一次结构（括号、分式、上标）就把统一位置丢回“节点 + 0”。
  (eikonal.math:formula-editor-focus state formula '(0))
  (eikonal.math:formula-commit-edit
   state (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))
   :session session
   :after (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a")
                                                (eikonal.math:var "c"))
                             (eikonal.math:var "b")))
  (check "结构提交保留 document caret 的 internal"
         (equalp (eikonal.editor.api:document-position-internal
                  (eikonal.editor.api:view-state-caret view))
                 #(1 0 0))
         (format nil "~s"
                 (eikonal.editor.api:document-position-internal
                  (eikonal.editor.api:view-state-caret view))))
  (check "结构提交事务的 redo 光标也带 internal"
         (let* ((transaction (eikonal.document:document-top-undo-transaction
                              (eikonal.editor.api:session-document session)))
                (caret (and transaction
                            (eikonal.document:document-transaction-caret-after
                             transaction))))
           (and caret
                (equalp (eikonal.editor.api:document-position-internal caret)
                        #(1 0 0))))
         (format nil "~s"
                 (let ((transaction
                         (eikonal.document:document-top-undo-transaction
                          (eikonal.editor.api:session-document session))))
                   (and transaction
                        (eikonal.document:document-transaction-caret-after
                         transaction)))))
  (eikonal.editor.api:session-undo session)
  (eikonal.editor.api:session-redo session)
  (eikonal.math:formula-edit-state-refresh state)
  (check "结构提交 redo 后光标仍是公式内部位置"
         (equalp (eikonal.editor.api:document-position-internal
                  (eikonal.editor.api:view-state-caret view))
                 #(1 0 0))
         (format nil "~s" (eikonal.editor.api:view-state-caret view)))
  (eikonal.math:formula-editor-deactivate state)
  (check "退出公式后不再覆盖命令表"
         (null (eikonal.editor.api:session-command-table-override session))))

;;; 公式表继承的 M-left 是文档块结构前缀项；必须直接覆盖成窗口焦点命令，否则数学
;;; 模式里按 M-left 报「光标不在结构块里」（用户 2026-11-24）。
(let ((found nil)
      (focus-left (or (find-symbol "COM-WINDOW-FOCUS-LEFT" "EIKONAL.EDITOR.CHAT")
                      (find-symbol "COM-WINDOW-FOCUS-LEFT" "EIKONAL.EDITOR.SURFACE")
                      (find-symbol "COM-WINDOW-FOCUS-LEFT" "EIKONAL.EDITOR.BASE"))))
  (eikonal.clim:map-over-command-table-keystrokes
   (lambda (name keystroke item)
     (declare (ignore name))
     (when (equal keystroke '(:left :meta))
       (let ((value (eikonal.clim:command-menu-item-value item)))
         (setf found (if (consp value) (first value) value)))))
   (eikonal.math::formula-editor-command-table)
   :inherited nil)
  (check "公式表 M-left 是窗口焦点命令"
         (and focus-left (eq found focus-left))
         (format nil "~s" found)))
;; C-a/C-e 由继承的 document surface 命令处理；命令内部先问公式对象
;; (INLINE-OBJECT-LINE-EDGE)，所以公式焦点的 C-a/C-e 仍落在公式里。
(let ((line-start (find-symbol "COM-DOCUMENT-SURFACE-LINE-START"
                               "EIKONAL.EDITOR.SURFACE"))
      (line-end (find-symbol "COM-DOCUMENT-SURFACE-LINE-END"
                             "EIKONAL.EDITOR.SURFACE")))
  (check "公式表 C-a 继承到文档行首命令"
         (and line-start
              (string= "C-a"
                       (eikonal.editor.api:command-key-string
                        line-start (eikonal.math::formula-editor-command-table)))))
  (check "公式表 C-e 继承到文档行尾命令"
         (and line-end
              (string= "C-e"
                       (eikonal.editor.api:command-key-string
                        line-end (eikonal.math::formula-editor-command-table)))))
  (check "公式表 Home 继承到文档行首命令"
         (and line-start
              (member '((:home))
                      (eikonal.editor.base:command-key-sequences
                       line-start (eikonal.math::formula-editor-command-table))
                      :test #'equal)))
  (check "公式表 End 继承到文档行尾命令"
         (and line-end
              (member '((:end))
                      (eikonal.editor.base:command-key-sequences
                       line-end (eikonal.math::formula-editor-command-table))
                      :test #'equal))))
;;; 公式键入只记 object-edit，不走 SESSION-EDIT；命令事务的 owner 必须在开事务时
;;; 就写上，否则 C-_ 的 SESSION-UNDO 会因为 owner=NIL 拒绝撤销。
(let* ((buffer (eikonal.base:make-empty-text-buffer))
       (formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (session (eikonal.editor.api:make-document-session
                 buffer :mode (eikonal.editor.api:find-mode "formula-key-audit-mode")
                 :backend :buffer))
       (view (eikonal.editor.api:session-view-state session))
       (document (eikonal.editor.api:session-document session))
       (state (eikonal.math:ensure-formula-edit-state view)))
  (eikonal.editor.api:session-edit
   session :insert-object :nodes (list (eikonal.editor.api:make-inline-object formula)))
  (setf (eikonal.editor.api:view-state-caret view)
        (eikonal.editor.api:make-document-position 0 0))
  (let ((eikonal.math::*formula-edit-document* document))
    (eikonal.math:formula-editor-focus state formula '(0))
    (eikonal.document:call-with-document-command-transaction
     document
     (lambda ()
       (eikonal.math:formula-editor-type-character state #\x))
     :owner session :commit-on-error t)
    (let ((top (eikonal.document:document-top-undo-transaction document)))
      (check "公式键入的事务 owner 是当前 session"
             (eq (eikonal.document:document-transaction-owner top) session)
             (format nil "~s" (and top (eikonal.document:document-transaction-owner top)))))
    (check "公式键入可被 session 撤销"
           (and (eikonal.editor.api:session-undo session)
                (equal (eikonal.math:formula-expression formula)
                       '(frac a b)))
           (format nil "~s" (eikonal.math:formula-expression formula)))))

;;; 空公式的根格再按一次 Backspace/Delete：没有可删的内容，就删公式对象本身。
(let* ((buffer (eikonal.base:make-empty-text-buffer))
       (formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (session (eikonal.editor.api:make-document-session
                 buffer :mode (eikonal.editor.api:find-mode "formula-key-audit-mode")
                 :backend :buffer))
       (view (eikonal.editor.api:session-view-state session))
       (document (eikonal.editor.api:session-document session))
       (state (eikonal.math:ensure-formula-edit-state view)))
  (eikonal.editor.api:session-edit
   session :insert-object :nodes (list (eikonal.editor.api:make-inline-object formula)))
  (let ((eikonal.math::*formula-edit-document* document))
    (eikonal.math:formula-editor-focus state formula nil)
    (setf (eikonal.editor.api:view-state-caret view)
          (eikonal.editor.api:make-document-position 0 0))
    (check "空公式再删除会删掉公式对象"
           (and (eikonal.math::formula-editor-delete-formula state :session session)
                (zerop (eikonal.document:document-node-count document)))
           (format nil "nodes=~d"
                   (eikonal.document:document-node-count document)))
    (check "删掉空公式后编辑状态退出"
           (null (eikonal.math:formula-edit-state-formula state))
           (format nil "~s" (eikonal.math:formula-edit-state-formula state)))
    (eikonal.editor.api:session-undo session)
    (check "撤销恢复空公式节点"
           (= 1 (eikonal.document:document-node-count document))
           (format nil "nodes=~d"
                   (eikonal.document:document-node-count document)))))

;;; 多字符数字/标识符必须能逐字符走满 0..length；旧代码在 offset 1 / length-1
;;; 就停住，`123` 从左边进不去、右边也到不了末尾（用户 2026-11-24）。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:seq (eikonal.math:var "x") #\= 123)))
       (state (fresh-state))
       (right-offsets '())
       (left-offsets '()))
  ;; 关系是平坦序列：`(= x 123)` 现在是 (LIST X = 123)，数字在第 2 格。
  (eikonal.math:formula-editor-focus state formula '(2) 0)
  (dotimes (i 3)
    (eikonal.math::formula-editor-spatial-move state :right)
    (push (eikonal.math:formula-edit-state-offset state) right-offsets))
  (dotimes (i 3)
    (eikonal.math::formula-editor-spatial-move state :left)
    (push (eikonal.math:formula-edit-state-offset state) left-offsets))
  (let ((right (nreverse right-offsets))
        (left (nreverse left-offsets)))
    (check "数字 123 向右逐字符到末尾"
           (equal right '(1 2 3))
           (format nil "~s" right))
    (check "数字 123 向左逐字符回到开头"
           (equal left '(2 1 0))
           (format nil "~s" left))))

;;; 公式末尾右键、开头左键都要退出结构编辑；否则会在公式和文档之间来回跳。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:seq (eikonal.math:var "f") (eikonal.math:ldelim "(") (eikonal.math:var "x") (eikonal.math:ldelim ")")) #\= 123)))
       (state (fresh-state))
       (paths (eikonal.math::formula-content-leaf-paths
               (eikonal.math:formula-expression formula))))
  (let* ((last-path (first (last paths)))
         (last-text (nth-value
                     0 (eikonal.math::formula-text-leaf-value
                        (eikonal.math::formula-path-value
                         (eikonal.math:formula-expression formula)
                         last-path)))))
    (eikonal.math:formula-editor-focus state formula last-path
                                       (length last-text)))
  (check "公式末尾右键退出结构编辑"
         (and (null (eikonal.math:formula-editor-move state :right))
              (null (eikonal.math:formula-edit-state-formula state)))
         (format nil "~s" (eikonal.math:formula-edit-state-formula state)))
  (eikonal.math:formula-editor-focus state formula (first paths) 0)
  (check "公式开头左键退出结构编辑"
         (and (null (eikonal.math:formula-editor-move state :left))
              (null (eikonal.math:formula-edit-state-formula state)))
         (format nil "~s" (eikonal.math:formula-edit-state-formula state))))

;;; 连续键入数字时光标必须跟着新字符走，而不是停在旧 offset 上。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:seq (eikonal.math:var "x") #\= (eikonal.math:empty))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(2) 0)
  (loop for character across "1234"
        do (eikonal.math:formula-editor-type-character state character))
  (check "连续键入 1234 后表达式是数字"
         (equal (eikonal.math:formula-expression
                 (eikonal.math:formula-edit-state-formula state))
                '(list x = 1234))
         (format nil "~s"
                 (eikonal.math:formula-expression
                  (eikonal.math:formula-edit-state-formula state)))))

;;; 左/右键按同父兄弟走，但兄弟不一定是相邻的格：`a (rprime b) 1` 里 `1` 的
;;; 左边是嵌套的 b/撇号，不是整条公式的第一个 a（用户 2026-11-26 报公式 (7)）。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:rprime (eikonal.math:var "b") "'") 1)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(2) 0)
  (eikonal.math::formula-editor-spatial-move state :left)
  (check "1 左边进嵌套的 b/撇号，不跳到第一个 a"
         (not (equal (eikonal.math:formula-edit-state-path state) '(0)))
         (format nil "~s" (eikonal.math:formula-edit-state-path state))))

;;; 缺参数是空槽，不是符号 NIL（否则空上标被当成 3 个字符走 0..3）。
(check "空参数不是三个字符的 NIL"
       (null (nth-value 0 (eikonal.math::formula-text-leaf-value nil)))
       (format nil "~s" (eikonal.math::formula-text-leaf-value nil)))

;;; ---------------------------------------------------------------------------
;;; MC2 P2：命名算符 / BIG 算符字形是导航 cell
;;; ---------------------------------------------------------------------------

(defun p2-leaves (formula)
  (eikonal.math::formula-content-leaf-paths (eikonal.math:formula-node formula)))

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "a") #\= (eikonal.math:big :prod (eikonal.math:var "j") (eikonal.math:var "n")) (eikonal.math:var "k"))))
       (state (fresh-state)))
  (check "BIG 在序列中间时算符头格排在脚本前"
         (equal (p2-leaves formula) '((0) (1) (2 0) (2 1) (2 2) (3)))
         (format nil "~s" (p2-leaves formula)))
  (eikonal.math:formula-editor-focus state formula '(1))
  (eikonal.math:formula-editor-move state :right)
  (check "Right 从 = 停在 ∏ 上"
         (equal (eikonal.math:formula-edit-state-path state) '(2 0))
         (format nil "~s" (eikonal.math:formula-edit-state-path state)))
  (eikonal.math:formula-editor-move state :right)
  (check "Right 从 ∏ 进它的下标"
         (equal (eikonal.math:formula-edit-state-path state) '(2 1))
         (format nil "~s" (eikonal.math:formula-edit-state-path state))))

;;; 在算符格上键入：替换算符原子，BIG 的 body 兄弟保留。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "a") #\= (eikonal.math:big :prod) (eikonal.math:var "k"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(2 0))
  (eikonal.math:formula-editor-type-character state #\x)
  (check "在 ∏ 上键入 x 替换算符并保留 body"
         (equal (eikonal.math:formula-expression formula) '(list a = x k))
         (format nil "~s" (eikonal.math:formula-expression formula)))
  (check "替换算符后焦点落在新原子上"
         (equal (eikonal.math:formula-edit-state-path state) '(2))
         (format nil "~s" (eikonal.math:formula-edit-state-path state)))
  (eikonal.math:formula-editor-undo state)
  (check "在算符格上键入可 undo 回 ∏"
         (eikonal.math:node-equal
          (eikonal.math:formula-node formula)
          (eikonal.math:coerce-formula-node (eikonal.math:seq (eikonal.math:var "a") #\= (eikonal.math:big :prod) (eikonal.math:var "k"))))
         (format nil "~s" (eikonal.math:formula-expression formula))))

;;; Backspace 在算符格上清成空槽，不弄坏固定元数的结构。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "a") #\= (eikonal.math:big :prod) (eikonal.math:var "k"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(2 0))
  (eikonal.math:formula-editor-backspace state)
  (check "Backspace 把 ∏ 清成空槽并保留 body"
         (equal (eikonal.math:formula-expression formula) '(list a = (empty) k))
         (format nil "~s" (eikonal.math:formula-expression formula))))

;;; copy：单个算符 cell 复制算符节点；父选择不重复脚本。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "a") #\= (eikonal.math:big :prod (eikonal.math:var "j") (eikonal.math:var "n")) (eikonal.math:var "k"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(2 0))
  (check "copy 算符 cell 得到算符节点"
         (equal (eikonal.math:node->expression
                 (eikonal.math:formula-editor-copy state))
                '(big prod j n))
         (format nil "~s" (eikonal.math:formula-editor-copy state)))
  (eikonal.math:formula-editor-select-parent state)
  (check "父选择只复制算符顶层一次（脚本不重复）"
         (equal (eikonal.math:node->expression
                 (eikonal.math:formula-editor-copy state))
                '(big prod j n))
         (format nil "~s" (eikonal.math:formula-editor-copy state))))

;;; 根上 BIG-first 的序列：算符头是 (0)，body 仍是子格。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:big :sum 0 (eikonal.math:var "n")) (eikonal.math:var "k")))))
  (check "根 BIG-first 序列的算符头是 (0)"
         (equal (p2-leaves formula) '((0) (1) (2) (3)))
         (format nil "~s" (p2-leaves formula))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
