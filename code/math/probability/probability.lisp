;;;; eikonal.math.probability -- 概率与统计记号，建在 eikonal.math.base 上。
;;;;
;;;; 期望 E[X]、概率 P(A) 用黑板体；Var/Cov/SD 用直立算符；条件概率中间用 MID
;;;; 写竖线，使它在同一对括号里（LaTeX 的 \middle|）。
(cl:in-package #:eikonal.math.probability)

(defun %variance-symbol ()
  "默认的 σ²（正态分布缺省方差）。每次新建节点，避免两棵树共享同一个对象。"
  (sup (var "sigma") (num 2)))

(defun %delim (content &key (open "(") (close ")"))
  (delim open content close))

(defun %comma (a b)
  (seq a #\, b))

;;; ---------------------------------------------------------------------------
;;; 矩与概率
;;; ---------------------------------------------------------------------------

(defun expect (random-variable)
  "期望 E[random-variable]（黑板体 E）。"
  (seq (mathbb (var "E")) (%delim random-variable :open "[" :close "]")))

(defun variance (random-variable)
  "方差 Var(random-variable)。"
  (seq (operator "Var") (%delim random-variable)))

(defun covariance (x y)
  "协方差 Cov(x, y)。"
  (seq (operator "Cov") (%delim (%comma x y))))

(defun cov (x y)
  "COVARIANCE 的短别名。"
  (covariance x y))

(defun standard-deviation (random-variable)
  "标准差 SD(random-variable)。"
  (seq (operator "SD") (%delim random-variable)))

(defun std (random-variable)
  "STANDARD-DEVIATION 的短别名。"
  (standard-deviation random-variable))

(defun probability (event)
  "概率 P(event)（黑板体 P）。"
  (seq (mathbb (var "P")) (%delim event)))

(defun prob (event)
  "PROBABILITY 的短别名。"
  (probability event))

(defun conditional (event condition)
  "条件概率 P(event | condition)。"
  (seq (mathbb (var "P"))
       (%delim (seq event (mid "|") condition))))

(defun cprob (event condition)
  "CONDITIONAL 的短别名。"
  (conditional event condition))

;;; ---------------------------------------------------------------------------
;;; 常见分布
;;; ---------------------------------------------------------------------------

(defun normal (&optional (mean (var "mu")) (variance (%variance-symbol)))
  "正态分布 N(mean, variance)；缺省写 N(μ, σ²)。"
  (seq (mathcal (var "N"))
       (%delim (%comma mean variance))))

(defun binomial (n p)
  "二项分布 Bin(n, p)。"
  (seq (operator "Bin") (%delim (%comma n p))))

(defun poisson (rate)
  "Poisson 分布 Pois(rate)。"
  (seq (operator "Pois") (%delim rate)))

(defun uniform (a b)
  "均匀分布 U(a, b)。"
  (seq (mathcal (var "U")) (%delim (%comma a b))))

;;; ---------------------------------------------------------------------------
;;; 命令表
;;; ---------------------------------------------------------------------------

(defparameter *probability-commands*
  '(("expect"             (random-variable)        "期望 E[…]")
    ("variance"           (random-variable)        "方差 Var(…)")
    ("covariance"         (x y)                     "协方差 Cov(x, y)")
    ("cov"                (x y)                     "COVARIANCE 的短别名")
    ("standard-deviation" (random-variable)        "标准差 SD(…)")
    ("std"                (random-variable)        "STANDARD-DEVIATION 的短别名")
    ("probability"        (event)                   "概率 P(…)")
    ("prob"               (event)                   "PROBABILITY 的短别名")
    ("conditional"        (event condition)         "条件概率 P(event|condition)")
    ("cprob"              (event condition)         "CONDITIONAL 的短别名")
    ("normal"             (&optional mean variance) "正态分布 N(μ, σ²)")
    ("binomial"           (n p)                     "二项分布 Bin(n, p)")
    ("poisson"            (rate)                    "Poisson 分布 Pois(rate)")
    ("uniform"            (a b)                     "均匀分布 U(a, b)"))
  "概率命令：(名字 参数表 说明)。")

(defun probability-command-names ()
  (mapcar #'first *probability-commands*))

(defun probability-command-p (name)
  (and (assoc name *probability-commands* :test #'string-equal) t))

;;; ---------------------------------------------------------------------------
;;; 页面构造器
;;; ---------------------------------------------------------------------------

(eval-when (:load-toplevel :execute)
  (dolist (entry *probability-commands*)
    (let ((symbol (intern (string-upcase (first entry))
                          (find-package '#:eikonal.math.probability))))
      (eikonal.page:define-page-operator
          symbol
        :provider :eikonal.math.probability
        :documentation (format nil "probability：~a" (third entry))))))
