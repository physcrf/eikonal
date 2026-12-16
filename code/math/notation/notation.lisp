;;;; eikonal.math.notation -- 通用数学记号，建在 eikonal.math.base 的基本命令上。
;;;;
;;;; 每个命令都是普通函数，返回基本节点（SEQ/DELIM/…）；排版与 LaTeX 导出都不
;;;; 需要新方法。页面存的是展开式，读回页面不依赖本系统。
(cl:in-package #:eikonal.math.notation)

;;; ---------------------------------------------------------------------------
;;; 小工具：命令要用到的节点
;;; ---------------------------------------------------------------------------

(defun %seq (&rest nodes) (apply #'seq nodes))

(defun %fenced (open content close)
  (delim open content close))

;;; ---------------------------------------------------------------------------
;;; 括号与范数
;;; ---------------------------------------------------------------------------

(defun qty (content &key (open "(") (close ")"))
  "自适应括号：默认圆括号，OPEN/CLOSE 给定界符名字（\"[\" \"]\"、\"lbrace\"/\"rbrace\"）。"
  (%fenced open content close))

(defun q (content &key (open "(") (close ")"))
  "QTY 的短别名。"
  (qty content :open open :close close))

(defun abs (content)
  "绝对值：|content|。"
  (%fenced "|" content "|"))

(defun norm (content)
  "范数：‖content‖（双竖线）。"
  (%fenced "Vert" content "Vert"))

;;; ---------------------------------------------------------------------------
;;; 量级与关系
;;; ---------------------------------------------------------------------------

(defun order (content)
  "量级 O(content)。"
  (%seq (var "O") (%fenced "(" content ")")))

(defun ord (content)
  "ORDER 的短别名。"
  (order content))

(defun ne (a b)
  "a ≠ b。平坦序列：`(seq a (var \"neq\") b)`，LaTeX 导出是 `a \\neq b`。

排版的缺口：Computer Modern 没有 ≠ 的单字形（plain.tex 的 \\neq 是 \\not= 叠印），
本仓的 cmsy 表里也没有槽位，所以屏幕上这个字形目前是空的；导出正确。"
  (seq a (var "neq") b))

;;; ---------------------------------------------------------------------------
;;; 命令表：名字、参数表、说明（补全菜单/模板/文档共用）
;;; ---------------------------------------------------------------------------

(defparameter *notation-commands*
  '(("qty"   (content &key open close) "自适应括号")
    ("q"     (content &key open close) "QTY 的短别名")
    ("abs"   (content)                  "绝对值")
    ("norm"  (content)                  "范数")
    ("order" (content)                  "量级 O(…)")
    ("ord"   (content)                  "ORDER 的短别名")
    ("ne"    (a b)                      "不等于 a ≠ b"))
  "通用记号命令：(名字 参数表 说明)。参数表只是给补全/文档看的形状说明。")

(defun notation-command-names ()
  "通用记号命令名（补全菜单用）。"
  (mapcar #'first *notation-commands*))

(defun notation-command-p (name)
  (and (assoc name *notation-commands* :test #'string-equal) t))

;;; ---------------------------------------------------------------------------
;;; 页面构造器（.eikon）
;;; ---------------------------------------------------------------------------
;;;
;;; 页面里写 (eikonal.math.notation:qty (var "x")) 即可；导言按需声明
;;; :requires ("eikonal.math.notation")。存盘时写的是展开后的基本节点，
;;; 所以读回页面不需要本系统。

(eval-when (:load-toplevel :execute)
  (dolist (entry *notation-commands*)
    (let ((symbol (intern (string-upcase (first entry))
                          (find-package '#:eikonal.math.notation))))
      (eikonal.page:define-page-operator
          symbol
        :provider :eikonal.math.notation
        :documentation (format nil "notation：~a" (third entry))))))
