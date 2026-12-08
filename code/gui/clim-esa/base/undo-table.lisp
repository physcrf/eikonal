;;; undo-table：撤销/重做的命令与按键。
;;;
;;; 记录在 document 事务里：编辑记成逆操作，命令边界封口，document undo/redo 倒着放。
;;; 这里只做命令层的三件事：
;;;
;;;   * UNDO / REDO 用户命令，以及内部的 COM-UNDO / COM-REDO；
;;;   * 按键绑定（Emacs 的 C-_ / C-/ / C-x u 撤销，C-? 重做）；
;;;   * UNDO-AMALGAMATING-COMMAND-P —— 界面层（GUI.LISP 的 execute-frame-command）
;;;     用它决定「命令结束时要不要封口」：连续打字的普通字符不封口，于是打一个词再
;;;     C-_ 撤的是整个词，而不是最后一个字符。
(cl:in-package #:eikonal.editor.base)

(eikonal.editor.base:define-internal-command (com-undo :name "Undo" :command-table global-table) ()
  (let ((session (with-noted-errors () (%surface-call "CURRENT-DOCUMENT-SESSION"))))
    (cond
      ;; surface 上执行：撤销走 session 自己的 document 历史（与编辑区同一套事务）。
      (session
       (unless (base:session-undo session)
         (display-message "没有可撤销的改动")))
      (t
       (com-undo-buffer)))))

(defun com-undo-buffer ()
  (let* ((buffer (current-buffer))
         (object (and buffer (item-at-point buffer))))
    ;; document 历史是正史：公式编辑也记在那里（见 NOTE-DOCUMENT-OBJECT-EDIT）。
    ;; 焦点对象的私有栈只用于「事务外的编辑」这一条回落，所以一次 C-_ 不会撤销同一步
    ;; 两次。命令层只看 document 历史；绕过 document 事务的编辑是 bug，
    ;; 不是一种可撤销的情况。
    (cond
      ((doc:document-undo buffer) (values))
      ((and object (inline-object-undo object))
       (when eikonal.clim:*application-frame*
         (refresh-current-pane eikonal.clim:*application-frame*))
       (values))
      (t (display-message "没有可撤销的改动")))))

(eikonal.editor.base:define-internal-command (com-redo :name "Redo" :command-table global-table) ()
  (let ((session (with-noted-errors () (%surface-call "CURRENT-DOCUMENT-SESSION"))))
    (cond
      (session
       (unless (base:session-redo session)
         (display-message "没有可重做的改动")))
      (t
       (com-redo-buffer)))))

(defun com-redo-buffer ()
  (let* ((buffer (current-buffer))
         (object (and buffer (item-at-point buffer))))
    (cond
      ((doc:document-redo buffer) (values))
      ((and object (inline-object-redo object))
       (when eikonal.clim:*application-frame*
         (refresh-current-pane eikonal.clim:*application-frame*))
       (values))
      (t (display-message "没有可重做的改动")))))

(eikonal.editor.base:define-user-command (undo :from com-undo :name "Undo" :command-table global-table
                                            :safety :write :approval :never
                                            :undo-group nil :agent-callable :yes) ()
  "用户入口：撤销当前缓冲区/行内对象的一步。")

(eikonal.editor.base:define-user-command (redo :from com-redo :name "Redo" :command-table global-table
                                            :safety :write :approval :never
                                            :undo-group nil :agent-callable :yes) ()
  "用户入口：重做一步。")

;;; 几条 Emacs 的撤销键都绑上。C-x u 是 Emacs 的 advertised-undo，写在多键那条路上
;;; （FILES.LISP 的 C-x C-f 就是这么绑的）。
(set-key 'undo 'global-table '((#\_ :control)))
(set-key 'undo 'global-table '((#\/ :control)))
(set-key 'undo 'global-table '((#\x :control) (#\u)))
;;; Emacs 自己只有撤销，没有默认的重做；这个组合取自 undo-fu（Doom 的 C-?）。
(set-key 'redo 'global-table '((#\? :control)))

(defun undo-amalgamating-command-p (command)
  "COMMAND 的编辑要不要跟上一组合并成一步（连续打字）。

界面层在命令结束时问这一句：答「是」就不封口，下一组编辑接着长。换行不算打字 —— 它
改的是行结构（拆行），自成一步。

**两种打字命令都要认**：line view 的 COM-INSERT-ITEM 与 document surface 的
COM-DOCUMENT-EDITOR-INSERT。连续 Backspace/Delete 同样合并成一段（MI3.3）。T8d 之后主编辑区与聊天输入框都是 surface，字符走的
都是第二种；只认第一种会让每次 C-_ 只撤一个字符（document-model.md §2.7 明确
说要合并）。两个命令的 `cadr` 都是要插入的字符。"
  (and (consp command)
       (or
        ;; 连续 Backspace/Delete 也按 run 合并：一段连续删除一次撤销。公式
        ;; 编辑器用 FORMULA-EDIT-STATE-DELETE-RUN 的 run 身份把退格和键入分成
        ;; 两条撤销条目（MI3.3）。
        (member (car command) (list (find-symbol "COM-DOCUMENT-EDITOR-BACKSPACE" :eikonal.editor.surface)
                                      (find-symbol "COM-DOCUMENT-EDITOR-DELETE" :eikonal.editor.surface))
                :test #'eq)
        ;; 第二个元素必须**求值**：写进引号里就是一张字面表
        ;; `(FIND-SYMBOL ...)`，`EQ` 永远不命中 SURFACE 的插入命令 —— 每个字符都
        ;; 变成独立撤销步（2026-12-08 由 eikonal.eikon 的 mode 检查暴露）。
        (and (member (car command)
                     (list 'com-insert-item
                           (find-symbol "COM-DOCUMENT-EDITOR-INSERT"
                                        :eikonal.editor.surface))
                     :test #'eq)
             (characterp (cadr command))
             (not (member (cadr command) '(#\Newline #\Return)
                          :test #'char=))))))
