;;; 审计：WITH-NOTED-ERRORS 的计数/清空/策略。
;;;
;;; 2026-11-29：从“每个位置只写一次、永远静默”扩成可计数、可清空、
;;; 可用 EIKONAL_NOTED_ERRORS=all/quiet/backtrace 切换；这里验机制，不验 stderr 文本。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.typesetting.clim" :silent t)
  ;; UI 命令在 editor.base；加载它以验 M-x 入口真的注册了。
  (ql:quickload "eikonal.editor" :silent t))

(defun tsym (name)
  (find-symbol name "EIKONAL.TYPESETTING.CLIM"))

(let ((clear (tsym "CLEAR-NOTED-ERRORS"))
      (summary (tsym "NOTED-ERROR-SUMMARY"))
      (count (tsym "NOTED-ERROR-COUNT"))
      (last (tsym "NOTED-ERROR-LAST"))
      (note (tsym "NOTE-ERROR-ONCE"))
      (mode (tsym "*NOTED-ERROR-MODE*"))
      (backtrace (tsym "*NOTED-ERROR-BACKTRACE-P*")))
  (check "符号都在" (every #'fboundp (list clear summary count last note))
         (list clear summary count last note))
  (funcall clear)
  (check "清空后计数为 0" (zerop (funcall count)))
  (check "清空后摘要为空" (null (funcall summary)))
  (let ((condition (make-condition 'simple-error
                                   :format-control "audit error")))
    (funcall note "audit-site-a" condition)
    (funcall note "audit-site-a" condition)
    (funcall note "audit-site-b" condition))
  (check "同一位置计两次、另一位置一次" (= 3 (funcall count)))
  (let ((rows (funcall summary)))
    (check "摘要有两个位置" (= 2 (length rows)))
    (check "摘要按次数降序" (>= (cdr (first rows)) (cdr (second rows))))
    (check "site-a 的次数是 2"
           (eql 2 (cdr (assoc "audit-site-a" rows :test #'equal)))))
  (let ((*noted-error-mode* :quiet))
    (funcall note "audit-site-a" (make-condition 'simple-error :format-control "quiet")))
  (check ":quiet 仍然计数" (= 4 (funcall count)))
  (let ((*noted-error-mode* :all))
    (funcall note "audit-site-c" (make-condition 'simple-error :format-control "all")))
  (check ":all 仍然计数" (= 5 (funcall count)))
  (check "clear 返回清掉的位置数" (= 3 (funcall clear)))
  (check "clear 之后归零" (and (zerop (funcall count))
                              (null (funcall summary))))
  (let ((*noted-error-mode* :once))
    (handler-case (progn (error "macro boom"))
      (error (condition) (funcall note "audit-macro" condition))))
  (check "直接 note 也计数" (= 1 (funcall count)))
  (let ((entry (funcall last)))
    (check "last 记住 context"
           (equal "audit-macro" (getf entry :context)))
    (check "last 记住 class"
           (string= "SIMPLE-ERROR" (getf entry :class)))
    (check "last 记住 message"
           (search "macro boom" (getf entry :message))))
  (check "策略变量是符号" (and (symbolp (symbol-value mode))
                              (symbolp (symbol-value backtrace))))
  (let* ((table (eikonal.clim:find-command-table
                 (find-symbol "GLOBAL-TABLE" "EIKONAL.EDITOR.BASE")))
         (lookup (find-symbol "FIND-COMMAND-BY-NAME" "EIKONAL.EDITOR.BASE")))
    (check "show-noted-errors 已注册成命令"
           (and table lookup
                (funcall lookup "show-noted-errors" table))
           table)
    (check "reset-noted-errors 已注册成命令"
           (and table lookup
                (funcall lookup "reset-noted-errors" table))
           table)))

(let ((result (report-audit :label "noted errors")))
  (unless result (uiop:quit 1)))
(format t "~&@@@ NOTED-ERRORS-OK~%")
(finish-output)
