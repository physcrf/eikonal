;;;; latex-commands.lisp — 公式 <-> 外部 LaTeX/MathML 的命令层（P7）。
;;;;
;;;; 复制方向只读：把当前公式投影成 LaTeX / MathML 放上剪贴板。
;;;; 粘贴方向走一次 document 事务（formula-replace-in-document），撤销由 document
;;;; undo 承担，不引入第二条历史。
(cl:in-package #:eikonal.math)

;;; ---------------------------------------------------------------------------
;;; 可测试的核心（命令只负责取状态与提示）
;;; ---------------------------------------------------------------------------

(defun formula-copy-latex-string (state)
  "把 STATE 的公式导出成 LaTeX 并放上剪贴板；返回字符串。"
  (let ((latex (formula->latex (formula-edit-state-formula state))))
    (api:clipboard-push-text latex)
    latex))

(defun formula-copy-mathml-string (state)
  "把 STATE 的公式导出成 MathML 并放上剪贴板；返回字符串。"
  (let ((mathml (formula->mathml (formula-edit-state-formula state))))
    (api:clipboard-push-text mathml)
    mathml))

(defun formula-paste-latex-string (state text &key session)
  "把 TEXT 解析成节点，替换 STATE 的公式；返回新 FORMULA。

替换是一次 document 事务（SESSION 缺省取当前 session）；没有 session 时退回原地
重排。解析失败时抛错，调用方决定怎么提示。"
  (let* ((node (latex-string->node text))
         (formula (formula-edit-state-formula state))
         (new (formula-replace-in-document formula node :session session)))
    (setf (formula-edit-state-formula state) new)
    (formula-editor-focus state new nil)
    new))

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(api:define-user-command (formula-copy-latex
                          :name "Copy formula as LaTeX"
                          :command-table api:global-table
                          :safety :read :approval :never
                          :agent-callable :yes) ()
  "把当前公式导出成 LaTeX 数学片段并复制到剪贴板（M-x）。"
  (let ((state (current-formula-edit-state)))
    (if (null state)
        (api:display-message "光标不在公式里。")
        (let ((latex (formula-copy-latex-string state)))
          (api:display-message "已复制 LaTeX：~a" latex)))))

(api:define-user-command (formula-copy-mathml
                          :name "Copy formula as MathML"
                          :command-table api:global-table
                          :safety :read :approval :never
                          :agent-callable :yes) ()
  "把当前公式导出成 Presentation MathML 并复制到剪贴板（M-x）。"
  (let ((state (current-formula-edit-state)))
    (if (null state)
        (api:display-message "光标不在公式里。")
        (let ((mathml (formula-copy-mathml-string state)))
          (api:display-message "已复制 MathML（~d 字符）" (length mathml))))))

(api:define-user-command (formula-paste-latex
                          :name "Paste LaTeX into formula"
                          :command-table api:global-table
                          :safety :write :approval :never
                          :agent-callable :no) ()
  "把剪贴板里的 LaTeX 数学片段解析并替换当前公式（M-x）。"
  (let ((state (current-formula-edit-state))
        (text (api:clipboard-current-text)))
    (cond
      ((null state)
       (api:display-message "光标不在公式里。"))
      ((or (null text) (zerop (length text)))
       (api:display-message "剪贴板里没有文本。"))
      (t
       (handler-case
           (let ((new (formula-paste-latex-string state text)))
             (api:refresh-current-pane eikonal.clim:*application-frame*)
             (api:display-message "已粘贴 LaTeX：~a"
                                  (formula->latex new)))
         (error (condition)
           (api:display-message "LaTeX 解析失败：~a" condition)))))))
