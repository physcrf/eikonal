;;; 审计：公式引用节点（P7 引用）。
;;;
;;;   sbcl --non-interactive --load check-formula-reference.lisp
;;;
;;; 覆盖：(ref label) 的构造/写回、LaTeX \\ref 的导出与导入、MathML 占位、
;;; 排版宽度。真正的编号/解析仍是文档级后续工作。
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

(let ((node (eikonal.math:ref "eq:one")))
  (check "构造器写回 (ref \"eq:one\")"
         (equal '(eikonal.math:ref "eq:one") (eikonal.math:node->form node))
         (eikonal.math:node->form node))
  (check "LaTeX 导出是 \\ref"
         (string= "\\ref{eq:one}" (eikonal.math:node->latex node))
         (eikonal.math:node->latex node))
  (check "MathML 是文本占位"
         (string= "<mtext>(ref eq:one)</mtext>" (eikonal.math:node->mathml node))
         (eikonal.math:node->mathml node))
  (let ((formula (eikonal.math:make-math-formula
                  (eikonal.math:seq (eikonal.math:ref "eq:one")))))
    (check "引用公式能排版（宽 > 0）"
           (plusp (eikonal.math:formula-box-width (eikonal.math:formula-box formula)))
           (eikonal.math:formula-box-width (eikonal.math:formula-box formula)))))

;;; LaTeX 导入 -> 节点 -> 再导出。
(let* ((node (eikonal.math:latex-string->node "\\ref{eq:two}"))
       (form (eikonal.math:node->form node)))
  (check "LaTeX 导入成 ref 节点"
         (equal '(eikonal.math:ref "eq:two") form)
         form)
  (check "导入后再导出稳定"
         (string= "\\ref{eq:two}" (eikonal.math:node->latex node))
         (eikonal.math:node->latex node)))

;;; 空标签/空白标签拒绝。
(dolist (label '("" "  " "eq one" "eq{one}"))
  (let ((message (handler-case (progn (eikonal.math:ref label) nil)
                   (error (condition) (princ-to-string condition)))))
    (check (format nil "非法引用标签 ~s 报错" label)
           (not (null message))
           message)))

(report-audit :label "公式引用")
(if (zerop *failures*)
    (progn (format t "~&@@@ FORMULA-REFERENCE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FORMULA-REFERENCE-FAILED~%") (uiop:quit 1)))
