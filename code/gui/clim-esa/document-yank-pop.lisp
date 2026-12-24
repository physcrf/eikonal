;;; DOCUMENT-YANK-POP --- M-y：把上一次 surface yank 换成 kill ring 的更早一条。
;;;
;;; buffer 的 M-y 用 KILL-RING-YANK-* 记下的行列区间删除上一次粘贴；surface 的位置
;;; 是节点/路径，node 插入还会拆 run，不能照抄行列。这里改用「上一次 yank 的事务」：
;;; 先 session-undo 掉它（光标回到 yank 前），再在恢复后的位置插入下一条 kill。
;;;
;;; 这条命令**不能被命令循环包事务**：DOCUMENT-UNDO 在 document 上还有打开的事务时
;;; 会拒绝（见 GUI-COMMANDS 的例外表）。撤销旧事务后，新的插入自己开事务并提交。
(cl:in-package #:eikonal.editor.surface)

(defparameter +surface-yank-commands+
  '(com-document-editor-yank
    com-main-surface-yank
    com-document-editor-yank-pop)
  "上一条是这些命令之一时，M-y 才有东西可翻。公式表把 C-y 换成了 FORMULA-PASTE-SUBEXPRESSION，不在其中。")

(define-internal-command (com-document-editor-yank-pop
                          :name "Yank-pop into document"
                          :command-table text-editing-table)
    ()
  "M-y：用 kill ring 的下一条替换上一次 surface yank。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (cond
      ((or (null pane) (null session))
       (display-message "当前没有可编辑的 document"))
      ((or (not (member base:*last-command* +surface-yank-commands+ :test #'eq))
           (not (surface-yank-current-p session)))
       (display-message "上一条命令不是 yank"))
      (t
       (let ((fragment (base:kill-ring-rotate)))
         (if (null fragment)
             (display-message "没有更早的 kill 了")
             (if (base:session-undo session)
                 (progn
                   (yank-fragment-into-session session fragment)
                   (note-surface-yank session)
                   (%document-editor-after-edit pane))
                 (progn
                   (clear-surface-yank)
                   (display-message "上一条命令不是 yank")))))))))
