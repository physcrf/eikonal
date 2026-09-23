;;; probe-menu.lisp — 菜单条目到底算不算「激活」
;;;
;;;   ./repl-eval.sh climacs-tools.lisp
;;;   ./repl-eval.sh probe-menu.lisp
;;;
;;; 背景：真实点击能到达菜单条目窗格（日志证明 ✓），但 handle-event 从不执行 ✗ ——
;;; McCLIM 对**未激活**的 gadget 直接忽略 ✓。菜单栏上只有子菜单 `Buffers` 是黑字 ✓，
;;; 其余（New buffer / Close buffer / 缓冲区标签）都是灰字 ✗ —— 灰色就是 gadget-active-p
;;; 为 NIL 时画出来的样子 ✓。这里把每一项的判定依据打印出来。
;;;
;;; 注意 HMENU-PANE / MENU-BUTTON-* 在 CLIM-INTERNALS 里，没导出 ✗。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(start-climacs)
(sleep 2)

(let* ((frame *frame*)
       (bar (let* ((top (eikonal.clim:frame-top-level-sheet frame))
                   (outer (first (eikonal.clim:sheet-children top))))
              (find-if (lambda (s) (typep s 'eikonal.clim.internals::hmenu-pane))
                       (eikonal.clim:sheet-children outer)))))
  (format t "~&@@@MENU 菜单栏 ~s  grafted=~a~%" (type-of bar) (eikonal.clim:sheet-grafted-p bar))
  (loop for item in (eikonal.clim:sheet-children bar)
        for i from 0
        do (let ((cmd (ignore-errors
                        (slot-value item 'eikonal.clim.internals::command-name))))
             (format t "~&@@@  ~a ~s grafted=~a active=~a cmd=~s enabled=~a~%"
                     i (type-of item)
                     (eikonal.clim:sheet-grafted-p item)
                     (ignore-errors (eikonal.clim.internals::gadget-active-p item))
                     cmd
                     (and cmd (ignore-errors
                                (eikonal.clim:command-enabled cmd frame)))))))

;; 这两个命令本身在不在命令表里、启不启用
(dolist (name '("COM-NEW-BUFFER" "COM-CLOSE-BUFFER" "COM-SWITCH-TO-BUFFER"))
  (let ((sym (find-symbol name :eikonal.clim.base)))
    (format t "~&@@@CMD ~a 存在=~a enabled=~a~%"
            name (and sym t)
            (and sym (ignore-errors (eikonal.clim:command-enabled sym *frame*))))))

(format t "~&@@@DONE~%")
(finish-output)
