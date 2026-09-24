;;; probe-menu-bar.lisp — 顶栏现在有哪些条目、子菜单里有哪些缓冲区
;;;
;;;   ./repl-eval.sh climacs-tools.lisp
;;;   ./repl-eval.sh probe-menu-bar.lisp
;;;
;;; 会话 8：顶栏不再各来一条缓冲区（和标签栏重复），只留「Buffers」「New buffer」
;;; 「Close buffer」；每个缓冲区进「Buffers」子菜单。这个探针把两个表都数一遍，
;;; 用来盯「关掉的缓冲区名字留在菜单里」那类回归。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

;; 把改动后的 TAB-BAR.LISP 重新读进来（只重定义函数/类，不碰 frame）
(load "/home/crf/.quicklisp/local-projects/eikonal/code/gui/mcclim-esa/tab-bar.lisp")

(defun menu-bar-of (frame)
  "frame 的菜单栏窗格（HMENU-PANE 在 CLIM-INTERNALS 里，没导出）。"
  (let* ((top (eikonal.clim:frame-top-level-sheet frame))
         (outer (first (eikonal.clim:sheet-children top))))
    (find-if (lambda (s) (typep s 'eikonal.clim.internals::hmenu-pane))
             (eikonal.clim:sheet-children outer))))

(on-frame-result
 (lambda ()
   (eikonal.clim.base::refresh-buffer-menu *frame*)
   (let ((bar (menu-bar-of *frame*)))
     (format t "~&@@@顶栏 ~a 个条目：~%" (length (eikonal.clim:sheet-children bar)))
     (dolist (item (eikonal.clim:sheet-children bar))
       (format t "~&@@@   ~s active=~a~%" (type-of item)
               (ignore-errors (eikonal.clim.internals::gadget-active-p item)))))
   (let ((sub (eikonal.clim:find-command-table 'eikonal.clim.base::buffers-table))
         (names '()))
     (eikonal.clim:map-over-command-table-menu-items
      (lambda (name keystroke item)
        (declare (ignore keystroke item))
        (push name names))
      sub)
     (format t "~&@@@子菜单 ~a 项：~s~%" (length names) (nreverse names)))
   (format t "~&@@@标签栏 ~s~%"
           (mapcar (lambda (b) (eikonal.esclados.utils:name b))
                   (eikonal.esclados.frame:buffers *frame*))))
 *frame*)
(format t "~&@@@DONE~%")
(finish-output)
