;;; MI1 M1：部分结构、自动配对、选区 + 结构运算符、M-f/M-s。
;;;
;;;   sbcl --non-interactive --load check-formula-partial-input.lisp
;;;
;;; 键位依据是 TeXmacs 2.1.4 的 progs/math/math-kbd.scm（M-f 分数、M-s 根号、
;;; `^`/`_` 脚本、`(`… 自动配对）；`/` 和 `\` 是普通字面字符，
;;; 分数入口是 `M-f`。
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



;; These checks cover the paired-FENCE input path, which is the TeXmacs-style
;; default.  The literal one-key path is audited by
;; CHECK-FORMULA-LITERAL-DELIMITERS with the variable explicitly set to NIL.
(setf eikonal.math:*formula-auto-pair-delimiters-p* t)

(defun fresh-state ()
  (eikonal.math:ensure-formula-edit-state (eikonal.editor.api:make-view-state)))

(defun state-for (initial)
  (let ((formula (eikonal.math:make-math-formula initial))
        (state (fresh-state)))
    (eikonal.math:formula-editor-focus state formula nil)
    (values formula state)))

(defun typed (string &optional (initial (eikonal.math:empty)))
  "Type STRING one character at a time into a fresh INITIAL formula."
  (multiple-value-bind (formula state) (state-for initial)
    (declare (ignore formula))
    (loop for character across string
          do (eikonal.math:formula-editor-type-character state character))
    (values (eikonal.math:formula-expression
             (eikonal.math:formula-edit-state-formula state))
            state)))

(defun text-form-p (expression)
  (and (consp expression)
       (symbolp (first expression))
       (string= "TEXT" (symbol-name (first expression)))))

;;; ---------------------------------------------------------------------------
;;; 1. 部分结构：前缀不落成 (TEXT …)
;;; ---------------------------------------------------------------------------

(check "a+ 是带空槽的加法" (equal (typed "a+") '(+ a (empty)))
       (format nil "~s" (typed "a+")))
(check "x^ 是带空槽的上标" (equal (typed "x^") '(sup x (empty)))
       (format nil "~s" (typed "x^")))
(check "x_ 是带空槽的下标" (equal (typed "x_") '(sub x (empty)))
       (format nil "~s" (typed "x_")))
(check "a/ 把 / 作为单字符原子接在 a 后面"
       (equal (typed "a/") (list 'list 'a (intern "/" :cl-user)))
       (format nil "~s" (typed "a/")))
(check "a/b+ 的 / 是原子，+ 接在整项后面"
       (equal (typed "a/b+") '(+ (list a / b) (empty)))
       (format nil "~s" (typed "a/b+")))
(check "(a+b 是括号 FENCE，不是文本"
       (equal (typed "(a+b") '(fence :paren (+ a b)))
       (format nil "~s" (typed "(a+b")))
(check "只敲 ( 就得到带空槽的 FENCE"
       (equal (typed "(") '(fence :paren (empty)))
       (format nil "~s" (typed "(")))
(check "|x 是竖线 FENCE"
       (equal (typed "|x") '(fence :bar x))
       (format nil "~s" (typed "|x")))
(check "单独 - 是一元负号结构"
       (equal (typed "-") '(- (empty)))
       (format nil "~s" (typed "-")))
(check "不完整前缀里没有 (TEXT …) 节点"
       (notany #'text-form-p (list (typed "a+") (typed "x^")
                                   (typed "a*") (typed "(a+b"))))

(check "a+ 后继续打 b 得到加法"
       (equal (typed "a+b") '(+ a b)))
(check "x^ 后继续打 2 得到上标"
       (equal (typed "x^2") '(sup x 2)))
(check "a/ 后继续打 b 成相邻因子"
       (equal (typed "a/b") (list 'list 'a (intern "/" :cl-user) 'b)))
(check "(a+b 后补 ) 焦点退出 FENCE"
       (multiple-value-bind (expression state) (typed "(a+b)")
         (and (equal expression '(fence :paren (+ a b)))
              (null (eikonal.math:formula-edit-state-path state))))
       (format nil "~s" (typed "(a+b)")))

;;; ---------------------------------------------------------------------------
;;; 2. 自动配对：开定界符、闭定界符、空配对退格
;;; ---------------------------------------------------------------------------

(multiple-value-bind (expression state) (typed "(")
  (check "开括号后焦点在 FENCE 内容格"
         (equal (eikonal.math:formula-edit-state-path state) '(1))
         (format nil "~s" (eikonal.math:formula-edit-state-path state)))
  (check "括号内容格是空槽"
         (equal expression '(fence :paren (empty)))))

(multiple-value-bind (expression state) (typed "()")
  (check "闭括号不写进内容，焦点回到 FENCE 上"
         (and (equal expression '(fence :paren (empty)))
              (null (eikonal.math:formula-edit-state-path state)))))

(multiple-value-bind (expression state) (typed "([])")
  (declare (ignore state))
  (check "方括号也配对"
         (equal expression '(fence :paren (fence :bracket (empty))))
         (format nil "~s" expression)))

;; 用户 2026-11-23：闭合括号后继续敲 `+`/`^`，应接在括号后面成为新结构，
;; 而不是把 `(+ (empty))` 当成一个因子塞进乘法里（看起来像“卡在括号里”）。
(multiple-value-bind (expression state) (typed "()+2")
  (check "闭括号后 +2 继续成加法"
         (equal expression '(+ (fence :paren (empty)) 2))
         (format nil "~s" expression))
  (check "闭括号后 + 的右槽拿到焦点"
         (equal (eikonal.math:formula-edit-state-path state) '(1))
         (format nil "~s" (eikonal.math:formula-edit-state-path state))))

(multiple-value-bind (expression state) (typed "()^2")
  (check "闭括号后 ^2 继续成上标"
         (equal expression '(sup (fence :paren (empty)) 2))
         (format nil "~s" expression))
  (check "闭括号后 ^ 的指数槽拿到焦点"
         (equal (eikonal.math:formula-edit-state-path state) '(1))))

;; 中文输入法常常把圆括号打成全角；它们应和 ASCII 括号一样自动配对。
(multiple-value-bind (expression state) (typed "（x）")
  (check "全角括号自动配对"
         (equal expression '(fence :paren x))
         (format nil "~s" expression))
  (check "全角闭括号把焦点移出 FENCE"
         (null (eikonal.math:formula-edit-state-path state))))

(multiple-value-bind (expression state) (typed "（）")
  (check "空全角括号是空 FENCE"
         (equal expression '(fence :paren (empty)))
         (format nil "~s" expression))
  (check "空全角括号闭合后焦点在 FENCE 后"
         (null (eikonal.math:formula-edit-state-path state))))

;; 闭括号之后如果父式里还有空的插入格，焦点应落到那里；已有内容则停在 fence 后面
;; （光标画在右括号上），不要跳过那段内容。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:plus (eikonal.math:fence :paren (eikonal.math:var "x")) (eikonal.math:empty))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0 1))
  (eikonal.math:formula-editor-type-character state #\))
  (check "闭括号后焦点到下一个空内容格"
         (equal (eikonal.math:formula-edit-state-path state) '(1))
         (format nil "~s" (eikonal.math:formula-edit-state-path state))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:plus (eikonal.math:fence :paren (eikonal.math:var "x")) (eikonal.math:var "y"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0 1))
  (eikonal.math:formula-editor-type-character state #\))
  (check "闭括号后不跳过已有内容"
         (equal (eikonal.math:formula-edit-state-path state) '(0))
         (format nil "~s" (eikonal.math:formula-edit-state-path state))))

;; 空配对退格整体删。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (eikonal.math:formula-editor-type-character state #\()
  (eikonal.math:formula-editor-backspace state)
  (check "空配对退格回到空槽"
         (equal (eikonal.math:formula-expression
                 (eikonal.math:formula-edit-state-formula state))
                '(empty))))

;; 不配对的闭括号被吞掉，不变成正文。
(check "多余的 ) 不写正文"
       (equal (typed ")") '(empty))
       (format nil "~s" (typed ")")))

;; 复合格上按开定界符：追加一个括号因子，不吞键。
(multiple-value-bind (expression state) (typed "x^2(")
  (check "复合格上按 ( 追加括号因子"
         (equal expression '(list (sup x 2) (fence :paren (empty))))
         (format nil "~s" expression))
  (check "新括号的焦点在内容格"
         (equal (eikonal.math:formula-edit-state-path state) '(1 1))
         (format nil "~s" (eikonal.math:formula-edit-state-path state))))

(multiple-value-bind (expression state) (typed "(a+b)(")
  (declare (ignore state))
  (check "已闭合括号上再按 ( 也是相邻排布"
         (equal expression '(list (fence :paren (+ a b)) (fence :paren (empty))))
         (format nil "~s" expression)))

;;; ---------------------------------------------------------------------------
;;; 3. 选区 + 结构运算符 = wrap
;;; ---------------------------------------------------------------------------

(defun selected-state (expression anchor focus)
  (let ((formula (eikonal.math:make-math-formula expression))
        (state (fresh-state)))
    (eikonal.math:formula-editor-focus state formula anchor)
    (eikonal.math:formula-editor-mark state)
    (eikonal.math:formula-editor-focus state formula focus)
    (values formula state)))

(multiple-value-bind (formula state) (selected-state (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) '(0) '(1))
  (declare (ignore formula))
  (eikonal.math:formula-editor-type-character state #\^)
  (check "选区按 ^ 包成上标（包住共同父式）"
         (equal (eikonal.math:formula-expression
                 (eikonal.math:formula-edit-state-formula state))
                '(sup (+ a b) (empty)))
         (format nil "~s" (eikonal.math:formula-expression
                           (eikonal.math:formula-edit-state-formula state)))))

(multiple-value-bind (formula state) (selected-state (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) '(0) '(1))
  (declare (ignore formula))
  (eikonal.math:formula-editor-type-character state #\/)
  (check "选区按 / 在第一格写字面字符，其余清空"
         (equal (eikonal.math:formula-expression
                 (eikonal.math:formula-edit-state-formula state))
                '(+ (text "/") (empty)))))

(multiple-value-bind (formula state) (selected-state (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) '(0) '(1))
  (declare (ignore formula))
  (eikonal.math:formula-editor-type-character state #\+)
  (check "选区按 + 包成二元加法，右槽为空"
         (equal (eikonal.math:formula-expression
                 (eikonal.math:formula-edit-state-formula state))
                '(+ (+ a b) (empty)))))

(multiple-value-bind (formula state) (selected-state (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) '(0) '(1))
  (declare (ignore formula))
  (eikonal.math:formula-editor-type-character state #\()
  (check "选区按 ( 包成 FENCE"
         (equal (eikonal.math:formula-expression
                 (eikonal.math:formula-edit-state-formula state))
                '(fence :paren (+ a b)))))

;; 单格选区：包它自己。
(multiple-value-bind (formula state) (selected-state (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) '(0) '(0))
  (declare (ignore formula))
  (eikonal.math:formula-editor-wrap-selection state :sup)
  (check "单格选区包成上标"
         (equal (eikonal.math:formula-expression
                 (eikonal.math:formula-edit-state-formula state))
                '(+ (sup a (empty)) b))))

(check "选区操作不产生 (TEXT …)"
       (multiple-value-bind (formula state) (selected-state (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) '(0) '(1))
         (declare (ignore formula))
         (eikonal.math:formula-editor-type-character state #\^)
         (notany #'text-form-p
                 (list (eikonal.math:formula-expression
                        (eikonal.math:formula-edit-state-formula state))))))

;;; ---------------------------------------------------------------------------
;;; 4. M-f / M-s：TeXmacs 的显式结构入口
;;; ---------------------------------------------------------------------------

(check "M-f 命令已定义" (fboundp 'eikonal.math:formula-fraction))
(check "M-s 命令已定义" (fboundp 'eikonal.math:formula-square-root))

(check "formula-fraction 与 formula-square-root 是用户命令"
       (and (fboundp 'eikonal.math:formula-fraction)
            (fboundp 'eikonal.math:formula-square-root)))

;; 模型侧的 M-f 语义：当前格包成分数，焦点进分子（用户 2026-11-24：默认在上面）。
(let* ((formula (eikonal.math:make-math-formula 'x))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (eikonal.math:formula-editor-wrap state :frac nil :numerator)
  (check "M-f 的模型动作：分数 + 焦点分子"
         (and (equal (eikonal.math:formula-expression
                      (eikonal.math:formula-edit-state-formula state))
                     '(frac x (empty)))
              (equal (eikonal.math:formula-edit-state-path state) '(0)))))

;; TeXmacs 的 M-n / M-a / M-b：取反、上脚本、下脚本。
(let* ((formula (eikonal.math:make-math-formula 'x))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (eikonal.math:formula-editor-wrap state :neg)
  (check "M-n 的模型动作：取反 + 焦点进内容"
         (and (equal (eikonal.math:formula-expression
                      (eikonal.math:formula-edit-state-formula state))
                     '(neg x))
              (equal (eikonal.math:formula-edit-state-path state) '(0)))))

(let* ((formula (eikonal.math:make-math-formula 'x))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (eikonal.math:formula-editor-wrap state :above)
  (check "M-a 的模型动作：上脚本 + 焦点进脚本槽"
         (and (equal (eikonal.math:formula-expression
                      (eikonal.math:formula-edit-state-formula state))
                     '(above (empty) x))
              (equal (eikonal.math:formula-edit-state-path state) '(0)))))

(let* ((formula (eikonal.math:make-math-formula 'x))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula nil)
  (eikonal.math:formula-editor-wrap state :below)
  (check "M-b 的模型动作：下脚本 + 焦点进脚本槽"
         (and (equal (eikonal.math:formula-expression
                      (eikonal.math:formula-edit-state-formula state))
                     '(below (empty) x))
              (equal (eikonal.math:formula-edit-state-path state) '(0)))))

(multiple-value-bind (formula state)
    (selected-state (eikonal.math:plus (eikonal.math:var "a")
                                       (eikonal.math:var "b"))
                    '(0) '(1))
  (declare (ignore formula))
  (eikonal.math:formula-editor-wrap-selection state :above)
  (check "M-a 在选区上包住共同父式"
         (and (equal (eikonal.math:formula-expression
                      (eikonal.math:formula-edit-state-formula state))
                     '(above (empty) (+ a b)))
              (equal (eikonal.math:formula-edit-state-path state) '(0)))))

(report-audit :label "公式部分结构/结构键")
(if (zerop *failures*)
    (progn (format t "~&@@@ FORMULA-PARTIAL-INPUT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FORMULA-PARTIAL-INPUT-FAILED~%") (uiop:quit 1)))
