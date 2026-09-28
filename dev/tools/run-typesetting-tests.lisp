;;; 跑 typesetting 自己的测试套件（矩阵居中改了 make-matrix 之后要确认没碰坏别的）。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.typesetting" :silent t))

(let ((result (asdf:test-system "eikonal.typesetting")))
  (format t "~&@@@ typesetting test-system -> ~s~%" result))
(format t "~&@@@ DONE~%")
(finish-output)
