;;; common-lisp-table 的自动缩进命令 com-indent-line（绑 C-i）：先更新
;;; incrementalist 分析器，再交给 cl-syntax:indent-line。
(cl:in-package #:eikonal.clim.view.common.lisp)

(eikonal.clim:define-command
    (com-indent-line :name t :command-table common-lisp-table)
    ()
  (let* ((view (eikonal.clim:stream-default-view (frame:current-window)))
         (climacs-view (clim-base:climacs-view view))
         (analyzer (base:analyzer climacs-view))
         (cache (ip:cache analyzer)))
    (ip:update analyzer)
    (clim-base:with-current-cursor (cursor)
      (cl-syntax:indent-line cache cursor))))

(tbl:set-key `(com-indent-line) 'common-lisp-table '((#\i :control)))
