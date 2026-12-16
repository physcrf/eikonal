;;;; eikonal.math.quantum -- Dirac 记号与量子算符，建在 eikonal.math.base 上。
;;;;
;;;; 括号用 DELIM 一次配好：LaTeX 里就是 `\left|\psi\right\rangle`，
;;;; 中间的分隔竖线用 MID（`\middle|`）；\middle 必须在同一对 \left…\right 里，
;;;; 所以整条式子写成一个 DELIM，而不是 left/right 各半个拼起来。
(cl:in-package #:eikonal.math.quantum)

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defun %seq (&rest nodes) (apply #'seq nodes))

(defun %fenced (open content close)
  (delim open content close))

(defun %fenced-fixed (open content close)
  "定尺寸的括号组：定界符字形（比正文里的 ⟨ 更高、贴得更紧），但不随内容长高。"
  (delim open content close t))

;;; ---------------------------------------------------------------------------
;;; Dirac 记号
;;; ---------------------------------------------------------------------------

(defun ket (label)
  "右矢 |label⟩。"
  (%fenced "|" label "rangle"))

(defun bra (label)
  "左矢 ⟨label|。"
  (%fenced "langle" label "|"))

(defun braket (left-label &optional right-label)
  "⟨a|b⟩；只给一个参数时是 ⟨a|a⟩。"
  (let ((right (or right-label left-label)))
    (%fenced "langle" (%seq left-label (mid "|") right) "rangle")))

(defun expval (operator &optional state)
  "期望值：只给 OPERATOR 是 ⟨operator⟩，再给 STATE 是 ⟨state|operator|state⟩。

对应 physics 的 \\expval / \\ev；星号变体见 EXPVAL*。"
  (%fenced "langle"
           (if state
               (%seq state (mid "|") operator
                     (mid "|") state)
               operator)
           "rangle"))

(defun expval* (operator &optional state)
  "EXPVAL 的星号变体（physics 的 \\expval*）。

尖括号用定界符小字形（\\langle … \\rangle），但尺寸固定、不随内容长高；非星号版
用 \\left … \\right 那一对，会按内容高度自适应。以前这里排的是正文字符
⟨ … ⟩：那个字形又矮又宽，括号和内容之间空得大（用户 2026-12-16 报）。"
  (%fenced-fixed "langle"
                 (if state
                     ;; \\middle 只在 \\left…\\right 里合法；定尺寸组没有 \\left，
                     ;; 所以竖线用普通的 MID，也是定界符字形。
                     (%seq state (mid "|") operator (mid "|") state)
                     operator)
                 "rangle"))

(defun ev (operator &optional state)
  "physics 的 \\ev：EXPECTATION-VALUE 的别名；可省略 STATE（⟨A⟩）。"
  (expval operator state))

(defun ev* (operator &optional state)
  "physics 的 \\ev*：EXPVAL* 的别名（固定高度尖括号）。"
  (expval* operator state))

(defun mel (left-label operator right-label)
  "矩阵元 ⟨left|operator|right⟩（physics 的 \\mel）。"
  (%fenced "langle"
           (%seq left-label (mid "|") operator
                 (mid "|") right-label)
           "rangle"))

;;; ---------------------------------------------------------------------------
;;; 算符名与对易子
;;; ---------------------------------------------------------------------------

(defun tr (&optional content &key (style :lower))
  "迹算符；给 CONTENT 就是 tr[content]。默认小写 \\tr，:style :upper 写大写 \\Tr。

Lisp 的符号名不分大小写，`tr` 与 `Tr` 是同一个符号，不能靠大小写拼写区分。
约定：基名 `tr` 默认小写 \\tr；大写变体用星号 `tr*`（符号名 TR*）。其他
「只差大小写」的命令对将来也照此用 `*` 后缀。"
  (let ((operator (operator (if (eq style :lower) "tr" "Tr"))))
    (if content (%seq operator (%fenced "[" content "]")) operator)))

(defun tr* (&optional content)
  "大写迹 Tr[content]；tr 的星号变体（Lisp 名字不分大小写，用 * 区分大小写）。"
  (tr content :style :upper))

(defun trace (&optional content &key (style :lower))
  "tr 的别名，名字更好打；默认小写，:style :upper 写大写。"
  (tr content :style style))

(defun trace* (&optional content)
  "大写 trace[content]；trace 的星号变体。"
  (trace content :style :upper))

(defun comm (a b &key (form :square))
  "对易子 [a,b]；FORM 给 :anticommutator 时是反对易子 {a,b}。"
  (let ((open "lbrace") (close "rbrace"))
    (when (eq form :square)
      (setf open "[" close "]"))
    (%fenced open (%seq a #\, b) close)))

(defun acomm (a b)
  "反对易子 {a,b}。"
  (comm a b :form :anticommutator))

;;; ---------------------------------------------------------------------------
;;; 命令表：名字、参数表、说明（补全菜单/模板/文档共用）
;;; ---------------------------------------------------------------------------

(defparameter *quantum-commands*
  '(("bra"    (label)                        "左矢 ⟨a|")
    ("ket"    (label)                        "右矢 |a⟩")
    ("braket" (left &optional right)         "⟨a|b⟩")
    ("expval" (operator &optional state)      "期望值 ⟨A⟩ / ⟨ψ|A|ψ⟩")
    ("expval*" (operator &optional state)     "期望值的星号变体（physics \\expval*）")
    ("ev"     (operator &optional state)      "期望值（physics 的 \\ev 别名）")
    ("ev*"    (operator &optional state)      "固定高度期望值（physics 的 \\ev* 别名）")
    ("mel"    (left operator right)          "矩阵元 ⟨a|A|b⟩")
    ("tr"     (&optional content &key style) "迹 tr（默认小写）")
    ("tr*"    (&optional content)            "大写迹 Tr（tr 的星号变体）")
    ("trace"  (&optional content &key style) "tr 的别名；默认小写")
    ("trace*" (&optional content)            "大写 trace（trace 的星号变体）")
    ("comm"   (a b &key form)                "对易子 [a,b]")
    ("acomm"  (a b)                          "反对易子 {a,b}"))
  "量子记号命令：(名字 参数表 说明)。参数表只是给补全/文档看的形状说明。")

(defun quantum-command-names ()
  "量子记号命令名（补全菜单用）。"
  (mapcar #'first *quantum-commands*))

(defun quantum-command-p (name)
  (and (assoc name *quantum-commands* :test #'string-equal) t))

;;; ---------------------------------------------------------------------------
;;; 页面构造器（.eikon）
;;; ---------------------------------------------------------------------------

(eval-when (:load-toplevel :execute)
  (dolist (entry *quantum-commands*)
    (let ((symbol (intern (string-upcase (first entry))
                          (find-package '#:eikonal.math.quantum))))
      (eikonal.page:define-page-operator
          symbol
        :provider :eikonal.math.quantum
        :documentation (format nil "quantum：~a" (third entry))))))
