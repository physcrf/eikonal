;;; 审计：Presentation MathML -> 公式节点（P7）。
;;;
;;;   sbcl --non-interactive --load check-mathml-import.lisp
;;;
;;; 覆盖 exporter 能产生的子集 + 最小 XML reader（属性/实体/自闭合/注释）。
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

(defun parse (string) (eikonal.math:mathml-string->node string))
(defun form-of (string) (eikonal.math:node->form (parse string)))
(defun to-mathml (node) (eikonal.math:node->mathml node))

(defmacro check-form (label expected string)
  `(let ((actual (form-of ,string)))
     (check ,label (equal ,expected actual)
            (format nil "expected ~s, got ~s" ,expected actual))))

(check-form "分式" '(eikonal.math:frac #\a
                                       #\b)
            "<mfrac><mi>a</mi><mi>b</mi></mfrac>")
(check-form "根号" '(eikonal.math:radical #\x nil)
            "<msqrt><mi>x</mi></msqrt>")
(check-form "带指数根号" '(eikonal.math:radical #\x 3)
            "<mroot><mi>x</mi><mn>3</mn></mroot>")
(check-form "上标" '(eikonal.math:sup #\x 2)
            "<msup><mi>x</mi><mn>2</mn></msup>")
(check-form "下标" '(eikonal.math:sub #\x #\i)
            "<msub><mi>x</mi><mi>i</mi></msub>")
(check-form "上下标" '(eikonal.math:sup (eikonal.math:sub #\x 1) 2)
            "<msubsup><mi>x</mi><mn>1</mn><mn>2</mn></msubsup>")
(check-form "Σ 大算符" '(eikonal.math:big #\∑ 0 #\n)
            "<munderover><mo>∑</mo><mn>0</mn><mi>n</mi></munderover>")
(check-form "∫ 大算符" '(eikonal.math:big #\∫ 0 1)
            "<msubsup><mo>∫</mo><mn>0</mn><mn>1</mn></msubsup>")
(check-form "重音" '(eikonal.math:accent :hat #\x)
            "<mover accent=\"true\"><mi>x</mi><mo>ˆ</mo></mover>")
(check-form "颜色" '(eikonal.math:color "red" #\x)
            "<mstyle mathcolor=\"red\"><mi>x</mi></mstyle>")
(check-form "盒子" '(eikonal.math:boxed #\x)
            "<menclose notation=\"box\"><mi>x</mi></menclose>")
(check-form "间距" '(eikonal.math:spc :thin)
            "<mspace width=\"0.1667em\"/>")
(check-form "空槽" '(eikonal.math:empty)
            "<mspace width=\"0.5em\"/>")
(check-form "实体解码" '(eikonal.math:text "a & b")
            "<mtext>a &amp; b</mtext>")
(check-form "自闭合标签" '(eikonal.math:seq #\x
                                           (eikonal.math:spc :thin))
            "<mrow><mi>x</mi><mspace width=\"0.1667em\"/></mrow>")
(check-form "注释被忽略" '#\x
            "<mrow><!-- hi --><mi>x</mi></mrow>")

;;; 表格
(check-form "矩阵" '(eikonal.math:matrix (eikonal.math:row 1 2)
                                         (eikonal.math:row 3 4))
            (concatenate 'string
                         "<mtable><mtr><mtd><mn>1</mn></mtd><mtd><mn>2</mn></mtd></mtr>"
                         "<mtr><mtd><mn>3</mn></mtd><mtd><mn>4</mn></mtd></mtr></mtable>"))
(check-form "对齐数组" '(eikonal.math:array-form
                         '(:left :right)
                         (eikonal.math:row #\x
                                           #\y))
            (concatenate 'string
                         "<mtable columnalign=\"left right\"><mtr>"
                         "<mtd><mi>x</mi></mtd><mtd><mi>y</mi></mtd></mtr></mtable>"))

;;; 前置脚本
(check-form "前置下标" '(eikonal.math:lsub #\i
                                          #\x)
            (concatenate 'string
                         "<mmultiscripts><mi>x</mi><mprescripts/>"
                         "<mi>i</mi><none/></mmultiscripts>"))

;;; 规范化往返：导出 -> 导入 -> 再导出，字符串应不变。
(let ((nodes (list (eikonal.math:frac #\a #\b)
                   (eikonal.math:radical #\x 3)
                   (eikonal.math:sup #\x 2)
                   (eikonal.math:big #\∑ 0 #\n)
                   (eikonal.math:big #\∫ 0 1)
                   (eikonal.math:fence :paren #\x)
                   (eikonal.math:delim "langle" #\x "rangle")
                   (eikonal.math:accent :hat #\x)
                   (eikonal.math:wide :bar #\x)
                   (eikonal.math:color :red #\x)
                   (eikonal.math:style :display #\x)
                   (eikonal.math:matrix (eikonal.math:row 1 2)
                                        (eikonal.math:row 3 4))
                   (eikonal.math:array-form '(:center :left)
                                            (eikonal.math:row 1 #\x))
                   (eikonal.math:application 'cos #\x)
                   (eikonal.math:spc :thin)
                   (eikonal.math:empty)
                   (eikonal.math:boxed (eikonal.math:frac #\a
                                                          #\b))
                   (eikonal.math:lscripts #\i 2
                                          #\x))))
  (dolist (node nodes)
    (let* ((once (to-mathml node))
           (twice (to-mathml (parse once))))
      (check (format nil "往返稳定：~a" once)
             (string= once twice)
             (format nil "once=~s twice=~s" once twice)))))

;;; 不认识的元素要报错。
(let ((message (handler-case (progn (parse "<foo><mi>x</mi></foo>") nil)
                 (error (condition) (princ-to-string condition)))))
  (check "未知元素报错" (and message (search "不认识的 MathML 元素" message))
         message))

(report-audit :label "MathML 导入")
(if (zerop *failures*)
    (progn (format t "~&@@@ MATHML-IMPORT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ MATHML-IMPORT-FAILED~%") (uiop:quit 1)))
