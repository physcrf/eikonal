;;;; eikonal.math.tensor -- 张量指标记号，建在 eikonal.math.base 上。
;;;;
;;;; 张量 T 的上指标 i、j 写成 T^{ij}，下指标 k 写成 T_k；上下同时给时
;;;; 先上后下（{{T}^{ij}}_{k}）。指标是普通变量，不是新节点。
(cl:in-package #:eikonal.math.tensor)

;;; ---------------------------------------------------------------------------
;;; 指标 -> 节点
;;; ---------------------------------------------------------------------------

(defun %base-node (value)
  (cond
    ((numberp value) (num value))
    ((stringp value) (var value))
    ((characterp value) (var (string value)))
    ((symbolp value) (var (symbol-name value)))
    (t value)))

(defun %index-node (index)
  "指标可以是字符串、符号、数字、字符或节点；符号按小写（'(i j) 是 i、j）。"
  (cond
    ((numberp index) (num index))
    ((stringp index) (var index))
    ((characterp index) (var (string index)))
    ((symbolp index) (var (string-downcase (symbol-name index))))
    (t index)))

(defun %indices-node (indices)
  (cond
    ((null indices) nil)
    ((listp indices)
     (let ((nodes (mapcar #'%index-node indices)))
       (if (= (length nodes) 1)
           (first nodes)
           (apply #'seq nodes))))
    (t (%index-node indices))))

;;; ---------------------------------------------------------------------------
;;; 张量
;;; ---------------------------------------------------------------------------

(defun tensor (base &key upper lower)
  "张量：BASE 后接 :UPPER 上指标、:LOWER 下指标。

UPPER/LOWER 可以是单个指标或指标列表（字符串/符号/数字/节点）。上下都给时
先写上标再写下标；两个都缺时就是 BASE 本身。
"
  (let ((node (%base-node base))
        (upper-node (%indices-node upper))
        (lower-node (%indices-node lower)))
    (when upper-node (setf node (sup node upper-node)))
    (when lower-node (setf node (sub node lower-node)))
    node))

(defun tens (base &key upper lower)
  "TENSOR 的短别名。"
  (tensor base :upper upper :lower lower))

(defun tensor-product (a b)
  "张量积 a ⊗ b。"
  (seq a (var "otimes") b))

(defun tprod (a b)
  "TENSOR-PRODUCT 的短别名。"
  (tensor-product a b))

;;; ---------------------------------------------------------------------------
;;; 命令表
;;; ---------------------------------------------------------------------------

(defparameter *tensor-commands*
  '(("tensor"         (base &key upper lower) "张量：上/下指标")
    ("tens"           (base &key upper lower) "TENSOR 的短别名")
    ("tensor-product" (a b)                   "张量积 a⊗b")
    ("tprod"          (a b)                   "TENSOR-PRODUCT 的短别名"))
  "张量命令：(名字 参数表 说明)。")

(defun tensor-command-names ()
  (mapcar #'first *tensor-commands*))

(defun tensor-command-p (name)
  (and (assoc name *tensor-commands* :test #'string-equal) t))

;;; ---------------------------------------------------------------------------
;;; 页面构造器
;;; ---------------------------------------------------------------------------

(eval-when (:load-toplevel :execute)
  (dolist (entry *tensor-commands*)
    (let ((symbol (intern (string-upcase (first entry))
                          (find-package '#:eikonal.math.tensor))))
      (eikonal.page:define-page-operator
          symbol
        :provider :eikonal.math.tensor
        :documentation (format nil "tensor：~a" (third entry))))))
