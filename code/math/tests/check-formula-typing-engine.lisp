;;; MI2：增量数学输入引擎的交互级审计。
;;;
;;;   sbcl --non-interactive --load check-formula-typing-engine.lisp
;;;
;;; 与 check-formula-input（最终 AST）不同，这里逐前缀记录中间态：任何一个
;;; 运算符按下去之后，下一个字符不许把已经显示出来的结构改写成另一个结构。
;;; 2026-11-24 的旧引擎在 `a+b^` + `2`、`a+b*` + `c`、`a+b/` + `c` 上都会变脸。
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

(defun state-for (initial)
  (let ((formula (eikonal.math:make-math-formula initial))
        (state (fresh-state)))
    (eikonal.math:formula-editor-focus state formula nil)
    (values formula state)))

(defun expression-of (state)
  (eikonal.math:formula-expression
   (eikonal.math:formula-edit-state-formula state)))

(defun type-keys (state keys)
  (loop for key in keys
        do (eikonal.math:formula-editor-type-character state key)))

(defun punct (name)
  "The view symbol for a one-character math-symbol atom (`/`, `,`, `:`…)."
  (intern name :cl-user))

(defun typed (string &optional (initial (eikonal.math:empty)))
  "Type STRING one character at a time; return (values EXPRESSION STATE)."
  (multiple-value-bind (formula state) (state-for initial)
    (declare (ignore formula))
    (type-keys state (coerce string 'list))
    (values (expression-of state) state)))

(defun prefix-expressions (string)
  "Expressions after each character of STRING, in order."
  (multiple-value-bind (formula state) (state-for (eikonal.math:empty))
    (declare (ignore formula))
    (loop for key across string
          collect (progn (eikonal.math:formula-editor-type-character state key)
                         (expression-of state)))))

(defun text-form-p (expression)
  (and (consp expression)
       (symbolp (first expression))
       (string= "TEXT" (symbol-name (first expression)))))

;;; ---------------------------------------------------------------------------
;;; 1. 中间态不变脸：运算符先长成结构，后续字符只填右槽
;;; ---------------------------------------------------------------------------

(check "a+b^ 先得到只包住 b 的上标"
       (equal (typed "a+b^") '(+ a (sup b (empty))))
       (format nil "~s" (typed "a+b^")))
(check "a+b^ 再按 2 仍是同一个上标"
       (equal (typed "a+b^2") '(+ a (sup b 2)))
       (format nil "~s" (typed "a+b^2")))
(check "a+b* 先得到只包住 b 的乘法"
       (equal (typed "a+b*") '(+ a (* b (empty))))
       (format nil "~s" (typed "a+b*")))
(check "a+b* 再按 c 仍是同一个乘法"
       (equal (typed "a+b*c") '(+ a (* b c)))
       (format nil "~s" (typed "a+b*c")))
(check "a+b/ 把 / 接在 b 后面作单字符原子"
       (equal (typed "a+b/") (list '+ 'a (list 'list 'b (punct "/"))))
       (format nil "~s" (typed "a+b/")))
(check "a+b/ 再按 c 成相邻因子，不吞字符"
       (equal (typed "a+b/c") (list '+ 'a (list 'list 'b (punct "/") 'c)))
       (format nil "~s" (typed "a+b/c")))
(check "a+b_ 先得到只包住 b 的下标"
       (equal (typed "a+b_") '(+ a (sub b (empty))))
       (format nil "~s" (typed "a+b_")))
(check "a+b_ 再按 1 仍是同一个下标"
       (equal (typed "a+b_1") '(+ a (sub b 1)))
       (format nil "~s" (typed "a+b_1")))

;; 每个前缀都必须已经是最终结构的子集；不能先出现 (SUP (+ A B) …) 再换掉。
(dolist (entry '(("a+b^" ("A" "(+ A (EMPTY))" "(+ A B)"
                                     "(+ A (SUP B (EMPTY)))"))
                 ("a+b^2" ("A" "(+ A (EMPTY))" "(+ A B)"
                                      "(+ A (SUP B (EMPTY)))" "(+ A (SUP B 2))"))
                 ("a+b*" ("A" "(+ A (EMPTY))" "(+ A B)"
                                     "(+ A (* B (EMPTY)))"))
                 ("a+b*c" ("A" "(+ A (EMPTY))" "(+ A B)"
                                      "(+ A (* B (EMPTY)))" "(+ A (* B C))"))
                 ("a+b/" ("A" "(+ A (EMPTY))" "(+ A B)"
                                     "(+ A (LIST B /))"))
                 ("a+b/c" ("A" "(+ A (EMPTY))" "(+ A B)"
                                      "(+ A (LIST B /))"
                                      "(+ A (LIST B / C))"))))
  (destructuring-bind (input expected-prefixes) entry
    (check (format nil "~a 的每个前缀都是稳定的结构" input)
           (equal (mapcar #'prin1-to-string (prefix-expressions input))
                  expected-prefixes)
           (format nil "~s" (prefix-expressions input)))))

;;; ---------------------------------------------------------------------------
;;; 2. 空槽里的开定界符填槽，而不是变成相邻因子
;;; ---------------------------------------------------------------------------

(check "a/(b+c) 的 b+c 仍是可编辑数学"
       (equal (typed "a/(b+c)")
              (list 'list 'a (punct "/") (list 'fence :paren (list '+ 'b 'c))))
       (format nil "~s" (typed "a/(b+c)")))
(check "a+(b) 的括号进右槽"
       (equal (typed "a+(b)") '(+ a (fence :paren b)))
       (format nil "~s" (typed "a+(b)")))
(check "a-(b+c) 的括号进右槽"
       (equal (typed "a-(b+c)") '(- a (fence :paren (+ b c))))
       (format nil "~s" (typed "a-(b+c)")))
(check "a^(b) 的括号进指数"
       (equal (typed "a^(b)") '(sup a (fence :paren b)))
       (format nil "~s" (typed "a^(b)")))

;; 已填满的格仍按“相邻因子”处理（x^2 已经是一个复合格）。
(check "x^2( 的括号是复合格旁边的因子"
       (equal (typed "x^2(") '(list (sup x 2) (fence :paren (empty))))
       (format nil "~s" (typed "x^2(")))

;;; ---------------------------------------------------------------------------
;;; 3. 词运算符/名字在空格边界收尾，不写成标识符串
;;; ---------------------------------------------------------------------------

(check "a in b 是关系（平坦序列）" (equal (typed "a in b") '(list a in b))
       (format nil "~s" (typed "a in b")))
(check "a mod b 是二元函数" (equal (typed "a mod b") '(mod a b))
       (format nil "~s" (typed "a mod b")))
(check "a subset b 是关系" (equal (typed "a subset b") '(subset a b))
       (format nil "~s" (typed "a subset b")))
(check "a b 仍是分隔的相邻排布"
       (equal (typed "a b") '(list a b))
       (format nil "~s" (typed "a b")))
(check "a b c 保持平铺的 LIST"
       (equal (typed "a b c")
              '(list a b c))
       (format nil "~s" (typed "a b c")))

;;; ---------------------------------------------------------------------------
;;; 4. Backspace：只退 token/空结构，不写 TEXT
;;; ---------------------------------------------------------------------------

(multiple-value-bind (expression state) (typed "a;")
  (declare (ignore expression))
  (eikonal.math:formula-editor-backspace state)
  (check "a; 退格回到 A，不写 (TEXT …)"
         (equal (expression-of state) 'a)
         (format nil "~s" (expression-of state))))
(multiple-value-bind (expression state) (typed "a+b^")
  (declare (ignore expression))
  (eikonal.math:formula-editor-backspace state)
  (check "上标空槽退格回到 b"
         (equal (expression-of state) '(+ a b))
         (format nil "~s" (expression-of state))))
(multiple-value-bind (expression state) (typed "a+")
  (declare (ignore expression))
  (eikonal.math:formula-editor-backspace state)
  (check "加号空槽退格回到 a"
         (equal (expression-of state) 'a)
         (format nil "~s" (expression-of state))))

;; 用户 2026-11-24：LIST 末尾的空槽按 Backspace 没反应；旧条件把参数个数当成了
;; 最后一个下标（4 个参数应删下标 3，却只认 4），空槽于是原样留着。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "f") (eikonal.math:ldelim "(") (eikonal.math:var "x") (eikonal.math:empty))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(3))
  (eikonal.math:formula-editor-backspace state)
  (check "LIST 末尾空槽退格删掉空槽"
         (equal (expression-of state) '(list f (ldelim "(") x))
         (format nil "~s" (expression-of state))))

;; 用户 2026-11-24：`f(x)` 末尾的 `)` 上按 `*`，应乘整组而不是只包住 `)`；
;; 随后 Tab 把 `*` 换成 times 时也不能把外层 LIST 换掉。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "f") (eikonal.math:ldelim "(") (eikonal.math:var "x") (eikonal.math:ldelim ")"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(3))
  (eikonal.math:formula-editor-type-character state #\*)
  (check "闭括号后按 * 包住整组 f(x)"
         (equal (expression-of state)
                '(* (list f (ldelim "(") x (ldelim ")")) (empty)))
         (format nil "~s" (expression-of state)))
  (eikonal.math::formula-editor-cycle-operator-variant state)
  (check "嵌套乘法换成 times 不丢外层内容"
         (equal (expression-of state)
                '(times (list f (ldelim "(") x (ldelim ")")) (empty)))
         (format nil "~s" (expression-of state)))
  (check "嵌套变体后焦点仍在右操作数"
         (equal (eikonal.math:formula-edit-state-path state) '(1))
         (format nil "~s" (eikonal.math:formula-edit-state-path state)))
  (eikonal.math:formula-editor-backspace state)
  (check "times 的空槽退格回到 f(x)"
         (equal (expression-of state)
                '(list f (ldelim "(") x (ldelim ")")))
         (format nil "~s" (expression-of state))))

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:times (eikonal.math:var "b") (eikonal.math:empty)))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(1 1))
  (eikonal.math::formula-editor-cycle-operator-variant state)
  (check "嵌套乘法变体只替换该节点"
         (equal (expression-of state)
                '(list a (times b (empty))))
         (format nil "~s" (expression-of state)))
  (check "嵌套乘法变体保留原路径"
         (equal (eikonal.math:formula-edit-state-path state) '(1 1))
         (format nil "~s" (eikonal.math:formula-edit-state-path state))))

;; 用户 2026-11-24：公式根上按 Backspace（例如从文档点进 `f(x`）不能什么都不做；
;; 根/复合格没有字符可删时，退格作用到最后一个内容叶。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "f") (eikonal.math:ldelim "(") (eikonal.math:var "x"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (eikonal.math:formula-editor-backspace state)
  (check "根上退格删掉最后的 x"
         ;; 2026-12-25 ME1 作者确认：序列内容格删内容是摘格，不是留 EMPTY；
         ;; LIST 还有两格，所以这里不应再留下一个空槽。
         (equal (expression-of state)
                '(list f (ldelim "(")))
         (format nil "~s" (expression-of state))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (eikonal.math:formula-editor-backspace state)
  (check "根上退格删掉分式最后的分母"
         (equal (expression-of state) '(frac a (empty)))
         (format nil "~s" (expression-of state))))

;;; ---------------------------------------------------------------------------
;;; 5. 结构键：括号/分组/Unicode 定界符/直接符号
;;; ---------------------------------------------------------------------------

(check "{a+b}^2 只分组不画括号"
       (equal (typed "{a+b}^2") '(sup (+ a b) 2))
       (format nil "~s" (typed "{a+b}^2")))
(check "2{a+b} 的分组也是透明"
       (equal (typed "2{a+b}") '(list 2 (+ a b)))
       (format nil "~s" (typed "2{a+b}")))
(check "⟨x⟩ 是 angle fence"
       (equal (typed "⟨x⟩") '(fence :angle x))
       (format nil "~s" (typed "⟨x⟩")))
(check "⌊x⌋ 是 floor fence"
       (equal (typed "⌊x⌋") '(fence :floor x))
       (format nil "~s" (typed "⌊x⌋")))
(check "⌈x⌉ 是 ceil fence"
       (equal (typed "⌈x⌉") '(fence :ceil x))
       (format nil "~s" (typed "⌈x⌉")))
(check "直接 α 是 alpha 符号"
       (eq (typed "α") 'alpha)
       (format nil "~s" (typed "α")))
(check "\\alpha 是字面文本"
       (equal (typed "\\alpha") '(text "\\alpha"))
       (format nil "~s" (typed "\\alpha")))
(check "θ 的每个中间态都不是 TEXT"
       (notany #'text-form-p (prefix-expressions "theta"))
       (format nil "~s" (prefix-expressions "theta")))

;;; ---------------------------------------------------------------------------
;;; 6. Undo 粒度：一段连续键入一条，退格单独一条
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:var "c"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0 0))
  (type-keys state (coerce "a+b" 'list))
  (check "连续 a+b 只记一条 undo"
         (= 1 (length (eikonal.math:formula-edit-state-undo-stack state)))
         (format nil "~s" (eikonal.math:formula-edit-state-undo-stack state)))
  (eikonal.math:formula-editor-undo state)
  (check "一次 undo 撤掉整段 a+b"
         (equal (eikonal.math:formula-expression
                 (eikonal.math:formula-edit-state-formula state))
                '(frac (+ a b) c))
         (format nil "~s" (eikonal.math:formula-expression
                            (eikonal.math:formula-edit-state-formula state)))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:var "c"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0 1))
  (type-keys state (coerce "zy" 'list))
  (eikonal.math:formula-editor-backspace state)
  (check "退格前的 zy 在 undo 里"
         (= 2 (length (eikonal.math:formula-edit-state-undo-stack state))))
  (eikonal.math:formula-editor-undo state)
  (check "undo 先回到 zy"
         (equal (eikonal.math:formula-expression formula)
                '(frac (+ a zy) c))
         (format nil "~s" (eikonal.math:formula-expression formula))))

;;; ---------------------------------------------------------------------------
;;; 7. 点进已有子式后，第一下运算符只改这个子式
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(1))
  (eikonal.math:formula-editor-type-character state #\+)
  (check "点进分母后 + 留在分母里"
         (equal (eikonal.math:formula-expression formula)
                '(frac a (+ b (empty))))
         (format nil "~s" (eikonal.math:formula-expression formula))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:sup (eikonal.math:var "b") 2))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(1 1))
  (eikonal.math:formula-editor-type-character state #\+)
  (check "点进指数后 + 留在指数里"
         (equal (eikonal.math:formula-expression formula)
                '(+ a (sup b (+ 2 (empty)))))
         (format nil "~s" (eikonal.math:formula-expression formula))))

;;; 词运算符退格后再补全，仍然认成运算符（因子上下文不能被退格清掉）。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (type-keys state (coerce "a in" 'list))
  (eikonal.math:formula-editor-backspace state)
  (eikonal.math:formula-editor-type-character state #\n)
  (eikonal.math:formula-editor-type-character state #\Space)
  (eikonal.math:formula-editor-type-character state #\b)
  (check "a in 退格再补 n 仍是关系（平坦序列）"
         (equal (eikonal.math:formula-expression formula) '(list a in b))
         (format nil "~s" (eikonal.math:formula-expression formula))))

;;; ---------------------------------------------------------------------------
;;; 8. 空槽/焦点
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (eikonal.math:formula-editor-type-character state #\a)
  (eikonal.math:formula-editor-type-character state #\+)
  (check "a+ 之后焦点在右空槽"
         (equal (eikonal.math:formula-edit-state-path state) '(1))
         (format nil "~s" (eikonal.math:formula-edit-state-path state)))
  (eikonal.math:formula-editor-type-character state #\b)
  (eikonal.math:formula-editor-type-character state #\^)
  (check "a+b^ 之后焦点在指数空槽"
         (equal (eikonal.math:formula-edit-state-path state) '(1 1))
         (format nil "~s" (eikonal.math:formula-edit-state-path state))))

(report-audit :label "公式增量输入引擎")
(if (zerop *failures*)
    (progn (format t "~&@@@ FORMULA-TYPING-ENGINE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FORMULA-TYPING-ENGINE-FAILED~%") (uiop:quit 1)))
