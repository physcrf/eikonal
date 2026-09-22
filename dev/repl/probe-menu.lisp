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

(start-climacs)
(sleep 2)

(let* ((frame *frame*)
       (bar (let* ((top (clim:frame-top-level-sheet frame))
                   (outer (first (clim:sheet-children top))))
              (find-if (lambda (s) (typep s 'clim-internals::hmenu-pane))
                       (clim:sheet-children outer)))))
  (format t "~&@@@MENU 菜单栏 ~s  grafted=~a~%" (type-of bar) (clim:sheet-grafted-p bar))
  (loop for item in (clim:sheet-children bar)
        for i from 0
        do (let ((cmd (ignore-errors
                        (slot-value item 'clim-internals::command-name))))
             (format t "~&@@@  ~a ~s grafted=~a active=~a cmd=~s enabled=~a~%"
                     i (type-of item)
                     (clim:sheet-grafted-p item)
                     (ignore-errors (clim-internals::gadget-active-p item))
                     cmd
                     (and cmd (ignore-errors
                                (clim:command-enabled cmd frame)))))))

;; 这两个命令本身在不在命令表里、启不启用
(dolist (name '("COM-NEW-BUFFER" "COM-CLOSE-BUFFER" "COM-SWITCH-TO-BUFFER"))
  (let ((sym (find-symbol name :second-climacs-clim-base)))
    (format t "~&@@@CMD ~a 存在=~a enabled=~a~%"
            name (and sym t)
            (and sym (ignore-errors (clim:command-enabled sym *frame*))))))

(format t "~&@@@DONE~%")
(finish-output)
