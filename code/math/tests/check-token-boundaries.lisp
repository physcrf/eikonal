;;; MI3.2：token 边界收口审计。
;;;
;;;   sbcl --non-interactive --load check-token-boundaries.lisp
;;;
;;; 两件事：
;;; 1. 行为：同一段键入（`cos`/`sin`/`foo`）在 Space、Tab、运算符、导航/离开这些
;;;    边界上得到同一个 token 结果，不再各走一套 finalize；
;;; 2. 结构：源码里 token 提交入口只有 COMMIT-FORMULA-TOKEN；
;;;    FORMULA-EDITOR-FINALIZE-TYPING 只剩兼容别名，没有第二个实现/调用点。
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

(defun typing (state)
  (or (eikonal.math:formula-edit-state-typing state) ""))

(defun pending (state)
  (or (eikonal.math::formula-edit-state-pending-text state) ""))

(defun boundary (state kind)
  "在 STATE 上执行一种 token 边界；返回表达式。"
  (ecase kind
    (:space (eikonal.math:formula-editor-type-character state #\Space))
    (:tab (eikonal.math:formula-editor-type-character state #\Tab))
    (:operator (eikonal.math:formula-editor-type-character state #\+))
    (:leave (eikonal.math::formula-editor-flush-typing state)))
  (expression-of state))

;;; ---------------------------------------------------------------------------
;;; 1. 行为：同一 token，不同边界同一个结果
;;; ---------------------------------------------------------------------------

(defun boundary-result (text kind)
  (let ((state (fresh-state)))
    (typed state text)
    (boundary state kind)
    (values (expression-of state) (typing state) (pending state))))

(dolist (case '(("cos" "COS 模板") ("sin" "SIN 模板")))
  (destructuring-bind (text label) case
    (let ((results
            (loop for kind in '(:space :tab :leave)
                  collect (multiple-value-bind (expression typing pending)
                              (boundary-result text kind)
                            (list kind expression typing pending)))))
      (check (format nil "~a：Space/Tab/离开得到同一个表达式" label)
             (every (lambda (row)
                      (equal (second row) (second (first results))))
                    (rest results))
             (format nil "~s" results))
      (dolist (row results)
        (destructuring-bind (kind expression typing pending) row
          (check (format nil "~a/~a：token 已提交，无 typing/pending 残留"
                         label kind)
                 (and (zerop (length typing)) (zerop (length pending)))
                 (format nil "typing=~s pending=~s" typing pending))
          (check (format nil "~a/~a：装的是模板，不是裸符号" label kind)
                 (and (consp expression)
                      (search (string-upcase text)
                              (format nil "~s" (first expression))))
                 (format nil "~s" expression)))))))

;;; 运算符边界：finalize 后还要包上 +，token 本身已提交。
(let* ((state (fresh-state))
       (expression (progn (typed state "cos")
                          (boundary state :operator))))
  (check "cos/运算符：先提交 COS 模板再应用 +"
         (and (consp expression)
              (search "COS" (format nil "~s" expression)))
         (format nil "~s" expression))
  (check "cos/运算符：没有未提交的 typing"
         (and (zerop (length (typing state)))
              (zerop (length (pending state))))
         (format nil "typing=~s pending=~s" (typing state) (pending state))))

;;; `sinx' 在引擎里逐键拆成 SIN 模板 + X；边界不应把它重读成标识符 SINX。
(let ((results
        (loop for kind in '(:space :tab :leave :operator)
              collect
              (multiple-value-bind (expression typing pending)
                  (boundary-result "sinx" kind)
                (declare (ignore typing pending))
                (list kind expression)))))
  (check "sinx：所有边界都保持 SIN 模板 + X"
         (every (lambda (row)
                  (search "SIN" (format nil "~s" (second row))))
                results)
         (format nil "~s" results))
  (check "sinx：没有一个边界把它变成标识符 SINX"
         (notany (lambda (row)
                   (string= "SINX"
                            (format nil "~s" (second row))))
                 results)
         (format nil "~s" results)))

;;; 普通标识符在所有边界上也是同一个符号。
(let ((results
        (loop for kind in '(:space :tab :leave)
              collect (multiple-value-bind (expression typing pending)
                          (boundary-result "foo" kind)
                        (declare (ignore typing pending))
                        (list kind expression)))))
  (check "foo：Space/Tab/离开都是符号 FOO"
         (every (lambda (row)
                  (and (symbolp (second row))
                       (string= "FOO" (symbol-name (second row)))))
                results)
         (format nil "~s" results)))

;;; ---------------------------------------------------------------------------
;;; 2. 结构：唯一提交入口
;;; ---------------------------------------------------------------------------

(defun source (name)
  (uiop:read-file-string (merge-pathnames name *root*)))

(defun count-string (needle haystack)
  (loop with start = 0
        for position = (search needle haystack :start2 start)
        while position
        count position
        do (setf start (+ position (length needle)))))

(let ((engine (source "input-engine.lisp"))
      (structure (source "structure.lisp"))
      (packages (source "packages.lisp")))
  (check "structure.lisp 不再直接调用旧 finalize 名"
         (zerop (count-string "formula-editor-finalize-typing" structure))
         (format nil "count=~d"
                 (count-string "formula-editor-finalize-typing" structure)))
  (check "input-engine 里旧名只剩兼容别名这一处"
         (= 1 (count-string "formula-editor-finalize-typing" engine))
         (format nil "count=~d"
                 (count-string "formula-editor-finalize-typing" engine)))
  (check "input-engine 的提交调用都指向 COMMIT-FORMULA-TOKEN"
         (>= (count-string "commit-formula-token" engine) 14)
         (format nil "count=~d" (count-string "commit-formula-token" engine)))
  (multiple-value-bind (symbol status)
      (find-symbol "COMMIT-FORMULA-TOKEN" :eikonal.math)
    (check "COMMIT-FORMULA-TOKEN 是包内唯一入口（不扩 external 面）"
           (and symbol (eq status :internal))
           (format nil "symbol=~s status=~s" symbol status)))
  (multiple-value-bind (symbol status)
      (find-symbol "FORMULA-EDITOR-FINALIZE-TYPING" :eikonal.math)
    (check "旧名仍是导出兼容入口"
           (and symbol (eq status :external))
           (format nil "symbol=~s status=~s" symbol status))))

;;; 旧名别名与主入口行为一致（同一个 token，结果相同）。
(let ((state (fresh-state)))
  (typed state "cos")
  (eikonal.math:formula-editor-finalize-typing state)
  (check "旧名别名仍提交 COS 模板"
         (search "COS" (format nil "~s" (expression-of state)))
         (format nil "~s" (expression-of state))))

(report-audit :label "MI3 token 边界收口")
(if (zerop *failures*)
    (progn (format t "~&@@@ TOKEN-BOUNDARIES-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ TOKEN-BOUNDARIES-FAILED~%") (uiop:quit 1)))
