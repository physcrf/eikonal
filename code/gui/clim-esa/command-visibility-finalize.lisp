;;; 命令可见性收尾：核心命令表都加载完之后，把只存在于 mode / 子表里的旧命令
;;; 标成 internal。它们仍然是按键背后的实现，但不再进 M-x / C-h 命令候选。
;;;
;;; 现在 global 表也一起收：没有显式 DEFINE-USER-COMMAND 的旧 COM- 命令一律 internal。
;;; 包在自身加载期显式登记的用户命令不受影响。
(cl:in-package #:eikonal.editor.base)

(defun finalize-core-command-visibility ()
  "把核心 legacy 命令标为 internal，返回标记数。

先扫非 global 表（mode / 子表里的 key-only 动作），再把仍然可见的 global legacy
命令收掉。用户入口必须是显式 DEFINE-USER-COMMAND；没有显式登记的 COM- 命令不再因为
“忘了迁”而漏进 M-x。包在自己的加载期定义的用户命令不受这里影响。
"
  (let ((count 0))
    (dolist (table (help-command-tables))
      (unless (eq table (eikonal.clim:find-command-table 'global-table :errorp nil))
        (with-noted-errors ()
          (eikonal.clim:map-over-command-table-names
           (lambda (name command)
             (declare (ignore name))
             (when (and (symbolp command) (legacy-command-p command))
               (register-internal-command command)
               (incf count)))
           table))))
    (dolist (command (help-all-commands))
      (when (legacy-command-p command)
        (register-internal-command command)
        (incf count)))
    count))

(finalize-core-command-visibility)
