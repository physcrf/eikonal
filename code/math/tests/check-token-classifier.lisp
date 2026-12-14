;;; MI3.1：纯 token 分类器的表驱动测试。
;;;
;;;   sbcl --non-interactive --load check-token-classifier.lisp
;;;
;;; 只测 CLASSIFY-FORMULA-TOKEN 本身：不建文档、不碰 view state。行为以 MI2
;;; 引擎的现有口径为准（oracle），本文件把那些口径写死成表。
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

(defparameter *token-package* (or (find-package '#:eikonal.math) *package*))

(defun classify (text &key factor boundary)
  (eikonal.math::classify-formula-token
   text
   :package *token-package*
   :factor-active-p factor
   :boundary-p boundary))

(defun kind (text &rest args)
  (eikonal.math::formula-input-token-kind (apply #'classify text args)))

(defun value-name (text &rest args)
  (let ((value (eikonal.math::formula-input-token-value
                (apply #'classify text args))))
    (and value (symbolp value) (symbol-name value))))

;;; ---------------------------------------------------------------------------
;;; 1. 空 token 与普通值
;;; ---------------------------------------------------------------------------

(check "空 token 分类为 :EMPTY" (eq (kind "") :empty)
       (format nil "~s" (kind "")))

(check "单字母 a 是普通值" (eq (kind "a") :value)
       (format nil "~s" (kind "a")))
(check "单字母 a 的值是符号 A" (string= "A" (value-name "a"))
       (format nil "~s" (value-name "a")))

(check "alpha 走符号表，值是 ALPHA" (string= "ALPHA" (value-name "alpha"))
       (format nil "~s" (value-name "alpha")))

(check "单大写 X 的值是 keyword"
       (let ((value (eikonal.math::formula-input-token-value (classify "X"))))
         (and (keywordp value) (string= "X" (symbol-name value))))
       (format nil "~s" (eikonal.math::formula-input-token-value (classify "X"))))

(check "foo 是普通标识符 FOO" (string= "FOO" (value-name "foo"))
       (format nil "~s" (value-name "foo")))

(check "3 是完整数字" (eq (kind "3") :value)
       (format nil "~s" (kind "3")))
(check "12 是数字 12"
       (eql 12 (eikonal.math::formula-input-token-value (classify "12")))
       (format nil "~s" (eikonal.math::formula-input-token-value (classify "12"))))

;;; ---------------------------------------------------------------------------
;;; 2. 模板 / 最长匹配 / 延后模板
;;; ---------------------------------------------------------------------------

(check "cos 键入中是延后模板" (eq (kind "cos") :deferred-template)
       (format nil "~s" (kind "cos")))
(check "cos 键入中带模板名" (string= "cos"
                                      (eikonal.math::formula-input-token-template
                                       (classify "cos")))
       (format nil "~s" (eikonal.math::formula-input-token-template
                         (classify "cos"))))
(check "cos 边界上是模板" (eq (kind "cos" :boundary t) :template)
       (format nil "~s" (kind "cos" :boundary t)))

(check "cosh 是模板，不延后" (eq (kind "cosh") :template)
       (format nil "~s" (kind "cosh")))

(check "sin 键入中是延后模板" (eq (kind "sin") :deferred-template)
       (format nil "~s" (kind "sin")))
(check "sinh 是模板" (eq (kind "sinh") :template)
       (format nil "~s" (kind "sinh")))

(check "sinx 键入中拆成 sin + 余文 x"
       (let ((token (classify "sinx")))
         (and (eq (eikonal.math::formula-input-token-kind token) :template-prefix)
              (string= "sin" (eikonal.math::formula-input-token-template token))
              (string= "x" (eikonal.math::formula-input-token-remainder token))))
       (format nil "~s" (classify "sinx")))
(check "sinx 边界上是标识符 SINX，不抢模板"
       (and (eq (kind "sinx" :boundary t) :value)
            (string= "SINX" (value-name "sinx" :boundary t)))
       (format nil "~s" (classify "sinx" :boundary t)))

(check "inf 键入中是延后模板" (eq (kind "inf") :deferred-template)
       (format nil "~s" (kind "inf")))
(check "inf 边界上是模板" (eq (kind "inf" :boundary t) :template)
       (format nil "~s" (kind "inf" :boundary t)))
(check "infty 是符号，不拆成 inf + ty" (eq (kind "infty") :value)
       (format nil "~s" (classify "infty")))

(check "sqrt 键入中立即安装模板" (eq (kind "sqrt") :template)
       (format nil "~s" (kind "sqrt")))
(check "text 键入中立即安装模板" (eq (kind "text") :template)
       (format nil "~s" (kind "text")))

;;; ---------------------------------------------------------------------------
;;; 3. 词运算符 / 关系
;;; ---------------------------------------------------------------------------

(let ((token (classify "div" :factor t)))
  (check "div 有左操作数时是词运算符" (eq (kind "div" :factor t) :word-operator)
         (format nil "~s" token))
  (check "div 词运算符 head 是 DIV" (equal "DIV"
                                             (eikonal.math::formula-input-token-head
                                              token))
         (format nil "~s" token))
  (check "div 词运算符优先级是乘法级"
         (eql eikonal.math::+formula-precedence-multiplicative+
              (eikonal.math::formula-input-token-precedence token))
         (format nil "~s" token)))

(check "div 没有左操作数、键入中先按延后模板显示"
       (eq (kind "div") :deferred-template)
       (format nil "~s" (classify "div")))
(check "div 没有左操作数、边界上退回二元模板"
       (eq (kind "div" :boundary t) :template)
       (format nil "~s" (classify "div" :boundary t)))

(check "in 有左操作数时是关系运算符"
       (eq (kind "in" :factor t) :word-operator)
       (format nil "~s" (classify "in" :factor t)))
(check "in 关系运算符 head 是 IN"
       (equal "IN" (eikonal.math::formula-input-token-head
                    (classify "in" :factor t)))
       (format nil "~s" (classify "in" :factor t)))
(check "subset 是关系，优先级低于乘法"
       (< (eikonal.math::formula-input-token-precedence
           (classify "subset" :factor t))
          eikonal.math::+formula-precedence-multiplicative+)
       (format nil "~s" (classify "subset" :factor t)))

;;; ---------------------------------------------------------------------------
;;; 4. 数字待续 / 反斜杠 / 点
;;; ---------------------------------------------------------------------------

(check "2e 键入中仍待续" (eq (kind "2e") :pending)
       (format nil "~s" (classify "2e")))
(let ((token (classify "2e" :boundary t)))
  (check "2e 边界上拆成完整前缀 2" (eq (kind "2e" :boundary t) :number-pending)
         (format nil "~s" token))
  (check "2e 边界的值是 \"2\"" (equal "2" (eikonal.math::formula-input-token-value token))
         (format nil "~s" token))
  (check "2e 边界的余文是 \"e\"" (equal "e" (eikonal.math::formula-input-token-remainder token))
         (format nil "~s" token)))

(let ((token (classify "3." :boundary t)))
  (check "3. 边界上是数字待续" (eq (eikonal.math::formula-input-token-kind token)
                                    :number-pending)
         (format nil "~s" token))
  (check "3. 边界的值是 \"3\"" (equal "3" (eikonal.math::formula-input-token-value token))
         (format nil "~s" token)))

(check "单个反斜杠待续" (eq (kind "\\") :pending)
       (format nil "~s" (classify "\\")))
(check "\\alpha 仍是待续（\\ 是普通字面字符）" (eq (kind "\\alpha") :pending)
       (format nil "~s" (classify "\\alpha")))

(check "三个点是 LDOTS" (string= "LDOTS" (value-name "..."))
       (format nil "~s" (value-name "...")))
(check "两个点仍待续" (eq (kind "..") :pending)
       (format nil "~s" (classify "..")))

;;; ---------------------------------------------------------------------------
;;; 5. Unicode / 未知标点 / 纯函数性
;;; ---------------------------------------------------------------------------

(check "α 是值 ALPHA" (string= "ALPHA" (value-name "α"))
       (format nil "~s" (value-name "α")))
(check "∞ 是值" (eq (kind "∞") :value)
       (format nil "~s" (classify "∞")))
(check "未知标点 * 待续" (eq (kind "*") :pending)
       (format nil "~s" (classify "*")))

(check "分类器不修改输入文本"
       (let ((text (copy-seq "cos")))
         (classify text)
         (string= text "cos"))
       "cos")

;;; 同一输入重复分类结果一致（无隐藏状态）。
(let ((first (classify "sinx"))
      (second (classify "sinx")))
  (check "同一输入重复分类结果一致"
         (and (eq (eikonal.math::formula-input-token-kind first)
                  (eikonal.math::formula-input-token-kind second))
              (equal (eikonal.math::formula-input-token-template first)
                     (eikonal.math::formula-input-token-template second))
              (equal (eikonal.math::formula-input-token-remainder first)
                     (eikonal.math::formula-input-token-remainder second)))
         (format nil "~s / ~s" first second)))

;;; 模板表里没有重复名字（最长匹配的前提）。
(check "模板表无重复名字"
       (let ((seen (make-hash-table :test #'equal)))
         (loop for name in eikonal.math::+formula-template-names+
               always (not (gethash (string-downcase name) seen))
               do (setf (gethash (string-downcase name) seen) t)))
       (format nil "count=~d" (length eikonal.math::+formula-template-names+)))

(report-audit :label "MI3 token 分类器")
(if (zerop *failures*)
    (progn (format t "~&@@@ TOKEN-CLASSIFIER-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ TOKEN-CLASSIFIER-FAILED~%") (uiop:quit 1)))
