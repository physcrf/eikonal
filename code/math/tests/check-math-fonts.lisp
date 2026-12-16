;;; 审计 18：数学字母字体（黑板体/花体/哥特体/粗体）。
;;;
;;;   sbcl --non-interactive --load check-math-fonts.lisp
;;;
;;; 钉住：
;;;   * 命令展开成变体变量名（基本节点），不是新节点类；
;;;   * 排版宽度为正，LaTeX 导出/导入往返；
;;;   * 页面存盘的单个变体字也能导出回 LaTeX 命令；
;;;   * MathML 带 mathvariant，并能导回来。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))
(asdf:load-asd (merge-pathnames "base/eikonal.math.base.asd" *root*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (asdf:load-system "eikonal.math")
  (asdf:load-system "eikonal.math.base"))

(defparameter *formula-scale* 2/65536)

(defun formula (node) (eikonal.math:make-math-formula node :scale *formula-scale*))
(defun latex (node) (eikonal.math:formula->latex (formula node)))
(defun width (node) (eikonal.math:formula-size (formula node)))
(defun parse (string) (eikonal.math:latex-string->node string))
(defun reexport (string) (eikonal.math:node->latex (parse string)))

;;; ---------------------------------------------------------------------------
;;; 命令 -> LaTeX
;;; ---------------------------------------------------------------------------

(check "字体命令导出为 LaTeX 字体命令"
       (let ((r (eikonal.math:var "R"))
             (f (eikonal.math:var "F"))
             (g (eikonal.math:var "g"))
             (x (eikonal.math:var "x"))
             (a (eikonal.math:var "A")))
         (and (string= "\\mathbb{R}" (latex (eikonal.math:mathbb r)))
              (string= "\\mathcal{F}" (latex (eikonal.math:mathcal f)))
              (string= "\\mathfrak{g}" (latex (eikonal.math:mathfrak g)))
              (string= "\\mathbf{x}" (latex (eikonal.math:mathbf x)))
              (string= "\\boldsymbol{A}" (latex (eikonal.math:bm a)))
              (string= "\\boldsymbol{A}" (latex (eikonal.math:boldsymbol a))))))

(check "粗体的希腊字母导出为 \\boldsymbol{\\alpha}"
       (string= "\\boldsymbol{\\alpha}"
                (latex (eikonal.math:bm (eikonal.math:var "alpha")))))

(check "短别名与原命令同义"
       (let ((r (eikonal.math:var "R"))
             (f (eikonal.math:var "F"))
             (g (eikonal.math:var "g"))
             (x (eikonal.math:var "x")))
         (and (string= (latex (eikonal.math:bb r))
                       (latex (eikonal.math:mathbb r)))
              (string= (latex (eikonal.math:cal f))
                       (latex (eikonal.math:mathcal f)))
              (string= (latex (eikonal.math:frak g))
                       (latex (eikonal.math:mathfrak g)))
              (string= (latex (eikonal.math:bf x))
                       (latex (eikonal.math:mathbf x))))))

(check "多字母内容逐个换字体，数字/非字母原样"
       (let ((seq (eikonal.math:seq (eikonal.math:var "A")
                                    (eikonal.math:num 2)))
             (two (eikonal.math:seq (eikonal.math:var "A")
                                    (eikonal.math:var "B"))))
         (and (string= "\\mathbb{A}2" (latex (eikonal.math:mathbb seq)))
              (string= "\\mathbb{A}\\mathbb{B}" (latex (eikonal.math:mathbb two))))))

(check "黑板体没有的希腊字母保持原样"
       (string= "\\alpha"
                (latex (eikonal.math:mathbb (eikonal.math:var "alpha")))))

(check "所有字体命令都排得出（宽度为正）"
       (let ((r (eikonal.math:var "R"))
             (a (eikonal.math:var "A")))
         (every (lambda (node) (plusp (width node)))
                (list (eikonal.math:mathbb r)
                      (eikonal.math:mathcal r)
                      (eikonal.math:mathfrak r)
                      (eikonal.math:mathbf a)
                      (eikonal.math:bm a)
                      (eikonal.math:boldsymbol a)))))

;;; ---------------------------------------------------------------------------
;;; LaTeX 导入 / 往返
;;; ---------------------------------------------------------------------------

(check "LaTeX 字体命令导入后再导出"
       (and (string= "\\mathbb{R}" (reexport "\\mathbb{R}"))
            (string= "\\mathcal{F}" (reexport "\\mathcal{F}"))
            (string= "\\mathfrak{g}" (reexport "\\mathfrak{g}"))
            (string= "\\mathbf{x}" (reexport "\\mathbf{x}"))
            (string= "\\boldsymbol{A}" (reexport "\\bm{A}"))
            (string= "\\boldsymbol{\\alpha}" (reexport "\\boldsymbol{\\alpha}"))
            (string= "{\\mathbb{R}}^{n}" (reexport "\\mathbb{R}^{n}"))))

(check "页面存盘的单个变体字（ℝ）导出回 \\mathbb{R}"
       (string= "\\mathbb{R}"
                (latex (eikonal.math:var (string (code-char #x211D))))))

;;; ---------------------------------------------------------------------------
;;; 页面形式与 MathML
;;; ---------------------------------------------------------------------------

(check "字体命令展开成基本节点：页面形式里没有 MATHBB/新节点名"
       (let* ((node (eikonal.math:mathbb (eikonal.math:var "R")))
              (formula (eikonal.math:make-math-formula node :style :display))
              (form (make-load-form formula)))
         (and (null (search "MATHBB" (prin1-to-string form)))
              (null (search "MATH-ALPHABET" (prin1-to-string form))))))

(check "MathML 导出带 mathvariant，导入能还原"
       (let* ((node (eikonal.math:mathbb (eikonal.math:var "R")))
              (mathml (eikonal.math:node->mathml node)))
         (and (search "mathvariant=\"double-struck\"" mathml)
              (search ">R<" mathml)
              (eikonal.math:node-equal
               node
               (eikonal.math:mathml-string->node
                (format nil "<math>~a</math>" mathml))))))

;;; ---------------------------------------------------------------------------
;;; 页面白名单与命令目录
;;; ---------------------------------------------------------------------------

(check "字体命令登记成页面操作符，provider 是 eikonal.math"
       (every (lambda (symbol)
                (and (eikonal.page:page-operator-p symbol)
                     (equal "eikonal.math"
                            (eikonal.page:page-operator-provider symbol))))
              '(eikonal.math:math-alphabet
                eikonal.math:mathbb
                eikonal.math:bb
                eikonal.math:mathcal
                eikonal.math:cal
                eikonal.math:mathfrak
                eikonal.math:frak
                eikonal.math:mathbf
                eikonal.math:bf
                eikonal.math:bm
                eikonal.math:boldsymbol)))

(check "基本命令目录里登记了字体命令"
       (every (lambda (name)
                (eq :structure
                    (eikonal.math.base:math-command-kind
                     (eikonal.math.base:find-math-command name))))
              '("mathbb" "bb" "mathcal" "cal" "mathfrak" "frak"
                "mathbf" "bf" "bm" "boldsymbol" "math-alphabet")))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
