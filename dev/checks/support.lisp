;;; dev/checks 的共用小工具：CHECK 记账、逐条报告、汇总。
;;;
;;; 用法（每个 check 文件先 load ../bootstrap.lisp，再 load 本文件）：
;;;
;;;   (load (merge-pathnames "support.lisp" *load-truename*))
;;;
;;; GT1（2026-11-30）：这套检查从 `dev/audits/` 的门禁形态下沉成 in-process
;;; `make test`。这里只留最容易抄漂的 `CHECK` 与计数器；没有失败现场 dump、
;;; 没有看门狗、没有超时环境变量——那些属于已拆掉的门禁编排。
(cl:in-package #:cl-user)

(defvar *checks* 0
  "本次检查文件已执行的检查数。")

(defvar *failures* 0
  "本次检查文件失败的检查数。")

(defvar *check-file-name* nil
  "当前检查文件名（不带目录），失败行会带上它。")

(defvar *check-runner-active* nil
  "T 表示由 dev/checks/run.lisp 串联加载：检查文件不要自己 QUIT。")

(defun reset-checks (&optional (name nil))
  "清零计数；NAME 是给人看的检查文件名。"
  (setf *checks* 0
        *failures* 0
        *check-file-name* name)
  (values))

(defun check (name ok &optional detail)
  "记一条检查：NAME 是给人看的描述，OK 是结果，DETAIL 只在需要时打印。

失败行带 `[检查文件名]`，这样多份检查串在一个进程里跑也知道是谁红的。"
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "~&@@@ 失败~@[ [~a]~] ~a~@[  ~a~]~%"
            *check-file-name* name detail))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun report-audit (&key (label "检查"))
  "打印汇总；有失败时返回 NIL，否则 T。"
  (format t "~&@@@ ~a：检查数 = ~d，失败数 = ~d~%" label *checks* *failures*)
  (finish-output)
  (zerop *failures*))
