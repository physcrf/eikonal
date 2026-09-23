;;; 审计 2：把 global-table / motion-table 的实际按键绑定打出来。
;;;   sbcl --non-interactive --load check-keybindings.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))

;; 必须在 eikonal.clim 加载之后：audit-tools 读取期就要 eikonal.clim 这个包存在。
(load (merge-pathnames "audit-tools.lisp" *load-truename*))

(dump-table 'eikonal.esclados.standard.key.bindings::global-table)
(dump-table 'eikonal.clim.base::motion-table)

(format t "~&@@@ ===== com-insert-item 是否置脏标志 =====")
(format t "~&@@@ needs-saving 相关：~s~%"
        (let ((r '()))
          (do-symbols (s "EIKONAL.BASE")
            (when (search "NEEDS-SAVING" (symbol-name s)) (push (symbol-name s) r)))
          r))

(format t "~&@@@ DONE~%")
(finish-output)
