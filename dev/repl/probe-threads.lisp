;;; 常驻 REPL 探针：让每个线程自己打印 backtrace。
;;; bordeaux-threads 负责线程枚举与 interrupt，trivial-backtrace 负责当前线程的栈。
;;;   ./repl-eval.sh probe-threads.lisp
(cl:in-package #:cl-user)

(ql:quickload "bordeaux-threads" :silent t)
(ql:quickload "trivial-backtrace" :silent t)

(dolist (thread (bt:all-threads))
  (unless (eq thread (bt:current-thread))
    (format t "~&@@@THREAD ~a~%" (bt:thread-name thread))
    (ignore-errors
      (bt:interrupt-thread
       thread
       (lambda ()
         (handler-case
             (trivial-backtrace:print-backtrace-to-stream *standard-output*)
           (error (c) (format t "~&@@@BT-ERR ~a~%" c))))))
    (sleep 0.5)))
(finish-output)
