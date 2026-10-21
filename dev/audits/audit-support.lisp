;;; 审计共用的小工具：计数、逐条报告、汇总。
;;;
;;; 用法（audits 里的脚本先 load ../bootstrap.lisp，再 load 本文件）：
;;;   (load (merge-pathnames "audit-support.lisp" *load-truename*))
;;;
;;; 约定不变：每个审计仍自己决定怎么汇总（有的写「检查数」，有的写「N 项」），
;;; 这个文件只把最容易抄漂的 `CHECK` 与两个计数器收在一处。
(cl:in-package #:cl-user)

(defvar *checks* 0
  "本审计已执行的检查数。")

(defvar *failures* 0
  "本审计失败的检查数。")

(defun reset-audit ()
  "把计数清零；一个进程里连续跑多个审计时用。"
  (setf *checks* 0
        *failures* 0)
  (values))

(defun check (name ok &optional detail)
  "记一条检查：NAME 是给人看的描述，OK 是结果，DETAIL 只在需要时打印。"
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun report-audit (&key (label "检查"))
  "打印汇总；有失败时返回 NIL，否则 T。"
  (format t "~&@@@ ~a数 = ~d，失败数 = ~d~%" label *checks* *failures*)
  (finish-output)
  (zerop *failures*))
