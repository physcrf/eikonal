;;; 常驻 REPL 探针：让每个线程自己打印 backtrace（SBCL 的 LIST-BACKTRACE 不接受
;;; :THREAD，得用 interrupt-thread 在目标线程里跑）。
;;;   ./repl-eval.sh probe-threads.lisp
(cl:in-package #:cl-user)

(dolist (thread (sb-thread:list-all-threads))
  (unless (eq thread sb-thread:*current-thread*)
    (format t "~&@@@THREAD ~a~%" (sb-thread:thread-name thread))
    (ignore-errors
      (sb-thread:interrupt-thread
       thread
       (lambda ()
         (handler-case (sb-debug:print-backtrace :count 40 :stream *standard-output*)
           (error (c) (format t "~&@@@BT-ERR ~a~%" c))))))
    (sleep 0.5)))
(finish-output)
