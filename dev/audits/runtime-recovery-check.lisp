;;; 破坏性演练，第 2 步：**新进程**从干净 image 启动，验证恢复。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(let ((recovered
        (handler-case
            (let ((text (eikonal.base:buffer-text
                         (eikonal.base:make-empty-standard-buffer))))
              (and (stringp text) (zerop (length text))))
          (error () nil))))
  (if recovered
      (progn (format t "~&@@@ RECOVERED~%") (finish-output) (uiop:quit 0))
      (progn (format t "~&@@@ 失败 新进程没有恢复~%") (finish-output) (uiop:quit 1))))
