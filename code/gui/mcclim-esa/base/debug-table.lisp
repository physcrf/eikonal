;;; debug-table 命令表：用 Clouseau 检查 frame、当前缓冲区和分析器，以及往缓冲区
;;; 随机插入/断行的测试命令。
(cl:in-package #:eikonal.clim.base)

(eikonal.clim:define-command-table debug-table)

;;; Printing commands
;;;
;;; There is none here any more.  PRINT-EXPRESSION-TREE walked the expression
;;; tree of the current buffer through EDIT.EXP, whose only implementation is
;;; the Common Lisp extension, and it was the core's single reason to depend on
;;; UTILITIES.PRINT-TREE.  It now lives in COMMON-LISP-COMMAND-TABLE.LISP,
;;; where the expressions actually exist.

;;; Inspection commands

(eikonal.clim:define-command (com-inspect :name t :command-table debug-table) ()
  (eikonal.clouseau:inspect eikonal.clim:*application-frame* :new-process t))

(eikonal.clim:define-command (com-inspect-buffer :name t :command-table debug-table)
    ()
  (eikonal.clouseau:inspect (current-buffer) :new-process t))

(eikonal.clim:define-command (com-inspect-analyzer :name t :command-table debug-table)
    ()
  (let* ((view     (current-view))
         (analyzer (base:analyzer view)))
    (eikonal.clouseau:inspect analyzer :new-process t)))

;;; Test commands

(eikonal.clim:define-command (com-random-edits :name t :command-table debug-table)
    ((count 'integer :default 10))
  (loop :with buffer = (current-buffer)
        :with point = (edit:point buffer)
        :repeat count
        :for line-number = (random (eikonal.cluffer:line-count buffer))
        :for line = (eikonal.cluffer:find-line buffer line-number)
        :do (edit:move-cursor-to-line
             point line (random (1+ (eikonal.cluffer:item-count line))))
            (case (random 5)
              (0         (eikonal.cluffer:split-line point))
              ((1 2 3 4) (eikonal.cluffer:insert-item point #\a)))))
