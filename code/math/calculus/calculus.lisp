;;;; eikonal.math.calculus -- 微分与向量微积分，建在 eikonal.math.base 上。
;;;;
;;;; 名字沿用 LaTeX physics 包的常用写法，但命令是普通函数、返回基本节点；
;;;; 页面存展开式。
(cl:in-package #:eikonal.math.calculus)

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defun %seq (&rest nodes) (apply #'seq nodes))
(defun %d () (upright "d"))
(defun %partial () (var "partial"))
(defun %nabla () (var "nabla"))

(defun %derivative (mark f x n)
  "d^n f / d x^n 或 ∂^n f / ∂x^n；MARK 是 d 或 ∂。"
  (let* ((power (and n (plusp n) (> n 1) n))
         (numerator (%seq (if power (sup mark power) mark) f))
         (denominator (%seq mark (if power (sup x power) x))))
    (frac numerator denominator)))

;;; ---------------------------------------------------------------------------
;;; 微分与导数
;;; ---------------------------------------------------------------------------

(defun dd (&optional content)
  "微分算子：直立 d；给 CONTENT 就是 d content（\\dd{x}）。"
  (if content (%seq (%d) content) (%d)))

(defun dv (f x &key (n 1))
  "全导数 d^n f / d x^n（physics 的 \\dv[n]{f}{x}）。"
  (%derivative (%d) f x n))

(defun pdv (f x &key (n 1))
  "偏导数 ∂^n f / ∂x^n（physics 的 \\pdv[n]{f}{x}）。"
  (%derivative (%partial) f x n))

;;; ---------------------------------------------------------------------------
;;; 向量微积分
;;; ---------------------------------------------------------------------------

(defun grad (&optional content)
  "梯度算符 ∇；给 CONTENT 是 ∇content。"
  (if content (%seq (%nabla) (spacing :thin) content) (%nabla)))

(defun divergence (&optional content)
  "散度 ∇·content（不叫 DIV，LaTeX 的 \\div 是除号）。"
  (let ((operator (%seq (%nabla) (var "cdot"))))
    (if content
        (%seq operator (spacing :thin) content)
        operator)))

(defun div (&optional content)
  "DIVERGENCE 的短别名（只在 Lisp 侧；LaTeX 导出仍是 ∇·）。"
  (divergence content))

(defun curl (&optional content)
  "旋度 ∇×content。"
  (let ((operator (%seq (%nabla) (var "times"))))
    (if content
        (%seq operator (spacing :thin) content)
        operator)))

(defun rot (&optional content)
  "CURL 的短别名（不少教材把旋度写作 rot）。"
  (curl content))

(defun laplacian (&optional content)
  "Laplacian ∇²content。"
  (let ((operator (sup (%nabla) 2)))
    (if content (%seq operator content) operator)))

(defun lap (&optional content)
  "LAPLACIAN 的短别名。"
  (laplacian content))

;;; ---------------------------------------------------------------------------
;;; 命令表：名字、参数表、说明（补全菜单/模板/文档共用）
;;; ---------------------------------------------------------------------------

(defparameter *calculus-commands*
  '(("dd"         (&optional content) "微分 d")
    ("dv"         (f x &key n)        "全导数 d^n f/dx^n")
    ("pdv"        (f x &key n)        "偏导数 ∂^n f/∂x^n")
    ("grad"       (&optional content) "梯度 ∇")
    ("divergence" (&optional content) "散度 ∇·")
    ("div"        (&optional content) "DIVERGENCE 的短别名")
    ("curl"       (&optional content) "旋度 ∇×")
    ("rot"        (&optional content) "CURL 的短别名")
    ("laplacian"  (&optional content) "Laplacian ∇²")
    ("lap"        (&optional content) "LAPLACIAN 的短别名"))
  "微积分命令：(名字 参数表 说明)。参数表只是给补全/文档看的形状说明。")

(defun calculus-command-names ()
  "微积分命令名（补全菜单用）。"
  (mapcar #'first *calculus-commands*))

(defun calculus-command-p (name)
  (and (assoc name *calculus-commands* :test #'string-equal) t))

;;; ---------------------------------------------------------------------------
;;; 页面构造器（.eikon）
;;; ---------------------------------------------------------------------------

(eval-when (:load-toplevel :execute)
  (dolist (entry *calculus-commands*)
    (let ((symbol (intern (string-upcase (first entry))
                          (find-package '#:eikonal.math.calculus))))
      (eikonal.page:define-page-operator
          symbol
        :provider :eikonal.math.calculus
        :documentation (format nil "calculus：~a" (third entry))))))
