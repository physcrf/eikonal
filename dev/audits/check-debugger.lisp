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

;;; ---------------------------------------------------------------------------
;;; 阻塞式 restart 选择：注入 chooser，不碰真实 minibuffer
;;; ---------------------------------------------------------------------------

(check "debugger-choice 解析"
       (and (eql 0 (eikonal.editor.base::debugger-choice "0" 3))
            (eq :abort (eikonal.editor.base::debugger-choice "q" 3))
            (eq :abort (eikonal.editor.base::debugger-choice "" 3))
            (eq :retry (eikonal.editor.base::debugger-choice "R" 3))
            (null (eikonal.editor.base::debugger-choice "9" 3))
            (null (eikonal.editor.base::debugger-choice "x" 3))))

(check "默认不阻塞（*eval-debugger-p* 为 NIL）"
       (null eikonal.editor.base::*eval-debugger-p*))

(let ((eikonal.editor.base::*eval-debugger-p* t)
      (eikonal.editor.base::*eval-debugger-choice-function*
        (lambda (condition restarts)
          (declare (ignore condition))
          (position :retry restarts
                    :key (lambda (entry) (getf entry :name))))))
  (let ((result (eval* "(restart-case (error \"boom\") (retry () :resumed))")))
    (check "chooser 选中 restart 时恢复求值"
           (and (eq (result-status result) :ok)
                (search ":RESUMED" (eikonal.editor.base:eval-result-printed result))))))

(let ((eikonal.editor.base::*eval-debugger-p* t)
      (eikonal.editor.base::*eval-debugger-choice-function*
        (lambda (condition restarts)
          (declare (ignore condition restarts))
          :abort)))
  (check "chooser 选 abort 时返回失败"
         (eq (result-status (eval* "(error \"aborted\")")) :failed)))

(let ((eikonal.editor.base::*eval-debugger-p* t)
      (eikonal.editor.base::*eval-debugger-choice-function*
        (lambda (condition restarts)
          (declare (ignore condition restarts))
          :retry))
      (eikonal.editor.base::*eval-debugger-retry-limit* 3))
  (setf *debugger-attempts* 0)
  (let ((result (eval* "(progn (incf *debugger-attempts*) (if (= *debugger-attempts* 1) (error \"again\") :retried))")))
    (check "chooser 选 retry 时重跑并成功"
           (and (eq (result-status result) :ok)
                (search ":RETRIED" (eikonal.editor.base:eval-result-printed result))))))

(let ((eikonal.editor.base::*eval-debugger-p* t)
      (eikonal.editor.base::*eval-debugger-choice-function*
        (lambda (condition restarts)
          (declare (ignore condition restarts))
          (error "agent eval must not prompt"))))
  (check "agent 调用不弹 debugger"
         (eq (eikonal.editor.base:eval-result-status
              (eikonal.editor.base:eval-form '(error "agent boom")
                                               :caller :agent :thread :worker))
             :failed)))

(dolist (name '("lisp-debugger" "lisp-debugger-retry" "lisp-debugger-quit"
                "lisp-debugger-toggle"))
  (check (format nil "命令 ~a 注册为用户命令" name)
         (let ((row (eikonal.api:platform-command name)))
           (and row (string= name (getf row :name))))))

(defun debugger-keystroke-command (keystroke)
  (let ((found nil))
    (eikonal.clim:map-over-command-table-keystrokes
     (lambda (menu-name keys item)
       (declare (ignore menu-name))
       (when (equal keys keystroke)
         (setf found (and (eq (eikonal.clim:command-menu-item-type item) :command)
                          (first (eikonal.clim:command-menu-item-value item))))))
     (eikonal.clim:find-command-table 'eikonal.editor.base::debugger-table))
    found))

(check "debugger-mode 已注册"
       (not (null (eikonal.base:find-mode 'debugger-mode))))

(check "*Debugger* 里 R 绑定到 retry"
       (eq 'eikonal.editor.base::lisp-debugger-retry (debugger-keystroke-command '(#\R))))

(check "*Debugger* 里 q 绑定到 quit"
       (eq 'eikonal.editor.base::lisp-debugger-quit (debugger-keystroke-command '(#\q))))

(unless (report-audit :label "debugger 检查")
  (uiop:quit 1))
(format t "~&@@@ DEBUGGER-OK~%")
(finish-output)
(uiop:quit 0)
