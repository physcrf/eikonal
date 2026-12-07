;;; ER2.5 探针：失败结果里的条件类型与 restart 名字。
;;;
;;;   sbcl --non-interactive --load dev/checks/check-command-outcome-fields.lisp
;;;
;;; 规则：agent 只看结构字段（:condition-type / :restarts / :recoveries），
;;; 不解析 message；message 仍是给人看的。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))
(load (merge-pathnames "support.lisp" *load-truename*))

(let* ((outcome (eikonal.editor.base:make-command-outcome
                 :status :failed :command 'probe-command))
       (condition (make-condition 'eikonal.document:document-state-error
                                  :operation 'document-undo
                                  :document nil
                                  :revision 3)))
  (setf (eikonal.editor.base:command-outcome-condition outcome) condition
        (eikonal.editor.base:command-outcome-message outcome) "boom"
        (eikonal.editor.base:command-outcome-recoveries outcome)
        '((:name :retry :label "retry") (:name :abort :label "abort")))
  (let ((plist (eikonal.editor.base:command-outcome-plist outcome)))
    (check "失败结果带 condition-type"
           (string= "document-state-error" (getf plist :condition-type)))
    (check "失败结果带 restart 名字列表"
           (equal '(:retry :abort) (getf plist :restarts)))
    (check ":recoveries 仍保留 label"
           (equal "retry" (getf (first (getf plist :recoveries)) :label)))
    (check "message 与结构字段分开"
           (string= "boom" (getf plist :message)))))

(report-audit :label "command outcome 字段")
(unless *check-runner-active*
  (uiop:quit (if (zerop *failures*) 0 1)))
