;;; MI1 M2：连续字母是数学标识符、符号名不闪烁、候选前缀延迟。
;;;
;;;   sbcl --non-interactive --load check-formula-identifiers.lisp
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


(defun fresh-state ()
  (eikonal.math:ensure-formula-edit-state (eikonal.editor.api:make-view-state)))

(defun typed (string &optional (initial (eikonal.math:empty)))
  (let* ((formula (eikonal.math:make-math-formula initial))
         (state (fresh-state)))
    (eikonal.math:formula-editor-focus state formula nil)
    (loop for character across string
          do (eikonal.math:formula-editor-type-character state character))
    (values (eikonal.math:formula-expression
             (eikonal.math:formula-edit-state-formula state))
            state)))

(defun text-form-p (expression)
  (and (consp expression)
       (symbolp (first expression))
       (string= "TEXT" (symbol-name (first expression)))))

(defun symbol-named-p (expression name)
  (and (symbolp expression)
       (string-equal (symbol-name expression) name)))

;;; ---------------------------------------------------------------------------
;;; 1. 多字母名字是标识符，不是直立文本
;;; ---------------------------------------------------------------------------

(check "foo 是标识符 FOO" (symbol-named-p (typed "foo") "FOO")
       (format nil "~s" (typed "foo")))
(check "ab 是标识符 AB" (symbol-named-p (typed "ab") "AB")
       (format nil "~s" (typed "ab")))
(check "alpha 仍走符号表（希腊字母）"
       (symbol-named-p (typed "alpha") "ALPHA")
       (format nil "~s" (typed "alpha")))
(check "Gamma 仍是符号表的 Gamma"
       (symbol-named-p (typed "Gamma") "GAMMA")
       (format nil "~s" (typed "Gamma")))
(check "单个大写字母保留成 keyword :X"
       (and (keywordp (typed "X"))
            (string= "X" (symbol-name (typed "X"))))
       (format nil "~s" (typed "X")))
(check "单个小写字母仍是普通符号 X"
       (and (symbolp (typed "x"))
            (not (keywordp (typed "x")))
            (string= "X" (symbol-name (typed "x"))))
       (format nil "~s" (typed "x")))
