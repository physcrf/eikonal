;;;; MI3.1 — typed-run 的纯 token 分类器。
;;;;
;;;; 目标：把“连续字母/数字在边界上到底是什么意思”从按键分支里拿出来，做成一个
;;;; 无副作用、可表驱动测试的函数。CALLER 只负责把分类结果变成 document 编辑；
;;;; 分类器不读 view state、不写公式、不移动光标。
;;;;
;;;; 术语：
;;;   token   —— 一段连续键入的文本（`cos`、`2e`、`\alpha`、`α`）。
;;;;   boundary —— 空格、Tab、运算符、方向键、点击、Enter、离开公式等“确认 token”
;;;;               的位置。分类器用 BOUNDARY-P 区分“还在键入”与“边界确认”两种口径。
;;;;
;;;; 本文件只依赖 STRUCTURE / TYPED-INPUT（加载顺序在它们之后、INPUT-ENGINE 之前）。

(in-package #:eikonal.math)

;;; ---------------------------------------------------------------------------
;;; 运算符优先级（token 分类数据；INPUT-ENGINE 的构造函数也用这些常量）
;;; ---------------------------------------------------------------------------

(defparameter +formula-precedence-relation+ 10)
(defparameter +formula-precedence-unary+ 15)
(defparameter +formula-precedence-additive+ 20)
(defparameter +formula-precedence-multiplicative+ 30)
(defparameter +formula-precedence-script+ 50)
(defparameter +formula-precedence-postfix+ 60)

;;; ---------------------------------------------------------------------------
;;; token 结构
;;; ---------------------------------------------------------------------------

;;; 槽：TEXT 原文；KIND 分类关键字；VALUE token 值；TEMPLATE 模板名；
;;; HEAD/PRECEDENCE 词运算符；REMAINDER 继续键入的余文。
(defstruct (formula-input-token
             (:constructor %make-formula-input-token)
             (:copier nil))
  (text "" :type string :read-only t)
  (kind :empty :read-only t)
  (value nil :read-only t)
  (template nil :read-only t)
  (head nil :read-only t)
  (precedence nil :read-only t)
  (remainder nil :read-only t))

(defun %input-token (text kind &key value template head precedence remainder)
  (%make-formula-input-token :text text :kind kind :value value
                             :template template :head head
                             :precedence precedence :remainder remainder))

;;; ---------------------------------------------------------------------------
;;; token 值：符号 / 数字 / Unicode / 反斜杠名字
;;; ---------------------------------------------------------------------------

(defun formula-token-value (text package)
  "TEXT 作为**一个 token** 的值，或 NIL（还不完整/不构成值）。

纯函数：不碰 formula、path 或 view state；PACKAGE 决定符号的归属。规则与
FORMULA-EDITOR-RUN-VALUE 的旧实现一致：

- 单字符 Unicode 数学符号（`α`、`∞`）优先于普通标识符；
- `\` 是普通字面字符：它不进符号表，`\\alpha` 由输入层写成 `(TEXT "\\alpha")`；
- 连续字母/数字是普通标识符；单大写字母进 KEYWORD；
- 数字按 FORMULA-NUMBER-PREFIX-STATE 判断完整/待续；
- `...` 是 LDOTS；纯点串还不完整。"
  (when (plusp (length text))
    (cond
      ((and (= (length text) 1)
            (formula-unicode-symbol-for-token text package))
       (formula-unicode-symbol-for-token text package))
      ;; `\` is a plain literal character (README): it starts neither a TeX
      ;; command name nor a symbol-table lookup, so `\alpha` is not ALPHA here;
      ;; the input layer writes it as a TEXT leaf instead (D10.4).
      ((char= (char text 0) #\\) nil)
      ((formula-typed-identifier-run-p text)
       (formula-typed-identifier text package))
      ((formula-number-prefix-state text)
       (let ((*read-eval* nil))
         (handler-case
             (multiple-value-bind (value position)
                 (read-from-string text nil nil)
               (and (numberp value) (= position (length text)) value))
           (error () nil))))
      ((string= text "...") (intern "LDOTS" package))
      ((every (lambda (character) (char= character #\.)) text) nil)
      (t
       (or (formula-unicode-symbol-for-token text package)
           (formula-symbol-for-name text package))))))

;;; ---------------------------------------------------------------------------
;;; 词运算符（token 分类数据；原来在 INPUT-ENGINE）
;;; ---------------------------------------------------------------------------

(defun formula-word-operator-p (text)
  "True when TEXT is a word binary operator/relation (`in`, `mod`, `subset`...)."
  (and (stringp text)
       (or (member text +formula-word-binary-operators+ :test #'string-equal)
           (member text +formula-typed-relation-names+ :test #'string-equal))))

(defun formula-word-operator-head (text package)
  "Formula head name for word operator TEXT."
  (declare (ignore package))
  (if (member text +formula-word-binary-operators+ :test #'string-equal)
      (string-upcase text)
      (formula-typed-relation-head text))) ; relation spellings

(defun formula-word-operator-precedence (text)
  (if (member text +formula-word-binary-operators+ :test #'string-equal)
      +formula-precedence-multiplicative+
      +formula-precedence-relation+))

;;; ---------------------------------------------------------------------------
;;; 自动识别开关
;;; ---------------------------------------------------------------------------

(defvar *formula-auto-function-templates-p* t
  "When NIL, typed template names are ordinary identifiers.

The convenience layer (`cos` -> COS template, `sqrt` -> radical, `sinx` ->
SIN x) is on by default.  Bind this to NIL to type literal names without
auto-recognition; the explicit commands (FORMULA-INSERT-TEMPLATE, the menu
palette, TEXT/UPRIGHT) still work.  Word operators/relations (`div`, `mod`,
`in`) are not template recognition and stay active.")

;;; ---------------------------------------------------------------------------
;;; 分类器
;;; ---------------------------------------------------------------------------

(defun classify-formula-token (text &key package (factor-active-p nil)
                                          (boundary-p nil))
  "把 TEXT 分类成 FORMULA-INPUT-TOKEN，纯函数。

`*FORMULA-AUTO-FUNCTION-TEMPLATES-P*` 为 NIL 时跳过模板/延后/拆分三条分支，
模板名按普通标识符分类；词运算符与数字规则不变。

BOUNDARY-P 区分两种口径：

- NIL（还在键入）：精确模板若是更长名字的前缀（`sin` 之于 `sinh`）要延后；
  能拆成长模板 + 余文时返回 `:TEMPLATE-PREFIX`；数字 `2e` 仍是 `:PENDING`。
- T（边界确认）：精确模板立即生效（`sin` + 空格 => SIN 模板）；`2e` 返回
  `:NUMBER-PENDING`，余文 `e` 由 caller 继续键入。

FACTOR-ACTIVE-P 表示当前位置已有左操作数：此时 `div`/`mod`/`in` 等是词运算符，
否则 `div`/`mod` 退回二元函数模板。

返回值 KIND 取值：

- `:empty`              空 token；
- `:word-operator`      词运算符/关系，带 :HEAD 与 :PRECEDENCE；
- `:template`           精确模板，带 :TEMPLATE；
- `:deferred-template`  模板名的真前缀（`sin`/`inf`），先按标识符显示；
- `:template-prefix`    长模板 + 余文（`sinx`），带 :TEMPLATE/:REMAINDER；
- `:number-pending`     边界上未完成的数字（`2e`），带 :VALUE/:REMAINDER；
- `:value`              普通值（符号/数字/Unicode/...）；
- `:pending`            还不构成值（`\\`、`..`、未知标点）。"
  (let* ((text (or text ""))
         (package (or package *package*)))
    (if (zerop (length text))
        (%input-token text :empty)
        (let* ((auto-templates *formula-auto-function-templates-p*)
               (exact-template
                 (and auto-templates
                      (member text +formula-template-names+ :test #'string-equal)))
               (deferred-p (and auto-templates
                                (formula-typed-template-deferred-p text)))
               (number-state (formula-number-prefix-state text)))
          (cond
            ;; 有左操作数时，词运算符优先于同名模板（`a mod b`）。
            ((and factor-active-p (formula-word-operator-p text))
             (%input-token text :word-operator
                           :value (formula-token-value text package)
                           :head (formula-word-operator-head text package)
                           :precedence (formula-word-operator-precedence text)))
            ;; 边界上精确模板立即生效；键入中要等更长名字（sin -> sinh）。
            ((and exact-template (or boundary-p (not deferred-p)))
             (%input-token text :template :template text))
            ;; 键入中：`sin`/`inf` 先按标识符显示，等边界或更长名字。
            ((and (not boundary-p) deferred-p)
             (%input-token text :deferred-template
                           :value (formula-token-value text package)
                           :template text))
            ;; 键入中：`sinx` 拆成 sin + x（符号表里已有的名字不拆）。
            ((and auto-templates (not boundary-p))
             (multiple-value-bind (template remainder)
                 (formula-typed-template-prefix-split text package)
               (if template
                   (%input-token text :template-prefix
                                 :template template :remainder remainder)
                   (let ((value (formula-token-value text package)))
                     (%input-token text (if value :value :pending)
                                   :value value)))))
            ;; 边界上：`2e`/`3.` 提交完整前缀，余文继续键入。
            ((eq number-state :pending)
             (multiple-value-bind (prefix remainder)
                 (formula-number-complete-prefix text)
               (%input-token text :number-pending
                             :value prefix :remainder remainder)))
            (t
             (let ((value (formula-token-value text package)))
               (%input-token text (if value :value :pending)
                             :value value))))))))

(defun formula-input-token->string (token)
  "调试/测试用的简短描述。"
  (format nil "~s(~s)~@[ template=~s~]~@[ head=~s~]~@[ value=~s~]~@[ rest=~s~]"
          (formula-input-token-kind token)
          (formula-input-token-text token)
          (formula-input-token-template token)
          (formula-input-token-head token)
          (formula-input-token-value token)
          (formula-input-token-remainder token)))
