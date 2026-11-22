;;; 审计：MI1 M1/M2 —— 数学输入的部分结构、自动配对、标识符与结构键。
;;;
;;;   sbcl --non-interactive --load check-formula-partial-input.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defun fresh-state ()
  (eikonal.math:ensure-formula-edit-state (eikonal.api:make-view-state)))

(defun typed (string &optional (initial '(empty)))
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

;;; --- 部分结构 -------------------------------------------------------------
(check "a+ 是带空槽的加法" (equal (typed "a+") '(+ a (empty))))
(check "x^ 是带空槽的上标" (equal (typed "x^") '(sup x (empty))))
(check "x_ 是带空槽的下标" (equal (typed "x_") '(sub x (empty))))
(check "a/ 是带空槽的分数" (equal (typed "a/") '(frac a (empty))))
(check "a/b+ 左侧保留分式" (equal (typed "a/b+") '(+ (frac a b) (empty))))
(check "(a+b 是括号结构" (equal (typed "(a+b") '(fence :paren (+ a b))))
(check "|x 是竖线结构" (equal (typed "|x") '(fence :bar x)))
(check "单独 - 是一元负号" (equal (typed "-") '(- (empty))))
(check "部分结构里没有 (TEXT …)"
       (notany #'text-form-p (list (typed "a+") (typed "x^") (typed "a/"))))

;;; --- 自动配对 -------------------------------------------------------------
(multiple-value-bind (expression state) (typed "(")
  (check "开括号是带空槽的 FENCE" (equal expression '(fence :paren (empty))))
  (check "开括号后焦点在内容格" (equal (eikonal.math:formula-edit-state-path state) '(1))))
(multiple-value-bind (expression state) (typed "()")
  (check "闭括号移出 FENCE"
         (and (equal expression '(fence :paren (empty)))
              (null (eikonal.math:formula-edit-state-path state)))))
(multiple-value-bind (expression state) (typed "([])")
  (declare (ignore state))
  (check "方括号也配对" (equal expression '(fence :paren (fence :bracket (empty))))))
(check "多余的 ) 不写正文" (equal (typed ")") '(empty)))
(check "隐式乘法 2(x+1)" (equal (typed "2(x+1)") '(* 2 (fence :paren (+ x 1)))))
(check "花括号分组 {a+b}^2" (equal (typed "{a+b}^2") '(sup (+ a b) 2)))
(check "双竖线是范数 ||x||" (equal (typed "||x||") '(fence :double-bar x)))
(check "带括号的阶乘 (n+1)!"
       (equal (typed "(n+1)!") '(factorial (fence :paren (+ n 1)))))

;;; --- 选区 + 结构运算符 ----------------------------------------------------
(defun selected-state (expression anchor focus)
  (let ((formula (eikonal.math:make-math-formula expression))
        (state (fresh-state)))
    (eikonal.math:formula-editor-focus state formula anchor)
    (eikonal.math:formula-editor-mark state)
    (eikonal.math:formula-editor-focus state formula focus)
    (values formula state)))

(multiple-value-bind (formula state) (selected-state '(+ a b) '(0) '(1))
  (declare (ignore formula))
  (eikonal.math:formula-editor-type-character state #\^)
  (check "选区按 ^ 包成上标"
         (equal (eikonal.math:formula-expression
                 (eikonal.math:formula-edit-state-formula state))
                '(sup (+ a b) (empty)))))
(multiple-value-bind (formula state) (selected-state '(+ a b) '(0) '(1))
  (declare (ignore formula))
  (eikonal.math:formula-editor-type-character state #\/)
  (check "选区按 / 包成分数"
         (equal (eikonal.math:formula-expression
                 (eikonal.math:formula-edit-state-formula state))
                '(frac (+ a b) (empty)))))
(multiple-value-bind (formula state) (selected-state '(+ a b) '(0) '(1))
  (declare (ignore formula))
  (eikonal.math:formula-editor-type-character state #\()
  (check "选区按 ( 包成 FENCE"
         (equal (eikonal.math:formula-expression
                 (eikonal.math:formula-edit-state-formula state))
                '(fence :paren (+ a b)))))

;;; --- 标识符 ---------------------------------------------------------------
(check "foo 是标识符"
       (let ((value (typed "foo"))) (and (symbolp value) (string-equal (symbol-name value)
                                                                     "FOO"))))
(check "ab 是标识符"
       (let ((value (typed "ab"))) (and (symbolp value) (string-equal (symbol-name value)
                                                                    "AB"))))
(check "alpha 仍走符号表"
       (let ((value (typed "alpha"))) (and (symbolp value)
                                           (string-equal (symbol-name value) "ALPHA"))))
(check "theta 中间态不是文本"
       (let* ((formula (eikonal.math:make-math-formula '(empty)))
              (state (fresh-state))
              (shapes '()))
         (eikonal.math:formula-editor-focus state formula nil)
         (loop for character across "theta"
               do (eikonal.math:formula-editor-type-character state character)
                  (push (eikonal.math:formula-expression
                         (eikonal.math:formula-edit-state-formula state))
                        shapes))
         (notany #'text-form-p shapes)))

(check "M-f / M-s 命令已定义"
       (and (fboundp 'eikonal.math:formula-fraction)
            (fboundp 'eikonal.math:formula-square-root)))

(report-audit :label "MI1 公式部分结构")
(if (zerop *failures*)
    (progn (format t "~&@@@ FORMULA-PARTIAL-INPUT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FORMULA-PARTIAL-INPUT-FAILED~%") (uiop:quit 1)))
