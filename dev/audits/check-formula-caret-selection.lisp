;;; 审计：MI1 M3 —— 公式内的光标、选区与按键。
;;;
;;;   sbcl --non-interactive --load check-formula-caret-selection.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defun fresh-state ()
  (eikonal.math:ensure-formula-edit-state (eikonal.api:make-view-state)))

(defun state-for (expression &optional path offset)
  (let ((formula (eikonal.math:make-math-formula expression))
        (state (fresh-state)))
    (if offset
        (eikonal.math:formula-editor-focus state formula path offset)
        (eikonal.math:formula-editor-focus state formula path))
    (values formula state)))

(defun expression-of (state)
  (eikonal.math:formula-expression
   (eikonal.math:formula-edit-state-formula state)))

;;; --- Delete 方向 ----------------------------------------------------------
(multiple-value-bind (formula state) (state-for '(text "abc") nil 1)
  (declare (ignore formula))
  (eikonal.math:formula-editor-forward-delete state)
  (check "Delete 删右边的字符" (equal (expression-of state) '(text "ac")))
  (check "Delete 不改 offset" (= (eikonal.math:formula-edit-state-offset state) 1)))
(multiple-value-bind (formula state) (state-for '(text "a") nil 1)
  (declare (ignore formula))
  (eikonal.math:formula-editor-forward-delete state)
  (check "删空文本叶变成空槽" (equal (expression-of state) '(empty))))
(multiple-value-bind (formula state) (state-for '(+ a b) '(0))
  (declare (ignore formula))
  (eikonal.math:formula-editor-delete-key state :backward)
  (check "Backspace 仍清当前格" (equal (expression-of state) '(+ (empty) b))))

;;; --- 复合格追加因子 -------------------------------------------------------
(multiple-value-bind (formula state) (state-for '(frac a b) nil)
  (declare (ignore formula))
  (eikonal.math:formula-editor-type-character state #\c)
  (check "复合格上打字追加因子" (equal (expression-of state) '(* (frac a b) c)))
  (check "焦点在新因子上" (equal (eikonal.math:formula-edit-state-path state) '(1))))

;;; --- 选区 ----------------------------------------------------------------
(multiple-value-bind (formula state) (state-for '(+ a b) '(0))
  (declare (ignore formula))
  (check "选区端点可标记" (equal (eikonal.math:formula-editor-mark state) '(0)))
  (eikonal.math:formula-editor-focus
   state (eikonal.math:formula-edit-state-formula state) '(1))
  (check "标记 + 移动形成选区"
         (equal (eikonal.math:formula-selection-paths state) '((0) (1))))
  (check "跨格选区的包装路径是共同父式"
         (multiple-value-bind (path found-p)
             (eikonal.math:formula-selection-subexpression-path state)
           (and found-p (null path)))))

(check "Shift+扩选协议默认不消费"
       (null (eikonal.editor.base:inline-object-extend-selection
              (make-instance 'eikonal.rich-text:rich-text :text "x")
              :right)))

;;; --- Esc ----------------------------------------------------------------
(check "公式 Esc 处理器已注册"
       (member 'eikonal.math::formula-focus-escape-handler
               eikonal.editor.base::*focus-escape-handlers*
               :test #'eq))
(check "没有活动公式时 Esc 处理器返回 NIL"
       (null (eikonal.math::formula-focus-escape-handler)))

(report-audit :label "MI1 公式光标/选区")
(if (zerop *failures*)
    (progn (format t "~&@@@ FORMULA-CARET-SELECTION-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FORMULA-CARET-SELECTION-FAILED~%") (uiop:quit 1)))
