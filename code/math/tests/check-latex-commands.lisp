;;; 审计：公式 <-> 外部 LaTeX/MathML 的复制/粘贴命令核心（P7）。
;;;
;;;   sbcl --non-interactive --load check-latex-commands.lisp
;;;
;;; 覆盖可测试的核心函数（命令只负责取状态/提示）：
;;;   * 复制：公式 -> LaTeX/MathML 字符串并进剪贴板；
;;;   * 粘贴：LaTeX -> 节点 -> 一次 document 事务替换公式，undo 恢复旧对象；
;;;   * 解析失败向上抛错，不产生半截事务。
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

(eikonal.editor.api:define-mode latex-command-test-mode
    (:description "LaTeX command test" :lighter "LCT")
  nil)

(defmethod eikonal.editor.api:mode-document-capabilities
    ((mode latex-command-test-mode))
  (declare (ignore mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

(defun make-state ()
  (let* ((formula (eikonal.math:make-math-formula
                   (eikonal.math:frac (eikonal.math:var "a")
                                      (eikonal.math:var "b"))))
         (document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.editor.api:make-inline-object formula))))
         (session (eikonal.editor.api:make-document-session
                   document :mode (eikonal.editor.api:find-mode
                                   "latex-command-test-mode")
                   :backend :tree))
         (state (eikonal.math:ensure-formula-edit-state
                 (eikonal.editor.api:session-view-state session))))
    (setf (eikonal.math:formula-edit-state-formula state) formula
          (eikonal.math:formula-edit-state-node-index state) 0
          (eikonal.math:formula-edit-state-path state) nil)
    (list formula document session state)))

;;; 复制
(let* ((entry (make-state))
       (formula (first entry))
       (state (fourth entry))
       (latex (eikonal.math::formula-copy-latex-string state)))
  (check "复制 LaTeX 字符串" (string= "\\frac{a}{b}" latex) latex)
  (check "LaTeX 进了剪贴板" (string= latex (eikonal.editor.api:clipboard-current-text))
         (eikonal.editor.api:clipboard-current-text))
  (check "复制不换公式对象"
         (eq formula (eikonal.math:formula-edit-state-formula state))))

(let* ((entry (make-state))
       (state (fourth entry))
       (mathml (eikonal.math::formula-copy-mathml-string state)))
  (check "复制 MathML 字符串"
         (string= "<mfrac><mi>a</mi><mi>b</mi></mfrac>" mathml)
         mathml)
  (check "MathML 进了剪贴板" (string= mathml (eikonal.editor.api:clipboard-current-text))))

;;; 粘贴：替换 + 一次 undo
(let* ((entry (make-state))
       (old-formula (first entry))
       (document (second entry))
       (session (third entry))
       (state (fourth entry))
       (new (let ((eikonal.math::*formula-edit-document* document))
              (eikonal.math::formula-paste-latex-string
               state "\\frac{x}{y}" :session session))))
  (check "粘贴后节点是分式"
         (equal '(frac x y) (eikonal.math:formula-expression new))
         (eikonal.math:formula-expression new))
  (check "粘贴产生新公式对象（换节点）" (not (eq old-formula new)))
  (check "state 指向新对象"
         (eq new (eikonal.math:formula-edit-state-formula state)))
  (check "document 里也是新对象"
         (eq new (eikonal.document:node-object
                  (eikonal.document:document-node-at document 0))))
  (check "粘贴走 document undo，一步回到旧表达式"
         (and (eikonal.editor.api:session-undo session)
              (equal '(frac a b)
                     (eikonal.math:formula-expression
                      (eikonal.document:node-object
                       (eikonal.document:document-node-at document 0)))))
         (eikonal.math:formula-expression
          (eikonal.document:node-object (eikonal.document:document-node-at document 0)))))

;;; 解析失败：抛错，不产生新对象。
(let* ((entry (make-state))
       (state (fourth entry))
       (message (handler-case
                    (progn (eikonal.math::formula-paste-latex-string
                            state "\\notacommand{x}")
                           nil)
                  (error (condition) (princ-to-string condition)))))
  (check "坏 LaTeX 报错" (and message (search "不认识的命令" message)) message))

(report-audit :label "公式 LaTeX 命令")
(if (zerop *failures*)
    (progn (format t "~&@@@ LATEX-COMMANDS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ LATEX-COMMANDS-FAILED~%") (uiop:quit 1)))
