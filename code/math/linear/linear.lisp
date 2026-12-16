;;;; eikonal.math.linear -- 向量/矩阵运算记号，建在 eikonal.math.base 上。
(cl:in-package #:eikonal.math.linear)

(defun %seq (&rest nodes) (apply #'seq nodes))

(defun %unary-operator (name content)
  (seq (operator name) (delim "(" content ")")))

;;; ---------------------------------------------------------------------------
;;; 矩阵记号
;;; ---------------------------------------------------------------------------

(defun transpose (content)
  "转置：content^⊤。"
  (sup content (var "top")))

(defun trans (content)
  "TRANSPOSE 的短别名。"
  (transpose content))

(defun inverse (content)
  "逆：content^-1。"
  (sup content (num -1)))

(defun inv (content)
  "INVERSE 的短别名。"
  (inverse content))

(defun determinant (content)
  "行列式：det(content)。"
  (%unary-operator "det" content))

(defun rank (content)
  "秩：rank(content)。"
  (%unary-operator "rank" content))

(defun rk (content)
  "RANK 的短别名。"
  (rank content))

;;; ---------------------------------------------------------------------------
;;; 向量运算
;;; ---------------------------------------------------------------------------

(defun dot (a b)
  "点积：a · b。"
  (seq a (var "cdot") b))

(defun cross (a b)
  "叉积：a × b。"
  (seq a (var "times") b))

;;; ---------------------------------------------------------------------------
;;; 命令表
;;; ---------------------------------------------------------------------------

(defparameter *linear-commands*
  '(("transpose"   (content) "转置 A^⊤")
    ("trans"       (content) "TRANSPOSE 的短别名")
    ("inverse"     (content) "逆 A^-1")
    ("inv"         (content) "INVERSE 的短别名")
    ("determinant" (content) "行列式 det(A)")
    ("rank"        (content) "秩 rank(A)")
    ("rk"          (content) "RANK 的短别名")
    ("dot"         (a b)     "点积 a·b")
    ("cross"       (a b)     "叉积 a×b"))
  "线性代数命令：(名字 参数表 说明)。")

(defun linear-command-names ()
  (mapcar #'first *linear-commands*))

(defun linear-command-p (name)
  (and (assoc name *linear-commands* :test #'string-equal) t))

;;; ---------------------------------------------------------------------------
;;; 页面构造器
;;; ---------------------------------------------------------------------------

(eval-when (:load-toplevel :execute)
  (dolist (entry *linear-commands*)
    (let ((symbol (intern (string-upcase (first entry))
                          (find-package '#:eikonal.math.linear))))
      (eikonal.page:define-page-operator
          symbol
        :provider :eikonal.math.linear
        :documentation (format nil "linear：~a" (third entry))))))
