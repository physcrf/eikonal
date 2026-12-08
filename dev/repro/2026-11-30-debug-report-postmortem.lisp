;;; 现象：事后 debug-report 把「当前栈」的 restart/backtrace 当成失败现场的。
;;; 复现：构造带 :retry 恢复项与 20 帧的 outcome，栈已展开后调 debug-report。
;;; 期望：:RESTARTS 只含 outcome 的 retry（:LIVE NIL），:BACKTRACE 是 outcome 的帧；
;;; 修复：DEBUG-REPORT 按 LIVE 分开取。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "scenario.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(eikonal.repro:with-editor-scenario (:name "debug-report-postmortem")
  (let* ((condition (make-condition 'simple-error :format-control "probe"))
         (outcome (make-instance 'eikonal.editor.base:command-outcome
                                 :status :failed :command 'com-probe
                                 :condition condition
                                 :recoveries '((:name :retry :label "Retry"))
                                 :backtrace '((:index 0 :function "FAILED-FRAME"
                                               :source "probe.lisp" :line 1
                                               :form 0))))
         (report (let ((eikonal.editor.base:*command-outcome* outcome))
                   (eikonal.editor.platform:debug-report))))
    (let ((restarts (getf report :restarts)))
      (eikonal.repro:check 'restarts-from-outcome
                           (and (= 1 (length restarts))
                                (string= "retry" (getf (first restarts) :name))
                                (null (getf (first restarts) :live)))
                           (format nil "~s" restarts)))
    (eikonal.repro:check 'backtrace-from-outcome
                         (equal "FAILED-FRAME"
                                (getf (first (getf report :backtrace)) :function))
                         (format nil "~s" (getf report :backtrace)))))
