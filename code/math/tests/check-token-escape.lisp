;;; MI3.4：保留字/模板的逃逸路径与自动识别开关。
;;;
;;;   sbcl --non-interactive --load check-token-escape.lisp
;;;
;;; 默认 `cos` 在边界上变成 COS 模板；本审计验证三条“想写字面名字”的路径：
;;;   - 空格分隔：c o s；
;;;   - 乘号分隔：c*o*s；
;;;   - TEXT/UPRIGHT：text 模板里输入 cos；
;;; 以及 *FORMULA-AUTO-FUNCTION-TEMPLATES-P* NIL 时模板名一律按标识符。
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

(defun fresh-state (&optional (initial (eikonal.math:empty)))
  (let* ((formula (eikonal.math:make-math-formula initial))
         (state (eikonal.math:ensure-formula-edit-state
                 (eikonal.editor.api:make-view-state))))
    (eikonal.math:formula-editor-focus state formula nil)
    state))

(defun typed (state string)
  (loop for character across string
        do (eikonal.math:formula-editor-type-character state character))
  state)

(defun expression-of (state)
  (eikonal.math:formula-expression
   (eikonal.math:formula-edit-state-formula state)))

(defun printed (state)
  (format nil "~s" (expression-of state)))

(defun contains-text-p (state needle)
  (search needle (printed state)))

;;; ---------------------------------------------------------------------------
;;; 1. 默认：模板识别仍在
;;; ---------------------------------------------------------------------------

(let ((state (fresh-state)))
  (typed state "cos ")
  (check "默认 cos + Space 仍是模板"
         (contains-text-p state "COS")
         (printed state)))

;;; ---------------------------------------------------------------------------
;;; 2. 空格分隔：c o s
;;; ---------------------------------------------------------------------------

(let ((state (fresh-state)))
  (typed state "c o s")
  (check "c o s 不是 COS 模板"
         (not (contains-text-p state "(COS"))
         (printed state))
  (check "c o s 是相邻的三个符号"
         (let ((expression (expression-of state)))
           (and (consp expression)
                (string= "LIST" (symbol-name (first expression)))
                (equal (mapcar (lambda (item)
                                 (and (symbolp item) (symbol-name item)))
                               (rest expression))
                       '("C" "O" "S"))))
         (printed state)))

;;; ---------------------------------------------------------------------------
;;; 3. 乘号分隔：c*o*s
;;; ---------------------------------------------------------------------------

(let ((state (fresh-state)))
  (typed state "c*o*s")
  (check "c*o*s 不是 COS 模板"
         (not (contains-text-p state "(COS"))
         (printed state))
  (check "c*o*s 保持乘法结构"
         (contains-text-p state "*")
         (printed state)))

;;; ---------------------------------------------------------------------------
;;; 4. TEXT 模板：显式字面文本
;;; ---------------------------------------------------------------------------

(let ((state (fresh-state)))
  (typed state "text")
  (eikonal.math::commit-formula-token state)
  (check "text 边界确认后安装 TEXT 模板"
         (contains-text-p state "TEXT")
         (printed state))
  (typed state "cos")
  (check "TEXT 里键入 cos 得到字面文本"
         (contains-text-p state "\"cos\"")
         (printed state))
  (check "TEXT 里的 cos 不是模板"
         (not (contains-text-p state "(COS"))
         (printed state)))

;;; ---------------------------------------------------------------------------
;;; 5. 关闭自动模板识别
;;; ---------------------------------------------------------------------------

(let ((state (fresh-state)))
  (let ((eikonal.math:*formula-auto-function-templates-p* nil))
    (typed state "cos "))
  (check "关闭自动识别后 cos 是标识符"
         (and (symbolp (expression-of state))
              (string= "COS" (symbol-name (expression-of state))))
         (printed state)))

(let ((state (fresh-state)))
  (let ((eikonal.math:*formula-auto-function-templates-p* nil))
    (typed state "sqrt "))
  (check "关闭自动识别后 sqrt 是标识符"
         (and (symbolp (expression-of state))
              (string= "SQRT" (symbol-name (expression-of state))))
         (printed state)))

(let ((state (fresh-state)))
  (let ((eikonal.math:*formula-auto-function-templates-p* nil))
    (typed state "sinx"))
  (check "关闭自动识别后 sinx 不拆成 SIN 模板"
         (and (symbolp (expression-of state))
              (string= "SINX" (symbol-name (expression-of state))))
         (printed state)))

(let ((state (fresh-state)))
  (let ((eikonal.math:*formula-auto-function-templates-p* nil))
    (typed state "a mod b "))
  (check "关闭自动识别不影响词运算符"
         (contains-text-p state "MOD")
         (printed state)))

;;; 分类器层面也要一致。
(let ((token (let ((eikonal.math:*formula-auto-function-templates-p* nil))
               (eikonal.math::classify-formula-token
                "cos" :package (find-package '#:eikonal.math)
                      :boundary-p t))))
  (check "关闭识别时分类器返回 :VALUE"
         (eq (eikonal.math::formula-input-token-kind token) :value)
         (format nil "~s" token))
  (check "关闭识别时分类器值是 COS 标识符"
         (and (symbolp (eikonal.math::formula-input-token-value token))
              (string= "COS"
                       (symbol-name
                        (eikonal.math::formula-input-token-value token))))
         (format nil "~s" token)))

(report-audit :label "MI3 保留字逃逸")
(if (zerop *failures*)
    (progn (format t "~&@@@ TOKEN-ESCAPE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ TOKEN-ESCAPE-FAILED~%") (uiop:quit 1)))
