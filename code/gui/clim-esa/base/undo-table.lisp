;;; undo-table：撤销/重做的命令与按键。
;;;
;;; 记录在 EIKONAL.BASE（见 CODE/BASE/DOCUMENT-EDITS.LISP）与 document 事务：原始编辑
;;; 记成逆操作，命令边界封口，document undo/redo 倒着放。这里只做命令层的三件事：
;;;
;;;   * UNDO / REDO 用户命令，以及内部的 COM-UNDO / COM-REDO；
;;;   * 按键绑定（Emacs 的 C-_ / C-/ / C-x u 撤销，C-? 重做）；
;;;   * UNDO-AMALGAMATING-COMMAND-P —— 界面层（GUI.LISP 的 execute-frame-command）
;;;     用它决定「命令结束时要不要封口」：连续打字的普通字符不封口，于是打一个词再
;;;     C-_ 撤的是整个词，而不是最后一个字符。
(cl:in-package #:eikonal.editor.base)

(eikonal.editor.base:define-internal-command (com-undo :name "Undo" :command-table global-table) ()
  (let ((session (ignore-errors (current-document-session))))
    (cond
      ;; surface 上执行：撤销走 session 自己的 document 历史（与编辑区同一套事务）。
      (session
       (unless (base:session-undo session)
         (mini:display-message "没有可撤销的改动")))
      (t
       (com-undo-buffer)))))

(defun com-undo-buffer ()
  (let* ((buffer (current-buffer))
         (object (and buffer (item-at-point buffer))))
    ;; document 历史是正史：公式编辑也记在那里（见 NOTE-DOCUMENT-OBJECT-EDIT）。
    ;; 焦点对象的私有栈只用于「事务外的编辑」这一条回落，所以一次 C-_ 不会撤销同一步
    ;; 两次。目标 A：命令层不再查 Cluffer 的原始历史；绕过 document 事务的编辑是 bug，
    ;; 不是一种可撤销的情况。
    (cond
      ((eikonal.document:document-undo buffer) (values))
      ((and object (inline-object-undo object))
       (when eikonal.clim:*application-frame*
         (refresh-current-pane eikonal.clim:*application-frame*))
       (values))
      (t (mini:display-message "没有可撤销的改动")))))

(eikonal.editor.base:define-internal-command (com-redo :name "Redo" :command-table global-table) ()
  (let ((session (ignore-errors (current-document-session))))
    (cond
      (session
       (unless (base:session-redo session)
         (mini:display-message "没有可重做的改动")))
      (t
       (com-redo-buffer)))))

(defun com-redo-buffer ()
  (let* ((buffer (current-buffer))
         (object (and buffer (item-at-point buffer))))
    (cond
      ((eikonal.document:document-redo buffer) (values))
      ((and object (inline-object-redo object))
       (when eikonal.clim:*application-frame*
         (refresh-current-pane eikonal.clim:*application-frame*))
       (values))
      (t (mini:display-message "没有可重做的改动")))))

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
(tbl:set-key 'undo 'global-table '((#\_ :control)))
(tbl:set-key 'undo 'global-table '((#\/ :control)))
(tbl:set-key 'undo 'global-table '((#\x :control) (#\u)))
;;; Emacs 自己只有撤销，没有默认的重做；这个组合取自 undo-fu（Doom 的 C-?）。
(tbl:set-key 'redo 'global-table '((#\? :control)))

(defun undo-amalgamating-command-p (command)
  "COMMAND 的编辑要不要跟上一组合并成一步（连续打字）。

界面层在命令结束时问这一句：答「是」就不封口，下一组编辑接着长。换行不算打字 —— 它
改的是行结构（拆行），自成一步。

**三种打字命令都要认**：line view 的 COM-INSERT-ITEM、document surface 的
COM-DOCUMENT-EDITOR-INSERT、聊天输入框的 COM-CHAT-INPUT-INSERT。T8d 之后主编辑区
从开窗起就是 surface，字符走的是第二种；只认第一种会让每次 C-_ 只撤一个字符
（document-model.md §2.7 明确说要合并）。三个命令的 `cadr` 都是要插入的字符。"
  (and (consp command)
       (member (car command) '(com-insert-item
                               com-document-editor-insert
                               com-chat-input-insert)
               :test #'eq)
       (characterp (cadr command))
       (not (member (cadr command) '(#\Newline #\Return)))))
