;;; 2026-12-14：启动造聊天窗格时 `(setf sheet-region)` 崩
;;; "invalid number of arguments: 1"，SDL2 loop 刚起来编辑器就退出。
;;;
;;; 现象（用户 10:40 报）：run.sh 开窗后立刻
;;;   !!! UNHANDLED (outer) SIMPLE-PROGRAM-ERROR
;;;      invalid number of arguments: 1
;;; 外层 handler-case 已经把栈拆了，看不到出错函数；栈里实际是
;;;   (SETF EIKONAL.CLIM:SHEET-REGION) :around（BASIC-SHEET）
;;;     -> EIKONAL.CLIM:NOTE-SHEET-REGION-CHANGED  <- 只传了一个 sheet
;;;     -> MAKE-CHAT-TRANSCRIPT-SURFACE-PANE -> SYNC-CHAT-TRANSCRIPT-SURFACE-WIDTH
;;;
;;; 原因：../eikonal.clim 的 render 后端（extensions/render/backend/port.lisp）
;;; 新加了二元函数 NOTE-SHEET-REGION-CHANGED，而 EIKONAL.CLIM.RENDER 这个包
;;; USE 了 EIKONAL.CLIM —— 这个名字在 EIKONAL.CLIM 里早就是一元的几何通知
;;; generic（Silex 的 8.5.2，`(setf sheet-region)` 的 :after 方法按一元调用）。
;;; 那个 DEFUN 读进来的是**继承的同一个符号**，于是把 generic 整个盖成二元普通
;;; 函数；之后任何 `(setf sheet-region)` 都报参数个数。
;;;
;;; 修复：上报像素的那个函数改名 NOTE-SHEET-REGION-PAINTED（语义也不同：那边
;;; 是几何变了，这边是画了但没上报脏区），CLIM 的 generic 不再被覆盖。
;;;
;;; 复现：按一元调一次几何通知就够了，不需要端口/窗口/帧。
;;;   make repro FILE=2026-12-14-startup-note-region-clobber
(cl:in-package #:cl-user)

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

;; 崩溃那一行就是 (NOTE-SHEET-REGION-CHANGED SHEET)：Silex 的 (setf sheet-region)
;; :after 方法按一元调它。这里直接按那个形状调一次，不需要端口/窗口。
(multiple-value-bind (ok detail)
    (handler-case
        (progn (eikonal.clim:note-sheet-region-changed
                (make-instance 'eikonal.clim:basic-sheet))
               t)
      (error (c) (values nil (princ-to-string c))))
  (eikonal.repro:check
   "几何通知按一元调用不报参数个数（旧代码：invalid number of arguments: 1）"
   ok detail))

(eikonal.repro:check
 "CLIM 的 NOTE-SHEET-REGION-CHANGED 仍是一元的几何通知 generic"
 (typep (fdefinition 'eikonal.clim:note-sheet-region-changed) 'generic-function)
 (format nil "实际是 ~a" (type-of (fdefinition 'eikonal.clim:note-sheet-region-changed))))

(eikonal.repro:check
 "render 的「画了但没上报」是另一个名字"
 (and (fboundp 'eikonal.clim.render:note-sheet-region-painted)
      (not (eq (fdefinition 'eikonal.clim.render:note-sheet-region-painted)
               (fdefinition 'eikonal.clim:note-sheet-region-changed)))))
