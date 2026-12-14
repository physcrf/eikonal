;;; 审计 16：基本数学命令库（eikonal.math.base，base/）与物理命令
;;; （eikonal.math.physics，physics/）。
;;;
;;;   sbcl --non-interactive --load check-math-physics.lisp
;;;
;;; 三件事要钉住：
;;;   * 命令库把名字归一成一个条目（别名、大小写、符号/复合符号/函数/大算符/定界符）；
;;;   * 每条物理命令都排得出（盒宽为正、墨迹不是空的），且 LaTeX 导出是**能编译的**
;;;     命令（不是 \mathit{cdots} 那种斜体单词，也不是 \cdotE 那种粘死的控制词）；
;;;   * 命令展开成基本节点，所以页面存盘再读回来还是同一棵节点树（不依赖本系统）。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))
(asdf:load-asd (merge-pathnames "base/eikonal.math.base.asd" *root*))
(asdf:load-asd (merge-pathnames "physics/eikonal.math.physics.asd" *root*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (asdf:load-system "eikonal.math")
  (asdf:load-system "eikonal.math.base")
  (asdf:load-system "eikonal.math.physics"))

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

(check "已知缺口：neq/!= 不进命令库（Computer Modern 没有单字形），改走 physics 的 NE"
       (and (null (eikonal.math.base:find-math-command "neq"))
            (null (eikonal.math.base:find-math-command "!="))
            (eikonal.math.physics:physics-command-p "ne")))

(check "查名字大小写不敏感"
       (eq (eikonal.math.base:find-math-command "SIN")
           (eikonal.math.base:find-math-command "sin")))

(check "physics 命令只用 base 的命令（源码里没有 eikonal.math: 引用）"
       (let ((text (uiop:read-file-string
                    (merge-pathnames "physics/physics.lisp" *root*))))
         (null (search "eikonal.math:" text))))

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

;;; ---------------------------------------------------------------------------
;;; 物理命令：排得出、导出对
;;; ---------------------------------------------------------------------------

(defparameter *physics-cases*
  (list (list "qty"        (eikonal.math.physics:qty (eikonal.math:var "x"))
              "\\left(x\\right)")
        (list "abs"        (eikonal.math.physics:abs (eikonal.math:var "x"))
              "\\left|x\\right|")
        (list "norm"       (eikonal.math.physics:norm (eikonal.math:var "x"))
              "\\left\\|x\\right\\|")
        (list "dd"         (eikonal.math.physics:dd (eikonal.math:var "x"))
              "\\mathrm{d}x")
        (list "dv"         (eikonal.math.physics:dv (eikonal.math:var "f")
                                                     (eikonal.math:var "x"))
              "\\frac{\\mathrm{d}f}{\\mathrm{d}x}")
        (list "pdv"        (eikonal.math.physics:pdv (eikonal.math:var "f")
                                                      (eikonal.math:var "x"))
              "\\frac{\\partial f}{\\partial x}")
        (list "ket"        (eikonal.math.physics:ket (eikonal.math:var "psi"))
              "\\left|\\psi\\right\\rangle ")
        (list "bra"        (eikonal.math.physics:bra (eikonal.math:var "psi"))
              "\\left\\langle \\psi\\right|")
        (list "braket"     (eikonal.math.physics:braket (eikonal.math:var "a")
                                                         (eikonal.math:var "b"))
              "\\left\\langle a\\middle|b\\right\\rangle ")
        (list "comm"       (eikonal.math.physics:comm (eikonal.math:var "A")
                                                       (eikonal.math:var "B"))
              "\\left[A,B\\right]")
        (list "acomm"      (eikonal.math.physics:acomm (eikonal.math:var "A")
                                                        (eikonal.math:var "B"))
              "\\left\\{A,B\\right\\}")
        (list "Tr"         (eikonal.math.physics:Tr (eikonal.math:var "A"))
              "\\operatorname{Tr}\\left[A\\right]")
        (list "order"      (eikonal.math.physics:order (eikonal.math:var "x"))
              "O\\left(x\\right)")
        (list "grad"       (eikonal.math.physics:grad (eikonal.math:var "f"))
              "\\nabla\\,f")
        (list "laplacian"  (eikonal.math.physics:laplacian (eikonal.math:var "f"))
              "{\\nabla}^{2}f"))
  "每条物理命令：(名字 节点 期望的 LaTeX)。")

(dolist (case *physics-cases*)
  (destructuring-bind (label node expected) case
    (check (format nil "物理命令 ~a 导出为 ~a" label expected)
           (string= expected (latex node))
           (format nil "得到 ~a" (latex node)))
    (check (format nil "物理命令 ~a 排得出（宽度为正）" label)
           (plusp (width node))
           (format nil "宽度 ~a" (width node)))))

(check "dv/pdv 的 n 阶写法（d^n f / d x^n）"
       (and (string= "\\frac{{\\mathrm{d}}^{2}f}{\\mathrm{d}{x}^{2}}"
                     (latex (eikonal.math.physics:dv (eikonal.math:var "f")
                                                     (eikonal.math:var "x")
                                                     :n 2)))
            (string= "\\frac{{\\partial}^{2}f}{\\partial{x}^{2}}"
                     (latex (eikonal.math.physics:pdv (eikonal.math:var "f")
                                                      (eikonal.math:var "x")
                                                      :n 2)))))

(check "Tr 的大小写靠关键字选（Lisp 符号不分大小写）"
       (let ((upper (eikonal.math.physics:Tr (eikonal.math:var "A")))
             (lower (eikonal.math.physics:Tr (eikonal.math:var "A") :style :lower)))
         (and (search "Tr" (latex upper))
              (search "tr" (latex lower))
              (not (equal (latex upper) (latex lower))))))

(check "ne 导出成 \\neq，排版不报错（字形缺口已知）"
       (string= "a\\neq b"
                (latex (eikonal.math.physics:ne (eikonal.math:var "a")
                                                (eikonal.math:var "b")))))

(check "physics 命令表与实现一一对应"
       (every (lambda (entry)
                (fboundp (intern (string-upcase (first entry))
                                 (find-package "EIKONAL.MATH.PHYSICS"))))
              eikonal.math.physics:*physics-commands*))

;;; ---------------------------------------------------------------------------
;;; 页面往返：命令展开成基本节点
;;; ---------------------------------------------------------------------------

(check "物理命令的节点写成页面形式后读回一致（不依赖 eikonal.math.physics）"
       (let* ((node (eikonal.math.physics:braket (eikonal.math:var "a")
                                                 (eikonal.math:var "b")))
              (formula (eikonal.math:make-math-formula node :style :display))
              (form (make-load-form formula)))
         ;; 页面里的公式形式是 (make-math-formula <节点形式> …)；节点形式里不该出现
         ;; PHYSICS 包的名字：命令已经展开，页面因此能在没装 physics 的镜像里打开。
         (and (null (search "PHYSICS" (prin1-to-string form)))
              (search "DELIM" (prin1-to-string form)))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
