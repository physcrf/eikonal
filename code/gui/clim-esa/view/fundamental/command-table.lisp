;;; fundamental-table 命令表：纯文本 view 用，继承 base 的 global / ascii-insert /
;;; delete / motion 四个表。
(cl:in-package #:eikonal.editor.fundamental-view)

(eikonal.clim:define-command-table fundamental-table
  :inherit-from
  (clim-base:global-table
   clim-base:ascii-insert-table
   clim-base:delete-table
   clim-base:motion-table))
