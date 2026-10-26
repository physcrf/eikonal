;;; 键盘宏：把 esclados 的 keyboard-macro-table 接到全局命令表。
;;;
;;; C-x (  开始录制
;;; C-x )  结束录制
;;; C-x C-k 重放（可用 C-u N 重复）
;;;
;;; 不用 C-x e：那个手势已经是「开关编辑区」。键盘宏本身仍在 ESCLADOS 的
;;; KEYBOARD-MACRO-TABLE 里，这里只加全局入口，不改它的实现。
(cl:in-package #:eikonal.editor.base)

(tbl:set-key 'eikonal.esclados.keyboard-macros:com-start-kbd-macro
             'global-table '((#\x :control) #\())

(tbl:set-key 'eikonal.esclados.keyboard-macros:com-end-kbd-macro
             'global-table '((#\x :control) #\)))

;; 数字参数标记让 C-u N 直接成为 COUNT，不在迷你缓冲里再问一次。
(tbl:set-key `(eikonal.esclados.keyboard-macros:com-call-last-kbd-macro
               ,eikonal.clim:*numeric-argument-marker*)
             'global-table '((#\x :control) (#\k :control)))