(check "A+B 两边的大写都保留"
       (equal (typed "A+B") '(+ :A :B))
       (format nil "~s" (typed "A+B")))
(check "多字母 XY 仍是普通标识符"
       (and (symbolp (typed "XY"))
            (not (keywordp (typed "XY"))))
       (format nil "~s" (typed "XY")))

(check "多字母名字不再产生 (TEXT …)"
       (notany #'text-form-p (list (typed "foo") (typed "ab") (typed "theta"))))

;;; theta 在完成前不闪烁成直立文本：每个中间态都是符号。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state))
       (intermediates '()))
  (eikonal.math:formula-editor-focus state formula nil)
  (loop for character across "theta"
        do (eikonal.math:formula-editor-type-character state character)
           (push (eikonal.math:formula-expression
                  (eikonal.math:formula-edit-state-formula state))
                 intermediates))
  (check "theta 的每个中间态都不是 (TEXT …)"
         (notany #'text-form-p intermediates)
         (format nil "~s" intermediates))
  (check "theta 完成时是 THETA"
         (symbol-named-p (first intermediates) "THETA")
         (format nil "~s" (first intermediates))))

;; 显式 text 模板仍然是唯一的直立文本入口。
(multiple-value-bind (expression state) (typed "t" (eikonal.math:text ""))
  (declare (ignore state))
  (check "text 模板里打字仍是文本叶"
         (or (equal expression '(text "t"))
             (equal expression '(text "T")))
         (format nil "~s" expression)))

;;; ---------------------------------------------------------------------------
;;; 2. 候选：前缀、提示、候选表
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (loop for character across "the"
        do (eikonal.math:formula-editor-type-character state character))
  (check "键入 the 后有符号候选"
         (plusp (length (eikonal.math:formula-symbol-candidates "the")))
         (format nil "~s" (eikonal.math:formula-symbol-candidates "the")))
  (check "候选提示包含补全入口"
         (let ((hint (eikonal.math:formula-completion-hint state)))
           (and hint (search "补全" hint)))
         (format nil "~s" (eikonal.math:formula-completion-hint state))))

(check "模板前缀延迟：sin 仍是 sinh 的前缀"
       (eikonal.math::formula-typed-template-deferred-p "sin"))

;;; ---------------------------------------------------------------------------
;;; 2.1 离开公式时提交被延迟的键入串
;;;
;;; `sin' 为了等 `sinh' 暂时不落文档，此时文档显示上一轮解析的 `SI'。按
;;; Enter/Esc/箭头离开或切到另一条公式时，必须按“按了空格”的规则收尾，不能
;;; 把最后一个字母丢掉。
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (loop for character across "sin"
        do (eikonal.math:formula-editor-type-character state character))
  (check "sin 未完成时文档显示完整名字 SIN（延迟期可见）"
         (symbol-named-p (eikonal.math:formula-expression formula) "SIN")
         (format nil "~s" (eikonal.math:formula-expression formula)))
  (eikonal.math:formula-editor-finalize-typing state)
  (check "finalize 把 sin 收成函数模板"
         (equal (eikonal.math:formula-expression formula) '(sin (empty)))
         (format nil "~s" (eikonal.math:formula-expression formula))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (loop for character across "sinh"
        do (eikonal.math:formula-editor-type-character state character))
  (check "延迟期补 h 后换成 sinh 模板"
         (equal (eikonal.math:formula-expression formula) '(sinh (empty)))
         (format nil "~s" (eikonal.math:formula-expression formula))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (loop for character across "int"
        do (eikonal.math:formula-editor-type-character state character))
  (check "int 延迟期显示 INT，不是 IN"
         (symbol-named-p (eikonal.math:formula-expression formula) "INT")
         (format nil "~s" (eikonal.math:formula-expression formula))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (loop for character across "cos"
        do (eikonal.math:formula-editor-type-character state character))
  (eikonal.math:formula-editor-exit state)
  (check "按退出键也提交延迟串，不留 CO"
         (equal (eikonal.math:formula-expression formula) '(cos (empty)))
         (format nil "~s" (eikonal.math:formula-expression formula))))

(let* ((first (eikonal.math:make-math-formula (eikonal.math:empty)))
       (second (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state first nil)
  (loop for character across "lim"
        do (eikonal.math:formula-editor-type-character state character))
  (eikonal.math:formula-editor-focus state second nil)
  (check "切到另一条公式时先提交前一条的延迟串"
         (equal (eikonal.math:formula-expression first)
                '(lim (empty) (empty)))
         (format nil "~s" (eikonal.math:formula-expression first)))
  (check "切换后编辑状态指向新公式"
         (eq (eikonal.math:formula-edit-state-formula state) second)))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (loop for character across "si"
        do (eikonal.math:formula-editor-type-character state character))
  (eikonal.math:formula-editor-finalize-typing state)
  (check "不构成模板的 si 仍收成标识符"
         (symbol-named-p (eikonal.math:formula-expression formula) "SI")
         (format nil "~s" (eikonal.math:formula-expression formula))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (loop for character across "a+"
        do (eikonal.math:formula-editor-type-character state character))
  (eikonal.math:formula-editor-finalize-typing state)
  (check "已经成结构的 a+ 不被 finalize 改写"
         (equal (eikonal.math:formula-expression formula) '(+ a (empty)))
         (format nil "~s" (eikonal.math:formula-expression formula))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (loop for character across "sin"
        do (eikonal.math:formula-editor-type-character state character))
  (eikonal.math:formula-editor-next-empty-slot state)
  (check "Tab 跳槽前先提交延迟串"
         (equal (eikonal.math:formula-expression formula) '(sin (empty)))
         (format nil "~s" (eikonal.math:formula-expression formula))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (loop for character across "cos"
        do (eikonal.math:formula-editor-type-character state character))
  (eikonal.math:formula-editor-move state :right)
  (check "方向键离开当前格前先提交延迟串"
         (equal (eikonal.math:formula-expression formula) '(cos (empty)))
         (format nil "~s" (eikonal.math:formula-expression formula))))

(check "未知前缀不是完整符号，但候选存在"
       (and (null (eikonal.math:formula-symbol-for-name "the" :cl-user))
            (plusp (length (eikonal.math:formula-symbol-candidates "the")))))

;;; ---------------------------------------------------------------------------
;;; 3. 补全选择：候选写回成符号
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (loop for character across "alp"
        do (eikonal.math:formula-editor-type-character state character))
  (multiple-value-bind (name count index)
      (eikonal.math:formula-editor-complete-symbol state)
    (declare (ignore index))
    (check "alp 补全得到候选" (and name (plusp count))
           (format nil "~s" name))
    (check "补全后公式是符号"
           (symbol-named-p (eikonal.math:formula-expression
                            (eikonal.math:formula-edit-state-formula state))
                           "ALPHA")
           (format nil "~s" (eikonal.math:formula-expression
                             (eikonal.math:formula-edit-state-formula state))))))

(report-audit :label "公式标识符/候选")
(if (zerop *failures*)
    (progn (format t "~&@@@ FORMULA-IDENTIFIERS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FORMULA-IDENTIFIERS-FAILED~%") (uiop:quit 1)))
