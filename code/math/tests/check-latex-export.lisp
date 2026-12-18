;;; 审计：公式节点 -> LaTeX（P7 第一片）。
;;;
;;;   sbcl --non-interactive --load check-latex-export.lisp
;;;
;;; 只测导出方向：节点是真相，LaTeX 是给外部应用/论文的表示。覆盖每个节点族的
;;; 基本形状、希腊/符号名、转义、矩阵/对齐、重音/宽重音、大算符与命名算符。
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

(defun latex (node) (eikonal.math:node->latex node))
(defmacro check-latex (label expected node)
  `(let ((actual (latex ,node)))
     (check ,label (string= ,expected actual)
            (format nil "expected ~s, got ~s" ,expected actual))))

;;; 原子与符号名
(check-latex "变量 x" "x" (eikonal.math:var "x"))
(check-latex "希腊字母 alpha -> \\alpha" "\\alpha" (eikonal.math:var "alpha"))
(check-latex "大写 Gamma -> \\Gamma" "\\Gamma" (eikonal.math:var "Gamma"))
(check-latex "多字符标识符保持直立" "\\mathit{eff}" (eikonal.math:var "eff"))
(check-latex "字符算符 = 原样" "=" (eikonal.math:seq #\=))
(check-latex "数字" "42" (eikonal.math:seq 42))
(check-latex "文本转义" "\\text{a\\_b}" (eikonal.math:text "a_b"))
(check-latex "upright" "\\mathrm{d}" (eikonal.math:upright "d"))
(check-latex "hphantom" "\\hphantom{x}" (eikonal.math:hphantom #\x))

;;; 顺序、关系、中缀
(check-latex "seq 拼接" "\\alpha+\\beta"
             (eikonal.math:seq (eikonal.math:var "alpha") #\+
                               (eikonal.math:var "beta")))
(check-latex "关系（平坦序列：x ≤ y）" "x\\leq y"
             (eikonal.math:seq (eikonal.math:var "x") (eikonal.math:var "leq")
                               (eikonal.math:var "y")))
(check-latex "中缀" "x + 1"
             (eikonal.math:plus (eikonal.math:var "x") 1))

;;; 分式、根号、上下标、大算符
(check-latex "分式" "\\frac{a}{b}"
             (eikonal.math:frac #\a #\b))
(check-latex "除法也是分式" "\\frac{a}{b}"
             (eikonal.math:divide (eikonal.math:var "a") (eikonal.math:var "b")))
(check-latex "二项式" "\\binom{n}{k}"
             (eikonal.math:binom (eikonal.math:var "n") (eikonal.math:var "k")))
(check-latex "根号" "\\sqrt{x}" (eikonal.math:radical #\x nil))
(check-latex "带指数根号" "\\sqrt[3]{x}"
             (eikonal.math:radical (eikonal.math:var "x") 3))
(check-latex "上标" "{x}^{2}" (eikonal.math:sup #\x 2))
(check-latex "下标（字符/字符串是变量，方言 2026-12-04）" "{x}_{i}"
             (eikonal.math:sub (eikonal.math:var "x") "i"))
(check-latex "前置上下标" "{}_{i}^{2}{x}"
             (eikonal.math:lscripts (eikonal.math:var "i") 2 (eikonal.math:var "x")))
(check-latex "右撇号" "{f}^{\\prime}"
             (eikonal.math:rprime (eikonal.math:var "f")))
(check-latex "大算符带上下限" "\\int_{0}^{\\beta}"
             (eikonal.math:big :int 0 'beta))
(check-latex "多个积分号" "\\iint" (eikonal.math:big :iint))
(check-latex "阶乘" "{n}!" (eikonal.math:factorial (eikonal.math:var "n")))
(check-latex "空槽" "\\square" (eikonal.math:empty))

;;; 定界符
(check-latex "圆括号 fence" "\\left(x\\right)"
             (eikonal.math:fence :paren #\x))
(check-latex "角括号 fence" "\\left\\langle x\\right\\rangle "
             (eikonal.math:fence :angle (eikonal.math:var "x")))
(check-latex "delim" "\\left|x\\right\\rangle "
             (eikonal.math:delim "|" (eikonal.math:var "x") "rangle"))
(check-latex "单侧定界符" "\\left[x\\right."
             (eikonal.math:left :bracket (eikonal.math:var "x")))
(check-latex "ldelim 字面字符" "|" (eikonal.math:ldelim "|"))

;;; 重音、宽重音、样式、颜色
(check-latex "重音 hat" "\\hat{x}" (eikonal.math:accent :hat #\x))
(check-latex "宽 bar" "\\overline{x}" (eikonal.math:wide :bar (eikonal.math:var "x")))
(check-latex "宽箭头" "\\xrightarrow{\\text{abc}}"
             (eikonal.math:wide :rightarrow (eikonal.math:text "abc")))
(check-latex "wide hat" "\\widehat{\\text{ABC}}" (eikonal.math:wide :hat (eikonal.math:text "ABC")))
(check-latex "display 样式" "\\displaystyle{x}"
             (eikonal.math:style :display (eikonal.math:var "x")))
(check-latex "颜色" "\\textcolor{red}{x}"
             (eikonal.math:color :red (eikonal.math:var "x")))
(check-latex "with :color" "\\textcolor{red}{x}"
             (eikonal.math:with '(:color :red) (eikonal.math:var "x")))

;;; 命名算符与应用
(check-latex "函数应用" "\\sin x"
             (eikonal.math:application 'sin (eikonal.math:var "x")))
(check-latex "自定义算符" "\\operatorname{tr} A"
             (eikonal.math:operator "tr" (eikonal.math:var "A")))
(check-latex "限制定算符" "\\lim_{0} x"
             (eikonal.math:operator-limits "lim" 0 nil (eikonal.math:var "x")))

;;; 矩阵、对齐
(check-latex "矩阵" "\\begin{matrix}1 & 2 \\\\ 3 & 4\\end{matrix}"
             (eikonal.math:matrix (eikonal.math:row 1 2)
                                  (eikonal.math:row 3 4)))
(check-latex "对齐数组" "\\begin{array}{lr}x & y\\end{array}"
             (eikonal.math:array-form '(:left :right)
                                      (eikonal.math:row (eikonal.math:var "x")
                                                         (eikonal.math:var "y"))))

;;; 公式对象包装
(let ((formula (eikonal.math:make-math-formula
                (eikonal.math:frac #\a #\b))))
  (check "formula->latex 读 formula-node"
         (string= "\\frac{a}{b}" (eikonal.math:formula->latex formula))
         (eikonal.math:formula->latex formula)))

;;; 每个节点类都必须有方法：新增类忘了实现会在这里红。
(let ((classes (list 'eikonal.math::math-number
                     'eikonal.math::math-variable
                     'eikonal.math::math-text
                     'eikonal.math::math-upright
                     'eikonal.math::math-symbol
                     'eikonal.math::math-sequence
                     'eikonal.math::math-application
                     'eikonal.math::math-infix
                     'eikonal.math::math-fraction
                     'eikonal.math::math-division
                     'eikonal.math::math-binomial
                     'eikonal.math::math-sqrt
                     'eikonal.math::math-superscript
                     'eikonal.math::math-subscript
                     'eikonal.math::math-left-superscript
                     'eikonal.math::math-left-subscript
                     'eikonal.math::math-left-scripts
                     'eikonal.math::math-left-prime
                     'eikonal.math::math-right-prime
                     'eikonal.math::math-big
                     'eikonal.math::math-named-operator
                     'eikonal.math::math-limits-operator
                     'eikonal.math::math-accent
                     'eikonal.math::math-wide
                     'eikonal.math::math-fence
                     'eikonal.math::math-delimiter
                     'eikonal.math::math-left-delimiter
                     'eikonal.math::math-right-delimiter
                     'eikonal.math::math-mid
                     'eikonal.math::math-spacing
                     'eikonal.math::math-style
                     'eikonal.math::math-color
                     'eikonal.math::math-with
                     'eikonal.math::math-matrix
                     'eikonal.math::math-array
                     'eikonal.math::math-row
                     'eikonal.math::math-neg
                     'eikonal.math::math-not
                     'eikonal.math::math-boxed
                     'eikonal.math::math-hphantom
                     'eikonal.math::math-cancel
                     'eikonal.math::math-overline
                     'eikonal.math::math-underline
                     'eikonal.math::math-overbrace
                     'eikonal.math::math-underbrace
                     'eikonal.math::math-factorial
                     'eikonal.math::math-above
                     'eikonal.math::math-below
                     'eikonal.math::math-empty
                     'eikonal.math::math-literal-delimiter)))
  (dolist (class classes)
    (check (format nil "~a 有 node->latex 方法" class)
           (not (null (compute-applicable-methods
                       #'eikonal.math:node->latex
                       (list (allocate-instance (find-class class))))))
           class)))

;;; 行内对象投影：公式作为 document 行内对象时的「纯文本」就是它的 LaTeX。
;;; 聊天输入框、复制成文本这类读者拿的就是这一份；没有它，一条只有公式的消息读出来
;;; 是空串（用户 2026-11-29 要求输入框能数学输入）。
(flet ((display (formula)
           (eikonal.editor.api:document-object-display-text formula))
         (plain (formula)
           (eikonal.editor.api:document-object-plain-text formula)))
  (check "display 公式的显示文本是 \\[...\\]"
         (string= "\\[x=1\\]"
                  (display (eikonal.math:make-math-formula
                            (eikonal.math:seq #\x #\= 1)
                            :style :display)))
         (display (eikonal.math:make-math-formula
                   (eikonal.math:seq #\x #\= 1)
                   :style :display)))
  (check "行内公式的显示文本是 $...$"
         (string= "$x=1$"
                  (display (eikonal.math:make-math-formula
                            (eikonal.math:seq #\x #\= 1)
                            :style :inline)))
         (display (eikonal.math:make-math-formula
                   (eikonal.math:seq #\x #\= 1)
                   :style :inline)))
  ;; CM3 T5：公式不是文档正文，plain text 是空串（显示文本走 display）。
  (check "公式的 content 文本是空串"
         (and (string= "" (plain (eikonal.math:make-math-formula
                                  (eikonal.math:seq #\x #\= 1))))
              (string= "" (plain (eikonal.math:make-math-formula
                                   (eikonal.math:seq #\x #\= 1)
                                   :style :display))))))

(report-audit :label "公式 LaTeX 导出")
(if (zerop *failures*)
    (progn (format t "~&@@@ LATEX-EXPORT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ LATEX-EXPORT-FAILED~%") (uiop:quit 1)))
