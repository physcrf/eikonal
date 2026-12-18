;;; 审计：LaTeX 数学片段 -> 公式节点（P7 第二片）。
;;;
;;;   sbcl --non-interactive --load check-latex-import.lisp
;;;
;;; 覆盖导出器能产生的子集：原子/希腊名、上下标、分式/根号、定界符、重音/包装、
;;; 文本、大算符与限制算符、矩阵/数组、空格；并做“导出 -> 导入 -> 再导出”的
;;; 规范化往返（导出器会在控制词定界符后加空格，所以比较再导出串，不比较原串）。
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

(defun parse (string) (eikonal.math:latex-string->node string))
(defun form-of (string) (eikonal.math:node->form (parse string)))
(defun to-latex (node) (eikonal.math:node->latex node))

(defmacro check-form (label expected string)
  `(let ((actual (form-of ,string)))
     (check ,label (equal ,expected actual)
            (format nil "expected ~s, got ~s" ,expected actual))))

;;; 原子与命令
(check-form "分式" '(eikonal.math:frac #\a
                                       #\b)
            "\\frac{a}{b}")
(check-form "无括号分数参数按单 token"
            '(eikonal.math:frac 1 2)
            "\\frac12")
(check-form "tfrac 是文本样式分数"
            '(eikonal.math:style :text
              (eikonal.math:frac 1 2))
            "\\tfrac12")
(check-form "dfrac 是显示样式分数"
            '(eikonal.math:style :display
              (eikonal.math:frac 1 2))
            "\\dfrac12")
(check-form "根号" '(eikonal.math:radical #\x nil)
            "\\sqrt{x}")
(check-form "带指数根号" '(eikonal.math:radical #\x 3)
            "\\sqrt[3]{x}")
(check-form "上下标" '(eikonal.math:sup #\x 2)
            "x^{2}")
(check-form "下标" '(eikonal.math:sub #\x #\i)
            "x_{i}")
(check-form "希腊名" '#\α "\\alpha")
;; 大小写不能折叠：\Delta 是大写 Δ，\Gamma 是大写 Γ（不是 δ / γ）。
(check-form "大写希腊名 Delta" '#\Δ "\\Delta")
(check-form "大写希腊名 Gamma" '#\Γ "\\Gamma")
(check-form "关系命令" '#\≤ "\\leq")
(check-form "双竖线" '(eikonal.math:seq #\DOUBLE_VERTICAL_LINE #\x #\DOUBLE_VERTICAL_LINE)
            "\\|x\\|")
(check-form "physics 微分" '(eikonal.math:uprt "d") "\\dd")
(check-form "physics 迹" '(eikonal.math:op "Tr") "\\Tr")
(check-form "physics ket" '(eikonal.math:delim "|" #\x "rangle")
            "\\ket{x}")
(check-form "physics bra" '(eikonal.math:delim "langle" #\x "|")
            "\\bra{x}")
(check-form "physics mel"
            '(eikonal.math:seq
              (eikonal.math:vphantom #\A)
              (eikonal.math:delim
               "langle"
               (eikonal.math:seq
                #\x (eikonal.math:mid "|")
                (eikonal.math:smash #\A)
                (eikonal.math:mid "|")
                #\y)
               "rangle"))
            "\\mel{x}{A}{y}")
(check-form "文本" '(eikonal.math:text "hi there") "\\text{hi there}")
(check-form "直立" '(eikonal.math:uprt "d") "\\mathrm{d}")
(check-form "重音" '(eikonal.math:accent :hat #\x) "\\hat{x}")
(check-form "包装" '(eikonal.math:boxed #\x) "\\boxed{x}")
(check-form "hphantom 保留宽度" '(eikonal.math:hphantom #\x)
            "\\hphantom{x}")
(check-form "vphantom" '(eikonal.math:vphantom #\x) "\\vphantom{x}")
(check-form "smash" '(eikonal.math:smash #\x) "\\smash{x}")
(check-form "空格" '(eikonal.math:spc :thin) "\\,")

;;; 定界符
(check-form "圆括号" '(eikonal.math:delim "(" #\x ")")
            "\\left( x \\right)")
(check-form "角括号" '(eikonal.math:delim "langle" #\x "rangle")
            "\\left\\langle x\\right\\rangle")
(check-form "bigl/bigr 固定尺寸"
            '(eikonal.math:seq
              (eikonal.math:left "(" nil 1)
              #\x
              (eikonal.math:right ")" nil 1))
            "\\bigl(x\\bigr)")
(check-form "Big 无方向配对"
            '(eikonal.math:seq
              (eikonal.math:mid "[" 3/2)
              #\x
              (eikonal.math:mid "]" 3/2))
            "\\Big[x\\Big]")
(check-form "Bigl/Bigr 角括号"
            '(eikonal.math:seq
              (eikonal.math:left "langle" nil 3/2)
              #\x
              (eikonal.math:right "rangle" nil 3/2))
            "\\Bigl\\langle x\\Bigr\\rangle")
(check-form "嵌套尺寸定界符"
            '(eikonal.math:seq
              (eikonal.math:left "[" nil 1)
              (eikonal.math:left "(" nil 3/2)
              #\x
              (eikonal.math:right ")" nil 3/2)
              (eikonal.math:right "]" nil 1))
            "\\bigl[\\Bigl(x\\Bigr)\\bigr]")

;;; 算符
(check-form "函数应用" '(eikonal.math:seq
                          (eikonal.math:app "sin")
                          #\x)
            "\\sin x")
(check-form "自定义算符" '(eikonal.math:op "tr")
            "\\operatorname{tr}")
(check-form "大算符带上下限" '(eikonal.math:big #\∫ 0 1)
            "\\int_{0}^{1}")
;; 尾随 NIL 省略（方言 2026-12-04）：没有上限时只写名字和下限。
(check-form "限制算符" '(eikonal.math:lim "lim"
                                          (eikonal.math:seq
                                           #\x
                                           #\→
                                           0))
            "\\lim_{x\\to0}")

;;; 矩阵 / 数组
(check-form "矩阵" '(eikonal.math:matrix (eikonal.math:row 1 2)
                                         (eikonal.math:row 3 4))
            "\\begin{matrix}1 & 2 \\\\ 3 & 4\\end{matrix}")
(check-form "pmatrix" '(eikonal.math:fence
                        :paren
                        (eikonal.math:matrix (eikonal.math:row 1 2)))
            "\\begin{pmatrix}1 & 2\\end{pmatrix}")
(check-form "对齐数组" '(eikonal.math:array-form
                         '(:left :right)
                         (eikonal.math:row #\x
                                           #\y))
            "\\begin{array}{lr}x & y\\end{array}")
(check-form "gathered 居中单列"
            '(eikonal.math:array*
              '(:center)
              (list
               (eikonal.math:row #\a)
               (eikonal.math:row #\b))
              :rules :none :colsep 0.5 :rowsep 0.5 :cell-style :display
              :vertical :baseline :jot 0.3)
            "\\begin{gathered}a\\\\b\\end{gathered}")
(check-form "split 对齐多行"
            '(eikonal.math:array*
              '(:right :left)
              (list
               (eikonal.math:row #\a (eikonal.math:seq #\= #\b))
               (eikonal.math:row #\c (eikonal.math:seq #\= #\d)))
              :rules :none :colsep 0.5 :rowsep 0.5 :cell-style :display
              :vertical :baseline :jot 0.3)
            "\\begin{split}a&=b\\\\c&=d\\end{split}")
(check-form "smallmatrix script 尺寸"
            '(eikonal.math:style
              :script
              (eikonal.math:array*
               '(:center :center)
               (list (eikonal.math:row 1 2) (eikonal.math:row 3 4))
               :rules :none :colsep 0.5 :rowsep 0.5 :cell-style :display
               :vertical :baseline :jot 0 :baseline-skip 0.7526
               :strut-height 0 :strut-depth 0))
            "\\begin{smallmatrix}1&2\\\\3&4\\end{smallmatrix}")

;;; 数字末尾的句点不能被当成小数点去读下一个字符（读到 EOF 会拿到 NIL）。
(check-form "小数末尾句点"
            '(eikonal.math:seq #\x #\= 0 #\.)
            "x=0.")
(check-form "前导零按逐位数字读"
            '(eikonal.math:seq 0 0)
            "00")
(check-form "尾随零小数按逐位数字保留"
            '(eikonal.math:seq 4 #\. 3 0)
            "4.30")

;;; 规范化往返：构造 -> 导出 -> 导入 -> 再导出，字符串应不变。
(let ((nodes (list (eikonal.math:frac #\a #\b)
                   (eikonal.math:radical #\x 3)
                   (eikonal.math:sup #\x 2)
                   (eikonal.math:delim "langle" #\x "rangle")
                   (eikonal.math:fence :paren #\x)
                   (eikonal.math:accent :hat #\x)
                   (eikonal.math:color :red #\x)
                   (eikonal.math:matrix (eikonal.math:row 1 2)
                                        (eikonal.math:row 3 4))
                   (eikonal.math:array-form '(:center :left)
                                            (eikonal.math:row 1 #\x))
                   (eikonal.math:big :sum 0 'n)
                   (eikonal.math:app "cos" #\x)
                   (eikonal.math:boxed (eikonal.math:frac #\a
                                                          #\b)))))
  (dolist (node nodes)
    (let* ((once (to-latex node))
           (twice (to-latex (parse once))))
      (check (format nil "往返稳定：~a" once)
             (string= once twice)
             (format nil "once=~s twice=~s" once twice)))))

;;; 不认识的命令要报错，而不是静默丢掉。
(let ((message (handler-case (progn (parse "\\notacommand{x}") nil)
                 (error (condition) (princ-to-string condition)))))
  (check "未知命令报错" (and message (search "不认识的命令" message))
         message))

(report-audit :label "LaTeX 导入")
(if (zerop *failures*)
    (progn (format t "~&@@@ LATEX-IMPORT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ LATEX-IMPORT-FAILED~%") (uiop:quit 1)))
