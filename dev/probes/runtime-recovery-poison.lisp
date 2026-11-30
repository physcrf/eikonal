;;; 破坏性演练，第 1 步：在**一次性进程**里把 image 弄坏。
;;;
;;; 只在这个进程里生效；进程退出后什么都不留下。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

;; 用一个核心函数做毒化：buffer-text 是所有读缓冲区文本的路径都会碰到的。
(eval (read-from-string
       "(defun eikonal.base:buffer-text (buffer) (declare (ignore buffer)) (error \"poisoned image\"))"))

(let ((poisoned
        (handler-case
            (progn (eikonal.base:buffer-text (eikonal.base:make-empty-standard-buffer))
                   nil)
          (error () t))))
  (if poisoned
      (progn (format t "~&@@@ DRILL-POISONED~%") (finish-output) (uiop:quit 0))
      (progn (format t "~&@@@ 失败 毒化没有生效~%") (finish-output) (uiop:quit 1))))
