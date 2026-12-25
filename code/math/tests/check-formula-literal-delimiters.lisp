;;; 审计：逐字定界符输入（`*FORMULA-AUTO-PAIR-DELIMITERS-P*` 设成 NIL）。
;;;
;;;   sbcl --non-interactive --load check-formula-literal-delimiters.lisp
;;;
;;; TeXmacs 数学模式默认自动配对，本实现也以 T 为默认；这个文件显式把它设成 NIL，
;;; 覆盖逐键路径：`(` 只插入一个 `(LDELIM "(")` 原子，不会同时生成一个看不见的 `)`；
;;; 闭括号也只由用户按键产生。这样调试输入引擎时可以逐键观察 `f`、`f(`、`f(x`、
;;; `f(x)` 的中间态。变量设 T 时仍走配对 FENCE。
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


(defun fresh-state ()
  (eikonal.math:ensure-formula-edit-state (eikonal.editor.api:make-view-state)))

(defun typed (string &optional (initial (eikonal.math:empty)))
  "Type STRING one character at a time; return (values EXPRESSION STATE)."
  (let* ((formula (eikonal.math:make-math-formula initial))
         (state (fresh-state)))
    (eikonal.math:formula-editor-focus state formula nil)
    (loop for character across string
          do (eikonal.math:formula-editor-type-character state character))
    (values (eikonal.math:formula-expression
             (eikonal.math:formula-edit-state-formula state))
            state)))

(check "TeXmacs 式自动配对默认开启"
       (not (null eikonal.math:*formula-auto-pair-delimiters-p*))
       (format nil "~s" eikonal.math:*formula-auto-pair-delimiters-p*))

;; 本文件专门覆盖逐字定界符路径；显式关掉自动配对。
(setf eikonal.math:*formula-auto-pair-delimiters-p* nil)

(check "逐字模式显式关闭自动配对"
       (null eikonal.math:*formula-auto-pair-delimiters-p*)
       (format nil "~s" eikonal.math:*formula-auto-pair-delimiters-p*))

(check "只按 ( 只得到 ( 一个字符"
       (equal (typed "(") '(ldelim "("))
       (format nil "~s" (typed "(")))

(check "按 () 得到两个独立的字符原子"
       (equal (typed "()") '(list (ldelim "(") (ldelim ")")))
       (format nil "~s" (typed "()")))

(check "f(x 停在未闭合状态，不自动补 )"
       (equal (typed "f(x") '(list f (ldelim "(") x))
       (format nil "~s" (typed "f(x")))

(check "f(x) 的闭括号由用户按键产生"
       (equal (typed "f(x)") '(list f (ldelim "(") x (ldelim ")")))
       (format nil "~s" (typed "f(x)")))

(check "f(x)=1 逐字键入后的完整表达式（平坦序列）"
       (equal (typed "f(x)=1") '(list f (ldelim "(") x (ldelim ")") = 1))
       (format nil "~s" (typed "f(x)=1")))

(check "全角括号也折叠成 ASCII 单字符"
       (equal (typed "（x）") '(list (ldelim "(") x (ldelim ")")))
       (format nil "~s" (typed "（x）")))

(check "多余的 ) 也按用户输入显示，不被吞掉"
       (equal (typed ")") '(ldelim ")"))
       (format nil "~s" (typed ")")))

(check "复合格后按 ( 只追加一个 ( 原子"
       (equal (typed "x^2(") '(list (sup x 2) (ldelim "(")))
       (format nil "~s" (typed "x^2(")))

(multiple-value-bind (expression state) (typed "f(x")
  (declare (ignore expression))
  (check "f(x 的焦点在 x 上"
         (equal (eikonal.math:formula-edit-state-path state) '(2))
         (format nil "~s" (eikonal.math:formula-edit-state-path state))))

(multiple-value-bind (expression state) (typed "f(x)")
  (declare (ignore expression))
  (check "f(x) 后焦点停在右括号原子之后"
         (equal (eikonal.math:formula-edit-state-path state) '(3))
         (format nil "path=~s offset=~s"
                 (eikonal.math:formula-edit-state-path state)
                 (eikonal.math:formula-edit-state-offset state))))

(check "右括号后继续键入仍按相邻因子处理"
       (equal (typed "f(x)+1")
              '(+ (list f (ldelim "(") x (ldelim ")")) 1))
       (format nil "~s" (typed "f(x)+1")))

;;; LDELIM 必须有真实盒和光标几何，否则调试模式里按了 `(` 看不到光标。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:seq (eikonal.math:var "f") (eikonal.math:ldelim "(") (eikonal.math:var "x") (eikonal.math:ldelim ")")) #\= 1)
                 :scale 1))
       (width (eikonal.math::formula-box-width
               (eikonal.math::formula-box formula))))
  (check "LDELIM 公式能排版"
         (plusp width)
         (format nil "width=~s" width))
  (multiple-value-bind (x top bottom)
      (eikonal.math::formula-caret-local-box formula '(0 1) 0)
    (check "左括号 LDELIM 有公式内的光标盒"
           (and (numberp x) (<= 0 x width) (< top bottom))
           (format nil "x=~s top=~s bottom=~s width=~s" x top bottom width)))
  (check "LDELIM 是方向键可停留的内容叶"
         (eikonal.math::formula-content-leaf-path-p formula '(0 1))
         (format nil "~s"
                 (eikonal.math::formula-content-leaf-paths
                  (eikonal.math:formula-expression formula)))))

(multiple-value-bind (expression state) (typed "f(")
  (declare (ignore expression))
  (eikonal.math:formula-editor-backspace state)
  ;; 2026-12-25 ME1 作者确认：literal delimiter 属于“删内容”，序列里删空
  ;; 即摘格，不再留下只占宽的 (EMPTY)；只剩一格时塌成该格。
  (check "LDELIM 上退格摘格并塌成 f"
         (equal (eikonal.math:formula-expression
                 (eikonal.math:formula-edit-state-formula state))
                'f)
         (format nil "~s"
                 (eikonal.math:formula-expression
                  (eikonal.math:formula-edit-state-formula state)))))

;;; 旧的配对路径仍然可用；现有输入审计显式绑定这个变量来覆盖它。
(let ((eikonal.math:*formula-auto-pair-delimiters-p* t))
  (check "变量设 T 时 ( 仍生成配对 FENCE"
         (equal (typed "(") '(fence :paren (empty)))
         (format nil "~s" (typed "(")))
  (check "变量设 T 时 f(x 仍是相邻 FENCE"
         (equal (typed "f(x") '(list f (fence :paren x)))
         (format nil "~s" (typed "f(x"))))

(report-audit :label "逐字定界符输入检查")
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
