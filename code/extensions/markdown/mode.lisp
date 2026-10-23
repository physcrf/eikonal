;;; Markdown 主模式：命令表继承 fundamental-table，视图类换成 markdown 视图。
(cl:in-package #:eikonal.markdown)

(eikonal.clim:define-command-table markdown-table
  :inherit-from (fundamental-table))

(define-mode markdown-mode
    (:description "Markdown"
     :lighter "MD"
     :command-table 'markdown-table
     :view-class 'markdown-syntax-view
     :comment-syntax "<!-- ")
  ;; 模式体在加载时跑；真正的每缓冲区状态以后要加就在这里。
  nil)

(define-file-type ("md" "markdown" "mdown" "mkd") markdown-mode)
