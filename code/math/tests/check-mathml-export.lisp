;;; 审计：公式节点 -> Presentation MathML（P7）。
;;;
;;;   sbcl --non-interactive --load check-mathml-export.lisp
;;;
;;; 与 LaTeX 导出互补：MathML 给浏览器/外部工具。只测导出方向与 XML 转义。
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

(defun mathml (node) (eikonal.math:node->mathml node))
(defmacro check-mathml (label expected node)
  `(let ((actual (mathml ,node)))
     (check ,label (string= ,expected actual)
            (format nil "expected ~s, got ~s" ,expected actual))))

(check-mathml "变量" "<mi>x</mi>" (eikonal.math:var "x"))
(check-mathml "希腊名取 Unicode" "<mi>α</mi>" (eikonal.math:var "alpha"))
(check-mathml "多字符标识符" "<mi>eff</mi>" (eikonal.math:var "eff"))
(check-mathml "数字" "<mrow><mn>42</mn></mrow>" (eikonal.math:seq 42))
(check-mathml "算符" "<mrow><mo>+</mo></mrow>" (eikonal.math:seq #\+))
(check-mathml "文本" "<mtext>hi</mtext>" (eikonal.math:text "hi"))
(check-mathml "XML 转义" "<mtext>a&lt;b&amp;c</mtext>"
             (eikonal.math:text "a<b&c"))
(check-mathml "直立" "<mtext>d</mtext>" (eikonal.math:upright "d"))
(check-mathml "空槽" "<mspace width=\"0.5em\"/>" (eikonal.math:empty))

(check-mathml "seq 包 mrow" "<mrow><mn>1</mn><mo>+</mo><mn>2</mn></mrow>"
             (eikonal.math:seq 1 #\+ 2))
(check-mathml "分式" "<mfrac><mi>a</mi><mi>b</mi></mfrac>"
             (eikonal.math:frac #\a #\b))
(check-mathml "根号" "<msqrt><mi>x</mi></msqrt>"
             (eikonal.math:radical #\x nil))
(check-mathml "带指数根号" "<mroot><mi>x</mi><mn>3</mn></mroot>"
             (eikonal.math:radical (eikonal.math:var "x") 3))
(check-mathml "上标" "<msup><mi>x</mi><mn>2</mn></msup>"
             (eikonal.math:sup #\x 2))
(check-mathml "下标" "<msub><mi>x</mi><mi>i</mi></msub>"
             (eikonal.math:sub (eikonal.math:var "x") (eikonal.math:var "i")))

(check-mathml "Σ 带上下限用 munderover"
             "<munderover><mo>∑</mo><mn>0</mn><mi>n</mi></munderover>"
             (eikonal.math:big :sum 0 (eikonal.math:var "n")))
(check-mathml "∫ 用 msubsup（nolimits）"
             "<msubsup><mo>∫</mo><mn>0</mn><mn>1</mn></msubsup>"
             (eikonal.math:big :int 0 1))

(check-mathml "圆括号 fence" "<mrow><mo>(</mo><mi>x</mi><mo>)</mo></mrow>"
             (eikonal.math:fence :paren #\x))
(check-mathml "角括号 delim" "<mrow><mo>⟨</mo><mi>x</mi><mo>⟩</mo></mrow>"
             (eikonal.math:delim "langle" (eikonal.math:var "x") "rangle"))

(check-mathml "重音" "<mover accent=\"true\"><mi>x</mi><mo>ˆ</mo></mover>"
             (eikonal.math:accent :hat #\x))
(check-mathml "宽 bar 用 mover"
             "<mover accent=\"true\"><mi>x</mi><mo>¯</mo></mover>"
             (eikonal.math:wide :bar (eikonal.math:var "x")))
(check-mathml "颜色" "<mstyle mathcolor=\"red\"><mi>x</mi></mstyle>"
             (eikonal.math:color :red (eikonal.math:var "x")))
(check-mathml "display 样式" "<mstyle displaystyle=\"true\"><mi>x</mi></mstyle>"
             (eikonal.math:style :display (eikonal.math:var "x")))
(check-mathml "空格" "<mspace width=\"0.1667em\"/>"
             (eikonal.math:spacing :thin))

(check-mathml "矩阵"
             (concatenate 'string
                          "<mtable><mtr>"
                          "<mtd><mn>1</mn></mtd><mtd><mn>2</mn></mtd>"
                          "</mtr><mtr>"
                          "<mtd><mn>3</mn></mtd><mtd><mn>4</mn></mtd>"
                          "</mtr></mtable>")
             (eikonal.math:matrix (eikonal.math:row 1 2)
                                  (eikonal.math:row 3 4)))
(check-mathml "对齐数组带 columnalign"
             (concatenate 'string
                          "<mtable columnalign=\"left right\"><mtr>"
                          "<mtd><mi>x</mi></mtd><mtd><mi>y</mi></mtd>"
                          "</mtr></mtable>")
             (eikonal.math:array-form '(:left :right)
                                      (eikonal.math:row (eikonal.math:var "x")
                                                         (eikonal.math:var "y"))))

(check-mathml "函数应用" "<mrow><mi>sin</mi><mi>x</mi></mrow>"
             (eikonal.math:application 'sin (eikonal.math:var "x")))
(check-mathml "限制算符" "<mrow><munder><mo>lim</mo><mi>x</mi></munder></mrow>"
             (eikonal.math:operator-limits "lim" (eikonal.math:var "x") nil))

;;; 公式对象包装
(let ((formula (eikonal.math:make-math-formula
                (eikonal.math:frac #\a #\b))))
  (check "formula->mathml 读 formula-node"
         (string= "<mfrac><mi>a</mi><mi>b</mi></mfrac>"
                  (eikonal.math:formula->mathml formula))
         (eikonal.math:formula->mathml formula)))

;;; 每个节点类都必须有方法。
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
    (check (format nil "~a 有 node->mathml 方法" class)
           (not (null (compute-applicable-methods
                       #'eikonal.math:node->mathml
                       (list (allocate-instance (find-class class))))))
           class)))

(report-audit :label "公式 MathML 导出")
(if (zerop *failures*)
    (progn (format t "~&@@@ MATHML-EXPORT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ MATHML-EXPORT-FAILED~%") (uiop:quit 1)))
