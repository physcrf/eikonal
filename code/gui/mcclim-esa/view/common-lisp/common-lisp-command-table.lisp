;;; common-lisp-table 命令表：在 base 各表之上加 Lisp 专用命令——自动填充段落、
;;; 打印 wad 树和表达式树。
(cl:in-package #:eikonal.clim.view.common.lisp)

(eikonal.clim:define-command-table common-lisp-table
  :inherit-from (clim-base::paredit-table
                 clim-base::transform-table
                 clim-base::search-table
                 clim-base:delete-table
                 clim-base:motion-table
                 clim-base:ascii-insert-table
                 clim-base:global-table))

(eikonal.clim:define-command
    (com-fill-paragraph :name t :command-table common-lisp-table)
    ()
  (let* ((buffer   (clim-base::current-buffer))
         (view     (clim-base::current-view))
         (analyzer (base:analyzer view)))
    (edit:perform buffer 'cl-syntax:fill-paragraph analyzer)))
(tbl:set-key `(com-fill-paragraph) 'common-lisp-table '((#\q :meta)))

(eikonal.clim:define-command
    (com-print-wad-tree :name t :command-table common-lisp-table)
    ()
  (with-current-cursor-and-cache (cursor cache)
    (declare (ignore cursor))
    (let ((wad (cl-syntax:first-top-level-wad cache)))
      (terpri *trace-output*)
      (if (null wad)
          (format *trace-output* "--no wads--~%")
          (cl-syntax:print-wad-tree wad *trace-output*)))))
(tbl:set-key `(com-print-wad-tree)
             'common-lisp-table
             '((#\w :meta :control)))

;;; Printing the expression tree.
;;;
;;; Moved here from the core's DEBUG-TABLE: it walks the buffer's expressions
;;; through EDIT.EXP, and the only implementation of that protocol is this
;;; extension, so in a plain text buffer the command could never have worked.
;;; It is also what used to make the core depend on UTILITIES.PRINT-TREE.

(defun print-expression-tree (cursor &key (stream *trace-output*))
  (let ((toplevel-expression
          (edit.exp:innermost-expression-containing-cursor cursor :ast)))
    (fresh-line stream)
    (eikonal.utilities.print-tree:print-tree
     stream toplevel-expression
     (eikonal.utilities.print-tree:make-node-printer
      (lambda (stream depth node)
        (declare (ignore depth))
        (princ node stream))
      nil #'edit.exp:children))))

(eikonal.clim:define-command
    (com-print-expression-tree :name t :command-table common-lisp-table)
    ()
  (clim-base:with-current-cursor (cursor)
    (edit:perform (eikonal.cluffer:buffer cursor) 'print-expression-tree)))
