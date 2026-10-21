;;; 常驻 REPL 探针：列出 handle-repaint 上针对 text-pane 及其子类的所有方法
;;; （含限定符与特化类），查重绘方法挂在了谁身上。
;;;   ./repl-eval.sh probe-hr.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(format t "~&@@@ 本文件的方法 = ~s~%"
        (ignore-errors
          (find-method #'eikonal.clim:handle-repaint '(:after)
                       (list (find-class 'eikonal.editor.base:text-pane)) nil)))
(format t "~&@@@ 针对 text-pane 的所有方法 = ~s~%"
        (loop for m in (sb-mop:generic-function-methods #'eikonal.clim:handle-repaint)
              for specs = (sb-mop:method-specializers m)
              when (some (lambda (s) (and (typep s 'class)
                                          (subtypep 'eikonal.editor.base:text-pane
                                                    (class-name s))))
                         specs)
                collect (cons (sb-mop:method-qualifiers m)
                              (mapcar (lambda (s) (if (typep s 'class) (class-name s) s))
                                      specs))))
