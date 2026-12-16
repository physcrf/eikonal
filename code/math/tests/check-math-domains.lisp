;;; 审计 16：基本数学命令库（eikonal.math.base，base/）与三个领域包
;;; （notation/calculus/quantum）。
;;;
;;;   sbcl --non-interactive --load check-math-domains.lisp
;;;
;;; 要钉住的事：
;;;   * 命令库把名字归一成一个条目（别名、大小写、符号/复合符号/函数/大算符/定界符）；
;;;   * 每条领域命令都排得出（盒宽为正、墨迹不是空的），且 LaTeX 导出是**能编译的**
;;;     命令（不是 \mathit{cdots} 那种斜体单词，也不是 \cdotE 那种粘死的控制词）；
;;;   * 命令展开成基本节点，所以页面存盘再读回来还是同一棵节点树（不依赖领域包）；
;;;   * 短别名与原命令同义。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))
(asdf:load-asd (merge-pathnames "base/eikonal.math.base.asd" *root*))
(asdf:load-asd (merge-pathnames "notation/eikonal.math.notation.asd" *root*))
(asdf:load-asd (merge-pathnames "calculus/eikonal.math.calculus.asd" *root*))
(asdf:load-asd (merge-pathnames "quantum/eikonal.math.quantum.asd" *root*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (asdf:load-system "eikonal.math")
  (asdf:load-system "eikonal.math.base")
  (asdf:load-system "eikonal.math.notation")
  (asdf:load-system "eikonal.math.calculus")
  (asdf:load-system "eikonal.math.quantum"))

;;; ---------------------------------------------------------------------------
;;; 命令库
;;; ---------------------------------------------------------------------------

(check "基本命令库认识符号、补充符号、复合符号、函数、大算符、定界符"
       (and (eq :symbol (eikonal.math.base:math-command-kind
                         (eikonal.math.base:find-math-command "leq")))
            (eq :symbol (eikonal.math.base:math-command-kind
                         (eikonal.math.base:find-math-command "uparrow")))
            (eq :composite (eikonal.math.base:math-command-kind
                            (eikonal.math.base:find-math-command "cdots")))
            (eq :function (eikonal.math.base:math-command-kind
                           (eikonal.math.base:find-math-command "sin")))
            (eq :big (eikonal.math.base:math-command-kind
                      (eikonal.math.base:find-math-command "sum")))
            (eq :fence (eikonal.math.base:math-command-kind
                        (eikonal.math.base:find-math-command "langle")))))

(check "同名撞车时一元算符赢，大算符改用 big- 前缀"
       (and (eq :symbol (eikonal.math.base:math-command-kind
                         (eikonal.math.base:find-math-command "cap")))
            (eq :big (eikonal.math.base:math-command-kind
                      (eikonal.math.base:find-math-command "big-cap")))
            (eq :big (eikonal.math.base:math-command-kind
                      (eikonal.math.base:find-math-command "int")))))

(check "别名归一到正式名字（to/le/ge/Re/Im/dots、<= 之类的 ASCII 写法）"
       (equal (mapcar (lambda (name)
                        (eikonal.math.base:math-command-name
                         (eikonal.math.base:find-math-command name)))
                      '("to" "le" "Re" "dots" "<="))
              '("rightarrow" "leq" "frak-R" "ldots" "leq")))

(check "已知缺口：neq/!= 不进命令库（Computer Modern 没有单字形），改走 notation 的 NE"
       (and (null (eikonal.math.base:find-math-command "neq"))
            (null (eikonal.math.base:find-math-command "!="))
            (eikonal.math.notation:notation-command-p "ne")))

(check "查名字大小写不敏感"
       (eq (eikonal.math.base:find-math-command "SIN")
           (eikonal.math.base:find-math-command "sin")))

(check "领域包只用 base 的命令（源码里没有 eikonal.math: 核心引用）"
       (every (lambda (path)
                (let ((text (uiop:read-file-string (merge-pathnames path *root*))))
                  (null (search "eikonal.math:" text))))
              '("notation/notation.lisp"
                "calculus/calculus.lisp"
                "quantum/quantum.lisp"
                "units/units.lisp"
                "tensor/tensor.lisp"
                "probability/probability.lisp"
                "chemistry/chemistry.lisp"
                "linear/linear.lisp")))

(check "命令名列表覆盖补全菜单（只留字母数字名字）"
       (let ((names (eikonal.math.base:math-command-completion-names)))
         (and (> (length names) 200)
              (every (lambda (name)
                       (every (lambda (character)
                                (or (alpha-char-p character)
                                    (digit-char-p character)))
                              name))
                     names))))

;;; ---------------------------------------------------------------------------
;;; 补充符号：箭头要画得出来、导出成真命令
;;; ---------------------------------------------------------------------------

(defparameter *formula-scale* 2/65536)

(defun formula (node) (eikonal.math:make-math-formula node :scale *formula-scale*))
(defun latex (node) (eikonal.math:formula->latex (formula node)))
(defun width (node) (eikonal.math:formula-size (formula node)))

(check "补充表里的箭头排得出（宽度为正）且导出成 \\uparrow 一族"
       (let ((up (eikonal.math:var "uparrow"))
             (down (eikonal.math:var "downarrow")))
         (and (plusp (width up))
              (plusp (width down))
              (string= "\\uparrow" (latex up))
              (string= "\\downarrow" (latex down)))))

(check "合成符号的 LaTeX 是真命令（cdots 不是 \\mathit{cdots}）"
       (and (string= "\\cdots" (latex (eikonal.math:var "cdots")))
            (string= "\\ldots" (latex (eikonal.math:var "dots")))))

(check "序列拼接不会粘死控制词（\\cdot 与 \\nabla 后面跟字母时补空格）"
       (let ((fragment (latex (eikonal.math:seq (eikonal.math:var "nabla")
                                                (eikonal.math:var "cdot")
                                                (eikonal.math:var "E")))))
         (and (null (search "cdotE" fragment))
              (search "cdot" fragment))))

(check "短别名与原命令给出同一节点/同一 LaTeX"
       (let ((x (eikonal.math:var "x"))
             (f (eikonal.math:var "f"))
             (a (eikonal.math:var "A"))
             (b (eikonal.math:var "B")))
         (and (string= (latex (eikonal.math.notation:q x))
                       (latex (eikonal.math.notation:qty x)))
              (string= (latex (eikonal.math.notation:ord x))
                       (latex (eikonal.math.notation:order x)))
              (string= (latex (eikonal.math.calculus:div f))
                       (latex (eikonal.math.calculus:divergence f)))
              (string= (latex (eikonal.math.calculus:rot f))
                       (latex (eikonal.math.calculus:curl f)))
              (string= (latex (eikonal.math.calculus:lap f))
                       (latex (eikonal.math.calculus:laplacian f)))
              (string= (latex (eikonal.math.quantum:acomm a b))
                       (latex (eikonal.math.quantum:comm a b :form :anticommutator))))))

;;; ---------------------------------------------------------------------------
;;; 领域命令：排得出、导出对
;;; ---------------------------------------------------------------------------

(defparameter *domain-cases*
  (list (list "qty"        (eikonal.math.notation:qty (eikonal.math:var "x"))
              "\\left(x\\right)")
        (list "abs"        (eikonal.math.notation:abs (eikonal.math:var "x"))
              "\\left|x\\right|")
        (list "norm"       (eikonal.math.notation:norm (eikonal.math:var "x"))
              "\\left\\|x\\right\\|")
        (list "dd"         (eikonal.math.calculus:dd (eikonal.math:var "x"))
              "\\mathrm{d}x")
        (list "dv"         (eikonal.math.calculus:dv (eikonal.math:var "f")
                                                      (eikonal.math:var "x"))
              "\\frac{\\mathrm{d}f}{\\mathrm{d}x}")
        (list "pdv"        (eikonal.math.calculus:pdv (eikonal.math:var "f")
                                                       (eikonal.math:var "x"))
              "\\frac{\\partial f}{\\partial x}")
        (list "ket"        (eikonal.math.quantum:ket (eikonal.math:var "psi"))
              "\\left|\\psi\\right\\rangle ")
        (list "bra"        (eikonal.math.quantum:bra (eikonal.math:var "psi"))
              "\\left\\langle \\psi\\right|")
        (list "braket"     (eikonal.math.quantum:braket (eikonal.math:var "a")
                                                         (eikonal.math:var "b"))
              "\\left\\langle a\\middle|b\\right\\rangle ")
        (list "expval"     (eikonal.math.quantum:expval (eikonal.math:var "A"))
              "\\left\\langle A\\right\\rangle ")
        (list "expval*"    (eikonal.math.quantum:expval* (eikonal.math:var "A"))
              "⟨A⟩")
        (list "expval* 显式"
              (eikonal.math.quantum:expval* (eikonal.math:var "A")
                                            (eikonal.math:var "psi"))
              "⟨\\psi|A|\\psi⟩")
        (list "expval 显式"
              (eikonal.math.quantum:expval (eikonal.math:var "A")
                                           (eikonal.math:var "psi"))
              "\\left\\langle \\psi\\middle|A\\middle|\\psi\\right\\rangle ")
        (list "ev"         (eikonal.math.quantum:ev (eikonal.math:var "A"))
              "\\left\\langle A\\right\\rangle ")
        (list "ev*"        (eikonal.math.quantum:ev* (eikonal.math:var "A"))
              "⟨A⟩")
        (list "mel"        (eikonal.math.quantum:mel (eikonal.math:var "a")
                                                      (eikonal.math:var "A")
                                                      (eikonal.math:var "b"))
              "\\left\\langle a\\middle|A\\middle|b\\right\\rangle ")
        (list "comm"       (eikonal.math.quantum:comm (eikonal.math:var "A")
                                                       (eikonal.math:var "B"))
              "\\left[A,B\\right]")
        (list "acomm"      (eikonal.math.quantum:acomm (eikonal.math:var "A")
                                                        (eikonal.math:var "B"))
              "\\left\\{A,B\\right\\}")
        (list "tr"         (eikonal.math.quantum:tr (eikonal.math:var "A"))
              "\\operatorname{tr}\\left[A\\right]")
        (list "tr*"        (eikonal.math.quantum:tr* (eikonal.math:var "A"))
              "\\operatorname{Tr}\\left[A\\right]")
        (list "order"      (eikonal.math.notation:order (eikonal.math:var "x"))
              "O\\left(x\\right)")
        (list "grad"       (eikonal.math.calculus:grad (eikonal.math:var "f"))
              "\\nabla\\,f")
        (list "laplacian"  (eikonal.math.calculus:laplacian (eikonal.math:var "f"))
              "{\\nabla}^{2}f"))
  "每条领域命令：(名字 节点 期望的 LaTeX)。")

(dolist (case *domain-cases*)
  (destructuring-bind (label node expected) case
    (check (format nil "领域命令 ~a 导出为 ~a" label expected)
           (string= expected (latex node))
           (format nil "得到 ~a" (latex node)))
    (check (format nil "领域命令 ~a 排得出（宽度为正）" label)
           (plusp (width node))
           (format nil "宽度 ~a" (width node)))))

(check "dv/pdv 的 n 阶写法（d^n f / d x^n）"
       (and (string= "\\frac{{\\mathrm{d}}^{2}f}{\\mathrm{d}{x}^{2}}"
                     (latex (eikonal.math.calculus:dv (eikonal.math:var "f")
                                                      (eikonal.math:var "x")
                                                      :n 2)))
            (string= "\\frac{{\\partial}^{2}f}{\\partial{x}^{2}}"
                     (latex (eikonal.math.calculus:pdv (eikonal.math:var "f")
                                                       (eikonal.math:var "x")
                                                       :n 2)))))

(check "tr 默认小写，:style 仍可切换大小写（Lisp 符号不分大小写）"
       (let ((lower (eikonal.math.quantum:tr (eikonal.math:var "A")))
             (upper (eikonal.math.quantum:tr (eikonal.math:var "A") :style :upper)))
         (and (string= "\\operatorname{tr}\\left[A\\right]" (latex lower))
              (string= "\\operatorname{Tr}\\left[A\\right]" (latex upper))
              (not (equal (latex lower) (latex upper))))))

(check "tr*/trace* 是大写星号变体"
       (let ((a (eikonal.math:var "A")))
         (and (string= (latex (eikonal.math.quantum:tr a :style :upper))
                       (latex (eikonal.math.quantum:tr* a)))
              (string= (latex (eikonal.math.quantum:trace a :style :upper))
                       (latex (eikonal.math.quantum:trace* a)))
              (string= "\\operatorname{Tr}\\left[A\\right]"
                       (latex (eikonal.math.quantum:tr* a)))
              (string= "\\operatorname{Tr}\\left[A\\right]"
                       (latex (eikonal.math.quantum:trace* a))))))

(check "expval/ev 同结构；expval*/ev* 同结构；ev 省略 state 是 ⟨A⟩"
       (let ((a (eikonal.math:var "A"))
             (psi (eikonal.math:var "psi")))
         (and (string= (latex (eikonal.math.quantum:expval a))
                       (latex (eikonal.math.quantum:ev a)))
              (string= (latex (eikonal.math.quantum:expval a psi))
                       (latex (eikonal.math.quantum:ev a psi)))
              (string= (latex (eikonal.math.quantum:expval* a))
                       (latex (eikonal.math.quantum:ev* a)))
              (string= (latex (eikonal.math.quantum:expval* a psi))
                       (latex (eikonal.math.quantum:ev* a psi))))))

(check "expval* 是固定高度尖括号，expval 是自适应定界符"
       (let ((a (eikonal.math:var "A"))
             (psi (eikonal.math:var "psi")))
         (let ((fixed (latex (eikonal.math.quantum:expval* a psi)))
               (sized (latex (eikonal.math.quantum:expval a psi))))
           (and (null (search "\\left" fixed))
                (null (search "\\right" fixed))
                (search "⟨" fixed)
                (and (search "\\left" sized) t)
                (and (search "\\right" sized) t)))))

(check "mel 是 matrixelement，左右状态可以不同"
       (let ((left (eikonal.math:var "a"))
             (operator (eikonal.math:var "A"))
             (right (eikonal.math:var "b")))
         (not (string= (latex (eikonal.math.quantum:mel left operator right))
                       (latex (eikonal.math.quantum:expval operator right))))))

(check "ne 导出成 \\neq，排版不报错（字形缺口已知）"
       (string= "a\\neq b"
                (latex (eikonal.math.notation:ne (eikonal.math:var "a")
                                                 (eikonal.math:var "b")))))

(check "三个领域包的命令表与实现一一对应"
       (every (lambda (pair)
                (destructuring-bind (package-name table) pair
                  (every (lambda (entry)
                           (fboundp (intern (string-upcase (first entry))
                                            (find-package package-name))))
                         table)))
              (list (list "EIKONAL.MATH.NOTATION"
                          eikonal.math.notation:*notation-commands*)
                    (list "EIKONAL.MATH.CALCULUS"
                          eikonal.math.calculus:*calculus-commands*)
                    (list "EIKONAL.MATH.QUANTUM"
                          eikonal.math.quantum:*quantum-commands*))))

(check "页面操作符的 provider 是领域包"
       (and (equal "eikonal.math.notation"
                   (eikonal.page:page-operator-provider 'eikonal.math.notation:qty))
            (equal "eikonal.math.calculus"
                   (eikonal.page:page-operator-provider 'eikonal.math.calculus:dv))
            (equal "eikonal.math.quantum"
                   (eikonal.page:page-operator-provider 'eikonal.math.quantum:bra))))

;;; ---------------------------------------------------------------------------
;;; 页面往返：命令展开成基本节点
;;; ---------------------------------------------------------------------------

(check "领域命令的节点写成页面形式后读回一致（不依赖 eikonal.math.quantum）"
       (let* ((node (eikonal.math.quantum:braket (eikonal.math:var "a")
                                                 (eikonal.math:var "b")))
              (formula (eikonal.math:make-math-formula node :style :display))
              (form (make-load-form formula)))
         ;; 页面里的公式形式是 (make-math-formula <节点形式> …)；节点形式里不该出现
         ;; QUANTUM 包的名字：命令已经展开，页面因此能在没装 quantum 的镜像里打开。
         (and (null (search "QUANTUM" (prin1-to-string form)))
              (search "DELIM" (prin1-to-string form)))))

;;; ---------------------------------------------------------------------------
;;; physics 聚合包已经退役
;;; ---------------------------------------------------------------------------

(check "eikonal.math.physics 已退役：系统与包都不在"
       (and (null (asdf:find-system "eikonal.math.physics" nil))
            (null (find-package "EIKONAL.MATH.PHYSICS"))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
