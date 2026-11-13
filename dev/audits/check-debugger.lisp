;;; 审计：RP1 A4 的 *Debugger* 事后视图（无窗口部分）。
;;;
;;;   sbcl --non-interactive --load check-debugger.lisp
;;;
;;; 验的是 DEBUGGER-TEXT 的分节、DEBUGGER-RETRY-RESULT 的“重跑整个 form”、
;;; 以及三个 M-x 命令注册。阻塞式 live restart 选择不在本审计范围。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.api" :silent t))

(defun eval* (string)
  (eikonal.editor.base:eval-string string))

(defun result-status (result)
  (eikonal.editor.base:eval-result-status result))

(defvar *debugger-attempts* 0
  "Counter the retried form reads; the first run fails, the second succeeds.")

(let* ((form-text
         (format nil "(progn (incf *debugger-attempts*) ~
                       (if (= *debugger-attempts* 1) (error \"first\") :second))"))
       (failure (eval* form-text)))
  (check "失败结果有 form / condition / backtrace"
         (and (eq (result-status failure) :failed)
              (eikonal.editor.base:eval-result-form failure)
              (eikonal.editor.base:eval-result-condition failure)
              (listp (eikonal.editor.base:eval-result-backtrace failure))))
  (let ((text (eikonal.editor.base::debugger-text failure)))
    (check "debugger 文本：condition + form"
           (and (search "EVAL_FAILED" text)
                (search "first" text)
                (search "(progn" text :test #'char-equal)))
    (check "debugger 文本：restarts 与 backtrace 分节"
           (and (search "restarts:" text)
                (search "backtrace:" text)
                (search "不能再调用" text))))
  (let ((retried (eikonal.editor.base::debugger-retry-result failure)))
    (check "retry 重跑同一个 form 并成功"
           (and (eq (result-status retried) :ok)
                (search ":SECOND" (eikonal.editor.base:eval-result-printed retried))))
    (check "retry 真的执行了第二次"
           (= 2 *debugger-attempts*))))

(check "成功结果的 debugger 文本不冒充错误"
       (let ((text (eikonal.editor.base::debugger-text (eval* "(+ 1 2)"))))
         (search "没有错误" text)))

(check "没有 form 的结果没有可重跑的东西"
       (null (eikonal.editor.base::debugger-retry-result nil)))

(dolist (name '("lisp-debugger" "lisp-debugger-retry" "lisp-debugger-quit"))
  (check (format nil "命令 ~a 注册为用户命令" name)
         (let ((row (eikonal.api:platform-command name)))
           (and row (string= name (getf row :name))))))

(unless (report-audit :label "debugger 检查")
  (uiop:quit 1))
(format t "~&@@@ DEBUGGER-OK~%")
(finish-output)
(uiop:quit 0)
