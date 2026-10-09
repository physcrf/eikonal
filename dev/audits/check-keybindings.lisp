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

;;; 四个方向键必须绑在**键名**手势上。SDL2 后端把箭头键报成 :LEFT / :RIGHT / :UP /
;;; :DOWN，而且不带字符（它不发 text input），所以 (#\Left) 那种字符写法永远匹配不上；
;;; 早先只有 (:left :control) 一类带修饰的绑（transform-table 的 eject/absorb），光按箭头
;;; 会掉到 COMMAND-FOR-UNBOUND-GESTURES 再报 "... is not bound"。左右按 item 走（镜像
;;; C-b / C-f），上下按**显示行**走（软换行折出来的行，不是逻辑行，见 MOTION-TABLE）。
;;; 这段盯住它们别再丢。
(defun keystroke-command-name (table keystroke)
  "在命令表 TABLE（含继承）里找 KEYSTROKE 绑的命令名；没有给 NIL。"
  (let ((found nil))
    (eikonal.clim:map-over-command-table-keystrokes
     (lambda (menu-name keystroke* item)
       (declare (ignore menu-name))
       (when (equal keystroke keystroke*)
         (setf found (and (eq (eikonal.clim:command-menu-item-type item) :command)
                          (first (eikonal.clim:command-menu-item-value item))))))
     (eikonal.clim:find-command-table table))
    found))

(let ((failures 0))
  (flet ((check-arrow (name keystroke expected)
           (let ((got (keystroke-command-name 'eikonal.clim.base::motion-table keystroke)))
             (if (eq got expected)
                 (format t "~&@@@ 通过 ~a~%" name)
                 (progn
                   (incf failures)
                   (format t "~&@@@ 失败 ~a：得到 ~s，期望 ~s~%" name got expected))))))
    (check-arrow "方向键 :left 绑到 com-backward-item"
                 '(:left) 'eikonal.clim.base::com-backward-item)
    (check-arrow "方向键 :right 绑到 com-forward-item"
                 '(:right) 'eikonal.clim.base::com-forward-item)
    (check-arrow "方向键 :up 绑到 com-previous-display-line"
                 '(:up) 'eikonal.clim.base::com-previous-display-line)
    (check-arrow "方向键 :down 绑到 com-next-display-line"
                 '(:down) 'eikonal.clim.base::com-next-display-line))
  (format t "~&@@@ 失败数 = ~d~%" failures))

(format t "~&@@@ DONE~%")
(finish-output)
